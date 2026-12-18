"""python -m unittest discover -s companion/hermes-plugin/tests

Ideas from the agent (redde-push/ideas.py): what each paired phone is sent, sealed like any note,
what is kept of each idea, and how often one agent may send them."""
import json
import tempfile
import unittest
from pathlib import Path

from test_calls import Relay, paired, plugin, read

core, ideas = plugin.core, plugin.ideas


class IdeasTests(unittest.TestCase):
    def setUp(self):
        self.relay = Relay()
        self.addCleanup(self.relay.close)
        self.main = Path(tempfile.mkdtemp())
        self.store = core.Store(self.main)

    def offered(self):
        return [{"title": "Book the vet for Pickles", "why": "His jab is due Friday",
                 "request": "Book Pickles in at the vet on Thursday afternoon and add it to my calendar"},
                {"title": "", "request": "Order more coffee beans"},
                {"title": "No request, so left out"}]

    def test_ideas_go_to_every_paired_phone_sealed_like_any_note(self):
        key = paired(self.store, self.relay.url, "dev-marta")
        paired(self.store, self.relay.url, "dev-pad")
        said = ideas.offer(self.store, self.main, "default", "Sol", self.offered(), now=1000)
        self.assertEqual(said["phones"], 2, said)
        sent = self.relay.pushes[0]
        self.assertEqual(sent.get("ttl"), 43200)
        self.assertNotEqual(sent.get("kind"), "call", "an ordinary notification, not a call")
        self.assertNotIn("Pickles", json.dumps(sent), "the relay sees nothing of them")
        made = read(key, "dev-marta", sent["payload"])
        self.assertEqual((made["k"], made["p"], made["d"]), ("ideas", "default", "Sol"))
        self.assertEqual(made["y"], [{"t": "Book the vet for Pickles", "r": "Book Pickles in at the vet on Thursday afternoon and add it to my calendar", "w": "His jab is due Friday"},
                                     {"t": "Order more coffee beans", "r": "Order more coffee beans"}],
                         "a heading from the request when none is given; one without a request left out")
        self.assertRegex(made["i"], r"^[0-9a-f]{16}$")

    def test_nothing_to_send_or_no_phone_sends_nothing(self):
        self.assertIn("No ideas", ideas.offer(self.store, self.main, "default", "Sol", [{"title": "x"}])["error"])
        self.assertIn("No iPhone", ideas.offer(self.store, self.main, "default", "Sol", self.offered())["error"])
        self.assertEqual(self.relay.pushes, [])

    def test_at_most_five_and_ten_times_an_hour_from_each_agent(self):
        paired(self.store, self.relay.url, "dev-marta")
        many = [{"title": f"Idea {n}", "request": f"Do thing {n}"} for n in range(8)]
        self.assertEqual(len(ideas.cleaned(many)), 5)
        for n in range(ideas.HOURLY):
            self.assertIn("sent", ideas.offer(self.store, self.main, "ops", "Home", many, now=1000 + n))
        self.assertIn("10 times", ideas.offer(self.store, self.main, "ops", "Home", many, now=1100)["error"])
        self.assertIn("sent", ideas.offer(self.store, self.main, "default", "Sol", many, now=1100), "another agent may")
        self.assertIn("sent", ideas.offer(self.store, self.main, "ops", "Home", many, now=1000 + 3601), "an hour on")

    def test_dont_suggest_this_leaves_like_ideas_out_and_tells_idea_runs(self):
        paired(self.store, self.relay.url, "dev-marta")
        self.assertIsNone(ideas.run_note(self.main, "Use suggest_to_user", "cron"), "nothing blocked, nothing said")
        self.assertTrue(ideas.block(self.main, "Book the vet for Pickles"))
        self.assertFalse(ideas.block(self.main, "  the a  "), "no words, nothing kept")
        self.assertTrue(ideas.block(self.main, "book the VET for pickles"), "the same again, once")
        self.assertEqual(ideas.blocked(self.main), ["book the VET for pickles"])
        said = ideas.offer(self.store, self.main, "ops", "Home", self.offered(), now=1000)
        self.assertEqual(said["phones"], 1)
        self.assertNotIn("Pickles", json.dumps([i for i in ideas.wanted(self.main, ideas.cleaned(self.offered()))]))
        self.assertIn("Don't Suggest This", ideas.offer(self.store, self.main, "ops", "Home",
                      [{"title": "Vet for Pickles", "request": "Book Pickles at the vet"}], now=1001)["error"])
        self.assertIn("Order more coffee", json.dumps(ideas.wanted(self.main, ideas.from_answer("IDEA: Order more coffee beans | low | Order beans"))))
        note = ideas.run_note(self.main, "Look at my day and use suggest_to_user", "cron")
        self.assertIn('"book the VET for pickles"', note)
        self.assertIsNone(ideas.run_note(self.main, "Look at my day and use suggest_to_user", "desktop"))
        self.assertIsNone(ideas.run_note(self.main, "Check the weather", "cron"))
        self.assertTrue(ideas.unblock(self.main, "book the vet for pickles"))
        self.assertFalse(ideas.unblock(self.main, "book the vet for pickles"))
        self.assertEqual(ideas.blocked(self.main), [])

    def test_the_app_blocks_lists_and_unblocks_over_either_connection(self):
        original = plugin._home
        plugin._home = lambda: self.main
        try:
            title = core.b64u("Tidy the garage".encode())
            self.assertEqual(plugin._slash(f"ideas block {title}"), "redde-push ideas blocked")
            listed = plugin._slash("ideas blocked").split()[-1]
            self.assertEqual(json.loads(core.unb64u(listed)), ["Tidy the garage"])
            self.assertEqual(plugin._slash(f"ideas unblock {title}"), "redde-push ideas unblocked")
            self.assertEqual(plugin._slash(f"ideas unblock {title}"), "redde-push ideas unknown")
            self.assertIn("for the Redde app", plugin._slash("ideas block a b c"))
        finally:
            plugin._home = original

    # Done on a card (1.67.0, asked 2026-12-17: "pressing done should check it off as done").

    def test_an_idea_keeps_the_to_do_or_reminder_it_is_about(self):
        made = ideas.cleaned([{"title": "Renew your passport", "request": "Help me renew my passport", "item": "  Renew   passport "}])
        self.assertEqual(made[0]["i"], "Renew passport")
        self.assertNotIn("i", ideas.cleaned(self.offered())[0], "none named, none sent")

    def test_done_ticks_its_list_item_and_keeps_ideas_like_it_away_for_a_week(self):
        lists = plugin.lists
        lists.change(self.main, {"action": "make", "title": "To Do", "items": ["Renew passport", "Call the bank"]})
        self.assertEqual(ideas.mark_done(self.main, "Renew your passport", "renew  PASSPORT", now=1000), ["To Do"])
        shown = lists.load(self.main)[0]["items"]
        self.assertEqual([(i["text"], bool(i.get("done"))) for i in shown], [("Renew passport", True), ("Call the bank", False)])
        self.assertEqual(ideas.mark_done(self.main, "Renew your passport", "Renew passport", now=1001), [], "done already")
        self.assertEqual([e["t"] for e in ideas.done_lately(self.main, now=1002)], ["Renew your passport"], "kept once")
        offered = ideas.cleaned([{"title": "Renew your passport", "request": "Start my passport renewal"},
                                 {"title": "Call the bank", "request": "Call the bank about the card"}])
        self.assertEqual([i["t"] for i in ideas.wanted(self.main, offered, now=2000)], ["Call the bank"])
        self.assertEqual(len(ideas.wanted(self.main, offered, now=1000 + ideas.DONE_FOR + 1)), 2, "a week on, it may come again")

    def test_done_ticks_nothing_it_cannot_tell_apart(self):
        lists = plugin.lists
        lists.change(self.main, {"action": "make", "title": "Home", "items": ["Fix the tap"]})
        lists.change(self.main, {"action": "make", "title": "Weekend", "items": ["Fix the tap", "Fix the tap and the sink"]})
        self.assertEqual(ideas.mark_done(self.main, "Fix the tap", "Fix the tap"), [], "on two lists: neither")
        self.assertEqual(ideas.mark_done(self.main, "Mow", "Mow the lawn"), [], "on none")
        self.assertFalse(any(i.get("done") for kept in lists.load(self.main) for i in kept["items"]))
        self.assertIsNone(ideas.mark_done(self.main, "  the a ", ""), "no words, nothing kept")

    def test_idea_runs_are_told_what_was_done_and_to_tick_it_off(self):
        self.assertIsNone(ideas.run_note(self.main, "Use suggest_to_user", "cron"))
        ideas.mark_done(self.main, "Renew your passport", "Renew passport")
        note = ideas.run_note(self.main, "Look at my day and use suggest_to_user", "cron")
        self.assertIn('"Renew your passport" (the item "Renew passport")', note)
        self.assertIn("tick it off", note)
        ideas.block(self.main, "Tidy the garage")
        both = ideas.run_note(self.main, "Look at my day and use suggest_to_user", "cron")
        self.assertIn('"Tidy the garage"', both)
        self.assertIn("Renew passport", both)
        self.assertIn("did them themselves", ideas.offer(self.store, self.main, "default", "Sol",
                      [{"title": "Renew your passport", "request": "Renew my passport"}], now=None)["error"])

    def test_the_app_marks_one_done_over_either_connection(self):
        plugin.lists.change(self.main, {"action": "make", "title": "To Do", "items": ["Renew passport"]})
        original = plugin._home
        plugin._home = lambda: self.main
        try:
            word = core.b64u(json.dumps({"t": "Renew your passport", "i": "Renew passport"}).encode())
            said = plugin._slash(f"ideas done {word}")
            self.assertTrue(said.startswith("redde-push ideas done "), said)
            self.assertEqual(json.loads(core.unb64u(said.split()[-1])), ["To Do"])
            self.assertEqual(plugin._slash(f"ideas done {core.b64u(json.dumps({'t': ' '}).encode())}"), "redde-push ideas unknown")
            self.assertIn("for the Redde app", plugin._slash("ideas done !!!"))
        finally:
            plugin._home = original

    def test_a_long_offer_is_cut_to_fit_a_notification(self):
        long = [{"title": "T" * 60, "why": "W" * 120, "request": "R" * 300} for _ in range(5)]
        made = core.ideas_note("default", "Sol", ideas.cleaned(long), "0123456789abcdef")
        self.assertLessEqual(len(json.dumps(made, ensure_ascii=False).encode()), core.NOTE_LIMIT)
        self.assertGreaterEqual(len(made["y"]), 1)


if __name__ == "__main__":
    unittest.main()
