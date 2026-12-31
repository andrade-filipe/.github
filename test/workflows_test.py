"""Locks that live in the workflows. Run: python3 -B -m unittest discover -s test -p workflows_test.py"""
import pathlib, re, unittest

FILES = {p.name: p.read_text(encoding="utf-8") for p in (pathlib.Path(__file__).resolve().parent.parent / ".github/workflows").glob("line-*.yml")}
STEPS = [(name, step) for name, text in FILES.items() for step in re.split(r"(?m)^      - ", text)]


class Locks(unittest.TestCase):
    def test_every_model_reads_only_its_folder_and_its_commands_see_no_login(self):
        models = [(name, step) for name, step in STEPS if "uses: anthropics/claude-code-action@" in step]
        self.assertEqual(["line-author.yml", "line-gate.yml", "line-task.yml"], sorted(name for name, _ in models))
        for name, step in models:
            with self.subTest(name):
                self.assertIn('CLAUDE_CODE_SUBPROCESS_ENV_SCRUB: "1"', step)
                self.assertRegex(step, r"settings: '.*(\"blockReadsOutsideWorkingDirectories\":true|\"sandbox\":{\"enabled\":true)")

    def test_no_artifact_stays_longer_than_a_week(self):  # in a public repository anybody can download it
        for name, step in STEPS:
            if "actions/upload-artifact@" in step:
                with self.subTest(name):
                    self.assertIn(int((re.search(r"retention-days: (\d+)", step) or [0, 90])[1]), range(1, 8))

    def test_a_card_that_wakes_the_author_has_no_login(self):
        self.assertIn("matrix.c.label != 'agent-ready' && github.token || ''", FILES["line-task.yml"])

    def test_only_the_app_writes_code(self):  # what the token of a job opens or merges starts no check
        for name in ("line-author.yml", "line-after.yml"):
            with self.subTest(name):
                self.assertNotIn("contents: write", FILES[name].replace("permission-contents: write", ""))
                self.assertNotIn("DEPLOY_KEY", FILES[name])
                self.assertEqual(1, FILES[name].count("actions/create-github-app-token@"))


if __name__ == "__main__":
    unittest.main()
