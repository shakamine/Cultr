"""Drive the MCP client in the installed Codex binary without a model turn."""
import contextlib
import json
import os
from pathlib import Path
import queue
import subprocess
import threading
import time


def reap(process):
    if process.poll() is None:
        process.terminate()
    try:
        process.wait(timeout=8)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait(timeout=5)
    # The child is reaped. Check that its PID has disappeared.
    assert subprocess.run(["ps", "-p", str(process.pid)], stdout=subprocess.DEVNULL).returncode != 0


class Client:
    def __init__(self, process):
        self.proc = process
        self.seq = 0
        self.messages = queue.Queue()
        threading.Thread(target=self.read_messages, daemon=True).start()

    def read_messages(self):
        for line in self.proc.stdout:
            self.messages.put(json.loads(line))
        self.messages.put(None)

    def request(self, method, params):
        self.seq += 1
        self.proc.stdin.write(json.dumps(dict(id=self.seq, method=method, params=params)) + "\n")
        self.proc.stdin.flush()
        deadline = time.monotonic() + 75
        while time.monotonic() < deadline:
            msg = self.messages.get(timeout=max(0.01, deadline - time.monotonic()))
            if msg is None:
                raise RuntimeError("Codex exited before replying to " + method)
            if msg.get("id") == self.seq and "method" not in msg:
                if "error" in msg:
                    raise RuntimeError(str(msg["error"]))
                return msg["result"]
        raise TimeoutError(method)

    def discover(self):
        result = self.request("mcpServerStatus/list", dict(threadId=self.thread, serverName="cultr"))
        return set(next(item for item in result["data"] if item["name"] == "cultr")["tools"])

    def call(self, name, **args):
        reply = self.request("mcpServer/tool/call", dict(threadId=self.thread, server="cultr",
                                                         tool=name, arguments=args))
        value = reply["structuredContent"]
        if reply.get("isError"):
            raise ValueError(value)
        return value


@contextlib.contextmanager
def codex_client(url):
    cmd = ["codex", "app-server", "--stdio", "-c", "mcp_servers.cultr.url=" + json.dumps(url)]
    with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True) as proc:
        try:
            c = Client(proc)
            c.request("initialize", dict(clientInfo=dict(name="cultr_acceptance", version="1"),
                                         capabilities=dict(experimentalApi=True)))
            proc.stdin.write('{"method":"initialized"}\n')
            proc.stdin.flush()
            res = c.request("thread/start", dict(cwd=str(Path.cwd()), ephemeral=True,
                                                 approvalPolicy="never", sandbox="read-only"))
            c.thread = res["thread"]["id"]
            yield c
        finally:
            proc.stdin.close()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
            reap(proc)
