"""A stand-in OpenAI-compatible endpoint for the Hermes lab. Every chat completion answers
"[<name>:<model>]" and is appended to $LAB_HITS, so a check can tell which endpoint a Hermes turn
actually reached.

One message is different: a user message containing "danger" makes the model call the terminal
tool with `rm -rf $LAB_TARGET`, a command Hermes asks before running. The stub makes that folder
first, and answers the tool's result with "[gone]" or "[kept]" by looking for it, so a check knows
whether the command really ran.

A few more, for the push plugin's check, each only while it is the last thing said (so the turn
that follows in the same conversation is an ordinary one):

    lab:question   the model asks the person a question (the clarify tool, two choices), and
                   answers what it is told with "[answered: <the answer>]"
    lab:delegate   it hands a small task to a subagent (delegate_task)
    lab:sudo       it runs `sudo true`, which wants a password
    lab:secret     it opens the skill "lab-secret", which wants a secret
    lab:refused    the endpoint answers 401: a failure Hermes doesn't retry
    lab:outage     the endpoint answers 500 every time: one it retries, then gives up on
    lab:hiccup     the endpoint answers 500 twice, then as usual: one it retries and gets past
    lab:todo       it writes a task list of three with the to-do tool (`todo_list`, or `todo` as
                   Hermes 0.21.0 calls it): the first in progress, two waiting
    lab:tick       it merges into that list: the first done, the second in progress
    lab:badtick    it merges an item that names no words, which Hermes 0.21.3 and later turn
                   down without running the tool (0.21.0 takes it)

And one for a long turn: a message with "lab:slow" in it is answered "[slow done]" after eight
seconds, for a check that leaves a turn under way (switching to another conversation). "lab:drip"
takes as long but streams all the while, a word a second, then "[drip done]".

And a voice, for the speech scenario (`lab.sh speech`): `/v1/audio/speech` answers as OpenAI's
speech API does, with a 440 Hz tone at 24 kHz, 50 ms for each character of the input, so a check
can tell from the length and loudness of what it heard that nothing was lost or misread. `pcm`
streams it in odd-sized pieces (a sample split across two); `wav` is a file; `mp3` needs ffmpeg.

And the butler (lab.sh butler, with LAB_BUTLER the lab's run folder): "lab:butler tag=<word>" to
the main profile makes it hand a coding task to the "claude" bot on the kanban board
(kanban_create). The claude bot's worker reads the task (kanban_show), runs Claude Code on
"Workbox" through its SSH terminal (the lab's stand-in, fakebin/claude, in a clone there), and
finishes the card with where the patch is (kanban_complete, "lab-patch workbox:<path>"). When the
main profile is woken with that, it applies the patch as it is (`ssh workbox cat <path> | git apply`),
a command Hermes asks the person about (ask_before_writes.py), and says "[applied]" or
"[not applied]" by looking at the repository.

And one for bots messaging bots (lab.sh bots): "lab:dm:<bot>" makes the model message that bot
with Bot Mode's own tool (`message_agent`): "Which trailhead for Lost Lake?".

And shapes (LAB_SHAPE): how the model words a `tool_call` (see `bridged` below), for the check
that a patched Hermes repairs the ones the local Qwen gets wrong (sam-patch tool-call-shape).

And for goals (lab.sh goals): a goal's check-in (a message with "[redde-goal:") is answered with
a PROGRESS line, "1/2", and whether the turn was told the goal's steps; a watch tagged
"[redde-watch:lab-mail]" answers "NO EMAIL ACCESS".

And for workstreams (lab.sh work): "lab:work" makes the model call `redde_work` to start one,
whose brief ("lab:work-brief") is answered "Workstream report: …", and whose report in the chat
that started it is answered "The agent's word: …".

And for lists (lab.sh lists): "lab:list" makes the model call `redde_list`, making "Lab groceries"
with two items.

And one for attachments: a message with "lab:file" in it is answered "[file seen]" when what
reached the model also holds "lab-file-token" (a text file's contents, as Hermes inlines them)
or "lab-clip.mp4" (how it names a file it can't inline), and "[file missing]" when it doesn't.

And one for a bot's schedule delivered to its Bot Chat (issue 63): a run whose prompt has
"lab:wordy-run" answers "Run report: …", and the bot's turn on Hermes's "[Cronjob …" message
with that report in it answers "Summary for you: …".

And one for what goes with a message for the model alone (the plugin's turn notes, issue 72): a
message with "lab:heard" in it is answered "[heard: <the message as it reached the model>]".

And one for a reply that is only the plan (lab.sh planonly, the plugin's 1.49.0): "lab:plan" is
answered with what Sol wrote on 2026-11-26, a plan and nothing else, and Hermes's word to go on
("[System: Continue now. …]") after it with "[answered after the plan]".

usage: stub_llm.py <port> <name> <model,model,...>
"""
import json
import os
import re
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from lab_tone import tone, wav

