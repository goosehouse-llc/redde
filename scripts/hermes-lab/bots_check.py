"""What Hermes does for Bot Mode, as Redde's bots use it (lab.sh bots), over the Dashboard socket:

  roster       `profiles.list` lists every profile, the default first or flagged `is_default`, each
               with `canonical_session` (none before its first chat).
  bot chat     a profile's chat is its session titled exactly "Bot Chat": `session.list {profile,
               title, include_hidden}` finds none at first; `session.create {profile, title,
               hidden, follow_profile_config}` and an eager `session.title` make it; the lookup and
               the roster's `canonical_session` then name it, and a turn in it is answered.
  hidden       the Dashboard's list of the profile's conversations (`GET /api/sessions?profile=`)
               leaves it out.
  resume       `session.resume` with the profile finds it.
  bot mode     with no profile set up as a bot the chat has no `message_agent`; once one profile's
               `ui_meta` has a "hermes-bots" entry (`profiles.configure`), a turn in a Bot Chat
               carries the teammate protocol and the tool, and an ordinary conversation still
               doesn't.
  messaging    Settings' Hermes Bots switch (`setBotsMessageEachOther`): each profile's
               `agent.bot_mode_protocol` read and written whole through `/api/config?profile=`; a bot's
               chat then has no `message_agent` (and none of the protocol), and has it back once on,
               the profile's other settings kept.

Mirrors HermesServeClient's bot calls (Echo/Services/Transport/ServerBots.swift).
Run against a lab that is up with the approval scenario.
"""
import asyncio
import json
import time
from pathlib import Path
import os

import check
from check import HITS, Dashboard, report
from status_check import patch, rest, rest_opener

BOT = "scout"


def hits():
    time.sleep(0.4)
    rows = [json.loads(line) for line in open(HITS) if line.strip()]
    return [r for r in rows if r["stream"]] or rows


async def turn(dash, runtime, text, profile=None):
    """One prompt; the reply's text, or what went wrong. On the canonical session owner (Hermes 1.0's
    Dashboard) a bot's chat is its profile's: a submit that names none is refused "resume required"
    (HermesServeClient.withProfile, issue 94)."""
    while not dash.events.empty():
        dash.events.get_nowait()
    check.clear_hits()
    params = {"session_id": runtime, "text": text}
    if profile and dash.authority:
        params["profile"] = profile
    await dash.call("prompt.submit", params)
    deadline = time.time() + 90
    while time.time() < deadline:
        try:
            event = await asyncio.wait_for(dash.events.get(), 2)
        except asyncio.TimeoutError:
            continue
        if event.get("session_id") != runtime:
            continue
        payload = event.get("payload") or {}
        if event.get("type") == "message.complete":
            return str(payload.get("text") or "")
        if event.get("type") == "error":
            return "error: " + str(payload.get("message"))[:120]
    return "timed out"


async def lookup(dash, profile):
    rows = (await dash.call("session.list", {"profile": profile, "title": "Bot Chat", "include_hidden": True, "limit": 200})).get("sessions") or []
    return next((r for r in rows if r.get("title") == "Bot Chat"), None)


