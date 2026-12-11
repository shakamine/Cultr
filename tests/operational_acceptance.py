"""Exercise concurrent tabs, MCP replay and point-in-time recovery with synthetic data."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, ExitStack
import ipaddress
from pathlib import Path
import re
import socket
import subprocess
import tempfile

from acceptance import check_boundary, commit, preview, seed
from codex_client import codex_client
from probe import free_port, shiny_worker

LAB = "http://shiny.example.org:3838/users/example/"
REQUEST = "m4-freeze"


def contents(client):
    cultures = client.call("list_cultures")["cultures"]
    return dict(cultures=cultures, history=[client.call("get_culture_history", group_id=r["id"]) for r in cultures],
                reference=client.call("get_reference_data"), receipt=client.call("get_operation_result", request_id=REQUEST))


def exercise(base):
    group = seed(base)
    subprocess.run(["node", "tests/browser.mjs", base, "two-tabs"], check=True)
    with ExitStack() as stack:
        clients = [stack.enter_context(codex_client(base + "mcp")) for _ in range(2)]
        c = clients[0]
        events = c.call("get_culture_history", group_id=group)["events"]
        feeds = [e for e in events if e["kind"] == "feed"]
        assert len(feeds) == 2 and {e["channel"] for e in feeds} == {"shiny"}
        assert sum(e["medium"].startswith("Tab medium ") for e in feeds) == 1
        assert sum(e["medium"] == "Reconciled medium" for e in feeds) == 1
        at = max(e["occurred_at"] for e in feeds)
        fields = dict(group_id=group, occurred_at=at, quantity=1, vials=3,
                      label="Rehearsal lot", storage_location="Fixture box")
        draft = preview(c, "freeze", fields)
        with ThreadPoolExecutor(max_workers=2) as pool:
            replies = list(pool.map(lambda client: commit(client, draft, REQUEST), clients))
        assert replies[0] == replies[1]
        assert replies[0] == dict(schema_version=1, **c.call("get_operation_result", request_id=REQUEST)["result"])
        wrong = preview(c, "freeze", {**fields, "label": "Alternative lot"})
        try:
            commit(c, wrong, REQUEST)
        except ValueError as exc:
            assert exc.args[0]["code"] == "CONFLICT"
        else:
            raise AssertionError("A reused key accepted a different payload.")
        ref = c.call("get_reference_data")
        stock, = ref["frozen_stocks"]
        assert stock["remaining_vials"] == 3 and stock["source_group_id"] == group
        thaw = preview(c, "thaw", dict(stock_id=stock["id"], occurred_at=at, vials=1, label="Recovered culture",
                       quantity=1, vessel_id=ref["vessels"][0]["id"]))
        child = commit(c, thaw, "m4-thaw")["entity_id"]
        parent, = c.call("get_culture_history", group_id=child)["parents"]
        assert parent["id"] == group and parent["relation"] == "thaw"
        state = contents(c)
        assert state["reference"]["frozen_stocks"][0]["remaining_vials"] == 2
        assert {r["label"]: r["quantity"] for r in state["cultures"]} == {"G01": 4, "Recovered culture": 1}
        assert sum(e["kind"] == "freeze" for e in c.call("get_culture_history", group_id=group)["events"]) == 1
    print("PASS: two sessions replayed one freeze, and a changed payload conflicted.", flush=True)
    return draft, state


def mark_after_backup(base):
    with codex_client(base + "mcp") as c:
        commit(c, preview(c, "register_cell_line", dict(name="After snapshot")), "m4-after")
        assert c.call("get_operation_result", request_id="m4-after")["status"] == "committed"


def verify_restored(base, draft, state):
    with codex_client(base + "mcp") as c:
        assert c.call("get_operation_result", request_id="m4-after")["status"] == "unknown"
        assert commit(c, draft, REQUEST) == dict(schema_version=1, **state["receipt"]["result"])
        assert contents(c) == state
    subprocess.run(["node", "tests/browser.mjs", base, "read-only"], check=True)
    print("PASS: same URL recovered inventory, provenance, history and receipt at the backup point.", flush=True)


def local(lan_address):
    port = free_port()
    base = f"http://127.0.0.1:{port}/"
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        db = root / "working.sqlite"
        restored = root / "restored.sqlite"
        with shiny_worker("scripts/run.R", {"CULTR_DB": str(db)}, port):
            check_boundary(base)
            if lan_address:
                address = ipaddress.IPv4Address(lan_address)
                if address.is_loopback or address.is_unspecified:
                    raise ValueError("Supply this computer's non-loopback IPv4 address.")
                with socket.socket() as own_address:
                    own_address.bind((str(address), 0))
                try:
                    sock = socket.create_connection((str(address), port), timeout=3)
                except ConnectionRefusedError:
                    print("PASS: local worker refused a connection on this computer's LAN address.")
                else:
                    sock.close()
                    raise AssertionError("Local worker accepted a LAN connection.")
            result = exercise(base)
            subprocess.run(["python3","scripts/copy-db.py","backup",db,root/"snapshot.sqlite"], check=True)
            mark_after_backup(base)
        subprocess.run(["python3","scripts/copy-db.py","restore",root/"snapshot.sqlite",restored], check=True)
        with shiny_worker("scripts/run.R", {"CULTR_DB": str(restored)}, port):
            verify_restored(base, *result)


@contextmanager
def shared_site(host):
    if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.@-]*", host):
        raise ValueError("Invalid SSH host.")
    helper = Path("tests/shared_drill.py").read_text()

    def remote(*args, capture=False):
        return subprocess.run(["ssh","-o","BatchMode=yes",host,"python3","-",*args], input=helper,
                              text=True, check=True, stdout=subprocess.PIPE if capture else None)

    token = remote("setup", capture=True).stdout.strip()
    if not re.fullmatch(r"cultr-m4-[a-z0-9_]{8}", token):
        raise ValueError("Unexpected rehearsal identifier.")
    try:
        yield LAB + token + "/", lambda action: remote(action, token)
    finally:
        remote("cleanup", token)
        print("Removed the synthetic server route and rehearsal files.", flush=True)


def shared(host):
    with shared_site(host) as (base, remote):
        check_boundary(base)
        result = exercise(base)
        remote("backup")
        mark_after_backup(base)
        remote("recover")
        verify_restored(base, *result)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--shared-server", metavar="SSH_ALIAS")
    mode.add_argument("--local-lan-address", metavar="IP")
    args = parser.parse_args()
    if args.shared_server:
        shared(args.shared_server)
    else:
        local(args.local_lan_address)
