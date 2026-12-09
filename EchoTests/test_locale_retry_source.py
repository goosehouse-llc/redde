"""Source-level regression for locale capture in the composer retry.

Run with python3 -m unittest discover -s EchoTests -p 'test_locale_retry_source.py'.
This checks call-site wiring, not iOS analyzer behavior.
"""

from pathlib import Path
import unittest


SOURCE = Path(__file__).resolve().parents[1] / "Echo/Services/Voice/SpeechRecognizer.swift"


class ComposerRetryLocaleTests(unittest.TestCase):
    def test_retry_uses_initial_locale_instead_of_reloading_settings(self):
        source = SOURCE.read_text()
        self.assertTrue("try await begin(held: held, onEnd: onEnd, for: Settings.shared.speechLocale)" in source,
                        "initial call must capture the selected locale")
        self.assertTrue("using: .dictation, for: chosen)" in source,
                        "retry must reuse the captured locale")
        begin = source.split("private func begin(held:", 1)[1].split("/// One result from the transcriber", 1)[0]
        self.assertNotIn("let chosen = Settings.shared.speechLocale", begin)


if __name__ == "__main__":
    unittest.main()
