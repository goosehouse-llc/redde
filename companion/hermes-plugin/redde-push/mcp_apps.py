"""MCP Apps (asked 2026-12-11, the last of the Claude-app visuals): an MCP tool that comes with a
screen of its own (`_meta.ui.resourceUri`, a `ui://` page of HTML; the MCP Apps extension
"io.modelcontextprotocol/ui", spec 2026-01-26) is drawn in Redde under the reply that called it,
as Claude draws one. Hermes (0.23, 1.0) hands the model the tool's text and nothing of its screen,
so the plugin, inside Hermes and through Hermes's own MCP connections, gives the app:

- which of an agent's tools have screens: `apps index <profile>`;
- each call of one in a chat, with what it was given and what it gave back (`saw`, from
  `post_tool_call`; kept in redde-push/apps/<chat>.json in the main home): `apps calls <profile> <chat>`;
- the screen: `apps ui <profile> <base64url {"server", "uri"}>` (the server's `resources/read`);
- what a screen asks its own server for: `apps call <profile> <base64url {"server", "tool",
  "arguments"}>` (`tools/call`, only that server's tools a screen may call: visibility "app") and
  `apps read <profile> <base64url {"server", "uri"}>` (`resources/read`).

Every answer is "redde-push apps <JSON>"; one that can't be given is {"error": "..."}.
"""
from __future__ import annotations

import importlib
import json
import logging
import threading
import time
import types
from pathlib import Path

log = logging.getLogger(__name__)

MIME = "text/html;profile=mcp-app"
PREFIX = "mcp__"
#: Calls kept per chat, newest last; and how big one call's result or a screen may be.
KEEP = 40
RESULT_CAP = 256_000
HTML_CAP = 4_000_000
FILE = "apps"

_lock = threading.Lock()


class Unusable(Exception):
    """Something the app asked for that can't be given: its words go back as {"error": ...}."""


# ---- Hermes's MCP connections --------------------------------------------------------------------

def hermes():
    """Hermes's own MCP functions, where this version keeps them: 1.0 in tools.mcp.manager and
    .runtime, 0.23 in tools.mcp.discovery and .loop. The same names in both (private ones among
    them: Hermes has no public way to reach a server's resources)."""
    for manager, loop in (("tools.mcp.manager", "tools.mcp.runtime"), ("tools.mcp.discovery", "tools.mcp.loop")):
        try:
            found, runner, schema = (importlib.import_module(m) for m in (manager, loop, "tools.mcp.schema"))
        except ImportError:
            continue
        needed = (getattr(found, "get_registered_mcp_server_names", None), getattr(found, "_get_connected_server_for_call", None),
                  getattr(runner, "_run_on_mcp_loop", None), getattr(schema, "mcp_prefixed_tool_name", None))
        if all(callable(f) for f in needed):
            return types.SimpleNamespace(names=needed[0], server=needed[1], run=needed[2], tool_name=needed[3],
                                         discover=getattr(found, "discover_mcp_tools", None))
    raise Unusable("This Hermes keeps its MCP servers where Redde can't reach them (Hermes 0.23 or later needed).")


def screen_of(tool) -> dict | None:
    """A tool's screen: {"uri", "visibility"}, or None for a tool without one. `_meta.ui.resourceUri`,
    or the deprecated flat `_meta["ui/resourceUri"]`; visibility "model" and/or "app", both if unsaid."""
    meta = getattr(tool, "meta", None)
    if meta is None and isinstance(tool, dict):
        meta = tool.get("_meta")
    if not isinstance(meta, dict):
        return None
    ui = meta.get("ui") if isinstance(meta.get("ui"), dict) else {}
    uri = ui.get("resourceUri") or meta.get("ui/resourceUri")
    if not isinstance(uri, str) or not uri.startswith("ui://"):
        return None
    return {"uri": uri, "visibility": visibility(tool) or ["model", "app"]}


def visibility(tool) -> list[str]:
    """Who may call a tool: "model" (the agent), "app" (a screen of its server). Both if unsaid."""
    meta = getattr(tool, "meta", None)
    if meta is None and isinstance(tool, dict):
        meta = tool.get("_meta")
    ui = meta.get("ui") if isinstance(meta, dict) and isinstance(meta.get("ui"), dict) else {}
    said = ui.get("visibility")
    if not isinstance(said, list):
        return ["model", "app"]
    return [v for v in ("model", "app") if v in said]


def _name(tool) -> str:
    return str(getattr(tool, "name", None) or (tool.get("name") if isinstance(tool, dict) else "") or "")


def _tools(server) -> list:
    return list(getattr(server, "_tools", None) or [])


