"""lab.sh apps, the host's half: an MCP tool with a screen of its own (mcp_apps_stub.py) through
Redde's plugin (mcp_apps.py), against an unmodified Hermes, on both connections.

  index    `apps index default` lists mcp__labapps__lab_counter and lab_counter_add (its page's
           alone), and not lab_reset (no screen).
  calls    "lab:app" makes the agent call the counter from 3: `apps calls default <chat>` has the
           call, with its arguments and what it gave back ({"count": 3}), on the Dashboard and the API.
  screen   `apps ui` hands over the page (text/html;profile=mcp-app, prefersBorder).
  page     `apps call` runs lab_counter_add (3 by 1: 4); lab_reset, the agent's alone, is refused,
           and so is a server that isn't there.

Run against a lab that is up with the push scenario and LAB_APPS=1 (lab.sh apps does both).
"""
import asyncio
import base64
import json
import sys
import time

import check
from check import Dashboard, api, api_session, report

PREFIX = "redde-push apps "
COUNTER = "mcp__labapps__lab_counter"


def b64(value) -> str:
    return base64.urlsafe_b64encode(json.dumps(value).encode()).decode().rstrip("=")


def parsed(output: str) -> dict:
    if not isinstance(output, str) or not output.startswith(PREFIX):
        return {"error": f"not an apps answer: {str(output)[:160]}"}
    return json.loads(output[len(PREFIX):])


def over_api(arg: str) -> dict:
    status, text = api("POST", "/v1/redde/command", {"command": arg})
    if status >= 300:
        return {"error": f"HTTP {status} {text[:160]}"}
    return parsed(json.loads(text).get("output"))


async def over_dashboard(dash, arg: str) -> dict:
    return parsed((await dash.redde(arg)).get("output"))


async def dashboard_turn(dash, text: str) -> tuple[str, str]:
    """A chat and one turn in it, as the app sends it: (its stored id, what the agent said)."""
    created = await dash.create({"source": "desktop", "close_on_disconnect": False})
    runtime, stored = created["session_id"], created.get("stored_session_id") or created["session_id"]
    while not dash.events.empty():
        dash.events.get_nowait()
    await dash.submit(runtime, text)
    said, deadline = "", time.time() + 90
    while time.time() < deadline:
        try:
            event = await asyncio.wait_for(dash.events.get(), 2)
        except asyncio.TimeoutError:
            continue
        if event.get("session_id") != runtime:
            continue
        if event.get("type") == "message.complete":
            said = str((event.get("payload") or {}).get("text") or "")
            break
    return stored, said


def the_call(calls: list) -> dict:
    return next((c for c in reversed(calls) if c.get("name") == COUNTER), {})


def kept_right(call: dict) -> bool:
    return (call.get("server") == "labapps" and call.get("tool") == "lab_counter" and call.get("uri") == "ui://lab/counter.html"
            and call.get("args") == {"start": 3} and (call.get("result") or {}).get("structuredContent") == {"count": 3})


async def main() -> int:
    dash = await Dashboard.connect()
    await dash.known()

    print("Index")
    for where, ask in (("Dashboard", None), ("API", over_api)):
        listed = (await over_dashboard(dash, "apps index default")) if ask is None else ask("apps index default")
        names = sorted(a.get("name") for a in listed.get("apps") or [])
        report(names == [COUNTER, "mcp__labapps__lab_counter_add"], f"{where}: the tools with screens are listed", listed)
        counter = next((a for a in listed.get("apps") or [] if a.get("name") == COUNTER), {})
        report(counter.get("uri") == "ui://lab/counter.html" and counter.get("visibility") == ["model", "app"],
               f"{where}: with the screen's address and who may call it", counter)

    print("Calls")
    stored, said = await dashboard_turn(dash, "lab:app please")
    report("[app: counter]" in said, "Dashboard: the agent called the counter", said[:120])
    call = the_call((await over_dashboard(dash, f"apps calls default {stored}")).get("calls") or [])
    report(kept_right(call), "Dashboard: the call is kept with what it was given and gave back", call)
    session = api_session()
    status, text = api("POST", f"/api/sessions/{session}/chat/stream", {"input": "lab:app please"})
    report(status < 300, "API: the turn ran", f"HTTP {status} {text[-160:]}")
    call = the_call(over_api(f"apps calls default {session}").get("calls") or [])
    report(kept_right(call), "API: the call is kept with what it was given and gave back", call)

    print("Screen and page")
    for where, ask in (("Dashboard", None), ("API", over_api)):
        async def say(arg):
            return (await over_dashboard(dash, arg)) if ask is None else ask(arg)
        page = (await say("apps ui default " + b64({"server": "labapps", "uri": "ui://lab/counter.html"}))).get("screen") or {}
        report(page.get("mimeType") == "text/html;profile=mcp-app" and "Lab counter" in (page.get("html") or "") and page.get("prefersBorder") is True,
               f"{where}: the page is handed over", {k: v for k, v in page.items() if k != "html"})
        added = await say("apps call default " + b64({"server": "labapps", "tool": "lab_counter_add", "arguments": {"count": 3, "by": 1}}))
        report((added.get("result") or {}).get("structuredContent") == {"count": 4}, f"{where}: the page calls its own tool", added)
        refused = await say("apps call default " + b64({"server": "labapps", "tool": "lab_reset", "arguments": {}}))
        report("can't be called from a screen" in str(refused.get("error")), f"{where}: the agent's own tool is refused", refused)
        nowhere = await say("apps call default " + b64({"server": "nowhere", "tool": "x", "arguments": {}}))
        report(bool(nowhere.get("error")), f"{where}: a server that isn't there is refused", nowhere)

    await dash.ws.close()
    if check.failures:
        print(f"\n{len(check.failures)} failed")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
