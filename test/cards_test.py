"""Tests of line/cards.py. Run: python3 -B -m unittest discover -s test -p cards_test.py"""
import datetime, pathlib, sys, tempfile, unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "line"))
import cards  # noqa: E402

WEDNESDAY = datetime.date(2026, 12, 30)


def card(when="every day", expires="2027-01-31", writes="issue", extra="", sh="echo hi", text="Say it."):
    return (f"---\ndoes: a thing\nwhen: {when}\nreader: the owner\nasks-owner: never\nexpires: {expires}\n"
            f"writes: {writes}\n{extra}---\n```sh\n{sh}\n```\n\n{text}\n")


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = pathlib.Path(tmp.name)

    def add(self, name, text):
        (self.folder / f"{name}.md").write_text(text, encoding="utf-8")

    def pick(self, event_name, event=None, number="", today=WEDNESDAY):
        found, notes = cards.pick(event_name, event or {}, number, today, self.folder)
        return [c["card"] for c in found], found, notes


class Read(Base):
    def read(self, text, name="one"):
        self.add(name, text)
        return cards.read(self.folder / f"{name}.md")

    def test_fields_script_and_text(self):
        found = self.read(card(sh="gh pr list\necho two", text="Line one.\n\nLine two."))
        self.assertEqual(("gh pr list\necho two", "Line one.\n\nLine two.", "one"), (found["sh"], found["prompt"], found["card"]))

    def test_quotes_around_a_value_and_nunca(self):
        found = self.read(card(when='"on call"').replace("asks-owner: never", "asks-owner: nunca")
                          .replace("does: a thing", 'does: says "hello"'))
        self.assertEqual(("on call", "never", 'says "hello"'), (found["when"], found["asks-owner"], found["does"]))

    def test_no_text_after_the_script(self):
        self.assertEqual("", self.read(card(text=""))["prompt"])

    def test_every_when_of_the_document(self):
        for when in ("every day", "monday", "sunday", "day 1", "day 28", "label:triage", "label:needs a look", "after merge", "on call"):
            self.assertEqual(when, self.read(card(when=when))["when"])

    def test_what_fails_and_says_which(self):
        cases = {
            "invalid when: day 29": card(when="day 29"),
            "invalid when: hourly": card(when="hourly"),
            "unknown field: model": card(extra="model: opus\n"),
            "missing field: reader": card().replace("reader: the owner\n", ""),
            "missing field: does, expires": card().replace("does: a thing\n", "").replace("expires: 2027-01-31\n", ""),
            "invalid writes: push": card(writes="push"),
            "invalid expires: soon": card(expires="soon"),
            "must be never": card(writes="summary").replace("asks-owner: never", "asks-owner: in doubt"),
            "range": card(expires="2027-02-30"),
            "label only goes": card(writes="comment", extra="label: agent-ready\n"),
            "```sh block": card().replace("```sh", "```bash"),
        }
        for reason, text in cases.items():
            with self.subTest(reason), self.assertRaisesRegex(ValueError, reason.replace("`", "\\`")):
                self.read(text)

    def test_a_card_that_wakes_the_author_reads_nothing_from_outside(self):
        chain = "label: agent-ready\n"
        for sh in ("gh issue list", "x=$(curl -s https://a.b)", "true | python3 -c 1", "git -C . fetch", "./check.sh", "cat < /dev/tcp/a/80", "bash tools/x"):
            with self.subTest(sh), self.assertRaisesRegex(ValueError, "agent-ready does not go"):
                self.read(card(sh=sh, extra=chain))
            self.assertEqual(sh, self.read(card(sh=sh))["sh"])  # without the label, or with another, it reads what it wants
            self.assertEqual("triage", self.read(card(sh=sh, extra="label: triage\n"))["label"])
        for sh in ("true # read by test/all.sh and gh", "grep -rn TODO src 2> /dev/null || true", "git log -1 --format=%s", "wc -l docs/*.md | sort -n"):
            self.assertEqual("agent-ready", self.read(card(sh=sh, extra=chain))["label"])

    def test_the_cards_of_this_repository(self):
        for path in (pathlib.Path(__file__).resolve().parent.parent / "automations").glob("*.md"):
            with self.subTest(path.name):
                cards.read(path)

    def test_the_file_name_goes_to_labels_and_commands(self):
        with self.assertRaisesRegex(ValueError, "file name"):
            self.read(card(), name="Bad Name")


class Pick(Base):
    def test_the_clock_runs_the_cards_of_today(self):
        for name, when in (("daily", "every day"), ("today", "wednesday"), ("other", "monday"), ("month", "day 2"),
                           ("asked", "on call"), ("tagged", "label:triage"), ("merged", "after merge")):
            self.add(name, card(when=when))
        for event_name in ("schedule", "workflow_dispatch"):
            self.assertEqual(["daily", "today"], self.pick(event_name)[0])

    def test_a_label_wakes_its_card_with_the_number(self):
        self.add("tagged", card(when="label:triage"))
        self.add("daily", card())
        names, found, _ = self.pick("issues", {"label": {"name": "triage"}, "issue": {"number": 7}})
        self.assertEqual((["tagged"], "7"), (names, found[0]["number"]))
        self.assertEqual([], self.pick("issues", {"label": {"name": "bug"}, "issue": {"number": 7}})[0])

    def test_after_merge_needs_a_merged_pull_request(self):
        self.add("merged", card(when="after merge"))
        self.assertEqual("12", self.pick("workflow_run", number="12")[1][0]["number"])
        self.assertEqual([], self.pick("workflow_run")[0])

    def test_asked_by_name(self):
        self.add("tagged", card(when="label:triage"))
        self.add("asked", card(when="on call"))
        self.assertEqual(["tagged"], self.pick("workflow_dispatch", {"inputs": {"card": "tagged", "number": "3"}})[0])
        names, found, _ = self.pick("repository_dispatch", {"action": "asked", "client_payload": {"number": 4}})
        self.assertEqual((["asked"], "4"), (names, found[0]["number"]))
        # from outside only `on call` answers, and a name nobody has is an error, not silence
        for name in ("tagged", "nobody"):
            self.assertIn("error", self.pick("repository_dispatch", {"action": name})[1][0])

    def test_a_number_is_digits(self):
        with self.assertRaisesRegex(ValueError, "invalid number"):
            self.pick("workflow_dispatch", {"inputs": {"number": "1; rm -rf x"}})

    def test_an_expired_card_says_so_and_does_not_run(self):
        self.add("old", card(expires="2026-12-29"))
        self.add("last", card(expires="2026-12-30"))
        names, _, notes = self.pick("schedule")
        self.assertEqual((["last"], ["old: expired on 2026-12-29, did not run"]), (names, notes))
        self.assertEqual(([], notes), self.pick("workflow_dispatch", {"inputs": {"card": "old"}})[::2])

    def test_a_broken_card_does_not_take_the_others_down(self):
        self.add("broken", card(when="hourly"))
        self.add("fine", card())
        names, found, _ = self.pick("schedule")
        self.assertEqual((["broken", "fine"], "invalid when: hourly"), (names, found[0]["error"]))


if __name__ == "__main__":
    unittest.main()