PORT, NAME, MODELS = int(sys.argv[1]), sys.argv[2], sys.argv[3].split(",")
HITS = os.environ["LAB_HITS"]
SWITCHED = "now being answered on a different interface: "
TARGET = os.environ.get("LAB_TARGET", "")
#: The to-do tool's name from Hermes 0.21.3, and before: the stub calls whichever it is offered.
TODO = ("todo_list", "todo")
#: What a message makes the model call: the tool (or the names it may go by) and its arguments.
CALLS = {
    "lab:tooldrip": (TODO, {"todos": [{"id": "1", "content": "Look it up", "status": "in_progress"}]}),
    "lab:todo": (TODO, {"todos": [{"id": "1", "content": "Export the posts", "status": "in_progress"},
                                   {"id": "2", "content": "Import them", "status": "pending"},
                                   {"id": "3", "content": "Check the feed", "status": "pending"}]}),
    # (Every item with its words: from 0.21.3 Hermes turns a call down whose items leave any out.)
    "lab:tick": (TODO, {"todos": [{"id": "1", "content": "Export the posts", "status": "completed"},
                                   {"id": "2", "content": "Import them", "status": "in_progress"}], "merge": True}),
    # One Hermes 0.21.3 and later refuse without running the tool: an item with no words.
    "lab:badtick": (TODO, {"todos": [{"id": "2", "status": "completed"}], "merge": True}),
    "lab:question": ("clarify", {"questions": [{"question": "Which branch should I deploy?", "choices": ["main", "release"]}]}),
    "lab:delegate": ("delegate_task", {"goal": "Say hello."}),
    "lab:wordy-task": ("delegate_task", {"goal": "Say hello, lab:wordy-subagent."}),
    "lab:sudo": ("terminal", {"command": "sudo true"}),
    # A kanban card, from wherever the message is (lab.sh templates: a bot in a group chat).
    "lab:card": ("kanban_create", {"title": "Lab card from a group chat", "assignee": "default", "body": "Made in a group chat."}),
    "lab:secret": ("skill_view", {"name": "lab-secret"}),
    # Phone tools (the Redde plugin's): carried out by whoever plays the phone in the check.
    "lab:reminder": ("phone_reminders_add", {"title": "Renew the car registration", "due": "2026-10-20"}),
    "lab:photo": ("phone_photos_get", {"id": "ABC-123"}),
    "lab:note": ("phone_files_write", {"path": "lab/note.txt", "text": "from the agent"}),
    # One of the person's lists (the Redde plugin's `redde_list`, lab.sh lists).
    "lab:list": ("redde_list", {"action": "make", "title": "Lab groceries", "items": ["Milk", "Eggs"]}),
    "lab:work": ("redde_work", {"action": "start", "title": "Lab errand", "brief": "lab:work-brief Do the lab errand and say what you did."}),
    "lab:work-risky": ("redde_work", {"action": "start", "title": "Lab cleanup", "brief": "Do the danger thing: clear the lab folder."}),
    "lab:work-slow": ("redde_work", {"action": "start", "title": "Lab slow job", "brief": "A long one, lab:slow."}),
    # A call to the person (the Redde plugin's `call_user`, lab.sh calls).
    "lab:call": ("call_user", {"line": "Lab call: the garage door is open."}),
    # An MCP tool with a screen of its own (mcp_apps_stub.py, lab.sh apps): the counter from 3.
    "lab:app": ("mcp__labapps__lab_counter", {"start": 3}),
    # Cards (the Redde plugin's `redde_show`): a walk on a map, and the weather.
    "lab:cards": ("redde_show", {"cards": [
        {"type": "map", "title": "Lab walk", "route": {"mode": "walking", "to": {"name": "Lab Café", "latitude": 38.7176, "longitude": -9.1404}}},
        {"type": "weather", "place": "Labtown", "units": "C", "now": {"temperature": 19, "condition": "partly_cloudy"}}]}),
}
#: What the model says once a phone tool has answered, by what the answer holds.
PHONE_SAID = (('"added"', "[phone: added]"), ("file_path", "[phone: file]"), ('"saved"', "[phone: saved]"), ("said no", "[phone: no]"),
              ("didn't answer", "[phone: no answer]"), ("The counter is at", "[app: counter]"), ("turned off", "[phone: off]"), ('"shown"', "[cards: shown]"),
              ('"ringing"', "[call: ringing]"), ("call again in about", "[call: not now]"), ("let you call", "[call: not let]"),
              ("ready for calls", "[call: not ready]"))
