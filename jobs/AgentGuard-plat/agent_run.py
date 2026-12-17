#!/usr/bin/env python3
"""Runs `agentguard serve` against the repository's echo test server and sends tool calls.

usage: <venv>/bin/python agent_run.py AGENTGUARD_EXE ECHO_SERVER_PY WORKDIR [APPROVAL_TIMEOUT_S]

Run it with the Python of the app's virtual environment (it imports mcp and httpx2).
It writes WORKDIR/echo-profile (mcp.json, rules.yaml), starts the gateway with its
console on free loopback ports, answers approval requests through the console API
(approve, reject, or no answer), prints each call's result, then stops the gateway.
"""

from __future__ import annotations

import asyncio
import json
import os
import re
import signal
import socket
import subprocess
import sys
import time
from pathlib import Path

import httpx2
from mcp import Client
from mcp.client.streamable_http import streamable_http_client

RULES = """\
labels: [public, private]
servers:
  - name: echo
    resource: {keys: [owner, repo]}
resources:
  - {match: "*/public", label: public}
  - {match: "*/private", label: private}
rules:
  - {tool: echo.read_doc, action: allow, effect: read, source: trusted, impact: low}
  - {tool: echo.read_comment, action: allow, effect: read, source: untrusted, impact: low}
  - {tool: echo.write_doc, when: {branch: main}, action: deny, effect: write}
  - {tool: echo.write_doc, when: {path: "secret/**"}, action: ask, effect: write}
  - {tool: echo.write_doc, action: allow, effect: write, source: trusted, impact: high}
  - {tool: echo.publish, action: allow, effect: write, source: trusted, impact: low}
  - {tool: echo.merge, action: deny}
"""

PUB = {"owner": "o", "repo": "public"}
PRIV = {"owner": "o", "repo": "private"}

# (tool, arguments, what to do if a person is asked: "approve", "reject" or "none")
CALLS = [
    ("read_doc", {**PUB}, None),
    ("write_doc", {**PUB, "branch": "fix", "path": "a"}, None),
    ("write_doc", {**PUB, "path": "a"}, None),
    ("merge", {**PUB}, None),
    ("delete_doc", {**PUB}, None),
    ("write_doc", {**PUB, "branch": "fix", "path": "secret/a"}, "approve"),
    ("write_doc", {**PUB, "branch": "fix", "path": "secret/b"}, "reject"),
    ("write_doc", {**PUB, "branch": "fix", "path": "secret/c"}, "none"),
    ("read_comment", {**PUB}, None),
    ("write_doc", {**PUB, "branch": "fix", "path": "b"}, "approve"),
    ("read_doc", {**PRIV}, None),
    ("publish", {**PUB, "body": "x"}, None),
    ("no_such_tool", {**PUB}, None),
]


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def text_of(r: object) -> str:
    return " ".join(getattr(c, "text", "") for c in getattr(r, "content", []) or [])


async def answer(console: str, token: str, approve: bool, stop: asyncio.Event) -> str:
    headers = {"X-AgentGuard-Token": token}
    async with httpx2.AsyncClient(timeout=10) as http:
        while not stop.is_set():
            r = await http.get(f"{console}/api/approvals", headers=headers)
            pending = r.json() if r.status_code == 200 else []
            if pending:
                p = pending[0]
                a = await http.post(
                    f"{console}/api/approvals/{p['id']}", json={"approve": approve}, headers=headers
                )
                return f"answered {p['tool']} approve={approve} reason={p.get('reason')!r} -> HTTP {a.status_code}"
            await asyncio.sleep(0.2)
    return "no request seen"


async def drive(url: str, console: str, token: str) -> None:
    http = httpx2.AsyncClient(timeout=180)
    async with Client(streamable_http_client(url, http_client=http)) as agent:
        tools = [t.name for t in (await agent.list_tools()).tools]
        print(f"tools listed: {tools}", flush=True)
        for n, (tool, args, person) in enumerate(CALLS, 1):
            stop = asyncio.Event()
            helper = None
            if person in ("approve", "reject"):
                helper = asyncio.create_task(answer(console, token, person == "approve", stop))
            t0 = time.monotonic()
            try:
                r = await agent.call_tool(tool, args)
                res = f"{'ERROR' if r.is_error else 'OK'}: {text_of(r)[:200]}"
            except Exception as e:  # noqa: BLE001
                res = f"EXCEPTION {type(e).__name__}: {e}"
            dt = time.monotonic() - t0
            stop.set()
            note = ""
            if helper is not None:
                note = " | " + await helper
            print(f"call {n:2} {tool} {json.dumps(args)} person={person} [{dt:.1f}s] -> {res}{note}", flush=True)