async def comes_back(dash):
    """Start Fresh took a second tap every time (2026-11-04, "Couldn't start fresh" after 10 s): the
    bot's chat had ended the way Redde's do (superseded by a resume, or reaped when the app's socket
    went), which Hermes counts as an accident, so `profiles.list` un-archives it at once
    (`_resurrect_recoverable_canonical`). Shown here, and the way round it: the new chat made in the
    same breath, before any roster read, takes the title, and the old one stays aside."""
    import sqlite3
    db = Path(os.environ["HERMES_HOME"]) / "profiles" / BOT / "state.db"

    async def chat_ended_as_reddes():
        made = await dash.call("session.create", {"profile": BOT, "title": "Bot Chat", "hidden": True, "follow_profile_config": True,
                                                  "source": "desktop", "close_on_disconnect": False})
        await dash.call("session.title", {"session_id": made.get("session_id"), "title": "Bot Chat"})
        await turn(dash, made.get("session_id"), "hello again", BOT)
        stored = made.get("stored_session_id") or made.get("session_id")
        with sqlite3.connect(db) as conn:
            conn.execute("UPDATE sessions SET end_reason = 'superseded_by_resume', ended_at = ? WHERE id = ?", (time.time(), stored))
        return stored

    async def named():
        roster = (await dash.call("profiles.list", {})).get("profiles") or []
        chat = next((p for p in roster if p.get("name") == BOT), {}).get("canonical_session") or {}
        return chat.get("id")

    # Whatever is the bot's chat now goes first, for a clean start.
    if (current := await lookup(dash, BOT)) is not None:
        await dash.call("session.archive", {"session_id": current["id"], "profile": BOT, "archived": True})
    old = await chat_ended_as_reddes()
    await dash.call("session.archive", {"session_id": old, "profile": BOT, "archived": True})
    print(f"  info  archived, then the roster read: it names {'the archived chat again' if await named() == old else 'no old chat'}")
    found = await lookup(dash, BOT)
    print(f"  info  and the title lookup finds {'the archived chat, un-archived' if found and found.get('id') == old else repr(found)}")

    old = await chat_ended_as_reddes() if found is None or found.get("id") != old else old
    await dash.call("session.archive", {"session_id": old, "profile": BOT, "archived": True})
    made = await dash.call("session.create", {"profile": BOT, "title": "Bot Chat", "hidden": True, "follow_profile_config": True,
                                              "source": "desktop", "close_on_disconnect": False})
    titled = await dash.call("session.title", {"session_id": made.get("session_id"), "title": "Bot Chat"})
    new = made.get("stored_session_id") or made.get("session_id")
    now = await named()
    found = await lookup(dash, BOT)
    report(now == new and found is not None and found.get("id") == new,
           "Start Fresh with the new chat made at once: the roster and the lookup name the new one, the old stays aside",
           f"roster {now!r}, lookup {(found or {}).get('id')!r}, new {new!r}, old {old!r}, title {json.dumps(titled)[:80]}")


def set_messaging(opener, on, profiles):
    """What `HermesServeClient.setBotsMessageEachOther` sends: the `agent` section whole."""
    for profile in profiles:
        where = "" if profile == "default" else f"?profile={profile}"
        config = rest(opener, "GET", "/api/config?include_defaults=false" + ("" if not where else "&profile=" + profile))
        agent = dict(config.get("agent") or {})
        if agent.get("bot_mode_protocol", True) == on:
            continue
        agent["bot_mode_protocol"] = on
        rest(opener, "PUT", "/api/config" + where, {"config": {"agent": agent}})


def messaging_of(opener, profile):
    where = "" if profile == "default" else "&profile=" + profile
    return rest(opener, "GET", "/api/config?include_defaults=false" + where)


