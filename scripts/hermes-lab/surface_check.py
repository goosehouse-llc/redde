"""GitHub issue 86: a chat opened again (`session.resume`) is told which interface it is on. Without a
`source`, Hermes takes its own process's surface ("tui" unless its environment says it is the
desktop app), and the agent is told it now runs in a terminal: MEDIA: tags print as text, no
inline previews, for the rest of the chat. The app names its surface on every resume as it does
on create ("desktop" on `hermes serve`, "gui" on the canonical owner, the same hint).

For each Dashboard of the lab's (`hermes serve` on :19119, and with LAB_WEBAPP=1 the gateway's own
on :19120): a chat made and answered on one connection, Hermes started again (no chat live in it), then the chat
reopened on a fresh connection, once with
no source and once with the app's, and answered again. The stub model records the interface the
agent was told (`platform`, `switched_to` in hits.jsonl).

Run with the release's own Python, against a lab that is up:
    LAB_WEBAPP=1 scripts/hermes-lab/lab.sh up v0.23.2 approval
    ~/.cache/redde-hermes-lab/hermes-v0.23.2/.venv/bin/python scripts/hermes-lab/surface_check.py
"""
import asyncio
import glob
import json
import os
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import record_fixtures as lab   # noqa: E402  (its Socket and login)

HITS = os.path.expanduser(os.environ.get("LAB_HITS", "~/.cache/redde-hermes-lab/hits.jsonl"))
failures = []


def report(ok, what, detail=""):
    print(f"  {'PASS' if ok else 'FAIL'}  {what} {'' if ok else detail}")
    if not ok:
        failures.append(what)


def hit_for(text):
    """The model request of the turn that said `text` (not the title Hermes asks for after it)."""
    with open(HITS) as f:
        hits = [json.loads(line) for line in f if line.strip()]
    return next((hit for hit in reversed(hits) if hit.get("tools") and text in (hit.get("asked") or "")), {})


LAB_HOME = os.path.expanduser(os.environ.get("REDDE_LAB_HOME", "~/.cache/redde-hermes-lab"))


def listening(port):
    found = subprocess.run(["lsof", "-ti", f"tcp:{port}", "-sTCP:LISTEN"], capture_output=True, text=True).stdout.split()
    return [int(pid) for pid in found
            if "hermes" in subprocess.run(["ps", "-o", "command=", "-p", pid], capture_output=True, text=True).stdout]


def up(url):
    try:
        urllib.request.urlopen(url, timeout=2).read()
        return True
    except urllib.error.HTTPError as error:
        return error.code < 500   # 503: still starting
    except Exception:
        return False


def restart(canonical):
    """Hermes started again, as after an update or a reboot: no chat is live in it any more. The
    gateway (`gateway run`, the Webapp's owner) or `hermes serve`, started as lab.sh does."""
    port, args, ready = ((19120, ["gateway", "run"], lab.WEBAPP + "/api/status") if canonical
                         else (19119, ["serve", "--host", "127.0.0.1", "--port", "19119", "--skip-build"], lab.SERVE + "/api/status"))
    for pid in listening(port):
        os.kill(pid, signal.SIGTERM)
    for _ in range(60):
        if not listening(port):
            break
        time.sleep(0.25)
    run = max(glob.glob(os.path.join(LAB_HOME, "run-*")), key=os.path.getmtime)
    env = dict(os.environ, HERMES_HOME=os.path.join(run, ".hermes"))
    log = open(os.path.join(run, "surface-restart.log"), "a")
    process = subprocess.Popen([os.path.join(os.path.dirname(sys.executable), "hermes"), *args], cwd=run, env=env,
                               stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
    with open(os.path.join(LAB_HOME, "pids"), "a") as pids:
        pids.write(f"{process.pid}\n")
    for _ in range(240):
        if up(ready) and (not canonical or up(lab.API + "/health")):
            return True
        time.sleep(0.5)
    return False


async def turn(sock, runtime, text, canonical):
    params = {"session_id": runtime, "text": text}
    if canonical:
        params["submission_id"] = str(uuid.uuid4())
    sock.drain()
    submitted = await sock.call("prompt.submit", params)
    if "error" in submitted:
        return submitted["error"]
    await sock.turn_events(runtime)
    await asyncio.sleep(0.5)
    return None


async def check(base, canonical):
    surface = "gui" if canonical else "desktop"
    told = "desktop"   # what both owners tell the agent for that surface
    name = "Webapp" if canonical else "hermes serve"
    print(f"{name} ({base})")
    for resume_source in (None, surface):
        maker = await lab.Socket.connect(base)
        await maker.ready()
        create = {"source": surface} if canonical else {"source": surface, "close_on_disconnect": False}
        made = lab.result(await maker.call("session.create", create))
        runtime, stored = made.get("session_id"), made.get("stored_session_id") or made.get("session_id")
        hello = f"Hello, lab {uuid.uuid4().hex[:8]}."
        problem = await turn(maker, runtime, hello, canonical)
        first = hit_for(hello)
        report(problem is None and first.get("platform") == told,
               f"{name}: a new chat is told it is on {told}", f"error {problem}, hit {first.get('platform')!r}")
        await maker.ws.close()
        if not restart(canonical):
            report(False, f"{name}: Hermes comes back after a restart")
            return
        for _ in range(60):   # the sign-in can answer 503 a moment longer
            try:
                again = await lab.Socket.connect(base)
                break
            except urllib.error.HTTPError as error:
                if error.code < 500:
                    raise
                await asyncio.sleep(1)
        else:
            report(False, f"{name}: the Dashboard lets a client in after a restart")
            return
        await again.ready()
        params = {"session_id": stored, "omit_messages": True}
        if resume_source:
            params["source"] = resume_source
        resumed = await again.call("session.resume", params)
        if "error" in resumed:
            report(False, f"{name}: a resume with source {resume_source!r} is taken", f"{resumed['error']}")
            await again.ws.close()
            continue
        more = f"And again {uuid.uuid4().hex[:8]}."
        problem = await turn(again, lab.result(resumed).get("session_id"), more, canonical)
        hit = hit_for(more)
        switched = hit.get("switched_to")
        if resume_source:
            report(problem is None and switched in (None, told),
                   f"{name}: reopened with source {resume_source!r}, it is still told {told}",
                   f"error {problem}, switched to {switched!r}")
        else:
            # Hermes's own behaviour, the bug the app works around: printed, not failed.
            print(f"  NOTE  {name}: reopened with no source, the agent was told: {switched or 'nothing new'} (prompt says {hit.get('platform')!r})")
        await again.ws.close()


async def main():
    await check(lab.SERVE, canonical=False)
    if os.environ.get("LAB_WEBAPP"):
        await check(lab.WEBAPP, canonical=True)
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    asyncio.run(main())
