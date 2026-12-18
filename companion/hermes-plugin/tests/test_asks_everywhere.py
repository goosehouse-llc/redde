"""Issue 89 (1.59.0): how long Hermes waits for an approval or a question, read as Hermes reads it,
and whether one asked here can be answered from the phone (only in the process its Dashboard is)."""
import argparse
import sys
import tempfile
import types
import unittest
import unittest.mock
from pathlib import Path

from test_calls import plugin

core = plugin.core


def module(name, **attributes):
    made = types.ModuleType(name)
    made.__dict__.update(attributes)
    return made


def hermes(kind):
    """Hermes 0.23's own record of what process this is."""
    return {"hermes_cli": module("hermes_cli"), "hermes_cli.observability": module("hermes_cli.observability"),
            "hermes_cli.observability.shared_metrics_process": module("shared_metrics_process", current_process_kind=lambda: kind)}


class AnsweredHereTests(unittest.TestCase):
    def test_only_a_dashboard_s_own_process_answers_from_the_phone(self):
        with unittest.mock.patch.dict(sys.modules, hermes("serve")):
            self.assertEqual([plugin._answers_here(p) for p in ("desktop", "tui", "gui", "telegram", "api_server", "")],
                             [True, True, True, False, False, False])
        with unittest.mock.patch.dict(sys.modules, hermes("gateway")):
            self.assertTrue(plugin._answers_here("gui"), "the Webapp runs in the gateway")
        for elsewhere in ("tui", "cli", "cron"):
            with unittest.mock.patch.dict(sys.modules, hermes(elsewhere)):
                for platform in ("tui", "cli", "local"):
                    self.assertFalse(plugin._answers_here(platform), f"a {elsewhere} process of its own can't be reached ({platform})")

    def test_a_chat_hermes_1_0_names_itself_is_answered_where_the_dashboard_is(self):
        # Issue 97: Hermes Desktop names no surface, and Hermes 1.0 names its chats by its own
        # process's platform: "cli" on 1.0.3 (measured in the lab), "local" on 1.0.4 (the report).
        for serving in ("gateway", "serve"):
            with unittest.mock.patch.dict(sys.modules, hermes(serving)):
                self.assertTrue(plugin._answers_here("local"), serving)
                self.assertTrue(plugin._answers_here("cli"), serving)
        # A process that can't say what it is: not on these names, whatever it loaded.
        with unittest.mock.patch.dict(sys.modules, {**hermes("other"), "hermes_cli.web_server": module("web_server")}):
            self.assertFalse(plugin._answers_here("local"))
            self.assertFalse(plugin._answers_here("cli"))

    def test_a_process_that_doesn_t_say_answers_when_the_dashboard_s_server_is_in_it(self):
        server = {"hermes_cli.web_server": module("web_server")}
        # Hermes older than 0.23, which can't say; `hermes dashboard`, which says "other".
        for unsaid in ({"hermes_cli.observability.shared_metrics_process": None}, hermes("other")):
            with unittest.mock.patch.dict(sys.modules, unsaid):
                sys.modules.pop("hermes_cli.web_server", None)
                self.assertFalse(plugin._answers_here("desktop"), "no Dashboard here")
                with unittest.mock.patch.dict(sys.modules, server):
                    self.assertTrue(plugin._answers_here("desktop"))
                    self.assertFalse(plugin._answers_here("cli"))
        with unittest.mock.patch.dict(sys.modules, {**hermes("tui"), **server}):
            self.assertFalse(plugin._answers_here("tui"), "a TUI of its own, whatever it loaded")


class CommandTests(unittest.TestCase):
    def test_hermes_redde_push_approvals_mine_and_all(self):
        store = core.Store(Path(tempfile.mkdtemp()))
        self.assertTrue(store.asks_all, "every conversation's, by default")
        with unittest.mock.patch.object(plugin, "_state", lambda: (store, core.Pusher(store))), \
                unittest.mock.patch("builtins.print") as said:
            plugin._cli(argparse.Namespace(action="approvals", which="mine"))
            self.assertFalse(store.asks_all)
            plugin._cli(argparse.Namespace(action="approvals", which="all"))
            self.assertTrue(store.asks_all)
        self.assertIn("every conversation", said.call_args.args[0])


class WaitTests(unittest.TestCase):
    def config(self, made):
        return unittest.mock.patch.object(plugin, "_config", lambda: made)

    def test_hermes_s_own_reading_of_its_timeouts_comes_first(self):
        own = {"tools": module("tools"),
               "tools.approval_context": module("approval_context", _get_approval_timeout=lambda: 86400),
               "tools.clarify_gateway": module("clarify_gateway", resolve_clarify_timeout=lambda config: 120)}
        with unittest.mock.patch.dict(sys.modules, own), self.config({"approvals": {"timeout": 5}}):
            self.assertEqual((plugin._waits_for("approval"), plugin._waits_for("question")), (86400, 120))

    def test_without_it_the_config_says_and_then_hermes_s_defaults(self):
        gone = {"tools.approval_context": None, "tools.clarify_gateway": None}
        with unittest.mock.patch.dict(sys.modules, gone):
            with self.config({"approvals": {"timeout": 1200}, "agent": {"clarify_timeout": 45}}):
                self.assertEqual((plugin._waits_for("approval"), plugin._waits_for("question")), (1200, 45))
            with self.config({"clarify": {"timeout": 30}, "agent": {"clarify_timeout": 45}}):
                self.assertEqual(plugin._waits_for("question"), 30, "the older clarify.timeout, when set, wins")
            with self.config({}):
                self.assertEqual((plugin._waits_for("approval"), plugin._waits_for("question")), (300, 90))
            with self.config({"approvals": {"timeout": "soon"}, "agent": {"clarify_timeout": 0}}):
                self.assertEqual(plugin._waits_for("approval"), 300)
                self.assertEqual(plugin._waits_for("question"), core.LONGEST_TTL, "no end: kept as long as a note can be")
        self.assertIsNone(plugin._waits_for("reply"))


if __name__ == "__main__":
    unittest.main()