async def messaging_switch(opener, writer_chat):
    before = messaging_of(opener, "writer")
    set_messaging(opener, False, ["default", BOT, "writer"])
    after = messaging_of(opener, "writer")
    kept = {k: v for k, v in after.items() if k != "agent"} == {k: v for k, v in before.items() if k != "agent"} and \
        {k: v for k, v in (after.get("agent") or {}).items() if k != "bot_mode_protocol"} == \
        {k: v for k, v in (before.get("agent") or {}).items() if k != "bot_mode_protocol"}
    report((after.get("agent") or {}).get("bot_mode_protocol") is False and kept,
           "Hermes Bots off: written to the profile, its other settings kept", json.dumps(after.get("agent"))[:200])
    report((messaging_of(opener, "default").get("agent") or {}).get("bot_mode_protocol") is False, "and to the main profile")
    # A bot's chat still open on the host keeps the agent it was built with: a new connection's
    # resume alone finds it as it was.
    off = await Dashboard.connect()
    resumed = await off.call("session.resume", {"session_id": writer_chat, "profile": "writer", "omit_messages": True})
    await turn(off, resumed.get("session_id"), "@scout can you help?")
    first = hits()[:1]
    print(f"  info  resumed while still open: message_agent {bool(first and first[0].get('message_agent'))}")
    # Closed (`session.close`) and resumed, as the app does on the switch (`setBotsMessageEachOther`
    # closes each bot's chat that isn't mid-turn): built again, off.
    await off.call("session.close", {"session_id": resumed.get("session_id")})
    resumed = await off.call("session.resume", {"session_id": writer_chat, "profile": "writer", "omit_messages": True})
    reply = await turn(off, resumed.get("session_id"), "@scout can you help now?")
    first = hits()[:1]
    report(bool(first) and not first[0].get("message_agent"),
           "with it off, closed and resumed, the bot's chat has no message_agent", f"{reply} {json.dumps(first)}")
    print(f"  info  and the protocol in its prompt: {bool(first and first[0].get('bots'))}")
    await off.call("session.close", {"session_id": resumed.get("session_id")})
    await off.ws.close()
    set_messaging(opener, True, ["default", BOT, "writer"])
    on = await Dashboard.connect()
    resumed = await on.call("session.resume", {"session_id": writer_chat, "profile": "writer", "omit_messages": True})
    print(f"  info  resume after close: {json.dumps(resumed)[:160]}")
    reply = await turn(on, resumed.get("session_id"), "@scout and now?")
    first = hits()[:1]
    report(bool(first) and first[0].get("message_agent"), "on again: message_agent is back", f"{reply} {json.dumps(first)}")
    await on.ws.close()