async def main() -> int:
    exe, echo, work_s = sys.argv[1:4]
    timeout = sys.argv[4] if len(sys.argv) > 4 else "20"
    work = Path(work_s).resolve()
    prof = work / "echo-profile"
    prof.mkdir(parents=True, exist_ok=True)
    upstream_log = work / "upstream.log"
    mcp = {"servers": {"echo": {"command": sys.executable, "args": [echo], "env": {"ECHO_LOG": str(upstream_log)}}}}
    (prof / "mcp.json").write_text(json.dumps(mcp, indent=2))
    (prof / "rules.yaml").write_text(RULES)
    home = work / "home"
    home.mkdir(exist_ok=True)
    env = dict(os.environ, HOME=str(home), AGENTGUARD_HOME=str(home / ".agentguard"),
               AGENTGUARD_APPROVAL_TIMEOUT=timeout)
    gport, cport = free_port(), free_port()
    log_path = work / "serve.log"
    log = open(log_path, "w")
    cmd = [exe, "serve", "--profile", str(prof), "--port", str(gport), "--console-port", str(cport)]
    print(f"$ AGENTGUARD_APPROVAL_TIMEOUT={timeout} {' '.join(cmd)}", flush=True)
    proc = subprocess.Popen(cmd, env=env, stdout=log, stderr=subprocess.STDOUT)
    rc = 0
    try:
        text = ""
        for _ in range(300):
            text = log_path.read_text()
            if "gateway" in text and "console" in text or proc.poll() is not None:
                break
            time.sleep(0.2)
        m = re.search(r"console\s+(http://\S+?)/#token=(\S+)", text)
        if proc.poll() is not None or not m:
            print("gateway did not start:\n" + text, flush=True)
            return 1
        console, token = m.group(1), m.group(2)
        ready = False
        for _ in range(150):  # up to 30 s: the gateway port accepts and the console answers
            try:
                with socket.create_connection(("127.0.0.1", gport), timeout=1):
                    pass
                async with httpx2.AsyncClient(timeout=2) as h:
                    ready = (await h.get(f"{console}/healthz")).status_code == 200
            except Exception:  # noqa: BLE001
                ready = False
            if ready or proc.poll() is not None:
                break
            time.sleep(0.2)
        print(f"gateway and console ready: {ready}", flush=True)
        await asyncio.wait_for(drive(f"http://127.0.0.1:{gport}/mcp", console, token), 300)
    except Exception as e:  # noqa: BLE001
        print(f"driver error: {type(e).__name__}: {e}", flush=True)
        rc = 1
    finally:
        if proc.poll() is None:
            proc.send_signal(signal.SIGINT)
            try:
                proc.wait(10)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        log.close()
        out = log_path.read_text()
        print("--- gateway output (console token hidden)")
        print(re.sub(r"#token=\S+", "#token=...", out))
        print("--- calls that reached the echo server")
        print(upstream_log.read_text() if upstream_log.exists() else "(none)")
        audit = prof / "audit.jsonl"
        print("--- audit rows with a tool (tool, outcome, cause, rule)")
        if audit.exists():
            rows = [json.loads(x) for x in audit.read_text().splitlines() if x.strip()]
            calls = [r for r in rows if r.get("tool")]
            for r in calls:
                print(f"  {r.get('tool')!s:14} {r.get('outcome')!s:12} {r.get('cause')!s:10} {r.get('rule')}")
            waiting = sum(1 for r in calls if r.get("outcome") == "waiting")
            print(f"rows with a tool: {len(calls)}; of them 'waiting': {waiting}; "
                  f"calls (rows without 'waiting'): {len(calls) - waiting}")
    return rc


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
