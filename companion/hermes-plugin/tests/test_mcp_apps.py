"""MCP tools' own screens (mcp_apps.py, 1.66.0): which tools have one, the calls of them kept for
the app, a screen's page, and a screen calling its own server, against a stand-in for Hermes's MCP
connections."""
import asyncio
import base64
import importlib.util
import json
import sys
import tempfile
import types
import unittest
from contextlib import contextmanager
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent / "redde-push"
if "redde_push" in sys.modules:
    plugin = sys.modules["redde_push"]
else:
    spec = importlib.util.spec_from_file_location("redde_push", HERE / "__init__.py", submodule_search_locations=[str(HERE)])
    plugin = importlib.util.module_from_spec(spec)
    sys.modules["redde_push"] = plugin
    spec.loader.exec_module(plugin)
apps = plugin.mcp_apps

PAGE = "<!doctype html><html><body><p>Counter</p></body></html>"


class Tool:
    def __init__(self, name, meta=None, title=None):
        self.name, self.meta, self.title = name, meta, title


class Content:
    def __init__(self, uri, mime, text, meta=None):
        self.uri, self.mime_type, self.text, self.meta, self.blob = uri, mime, text, meta, None


class Session:
    def __init__(self):
        self.called = []

    async def read_resource(self, uri):
        if uri == "ui://counter/page.html":
            return types.SimpleNamespace(contents=[Content(uri, apps.MIME, PAGE, {"ui": {"prefersBorder": True,
                                                                                        "csp": {"connectDomains": ["https://api.example.com"]}}})])
        if uri == "ui://counter/plain.txt":
            return types.SimpleNamespace(contents=[Content(uri, "text/plain", "hello")])
        return {"contents": [{"uri": uri, "text": "data"}]}

    async def call_tool(self, name, arguments):
        self.called.append((name, arguments))
        return {"content": [{"type": "text", "text": f"{name} {json.dumps(arguments)}"}]}


class Server:
    def __init__(self, tools):
        self._tools, self.session = tools, Session()


def hermes(servers):
    return types.SimpleNamespace(
        names=lambda: set(servers), server=lambda name: servers.get(name), discover=None,
        run=lambda factory, timeout=30: asyncio.run(factory()),
        tool_name=lambda server, tool: f"mcp__{server}__{tool}")


def counter():
    return {"counter": Server([
        Tool("show_counter", {"ui": {"resourceUri": "ui://counter/page.html"}}, title="Counter"),
        Tool("add", {"ui": {"resourceUri": "ui://counter/page.html", "visibility": ["app"]}}),
        Tool("reset", {"ui": {"visibility": ["model"]}}),
        Tool("old_style", {"ui/resourceUri": "ui://counter/page.html"}),
        Tool("plain")]),
        "notes": Server([Tool("note")])}


@contextmanager
def nothing(api, name):
    yield


def b64(value) -> str:
    return base64.urlsafe_b64encode(json.dumps(value).encode()).decode().rstrip("=")