async def earlier_chats(dash, opener, old):
    """A bot's earlier chats (Redde's Earlier Chats, 2026-10-29): Start Fresh archives the chat
    (`session.archive`), the new one takes the title "Bot Chat" (Hermes clears it off the archived
    one), the Dashboard lists the archived one (`GET /api/profiles/sessions?archived=only`, hidden
    rows included), and bringing it back (the new one archived, the old one given the title and
    unarchived, `PATCH /api/sessions/{id}`) makes it the bot's chat again. Hermes 0.22 and later."""
    try:
        await dash.call("session.archive", {"session_id": old, "profile": BOT, "archived": True})
    except Exception as error:
        print(f"  info  earlier chats: no session.archive here ({str(error)[:80]}), skipped")
        return
    # What Redde reads right after (2026-11-04: Start Fresh took two taps): does the roster still
    # name the chat just archived? Said, not judged.
    for wait in (0, 1, 3):
        await asyncio.sleep(wait)
        roster = (await dash.call("profiles.list", {})).get("profiles") or []
        named = (next((p for p in roster if p.get("name") == BOT), {}).get("canonical_session") or {})
        named = named.get("resolved_id") or named.get("id")
        print(f"  info  {wait}s after the archive, the roster names {'the archived chat' if named == old else repr(named)}")
    made = await dash.call("session.create", {"profile": BOT, "title": "Bot Chat", "hidden": True, "follow_profile_config": True,
                                              "source": "desktop", "close_on_disconnect": False})
    await dash.call("session.title", {"session_id": made.get("session_id"), "title": "Bot Chat"})
    new = made.get("stored_session_id") or made.get("session_id")
    found = await lookup(dash, BOT)
    report(found is not None and found.get("id") == new, "Start Fresh: the new chat takes the title from the archived one",
           json.dumps(found)[:200])
    rows = rest(opener, "GET", f"/api/profiles/sessions?profile={BOT}&archived=only&order=recent&limit=100").get("sessions") or []
    kept = next((r for r in rows if r.get("id") == old), None)
    report(kept is not None, "the Dashboard lists the archived chat, hidden as it is",
           f"{len(rows)} archived; row {json.dumps({k: (kept or {}).get(k) for k in ('id', 'title', 'hidden', 'archived', 'source', 'message_count')})}")
    patch(opener, new, {"archived": True, "profile": BOT})
    patch(opener, old, {"title": "Bot Chat", "archived": False, "profile": BOT})
    found = await lookup(dash, BOT)
    report(found is not None and found.get("id") == old, "brought back, the old chat is the bot's chat again", json.dumps(found)[:200])
    rows = rest(opener, "GET", f"/api/profiles/sessions?profile={BOT}&archived=only&order=recent&limit=100").get("sessions") or []
    report(any(r.get("id") == new for r in rows) and not any(r.get("id") == old for r in rows),
           "and the one it replaced is the earlier chat now", json.dumps([r.get("id") for r in rows]))
    # The Hermes API: no listing of archived chats, but one is still had by its id.
    sid = check.api_session(title="Lab earlier chat")
    patched = check.api("PATCH", f"/api/sessions/{sid}", {"archived": True, "hidden": True})
    status, body = check.api("GET", f"/api/sessions/{sid}")
    got = json.loads(body or "{}")
    listed = [s.get("id") for s in (json.loads(check.api("GET", "/api/sessions?limit=200")[1] or "{}").get("data") or [])]
    report(patched[0] == 200 and status == 200 and (got.get("session") or got).get("id") == sid and sid not in listed,
           "Hermes API: archived and hidden, a chat isn't listed but is had by its id", f"{patched[0]} {status} {body[:200]}")
    status, body = check.api("GET", "/api/sessions?limit=200&title=Lab%20earlier%20chat&include_hidden=true")
    report(sid not in [s.get("id") for s in json.loads(body or "{}").get("data") or []],
           "Hermes API: the title lookup leaves an archived one out too", body[:200])
    # A bot's chat made over the API is hidden like the Dashboard's, and still found by its title.
    chat = check.api_session(title="Bot Chat")
    hid = check.api("PATCH", f"/api/sessions/{chat}", {"hidden": True})
    plain = [s.get("id") for s in json.loads(check.api("GET", "/api/sessions?limit=200")[1] or "{}").get("data") or []]
    status, body = check.api("GET", "/api/sessions?limit=200&title=Bot%20Chat&include_hidden=true")
    report(hid[0] == 200 and chat not in plain and chat in [s.get("id") for s in json.loads(body or "{}").get("data") or []],
           "Hermes API: a hidden Bot Chat leaves the list and is found by its title", f"{hid[0]} {body[:200]}")
    check.api("DELETE", f"/api/sessions/{chat}")