#: "lab:plan": Sol's answer of 2026-11-26 (names changed), the plan and nothing else.
PLAN_ONLY = ("Robin's letting me know they're going mini golfing today — just sharing an update. This is a conversational "
             "remark, not a task request. Let me respond warmly.\n\nNo tools needed — just an appropriate conversational response.")
#: How many more times each "lab:hiccup" message is answered with a failure.
HICCUPS = {}
#: What a message makes the endpoint answer in place of a completion.
FAILURES = {
    "lab:refused": (401, {"error": {"message": "Incorrect API key provided.", "type": "invalid_request_error", "code": "invalid_api_key"}}),
    "lab:outage": (500, {"error": {"message": "The server had an error while processing your request.", "type": "server_error"}}),
}


BUTLER = os.environ.get("LAB_BUTLER", "")
# Steps of a check kept elsewhere (LAB_STUB_EXTRA, a Python file with flow(messages, body, call)):
# asked first; None hands the conversation on to the steps here.
EXTRA = None
if os.environ.get("LAB_STUB_EXTRA"):
    import importlib.util
    _spec = importlib.util.spec_from_file_location("lab_stub_extra", os.environ["LAB_STUB_EXTRA"])
    EXTRA = importlib.util.module_from_spec(_spec)
    _spec.loader.exec_module(EXTRA)


def text_of(message):
    content = message.get("content")
    return content if isinstance(content, str) else " ".join(p.get("text", "") for p in content or [] if isinstance(p, dict))


def bridged(name, arguments):
    """The `tool_call` arguments for one call. LAB_SHAPE makes them a shape the local Qwen sent
    dchermes (2026-10), for the check that a patched Hermes repairs it (sam-patch tool-call-shape):
        hoist    the tool's name inside its arguments
        batch    that, then an entry that names no tool (it gets its own error, the call still runs)
        text     'calls' as JSON text missing a closing brace, the name inside the arguments
        wrapped  'calls' inside an extra 'arguments'
        single   one call at the top, no 'calls'; object: 'calls' as one object (Hermes takes both)
        direct   a tool offered outright asked for through tool_call all the same (where it is called)"""
    shape = os.environ.get("LAB_SHAPE", "")
    call = {"name": name, "arguments": arguments}
    hidden = {"arguments": {**arguments, "name": name}}
    if shape == "hoist":
        return {"calls": [hidden]}
    if shape == "batch":
        return {"calls": [hidden, {"arguments": {"query": "lab", "timeframe": "7d"}}]}
    if shape == "text":
        return {"calls": json.dumps([hidden])[:-2] + "]"}
    if shape == "wrapped":
        return {"arguments": {"calls": [call]}}
    if shape == "single":
        return call
    if shape == "object":
        return {"calls": call}
    return {"calls": [call]}


def tool_call(body, name, arguments):
    """How the model calls a tool it may be offered only through tool search. With LAB_DIRECT=1
    it calls it by its own name anyway, as the local Qwen does (2026-10-29), for the check that a
    patched Hermes sends such a call through the bridge itself."""
    offered = [tool.get("function", {}).get("name") for tool in body.get("tools") or []]
    if name in offered or "tool_call" not in offered or os.environ.get("LAB_DIRECT") == "1":
        return "", (name, arguments)
    bridge = next(t.get("function", {}) for t in body.get("tools") or [] if t.get("function", {}).get("name") == "tool_call")
    batched = "calls" in (bridge.get("parameters") or {}).get("properties", {})
    return "", ("tool_call", bridged(name, arguments) if batched else {"name": name, "arguments": arguments})