def unb64(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


class Index(unittest.TestCase):
    def test_tools_with_screens_are_listed_with_their_names_for_the_agent(self):
        found = apps.index(hermes(counter()))
        self.assertEqual([a["name"] for a in found], ["mcp__counter__show_counter", "mcp__counter__add", "mcp__counter__old_style"])
        self.assertEqual(found[0], {"name": "mcp__counter__show_counter", "server": "counter", "tool": "show_counter", "title": "Counter",
                                    "uri": "ui://counter/page.html", "visibility": ["model", "app"]})
        self.assertEqual(found[1]["visibility"], ["app"])

    def test_a_process_with_no_servers_yet_connects_them_first(self):
        servers, found = {}, counter()
        h = hermes(servers)
        h.discover = lambda: servers.update(found)
        self.assertEqual(len(apps.index(h)), 3)

    def test_a_tool_without_a_ui_address_has_no_screen(self):
        self.assertIsNone(apps.screen_of(Tool("x", {"ui": {"resourceUri": "https://example.com/page"}})))
        self.assertIsNone(apps.screen_of(Tool("x")))
        self.assertEqual(apps.screen_of({"name": "x", "_meta": {"ui": {"resourceUri": "ui://a/b"}}})["uri"], "ui://a/b")


class Results(unittest.TestCase):
    def test_hermes_text_is_a_call_result_again(self):
        self.assertEqual(apps.tool_result('{"result": "3 items"}'), {"content": [{"type": "text", "text": "3 items"}]})
        self.assertEqual(apps.tool_result('{"result": "Done", "structuredContent": {"count": 3}}'),
                         {"content": [{"type": "text", "text": "Done"}], "structuredContent": {"count": 3}})
        # Structured content alone fills "result"; a JSON text is the structured copy Hermes dropped.
        self.assertEqual(apps.tool_result('{"result": {"count": 3}}'), {"content": [], "structuredContent": {"count": 3}})
        self.assertEqual(apps.tool_result('{"result": "{\\"count\\": 3}"}')["structuredContent"], {"count": 3})
        self.assertEqual(apps.tool_result('{"error": "Server down"}'), {"content": [{"type": "text", "text": "Server down"}], "isError": True})
        self.assertEqual(apps.tool_result("plain words"), {"content": [{"type": "text", "text": "plain words"}]})


class Kept(unittest.TestCase):
    def test_only_calls_of_tools_with_screens_are_kept_per_chat(self):
        with tempfile.TemporaryDirectory() as home:
            h = hermes(counter())
            self.assertTrue(apps.saw(Path(home), "chat-1", "mcp__counter__show_counter", {"start": 3}, '{"result": "3"}', "call-a", h))
            self.assertFalse(apps.saw(Path(home), "chat-1", "mcp__notes__note", {}, "ok", "call-b", h))
            self.assertFalse(apps.saw(Path(home), "chat-1", "terminal", {}, "ok", "call-c", h))
            self.assertFalse(apps.saw(Path(home), "", "mcp__counter__show_counter", {}, "ok", "call-d", h))
            kept = apps.calls(Path(home), "chat-1")
            self.assertEqual(len(kept), 1)
            self.assertEqual({k: kept[0][k] for k in ("id", "name", "server", "tool", "uri", "args")},
                             {"id": "call-a", "name": "mcp__counter__show_counter", "server": "counter", "tool": "show_counter",
                              "uri": "ui://counter/page.html", "args": {"start": 3}})
            self.assertEqual(kept[0]["result"], {"content": [{"type": "text", "text": "3"}]})
            for n in range(apps.KEEP + 5):
                apps.saw(Path(home), "chat-1", "mcp__counter__show_counter", {"start": n}, "{}", f"c{n}", h)
            self.assertEqual(len(apps.calls(Path(home), "chat-1")), apps.KEEP)
            self.assertEqual(apps.calls(Path(home), "chat-1")[-1]["args"], {"start": apps.KEEP + 4})
            self.assertEqual(apps.calls(Path(home), "../other"), [])


class Screens(unittest.TestCase):
    def test_a_screen_is_its_page_with_what_it_asks_of_the_host(self):
        page = apps.screen("counter", "ui://counter/page.html", hermes(counter()))
        self.assertEqual(page, {"html": PAGE, "mimeType": apps.MIME, "prefersBorder": True,
                                "csp": {"connectDomains": ["https://api.example.com"]}})

    def test_only_a_ui_page_of_html_is_a_screen(self):
        with self.assertRaises(apps.Unusable):
            apps.screen("counter", "https://example.com", hermes(counter()))
        with self.assertRaises(apps.Unusable):
            apps.screen("counter", "ui://counter/plain.txt", hermes(counter()))
        with self.assertRaises(apps.Unusable):
            apps.screen("elsewhere", "ui://counter/page.html", hermes(counter()))

    def test_a_screen_calls_only_tools_its_server_lets_screens_call(self):
        servers = counter()
        h = hermes(servers)
        self.assertEqual(apps.call("counter", "add", {"by": 1}, h), {"content": [{"type": "text", "text": 'add {"by": 1}'}]})
        self.assertEqual(apps.call("counter", "plain", {}, h)["content"][0]["text"], "plain {}")   # unsaid: both
        with self.assertRaises(apps.Unusable):
            apps.call("counter", "reset", {}, h)   # the agent's only
        with self.assertRaises(apps.Unusable):
            apps.call("counter", "note", {}, h)    # another server's
        self.assertEqual(servers["counter"].session.called, [("add", {"by": 1}), ("plain", {})])


class Slash(unittest.TestCase):
    def run_slash(self, home, *words):
        said = apps.slash(Path(home), list(words), nothing, unb64, hermes(counter()))
        self.assertTrue(said.startswith("redde-push apps "), said)
        return json.loads(said[len("redde-push apps "):])

    def test_the_app_asks_in_words_and_base64(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(len(self.run_slash(home, "index", "default")["apps"]), 3)
            self.assertEqual(self.run_slash(home, "ui", "default", b64({"server": "counter", "uri": "ui://counter/page.html"}))["screen"]["html"], PAGE)
            self.assertEqual(self.run_slash(home, "call", "default", b64({"server": "counter", "tool": "add", "arguments": {"by": 2}}))["result"]["content"][0]["text"],
                             'add {"by": 2}')
            self.assertIn("can't be called from a screen", self.run_slash(home, "call", "default", b64({"server": "counter", "tool": "reset"}))["error"])
            self.assertEqual(self.run_slash(home, "read", "default", b64({"server": "counter", "uri": "data://x"}))["result"]["contents"][0]["text"], "data")
            self.assertEqual(self.run_slash(home, "calls", "default", "chat-9"), {"calls": []})
            self.assertIn("error", self.run_slash(home, "index", "../etc"))
            self.assertIn("error", self.run_slash(home, "nope", "default"))
            self.assertIn("error", self.run_slash(home, "ui", "default", "not-base64!"))

    def test_the_command_reaches_the_module(self):
        said = plugin._slash("apps index ../etc")
        self.assertTrue(said.startswith("redde-push apps "), said)


if __name__ == "__main__":
    unittest.main()