async def main():
    dash = await Dashboard.connect()
    opener = rest_opener()

    await dash.call("profiles.create", {"name": BOT, "clone_from": "default", "no_alias": True})
    roster = (await dash.call("profiles.list", {})).get("profiles") or []
    names = [p.get("name") for p in roster]
    default = next((p for p in roster if p.get("is_default")), None)
    scout = next((p for p in roster if p.get("name") == BOT), {})
    report(BOT in names and default is not None and scout.get("canonical_session") is None,
           "roster: every profile, the default flagged, no chat yet", f"names {names}, scout {json.dumps(scout)[:200]}")

    report(await lookup(dash, BOT) is None, "no Bot Chat before the first")
    made = await dash.call("session.create", {"profile": BOT, "title": "Bot Chat", "hidden": True, "follow_profile_config": True,
                                              "source": "desktop", "close_on_disconnect": False})
    runtime, stored = made.get("session_id"), made.get("stored_session_id") or made.get("session_id")
    titled = ""
    try:
        await dash.call("session.title", {"session_id": runtime, "title": "Bot Chat"})
    except Exception as error:
        titled = str(error)[:160]
    print(f"  info  eager session.title: {'taken' if not titled else titled}")
    found = await lookup(dash, BOT)
    report(found is not None and found.get("id") == stored, "the eager title makes the Bot Chat findable before a turn",
           f"found {json.dumps(found)[:200]}, stored {stored}")

    reply = await turn(dash, runtime, "hello scout", BOT)
    report(reply.startswith("["), "a turn in the bot's chat is answered", reply)
    first = hits()[:1]
    report(bool(first) and not first[0].get("message_agent"), "no message_agent while no profile is a bot", json.dumps(first))

    found = await lookup(dash, BOT)
    report(found is not None and found.get("id") == stored, "the lookup finds the same chat after a turn", json.dumps(found)[:200])
    roster = (await dash.call("profiles.list", {})).get("profiles") or []
    scout = next((p for p in roster if p.get("name") == BOT), {})
    canonical = scout.get("canonical_session") or {}
    report(stored in (canonical.get("id"), canonical.get("resolved_id")), "the roster names it as the bot's chat",
           json.dumps(canonical)[:200])

    listed = [s.get("id") for s in rest(opener, "GET", f"/api/sessions?limit=100&offset=0&order=recent&profile={BOT}").get("sessions") or []]
    report(stored not in listed, "the profile's conversation list leaves it out", f"{len(listed)} listed")

    resumed = await dash.call("session.resume", {"session_id": stored, "profile": BOT, "omit_messages": False})
    texts = [m.get("text") or m.get("content") for m in resumed.get("messages") or []]
    report(any("hello scout" in json.dumps(t) for t in texts), "resumed with its profile, with its messages", json.dumps(texts)[:200])

    applied = await dash.call("profiles.configure", {"name": "default", "ui_meta": {"hermes-bots": {"title": "Hermes"}}})
    report((applied.get("applied") or {}).get("ui_meta") is True, "a profile set up as a bot", json.dumps(applied)[:200])
    # A new connection's resume builds the agent again, with the protocol now that one is a bot.
    fresh = await Dashboard.connect()
    again = await fresh.call("session.resume", {"session_id": stored, "profile": BOT, "omit_messages": True})
    reply = await turn(fresh, again.get("session_id"), "@hermes what do you think?")
    first = hits()[:1]
    report(bool(first) and first[0].get("message_agent"), "with a bot set up, a bot's chat made before has message_agent",
           f"{reply} {json.dumps(first)}")
    # Its system prompt was written before there were bots: Hermes keeps it, without the protocol.
    print(f"  info  and the teammate protocol in its prompt: {bool(first and first[0].get('bots'))}")
    await fresh.call("profiles.create", {"name": "writer", "clone_from": "default", "no_alias": True})
    made = await fresh.call("session.create", {"profile": "writer", "title": "Bot Chat", "hidden": True, "follow_profile_config": True,
                                               "source": "desktop", "close_on_disconnect": False})
    await fresh.call("session.title", {"session_id": made.get("session_id"), "title": "Bot Chat"})
    reply = await turn(fresh, made.get("session_id"), "hello writer")
    first = hits()[:1]
    report(bool(first) and first[0].get("bots") and first[0].get("message_agent"),
           "a bot's chat made after has the protocol and message_agent", f"{reply} {json.dumps(first)}")

    plain = await fresh.call("session.create", {"profile": BOT, "source": "desktop", "close_on_disconnect": False})
    await turn(fresh, plain.get("session_id"), "an ordinary conversation")
    first = hits()[:1]
    report(bool(first) and not first[0].get("bots") and not first[0].get("message_agent"),
           "an ordinary conversation on the same profile has neither", json.dumps(first))

    await messaging_switch(opener, made.get("stored_session_id") or made.get("session_id"))

    await earlier_chats(fresh, opener, stored)
    await comes_back(fresh)

    # Leave the lab as it was found: the next check starts with no bots.
    await fresh.call("profiles.configure", {"name": "default", "ui_meta": {"hermes-bots": None}})
    for d in (dash, fresh):
        await d.ws.close()
    raise SystemExit(1 if check.failures else 0)


if __name__ == "__main__":
    asyncio.run(main())
