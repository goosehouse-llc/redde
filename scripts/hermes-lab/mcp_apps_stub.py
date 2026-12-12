#!/usr/bin/env python3
"""A stand-in MCP server with a screen (MCP Apps, "io.modelcontextprotocol/ui", spec 2026-01-26),
over stdio, for the lab's `apps` check (asked 2026-12-11): `lab_counter` shows a counter on its
own page (`ui://lab/counter.html`); `lab_counter_add` is the page's alone (visibility "app");
`lab_reset` the agent's alone (visibility "model"). The page speaks the protocol by hand, with no
library: it initializes, shows the tool's input and result, calls `lab_counter_add` from its
button, and sends a message to the chat from another."""
import json
import sys

URI = "ui://lab/counter.html"

PAGE = """<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<style>
  body { font: 16px -apple-system, system-ui, sans-serif; margin: 0; padding: 16px;
         color: var(--color-text-primary, #111); background: var(--color-background-primary, #fff); }
  h2 { font-size: 17px; margin: 0 0 8px; }
  #count { font-size: 34px; font-weight: 700; margin: 6px 0 12px; }
  button { font: inherit; padding: 8px 14px; border-radius: 10px; border: 1px solid #8884; background: #8881; color: inherit; }
</style></head>
<body>
  <h2>Lab counter</h2>
  <div id="count" role="status">Count: …</div>
  <button id="add">Add one</button> <button id="tell">Tell the agent</button> <button id="big">Full screen</button>
  <p id="said"></p>
<script>
  let next = 1, count = 0;
  const waiting = {};
  function ask(method, params) {
    const id = next++;
    window.parent.postMessage({ jsonrpc: "2.0", id, method, params }, "*");
    return new Promise(done => { waiting[id] = done; });
  }
  function tell(method, params) { window.parent.postMessage({ jsonrpc: "2.0", method, params }, "*"); }
  function size() {
    tell("ui/notifications/size-changed", { width: document.documentElement.scrollWidth, height: document.documentElement.scrollHeight });
  }
  function show(n, from) {
    count = n;
    document.getElementById("count").textContent = "Count: " + n;
    document.body.dataset.from = from;
    size();
  }
  window.addEventListener("message", event => {
    const m = event.data;
    if (!m || m.jsonrpc !== "2.0") return;
    if (m.id !== undefined && waiting[m.id] && !m.method) { waiting[m.id](m); delete waiting[m.id]; return; }
    if (m.method === "ui/notifications/tool-input") show((m.params.arguments || {}).start || 0, "input");
    if (m.method === "ui/notifications/tool-result" && m.params.structuredContent) show(m.params.structuredContent.count, "result");
    if (m.method === "ui/notifications/host-context-changed" && m.params.theme) document.documentElement.dataset.theme = m.params.theme;
    if (m.method === "ui/resource-teardown") window.parent.postMessage({ jsonrpc: "2.0", id: m.id, result: {} }, "*");
    if (m.method === "ping") window.parent.postMessage({ jsonrpc: "2.0", id: m.id, result: {} }, "*");
  });
  document.getElementById("add").onclick = async () => {
    const reply = await ask("tools/call", { name: "lab_counter_add", arguments: { count, by: 1 } });
    const s = reply.result && reply.result.structuredContent;
    if (s) show(s.count, "call"); else document.getElementById("said").textContent = JSON.stringify(reply.error || reply.result);
  };
  document.getElementById("tell").onclick = async () => {
    const reply = await ask("ui/message", { role: "user", content: { type: "text", text: "The lab counter is at " + count + "." } });
    document.getElementById("said").textContent = reply.error ? "Not sent" : "Sent";
    size();
  };
  document.getElementById("big").onclick = () => ask("ui/request-display-mode", { mode: "fullscreen" });
  ask("ui/initialize", { protocolVersion: "2026-01-26", clientInfo: { name: "lab-counter", version: "1" },
                         capabilities: {}, appCapabilities: { availableDisplayModes: ["inline", "fullscreen"] } })
    .then(reply => {
      const context = (reply.result && reply.result.hostContext) || {};
      document.documentElement.dataset.theme = context.theme || "";
      document.body.dataset.host = (reply.result && reply.result.hostInfo && reply.result.hostInfo.name) || "";
      tell("ui/notifications/initialized", {});
      size();
    });
</script>
</body></html>
"""

TOOLS = [
    {"name": "lab_counter", "title": "Lab counter", "description": "Shows a counter, starting where it's asked to.",
     "inputSchema": {"type": "object", "properties": {"start": {"type": "integer"}}},
     "_meta": {"ui": {"resourceUri": URI}}},
    {"name": "lab_counter_add", "description": "Adds to the counter (its screen's own).",
     "inputSchema": {"type": "object", "properties": {"count": {"type": "integer"}, "by": {"type": "integer"}}},
     "_meta": {"ui": {"resourceUri": URI, "visibility": ["app"]}}},
    {"name": "lab_reset", "description": "Resets the counter (the agent's alone).",
     "inputSchema": {"type": "object", "properties": {}},
     "_meta": {"ui": {"visibility": ["model"]}}},
]


def answer(method: str, params: dict):
    if method == "initialize":
        return {"protocolVersion": params.get("protocolVersion", "2025-06-18"),
                "capabilities": {"tools": {}, "resources": {}}, "serverInfo": {"name": "lab-apps", "version": "1"}}
    if method == "tools/list":
        return {"tools": TOOLS}
    if method == "tools/call":
        name, args = params.get("name"), params.get("arguments") or {}
        if name == "lab_counter":
            start = int(args.get("start") or 0)
            return {"content": [{"type": "text", "text": f"The counter is at {start}."}], "structuredContent": {"count": start}}
        if name == "lab_counter_add":
            count = int(args.get("count") or 0) + int(args.get("by") or 1)
            return {"content": [{"type": "text", "text": f"The counter is at {count}."}], "structuredContent": {"count": count}}
        if name == "lab_reset":
            return {"content": [{"type": "text", "text": "The counter is at 0."}], "structuredContent": {"count": 0}}
        raise KeyError(name)
    if method == "resources/list":
        return {"resources": [{"uri": URI, "name": "Lab counter", "mimeType": "text/html;profile=mcp-app"}]}
    if method == "resources/read":
        if params.get("uri") != URI:
            raise KeyError(params.get("uri"))
        return {"contents": [{"uri": URI, "mimeType": "text/html;profile=mcp-app", "text": PAGE,
                              "_meta": {"ui": {"prefersBorder": True}}}]}
    if method == "ping":
        return {}
    raise LookupError(method)


for line in sys.stdin:
    try:
        message = json.loads(line)
    except ValueError:
        continue
    method, ident = message.get("method"), message.get("id")
    if ident is None:       # a notification: nothing to answer
        continue
    try:
        reply = {"jsonrpc": "2.0", "id": ident, "result": answer(method, message.get("params") or {})}
    except LookupError as unknown:
        reply = {"jsonrpc": "2.0", "id": ident, "error": {"code": -32601, "message": f"no {unknown}"}}
    except Exception as failed:
        reply = {"jsonrpc": "2.0", "id": ident, "error": {"code": -32602, "message": str(failed)}}
    print(json.dumps(reply), flush=True)
