"""Lab probe (fork, 2026-12-10): raw shapes Hermes 1.0 gives for the cases that failed in the app checks.
Run against `lab.sh up v1.0.0 approval`.
  1. Hermes API run with lab:todo: every SSE event naming a tool (does todo carry args/output? names?)
  2. Hermes API run with lab:delegate: subagent events (child_session_id?)
  3. Dashboard (canonical owner on 1.0): lab:todo turn, then session.resume rows (tool calls kept how?)
  4. Dashboard: a bot profile's session, prompt.submit with and without `profile`
"""
import asyncio
import json
import time
import urllib.request

import check
from check import API, KEY, Dashboard, api, api_session


def run_events(text):
    sid = api_session()
    status, body = api("POST", "/v1/runs", {"input": text, "session_id": sid})
    run = json.loads(body)["run_id"]
    request = urllib.request.Request(f"{API}/v1/runs/{run}/events", headers={"Authorization": f"Bearer {KEY}"})
    events = []
    with urllib.request.urlopen(request, timeout=90) as response:
        for raw in response:
            line = raw.decode().strip()
            if line.startswith("data:"):
                try:
                    events.append(json.loads(line[5:].strip()))
                except ValueError:
                    pass
            if any(e.get("event") in ("run.completed", "run.failed") for e in events[-1:]):
                break
    return sid, events


async def main():
    print("== 1. API lab:todo tool events")
    sid, events = run_events("lab:todo")
    for e in events:
        if "tool" in json.dumps(e)[:400]:
            print("  ", json.dumps(e)[:500])
    print("== 2. API lab:delegate subagent events")
    sid, events = run_events("lab:delegate")
    for e in events:
        if "subagent" in json.dumps(e)[:300]:
            print("  ", json.dumps(e)[:500])
    print("== 3. Dashboard lab:todo then resume rows")
    dash = await Dashboard.connect()
    print("   authority:", dash.authority)
    made = await dash.call("session.create", {"source": "desktop", "close_on_disconnect": False})
    runtime, stored = made["session_id"], made.get("stored_session_id") or made["session_id"]
    await dash.call("prompt.submit", {"session_id": runtime, "text": "lab:todo", "submission_id": f"p-{time.time()}"})
    deadline = time.time() + 60
    while time.time() < deadline:
        try:
            ev = await asyncio.wait_for(dash.events.get(), 1)
        except asyncio.TimeoutError:
            continue
        if ev.get("type", "").startswith("tool"):
            print("   live", ev.get("type"), json.dumps(ev.get("payload"))[:300])
        if ev.get("session_id") == runtime and ev.get("type") in ("message.complete", "error"):
            break
    await asyncio.sleep(1)
    resumed = await dash.call("session.resume", {"session_id": stored, "omit_messages": False})
    for row in resumed.get("messages") or []:
        print("   row", json.dumps({k: v for k, v in row.items() if k not in ("display_metadata",)})[:400])
    print("== 4. bot profile session, submit with/without profile")
    try:
        await dash.call("profiles.create", {"name": "probe", "clone_from": "default", "no_alias": True})
    except Exception as error:
        print("   profiles.create", error)
    made = await dash.call("session.create", {"profile": "probe", "hidden": True, "follow_profile_config": True,
                                              "source": "gui", "close_on_disconnect": False})
    runtime = made["session_id"]
    for with_profile in (False, True):
        params = {"session_id": runtime, "text": "hi", "submission_id": f"b-{time.time()}"}
        if with_profile:
            params["profile"] = "probe"
        rid = f"lab-raw-{time.time()}"
        dash.pending[rid] = asyncio.get_running_loop().create_future()
        await dash.ws.send(json.dumps({"jsonrpc": "2.0", "id": rid, "method": "prompt.submit", "params": params}))
        msg = await asyncio.wait_for(dash.pending[rid], 30)
        print(f"   profile={with_profile}:", json.dumps(msg.get("error") or msg.get("result"))[:300])
    print("== 5. a turn waiting on a question: resume snapshot, then interrupt")
    made = await dash.call("session.create", {"source": "desktop", "close_on_disconnect": False})
    runtime, stored = made["session_id"], made.get("stored_session_id") or made["session_id"]
    await dash.call("prompt.submit", {"session_id": runtime, "text": "lab:question", "submission_id": f"q-{time.time()}"})
    deadline = time.time() + 30
    while time.time() < deadline:
        try:
            ev = await asyncio.wait_for(dash.events.get(), 1)
        except asyncio.TimeoutError:
            continue
        if str(ev.get("type", "")).endswith(".request"):
            print("   asked:", ev.get("type"), json.dumps(ev.get("payload"))[:200])
            break
    snap = await dash.call("session.resume", {"session_id": stored, "omit_messages": True})
    print("   snapshot:", json.dumps({k: snap.get(k) for k in ("session_id", "running", "execution_generation", "revision", "pending", "prompts")})[:600])
    for gen in (snap.get("execution_generation"), (snap.get("execution_generation") or 0) + 1):
        try:
            got = await dash.call("session.interrupt", {"session_id": runtime, "execution_generation": gen})
            print(f"   interrupt gen={gen}: ok", json.dumps(got)[:200])
            break
        except Exception as error:
            print(f"   interrupt gen={gen}: {error}")
    await dash.ws.close()


asyncio.run(main())