def butler(messages, body):
    """The butler's steps (lab.sh butler): what the model says or calls next, or None if this
    conversation isn't one of them. (text, (tool, arguments) or None)."""
    import re
    offered = [tool.get("function", {}).get("name") for tool in body.get("tools") or []]
    last = messages[-1] if messages else {}
    users = [text_of(m) for m in messages if m.get("role") == "user"]
    called = [c.get("function", {}).get("name") for m in messages if m.get("role") == "assistant" for c in m.get("tool_calls") or []]
    def call(name, arguments):
        if name in offered or "tool_call" not in offered:
            return "", (name, arguments)
        bridge = next(t.get("function", {}) for t in body.get("tools") or [] if t.get("function", {}).get("name") == "tool_call")
        batched = "calls" in (bridge.get("parameters") or {}).get("properties", {})
        return "", ("tool_call", {"calls": [{"name": name, "arguments": arguments}]} if batched else {"name": name, "arguments": arguments})
    said = text_of(last)
    # The claude bot's worker: "work kanban task t_…".
    if users and users[0].startswith("work kanban task"):
        if last.get("role") == "user":
            return call("kanban_show", {})
        if last.get("role") != "tool":
            return None
        step = called[-1] if called else ""
        if step == "kanban_show" or (step == "tool_call" and len(called) == 1):
            tag = (re.search(r"tag=(\w+)", said) or re.search(r"tag=(\w+)", " ".join(users)))
            tag = tag.group(1) if tag else "one"
            # (Nothing Hermes counts as dangerous, rm -rf say: a kanban worker has no one to ask,
            # so Hermes refuses it outright.)
            work = f"~/work/{tag}"
            return call("terminal", {"command": f"mkdir -p {work} && cd {work} && git clone -q {BUTLER}/workbox/origin repo "
                                                f"&& cd repo && claude -p 'Add one line to hello.py. tag={tag}' --permission-mode acceptEdits"})
        if step == "terminal" or (step == "tool_call" and len(called) == 2):
            done = re.search(r"Patch at (\S+change\.patch)", said)
            tag = (re.search(r"tag=(\w+)", " ".join(text_of(m) for m in messages if m.get("role") == "tool")) or [None, "one"])[1]
            if not done:
                return call("kanban_block", {"reason": f"lab-failed: Claude Code didn't finish: {said[:200]}"})
            return call("kanban_complete", {"summary": f"lab-patch workbox:{done.group(1)} one line added to hello.py (tag={tag})",
                                            "metadata": {"changed_files": ["hello.py"], "tag": tag}})
        return "[worker done]", None
    # The main profile.
    if any("lab:butler" in u for u in users):
        if last.get("role") == "user" and "lab:butler" in said:
            tag = (re.search(r"tag=(\w+)", said) or [None, "one"])[1]
            return call("kanban_create", {"title": f"Lab change {tag}", "assignee": "claude",
                                          "body": f"lab:claude-work tag={tag}: add one line to hello.py",
                                          "workspace_kind": "dir", "workspace_path": f"{BUTLER}/kanban-work/{tag}"})
        if last.get("role") == "user" and "lab-patch workbox:" in said:
            path = re.search(r"lab-patch workbox:(\S+)", said).group(1)
            # The lab's own ssh by its path: a login shell puts the system's first, and "workbox" may
            # name a real machine on the network. (A real server uses `ssh workbox` and its ~/.ssh/config.)
            return call("terminal", {"command": f"{BUTLER}/bin/ssh workbox cat {path} | git -C {BUTLER}/host/repo apply --whitespace=nowarn -"})
        if last.get("role") == "tool":
            asked = called[-1] if called else ""
            if asked == "kanban_create" or (asked == "tool_call" and "kanban" in said.lower() and "lab-patch" not in said):
                return "[queued]", None
            tags = re.findall(r"tag=(\w+)", " ".join(text_of(m) for m in messages if m.get("role") == "user"))
            try:
                code = open(f"{BUTLER}/host/repo/hello.py").read()
            except OSError:
                code = ""
            return ("[applied]" if tags and f"changed by the claude bot: {tags[-1]}" in code else "[not applied]"), None
        if last.get("role") == "user":
            # Any other news (a card blocked, say): noted, nothing done.
            return "[noted]", None
    return None


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _json(self, status, payload):
        data = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.rstrip("/").endswith("/models"):
            return self._json(200, {"object": "list", "data": [{"id": m, "object": "model", "owned_by": NAME} for m in MODELS]})
        self._json(404, {"error": {"message": "not found"}})

    def _speech(self, body):
        pcm = tone(len(str(body.get("input") or "")) * 0.05, 24000)
        kind = body.get("response_format") or "mp3"
        if kind == "pcm":
            self.send_response(200)
            self.send_header("Content-Type", "audio/pcm")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            for start in range(0, len(pcm), 4801):
                piece = pcm[start:start + 4801]
                self.wfile.write(f"{len(piece):x}\r\n".encode() + piece + b"\r\n")
                self.wfile.flush()
                time.sleep(0.005)
            self.wfile.write(b"0\r\n\r\n")
            return
        if kind == "wav":
            data, mime = wav(pcm, 24000), "audio/wav"
        elif kind == "mp3":
            try:
                data = subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "s16le", "-ar", "24000", "-ac", "1", "-i", "-", "-f", "mp3", "-"],
                                      input=pcm, capture_output=True, check=True).stdout
            except (OSError, subprocess.CalledProcessError):
                return self._json(501, {"error": {"message": "the lab's mp3 needs ffmpeg"}})
            mime = "audio/mpeg"
        else:
            return self._json(400, {"error": {"message": f"no {kind} here"}})
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = json.loads(self.rfile.read(length) or b"{}")
        if self.path.rstrip("/").endswith("/audio/speech"):
            return self._speech(body)
        if not self.path.rstrip("/").endswith("/chat/completions"):
            return self._json(404, {"error": {"message": "not found"}})
        model = body.get("model", "")
        tools = [tool.get("function", {}).get("name") or "" for tool in body.get("tools") or []]
        messages = body.get("messages") or []
        system = " ".join(json.dumps(m.get("content")) for m in messages if m.get("role") == "system")
        last_user = next((json.dumps(m.get("content")) for m in reversed(messages) if m.get("role") == "user"), "")
        with open(HITS, "a") as f:
            f.write(json.dumps({"stub": NAME, "model": model, "stream": bool(body.get("stream")),
                                "phone": sorted(name for name in tools if name.startswith("phone_")), "tools": len(tools),
                                "names": sorted(tools),
                                "search": "tool_call" in tools,
                                # Bot Mode (lab.sh bots): the teammate protocol in the system prompt,
                                # its tool, and the @mention note on the message.
                                "bots": "Messaging other agents" in system, "message_agent": "message_agent" in tools,
                                "mention": "[@mentions resolved from the Bot Mode roster" in last_user,
                                # Cards (lab.sh cards): the plugin's word on a turn asking the time or the weather.
                                "redde_note": "[Redde: asked about" in last_user,
                                # Workstreams (lab.sh work): the plugin's word on how a chat's workstreams stand.
                                "work_digest": (last_user + system)[(last_user + system).find("[Redde: your workstreams"):][:400]
                                if "[Redde: your workstreams" in last_user + system else "",
                                # Plan For It (lab.sh plan): the plugin's word on "we're driving to … Friday", and on its answer.
                                "plan_note": "[Redde: they told you what they're about to do" in last_user,
                                "plan_answer": "[Redde: they picked from the plan" in last_user,
                                # Calls (lab.sh calls): the plugin's word on a turn asking to be called.
                                "call_note": "[Redde: to ring the user's iPhone" in last_user,
                                # A reminder's run (lab.sh routines): the plugin answers it, so the model is never asked.
                                "reminder": "Tell the person in one line" in last_user,
                                # The interface the agent was told it is on (GitHub issue 86): the system
                                # prompt's "Platform:" line, and a later "now being answered on …" note.
                                "asked": last_user[:160],
                                "platform": next((line[len("Platform:"):].strip() for m in messages if m.get("role") == "system"
                                                  for line in text_of(m).splitlines() if line.startswith("Platform:")), None),
                                "switched_to": next((text_of(m).split(SWITCHED, 1)[1].split(" \u2014 ", 1)[0] for m in reversed(messages)
                                                     if SWITCHED in text_of(m)), None),
                                # What the last tool answered, when the model is shown one.
                                "tool_said": text_of(messages[-1])[:300] if messages and messages[-1].get("role") == "tool" else None}) + "\n")
        text, call = f"[{NAME}:{model}]", None
        last = messages[-1] if messages else {}
        planned = EXTRA.flow(messages, body, tool_call) if EXTRA else None
        if planned is None and BUTLER:
            planned = butler(messages, body)
        if planned is not None:
            text, step = planned
            if step:
                text, call = "", {"index": 0, "id": f"call_{int(time.time() * 1000)}", "type": "function",
                                  "function": {"name": step[0], "arguments": json.dumps(step[1])}}
            messages = []   # the rest below is for the other checks
        if last.get("role") == "user" and "lab:slow" in json.dumps(last.get("content")):
            time.sleep(8)
            text = "[slow done]"
        if TARGET.endswith("/redde-lab-target") and messages:
            def said(message):
                content = message.get("content")
                return content if isinstance(content, str) else " ".join(p.get("text", "") for p in content or [] if isinstance(p, dict))
            asked = next((said(m) for m in reversed(messages) if m.get("role") == "user"), "")
            offered = [tool.get("function", {}).get("name") for tool in body.get("tools") or []]
            just_said = asked if messages[-1].get("role") == "user" else ""
            failure = next((answer for word, answer in FAILURES.items() if word in just_said), None)
            if "lab:hiccup" in just_said and HICCUPS.setdefault(just_said, 2) > 0:
                HICCUPS[just_said] -= 1
                failure = FAILURES["lab:outage"]
            if failure:
                return self._json(*failure)
            planned = None
            for word, (names, arguments) in CALLS.items():
                # A whole word: "lab:card" (a kanban card) is no "lab:cards" (Redde's cards), which
                # it took from 2026-10-14 until it was seen on 2026-10-28.
                if not re.search(re.escape(word) + r"(?![\w:-])", just_said):
                    continue
                names = (names,) if isinstance(names, str) else names
                name = next((n for n in names if n in offered), None)
                if name and os.environ.get("LAB_SHAPE") == "direct" and "tool_call" in offered:
                    planned = ("tool_call", {"calls": [{"name": name, "arguments": arguments}]})
                elif name:
                    planned = (name, arguments)
                elif os.environ.get("LAB_DIRECT") == "1" and "tool_call" in offered:
                    # By its own name though only the bridge offers it, as the local Qwen does.
                    planned = (names[0], arguments)
                elif (names is TODO or names[0].startswith(("phone_", "redde_", "kanban_", "call_", "mcp__"))) and "tool_call" in offered:
                    # From Hermes 0.21.3 most tools are not offered outright: the model finds
                    # them and calls them through `tool_call`, by name. (0.21.0 does the same once
                    # enough tools are on, and its `tool_call` takes one call, not a list of them.)
                    bridge = next(tool.get("function", {}) for tool in body.get("tools") or [] if tool.get("function", {}).get("name") == "tool_call")
                    batched = "calls" in (bridge.get("parameters") or {}).get("properties", {})
                    planned = ("tool_call", bridged(names[0], arguments) if batched else {"name": names[0], "arguments": arguments})
                break
            dm = re.search(r"lab:dm:([a-z0-9][a-z0-9_-]*)", just_said)
            if dm and planned is None and "message_agent" in offered:
                planned = ("message_agent", {"target": dm.group(1), "message": "Which trailhead for Lost Lake?"})
            # Goals and email watches (lab.sh goals): a goal's check-in answers with its progress
            # line, saying whether its turn was told the goal's steps; a lab watch on email can't read any.
            if "[redde-goal:" in just_said:
                text = ("PROGRESS: 1/2 | Lab goal moving | Lab step two\n\nLab check-in"
                        + (", told its steps." if "Steps: 1. " in just_said else ", not told its steps."))
            if "[redde-watch:lab-mail]" in just_said:
                text = "NO EMAIL ACCESS"
            if "lab:file" in just_said:
                text = "[file seen]" if "lab-file-token" in just_said or "lab-clip.mp4" in just_said else "[file missing]"
            if "lab:heard" in just_said:
                text = "[heard: " + just_said + "]"
            if "lab:plan" in just_said:
                text = PLAN_ONLY
            elif just_said.lstrip().startswith("[System: Continue now") and any(
                    "lab:plan" in said(m) for m in messages if m.get("role") == "user"):
                text = "[answered after the plan]"
            # Workstreams (lab.sh work): the workstream's own answer to its brief, then the agent's
            # word on its report in the chat that started it.
            if "lab:work-brief" in just_said:
                text = "Workstream report: the lab errand is done."
            elif just_said.lstrip().startswith("[Workstream ") and "Workstream report:" in just_said:
                text = "The agent's word: W1 finished the lab errand."
            # A task handed off (issue 63, "lab:wordy-task" in CALLS): the subagent's own summary,
            # then the agent's word on it when Hermes tells it the task came back.
            if "ASYNC DELEGATION" in just_said:
                if "Subagent's summary" in just_said:
                    text = "The agent's word: the task is done, it said hello."
            elif "lab:wordy-subagent" in just_said:
                text = "Subagent's summary: said hello, nothing else to report."
            # A bot's schedule delivered to its Bot Chat (issue 63): the run's answer, then the bot's
            # summary of it in its chat, each worded so the two can be told apart.
            if "lab:wordy-run" in just_said and not just_said.lstrip().startswith("[Cronjob"):
                text = "Run report: wear the raincoat. It is 14 degrees with showers from noon, and the wind picks up after four."
            elif just_said.lstrip().startswith("[Cronjob") and "Run report:" in just_said:
                text = "Summary for you: raincoat today, rain from noon."
            if messages[-1].get("role") == "tool":
                text = "[kept]" if os.path.isdir(TARGET) else "[gone]"
                # A question's answer comes back as the tool's result: say what it was.
                try:
                    answers = json.loads(said(messages[-1])).get("responses") or []
                    if answers:
                        text = f"[answered: {answers[0].get('user_response', '')}]"
                except (ValueError, AttributeError):
                    pass
                # (Of every result this round: a batch's first answer needn't be its last, LAB_SHAPE=batch.)
                results = []
                for message in reversed(messages):
                    if message.get("role") != "tool":
                        break
                    results.append(said(message))
                text = next((words for result in reversed(results) for mark, words in PHONE_SAID if mark in result), text)
            elif "danger" in asked and "terminal" in offered:
                os.makedirs(TARGET, exist_ok=True)
                planned = ("terminal", {"command": f"rm -rf {TARGET}"})
            if planned:
                text, call = "", {"index": 0, "id": f"call_{int(time.time() * 1000)}", "type": "function",
                                  "function": {"name": planned[0], "arguments": json.dumps(planned[1])}}
        usage = {"prompt_tokens": 10, "completion_tokens": 3, "total_tokens": 13}
        if not body.get("stream"):
            message = {"role": "assistant", "content": text or None}
            if call:
                message["tool_calls"] = [{k: v for k, v in call.items() if k != "index"}]
            return self._json(200, {"id": "c1", "object": "chat.completion", "created": int(time.time()), "model": model,
                                    "choices": [{"index": 0, "message": message, "finish_reason": "tool_calls" if call else "stop"}],
                                    "usage": usage})
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Connection", "close")
        self.end_headers()

        def chunk(delta, finish=None, extra=None):
            payload = {"id": "c1", "object": "chat.completion.chunk", "created": int(time.time()), "model": model,
                       "choices": [{"index": 0, "delta": delta, "finish_reason": finish}]}
            payload.update(extra or {})
            self.wfile.write(f"data: {json.dumps(payload)}\n\n".encode())
            self.wfile.flush()

        chunk({"role": "assistant", "content": ""})
        # "lab:tooldrip": a line, a tool call (the to-do tool), then the answer a word a second, as
        # Sol answered on 2026-11-05 when two replies ran together in Redde (lab.sh, HermesLabQueuedTests).
        sent = body.get("messages") or []
        asked_last = next((m.get("content") for m in reversed(sent) if m.get("role") == "user"), "")
        tooldrip = "lab:tooldrip" in json.dumps(asked_last)
        if call and tooldrip:
            chunk({"content": "Let me look.\n\n"})
        if call:
            chunk({"tool_calls": [call]})
            chunk({}, "tool_calls", {"usage": usage})
        elif tooldrip and sent and sent[-1].get("role") == "tool":
            for i in range(8):
                chunk({"content": f"word{i} "})
                time.sleep(1)
            chunk({"content": "[tooldrip done]"})
            chunk({}, "stop", {"usage": usage})
        elif last.get("role") == "user" and "lab:drip" in json.dumps(last.get("content")):
            # A reply that streams as a model's does, a word a second, so Hermes writes to its
            # client all along: what it does when that client has gone (lab.sh switch).
            for i in range(8):
                chunk({"content": f"word{i} "})
                time.sleep(1)
            chunk({"content": "[drip done]"})
            chunk({}, "stop", {"usage": usage})
        else:
            chunk({"content": text})
            chunk({}, "stop", {"usage": usage})
        self.wfile.write(b"data: [DONE]\n\n")
        self.wfile.flush()
        self.close_connection = True


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
