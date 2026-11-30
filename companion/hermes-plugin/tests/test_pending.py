"""Issue 89, point 5 (1.60.0): everything a conversation waits on the person for, kept in the profile's
home by whichever process waits (`pending.py`) and given to the app with `/redde-push waiting`."""
import json
import os
import subprocess
import sys
import tempfile
import time
import types
import unittest
import unittest.mock
from pathlib import Path

from test_calls import plugin

pending = plugin.pending


class PendingTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "profiles" / "writer").mkdir(parents=True)

    def tearDown(self):
        self.tmp.cleanup()

    def test_a_wait_is_listed_until_it_ends(self):
        now = time.time()
        self.assertTrue(pending.asked(self.root, "r1", "approval", "s1", platform="desktop", title="Clean up",
                                      text="rm -rf build", wait=300, now=now))
        self.assertTrue(pending.asked(self.root, "r2", "clarify", "s2", text="Which one?", wait=90, now=now + 1))
        listed = pending.read(self.root, now + 2)
        self.assertEqual([(i["id"], i["kind"], i["session"]) for i in listed], [("r1", "approval", "s1"), ("r2", "question", "s2")])
        self.assertEqual(listed[0], {"id": "r1", "kind": "approval", "session": "s1", "platform": "desktop", "title": "Clean up",
                                     "text": "rm -rf build", "at": int(now), "until": int(now + 300)})
        self.assertEqual(oct((self.root / pending.FILE).stat().st_mode & 0o777), "0o600")
        self.assertTrue(pending.ended(self.root, "r1", now + 3))
        self.assertFalse(pending.ended(self.root, "r1", now + 3), "already off the list")
        self.assertEqual([i["id"] for i in pending.read(self.root, now + 3)], ["r2"])
        pending.ended(self.root, "r2", now + 4)
        self.assertFalse((self.root / pending.FILE).exists(), "nothing waits: no file")

    def test_how_long_each_is_kept(self):
        now = time.time()
        pending.asked(self.root, "sudo", "sudo", "s1", wait=None, now=now)
        pending.asked(self.root, "endless", "approval", "s2", wait=0, now=now)
        pending.asked(self.root, "unknown", "clarify", "s3", wait=None, now=now)
        until = {i["id"]: i["until"] - i["at"] for i in pending.read(self.root, now)}
        self.assertEqual(until, {"sudo": pending.SUDO_WAIT, "endless": pending.LONGEST, "unknown": pending.LONGEST})
        self.assertEqual(pending.read(self.root, now + pending.SUDO_WAIT + 1)[0]["id"], "endless", "the sudo prompt has run out")

    def test_only_what_redde_shows_and_can_open(self):
        self.assertFalse(pending.asked(self.root, "r", "elicitation", "s"))
        self.assertFalse(pending.asked(self.root, "r", "approval", ""))
        self.assertFalse(pending.asked(self.root, "", "approval", "s"))
        self.assertEqual(pending.read(self.root), [])

    def test_a_process_gone_takes_its_waits_with_it(self):
        done = subprocess.Popen([sys.executable, "-c", "pass"])
        done.wait()
        pending.asked(self.root, "mine", "approval", "s1", wait=300)
        with unittest.mock.patch.object(os, "getpid", lambda: done.pid):
            pending.asked(self.root, "gone", "approval", "s2", wait=300)
        self.assertEqual([i["id"] for i in pending.read(self.root)], ["mine"])

    def test_every_profile_oldest_first(self):
        now = time.time()
        pending.asked(self.root / "profiles" / "writer", "w", "approval", "sw", wait=300, now=now - 30)
        pending.asked(self.root, "d", "clarify", "sd", wait=300, now=now - 10)
        listed = pending.listing(plugin.waiting.homes(self.root), now)
        self.assertEqual([(i["profile"], i["id"]) for i in listed], [("writer", "w"), ("default", "d")])
        (self.root / pending.FILE).write_text("{not json")
        self.assertEqual([i["id"] for i in pending.listing(plugin.waiting.homes(self.root), now)], ["w"])


class HookTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.patches = [unittest.mock.patch.object(plugin, "_home", lambda: self.root),
                        unittest.mock.patch.object(plugin, "_title", lambda session: f"Title of {session}"),
                        unittest.mock.patch.object(plugin, "_waits_for", lambda kind: {"approval": 600, "question": 45}.get(kind))]
        for patch in self.patches:
            patch.start()

    def tearDown(self):
        for patch in reversed(self.patches):
            patch.stop()
        self.tmp.cleanup()

    def test_hermes_saying_it_waits_and_that_it_stopped(self):
        plugin._on_human_input(kind="approval", request_id="r1", session_id="s1", platform="desktop", prompt="sudo reboot")
        plugin._on_human_input(kind="clarify", request_id="r2", session_key="agent:main:s2", platform="telegram", prompt="Lisbon or Porto?")
        listed = {i["id"]: i for i in pending.read(self.root)}
        self.assertEqual(listed["r1"]["title"], "Title of s1")
        self.assertEqual(listed["r1"]["until"] - listed["r1"]["at"], 600, "as long as Hermes waits on an approval")
        self.assertEqual((listed["r2"]["kind"], listed["r2"]["session"], listed["r2"]["until"] - listed["r2"]["at"]),
                         ("question", "agent:main:s2", 45))
        plugin._on_human_input_over(request_id="r1", kind="approval", outcome="timeout")
        self.assertEqual([i["id"] for i in pending.read(self.root)], ["r2"])

    def test_nobody_s_waits_are_left_out(self):
        for platform in ("subagent", "bot_room", "cron"):
            plugin._on_human_input(kind="approval", request_id=platform, session_id="s-" + platform, platform=platform, prompt="x")
        self.assertEqual(pending.read(self.root), [])

    def test_a_workstream_s_wait_is_left_to_the_work_sheet(self):
        with unittest.mock.patch.object(plugin.work.Store, "of_session", lambda store, session: {"id": "w1"} if session == "s-work" else None):
            plugin._on_human_input(kind="approval", request_id="w", session_id="s-work", platform="api_server", prompt="make deploy")
            plugin._on_human_input(kind="approval", request_id="c", session_id="s-chat", platform="api_server", prompt="ls")
        self.assertEqual([i["id"] for i in pending.read(self.root)], ["c"])

    def test_a_held_hand_off_says_what_it_asks(self):
        plugin._on_human_input(kind="approval", request_id="h", session_id="s", platform="desktop",
                               prompt="<message_agent> Ask @writer: draft the letter")
        self.assertEqual(pending.read(self.root)[0]["text"], "Ask @writer: draft the letter")

    def test_a_broken_home_never_stops_hermes(self):
        with unittest.mock.patch.object(plugin.pending, "asked", side_effect=OSError("read-only")):
            plugin._on_human_input(kind="approval", request_id="r", session_id="s", prompt="x")
        with unittest.mock.patch.object(plugin.pending, "ended", side_effect=OSError("read-only")):
            plugin._on_human_input_over(request_id="r")


def dashboard_with_a_secret(at):
    request = types.SimpleNamespace(id=7, sid="rt-1", method="secret", params={"env_var": "OPENAI_API_KEY", "prompt": "Paste it"},
                                    created_at=at)
    other = types.SimpleNamespace(id=8, sid="rt-1", method="approval", params={"command": "ls"}, created_at=at)
    agent = types.SimpleNamespace(session_id="s-secret")
    return {"tui_gateway": types.ModuleType("tui_gateway"),
            "tui_gateway.server_requests": types.SimpleNamespace(_open={"7": request, "8": other}),
            "tui_gateway.server": types.SimpleNamespace(_sessions={"rt-1": {"agent": agent}})}


class SlashTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "profiles" / "writer").mkdir(parents=True)
        self.patches = [unittest.mock.patch.object(plugin, "_home", lambda: self.root),
                        unittest.mock.patch.object(plugin, "_title", lambda session: "")]
        for patch in self.patches:
            patch.start()

    def tearDown(self):
        for patch in reversed(self.patches):
            patch.stop()
        self.tmp.cleanup()

    def said(self):
        reply = plugin._slash("waiting")
        self.assertTrue(reply.startswith("redde-push waiting "))
        return json.loads(reply[len("redde-push waiting "):])

    def test_the_app_gets_every_conversation_s_asks_with_the_bots_waits(self):
        now = time.time()
        pending.asked(self.root / "profiles" / "writer", "w", "approval", "sw", text="git push", wait=300, now=now - 20)
        with unittest.mock.patch.object(plugin, "_asks_listed", lambda: True), \
                unittest.mock.patch.dict(sys.modules, dashboard_with_a_secret(now - 5)):
            said = self.said()
        self.assertEqual(said["waiting"], [])
        self.assertEqual([(a["profile"], a["kind"], a["session"], a["text"]) for a in said["asks"]],
                         [("writer", "approval", "sw", "git push"), ("default", "secret", "s-secret", "OPENAI_API_KEY")])
        self.assertEqual(said["asks"][1]["until"] - said["asks"][1]["at"], 300)

    def test_a_hermes_that_can_t_say_leaves_asks_out(self):
        with unittest.mock.patch.object(plugin, "_asks_listed", lambda: False):
            self.assertNotIn("asks", self.said(), "an empty list would say nothing waits")
        with unittest.mock.patch.object(plugin, "_asks_listed", lambda: True):
            self.assertEqual(self.said()["asks"], [])

    def test_only_a_hermes_with_both_hooks_lists_asks(self):
        def hermes(*hooks):
            return {"hermes_cli": types.ModuleType("hermes_cli"),
                    "hermes_cli.plugins": types.SimpleNamespace(VALID_HOOKS={"pre_approval_request", *hooks})}
        with unittest.mock.patch.dict(sys.modules, hermes("on_human_input_request", "on_human_input_resolved")):
            self.assertTrue(plugin._asks_listed())
        with unittest.mock.patch.dict(sys.modules, hermes("on_human_input_request")):
            self.assertFalse(plugin._asks_listed(), "without the end of a wait, the list would only grow")
        with unittest.mock.patch.dict(sys.modules, hermes()):
            self.assertFalse(plugin._asks_listed(), "Hermes older than 0.22.2")


if __name__ == "__main__":
    unittest.main()