def _names(h) -> set:
    """This agent's MCP servers that have tools; connecting them first when this process has none
    yet (0.23's Dashboard before its first turn: seen in the lab 2026-12-11)."""
    names = set(h.names() or ())
    if not names and callable(h.discover):
        try:
            h.discover()
        except Exception:
            log.debug("redde-push: MCP discovery for screens failed", exc_info=True)
        names = set(h.names() or ())
    return names


def _connected(h, server_name: str):
    """A server of this agent's, connected (Hermes connects one it had put off, and `_names` every
    one when this process has none yet)."""
    server = h.server(server_name)
    if server is None or getattr(server, "session", None) is None:
        _names(h)
        server = h.server(server_name)
    if server is None or getattr(server, "session", None) is None:
        raise Unusable(f"The MCP server {server_name} isn't connected.")
    return server


def index(h=None) -> list[dict]:
    """Every tool of this agent's MCP servers that has a screen: its name as the agent calls it,
    its server and own name, the screen's address and who may call it."""
    h = h or hermes()
    found = []
    for server_name in sorted(_names(h)):
        try:
            server = h.server(server_name)
        except Exception:
            server = None
        for tool in _tools(server) if server is not None else ():
            screen = screen_of(tool)
            if screen is None:
                continue
            title = getattr(tool, "title", None)
            found.append({"name": h.tool_name(server_name, _name(tool)), "server": server_name, "tool": _name(tool),
                          **({"title": title} if isinstance(title, str) and title else {}), **screen})
    return found


# ---- calls with screens, as they happen ------------------------------------------------------------

def tool_result(result) -> dict:
    """What a call gave back, as MCP's CallToolResult again, from Hermes's text for the model
    ({"result": text, "structuredContent": …, "_meta": …}; structured content alone fills "result";
    {"error": …} for a failure). A text that is JSON, where Hermes dropped the structured copy it
    duplicated, is the structured content too."""
    payload = result
    if isinstance(result, str):
        try:
            payload = json.loads(result)
        except ValueError:
            payload = None
    if not isinstance(payload, dict):
        text = "" if result is None else str(result)
        return {"content": [{"type": "text", "text": text[:RESULT_CAP]}] if text else []}
    if "error" in payload and "result" not in payload:
        return {"content": [{"type": "text", "text": str(payload.get("error"))[:RESULT_CAP]}], "isError": True}
    text, structured = payload.get("result"), payload.get("structuredContent")
    if not isinstance(text, str):
        text, structured = None, text if structured is None else structured
    out: dict = {"content": [{"type": "text", "text": text}] if text else []}
    if structured is None and text and text.lstrip()[:1] in "{[":
        try:
            parsed = json.loads(text)
            structured = parsed if isinstance(parsed, dict) else None
        except ValueError:
            pass
    if structured is not None:
        out["structuredContent"] = structured
    if isinstance(payload.get("_meta"), dict):
        out["_meta"] = payload["_meta"]
    if len(json.dumps(out, ensure_ascii=False, default=str)) > RESULT_CAP:
        out.pop("structuredContent", None)
        out["content"] = [{"type": "text", "text": (text or "")[:RESULT_CAP]}] if text else []
    return out


def _path(home: Path, session: str) -> Path:
    safe = "".join(c for c in session if c.isalnum() or c in "-_.")[:120] or "chat"
    return Path(home) / "redde-push" / FILE / f"{safe}.json"


def calls(home: Path, session: str) -> list[dict]:
    """The calls with screens in a chat, oldest first."""
    try:
        kept = json.loads(_path(home, session).read_text())
    except (OSError, ValueError):
        return []
    return [c for c in kept if isinstance(c, dict)] if isinstance(kept, list) else []


def saw(home: Path, session_id: str, tool_name: str, args, result, tool_call_id: str = "", h=None) -> bool:
    """`post_tool_call`: a call of a tool with a screen is kept for the app. Quick for any other
    tool (a name that isn't an MCP tool's is passed over at once)."""
    if not session_id or not isinstance(tool_name, str) or not tool_name.startswith(PREFIX):
        return False
    try:
        app = next((a for a in index(h) if a["name"] == tool_name), None)
    except Unusable:
        return False
    if app is None:
        return False
    call = {"id": str(tool_call_id or ""), "name": tool_name, "server": app["server"], "tool": app["tool"], "uri": app["uri"],
            "args": args if isinstance(args, dict) else {}, "result": tool_result(result), "at": int(time.time())}
    path = _path(home, session_id)
    with _lock:
        kept = calls(home, session_id) + [call]
        path.parent.mkdir(parents=True, exist_ok=True)
        part = path.with_suffix(".part")
        part.write_text(json.dumps(kept[-KEEP:], ensure_ascii=False, default=str))
        part.replace(path)
    return True


