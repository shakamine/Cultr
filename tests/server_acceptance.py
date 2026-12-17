"""Exercise a dedicated acceptance instance over SSH or check a live URL read-only."""
import argparse
import json
from contextlib import contextmanager
import re
import socket
import subprocess
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from acceptance import TOOLS, check_boundary, live_browser, seed, verify
from codex_client import codex_client, reap


def server_url(parser, url):
    if not re.fullmatch(r"https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~-]+)*/?", url):
        parser.error("Use an HTTP or HTTPS URL without credentials, query or fragment.")
    return url.rstrip("/") + "/"


@contextmanager
def forward(host, port):
    # Never run a write scenario through an already occupied local port.
    with socket.socket() as available:
        available.bind(("127.0.0.1", port))
    command = ["ssh", "-o", "BatchMode=yes", "-o", "ExitOnForwardFailure=yes",
               "-o", "ConnectTimeout=8", "-N", "-L", f"127.0.0.1:{port}:127.0.0.1:{port}", host]
    with subprocess.Popen(command) as proc:
        try:
            for _ in range(100):
                if proc.poll() is not None:
                    raise RuntimeError("SSH forward exited.")
                try:
                    with socket.create_connection(("127.0.0.1", port), timeout=.2):
                        break
                except OSError:
                    time.sleep(.1)
            else:
                raise TimeoutError("SSH forward did not start.")
            yield
        finally:
            reap(proc)


def worker_ids(host):
    # Restrict inspection to the acceptance unit's cgroup. The SSH probe does not touch HTTP.
    cmd = """set -eu
unit=$(systemctl --user show cultr-acceptance.service -p ControlGroup --value)
test -n "$unit"
while read -r p; do
  if test "$(cat "/proc/$p/comm" 2>/dev/null || true)" = R; then echo "$p"; fi
done < "/sys/fs/cgroup$unit/cgroup.procs" """
    return set(subprocess.check_output(["ssh", "-o", "BatchMode=yes", host, cmd], text=True).split())


def check_live_authority(base):
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "ping"}).encode()
    for name in ("Host", "Origin"):
        extra = {name: "untrusted.invalid" if name == "Host" else "https://untrusted.invalid"}
        try:
            with urlopen(Request(base + "mcp", data=body, headers={**headers, **extra}), timeout=10):
                raise AssertionError("Live route accepted an untrusted " + name)
        except HTTPError as err:
            assert err.code == 403 and "Access-Control-Allow-Origin" not in err.headers
    print("PASS: live endpoint rejected untrusted Host and Origin with HTTP 403.")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    mode = p.add_mutually_exclusive_group(required=True)
    mode.add_argument("ssh_host", nargs="?", metavar="SSH_ALIAS",
                      help="Write fixtures to the dedicated acceptance instance via SSH.")
    mode.add_argument("--live-read-only", metavar="LIVE_URL",
                      help="Check the live UI and MCP reader without creating fixtures.")
    args = p.parse_args()
    if args.live_read_only is not None:
        base = server_url(p, args.live_read_only)
        check_live_authority(base)
        with codex_client(base + "mcp") as client:
            assert client.discover() == TOOLS
            assert client.call("list_cultures", limit=1)["schema_version"] == 1
            reference = client.call("get_reference_data", limit=1)
            assert isinstance(reference["frozen_stocks"], list)
            assert isinstance(client.call("list_cultures", status="ended", limit=1)["cultures"], list)
            assert set(reference["operations"]) == {
                "register_cell_line", "register_vessel", "edit_cell_line", "edit_vessel",
                "register_group", "observe", "feed", "note", "passage", "split_group",
                "treat", "end_treatment", "freeze", "thaw", "harvest_cells", "harvest_supernatant", "end", "correct", "void",
            }
        subprocess.run(["node", "tests/browser.mjs", base, "read-only"], check=True)
        print("PASS: live Codex discovery and inventory read.")
        return
    host = args.ssh_host
    if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.@-]*", host):
        p.error("Use an SSH alias or host name.")
    base = "http://127.0.0.1:43839/acceptance/"
    with forward(host, 43839):
        group = seed(base)
        check_boundary(base)
        live_browser(base, group)
        verify(base, full=True)
        old = worker_ids(host)
        assert old, "The initial R worker must be present."
        deadline = time.monotonic() + 50
        while worker_ids(host):
            if time.monotonic() >= deadline:
                raise TimeoutError("The acceptance R worker did not idle out.")
            time.sleep(2)
        # Codex is the first app client after idle shutdown.
        verify(base, full=True)
        new = worker_ids(host)
        assert new and old.isdisjoint(new), (old, new)
        subprocess.run(["node", "tests/browser.mjs", base, "verify"], check=True)
        print("PASS: verified idle worker exit and cold MCP reconnection at the Shiny Server subpath.")


if __name__ == "__main__":
    main()