# ---- what a screen needs -------------------------------------------------------------------------

def screen(server_name: str, uri: str, h=None) -> dict:
    """A screen's page: {"html", "mimeType", and from its `_meta.ui`: "csp", "permissions",
    "domain", "prefersBorder"}."""
    if not isinstance(uri, str) or not uri.startswith("ui://"):
        raise Unusable("A screen's address starts ui://.")
    h = h or hermes()
    server = _connected(h, server_name)
    read = h.run(lambda: server.session.read_resource(uri), timeout=30)
    for content in getattr(read, "contents", None) or []:
        mime = str(getattr(content, "mime_type", None) or getattr(content, "mimeType", None) or "")
        if mime.split(";")[0].strip().lower() != "text/html":
            continue
        html = getattr(content, "text", None)
        if html is None and getattr(content, "blob", None):
            import base64
            html = base64.b64decode(content.blob).decode("utf-8", "replace")
        if not isinstance(html, str) or not html.strip():
            continue
        if len(html) > HTML_CAP:
            raise Unusable("The screen is too big to show.")
        meta = getattr(content, "meta", None) or {}
        ui = meta.get("ui") if isinstance(meta, dict) and isinstance(meta.get("ui"), dict) else {}
        page = {"html": html, "mimeType": mime}
        for key in ("csp", "permissions", "domain", "prefersBorder"):
            if key in ui:
                page[key] = ui[key]
        return page
    raise Unusable(f"{server_name} has no page at {uri}.")


def call(server_name: str, tool: str, arguments, h=None) -> dict:
    """A screen calling a tool of its own server (`tools/call`): only one the server lets screens
    call (visibility "app"). Its CallToolResult, as JSON."""
    h = h or hermes()
    server = _connected(h, server_name)
    known = next((t for t in _tools(server) if _name(t) == tool), None)
    if known is None:
        raise Unusable(f"{server_name} has no tool {tool}.")
    if "app" not in visibility(known):
        raise Unusable(f"{tool} can't be called from a screen.")
    result = h.run(lambda: server.session.call_tool(tool, arguments if isinstance(arguments, dict) else {}), timeout=120)
    return _json(result)


def read(server_name: str, uri: str, h=None) -> dict:
    """A screen reading one of its server's resources (`resources/read`)."""
    if not isinstance(uri, str) or not uri:
        raise Unusable("No address.")
    h = h or hermes()
    server = _connected(h, server_name)
    return _json(h.run(lambda: server.session.read_resource(uri), timeout=30))


def _json(value) -> dict:
    dump = getattr(value, "model_dump", None)
    if callable(dump):
        return dump(mode="json", by_alias=True, exclude_none=True)
    return value if isinstance(value, dict) else {"value": value}


# ---- /redde-push apps ------------------------------------------------------------------------------

def slash(main_home: Path, words: list[str], scoped, unb64, h=None) -> str:
    """`apps index|calls|ui|call|read <profile> …`, scoped to that agent's MCP servers (`scoped`:
    models.scoped). Every answer is "redde-push apps <JSON>"."""
    from . import wire

    def answer(value) -> str:
        return wire.reply("apps", value, compact=True)

    if len(words) < 2:
        return answer({"error": "apps index|calls|ui|call|read <profile> …"})
    verb, profile = words[0], words[1]
    from .calls import PROFILE
    if not PROFILE.fullmatch(profile):
        return answer({"error": "No such agent."})
    try:
        if verb == "calls":
            return answer({"calls": calls(main_home, words[2]) if len(words) > 2 else []})
        with scoped(None, None if profile == "default" else profile):
            if verb == "index":
                return answer({"apps": index(h)})
            asked = json.loads(unb64(words[2]).decode()) if len(words) > 2 else {}
            if not isinstance(asked, dict):
                raise Unusable("A request is a JSON object.")
            server = str(asked.get("server") or "")
            if verb == "ui":
                return answer({"screen": screen(server, asked.get("uri"), h)})
            if verb == "call":
                return answer({"result": call(server, str(asked.get("tool") or ""), asked.get("arguments"), h)})
            if verb == "read":
                return answer({"result": read(server, asked.get("uri"), h)})
        return answer({"error": f"No apps command {verb}."})
    except Unusable as refused:
        return answer({"error": str(refused)})
    except Exception as failed:
        log.debug("redde-push: apps %s failed", verb, exc_info=True)
        return answer({"error": f"{type(failed).__name__}: {failed}"[:400]})
