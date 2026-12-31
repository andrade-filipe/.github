"""Tests of line/text.tsv. Run: python3 -B -m unittest discover -s test -p text_test.py"""
import pathlib, re, unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
ROWS = [line.split("\t") for line in (ROOT / "line/text.tsv").read_text(encoding="utf-8").splitlines()]
CODE = {p.name: re.sub(r"(?m)(^|\s)# .*$", "", p.read_text(encoding="utf-8"))  # without comments
        for p in (*ROOT.glob("line/*.sh"), *ROOT.glob("line/*.py"), *ROOT.glob(".github/workflows/*.yml"))}


class Text(unittest.TestCase):
    def test_every_row_has_both_languages_and_the_same_values(self):
        self.assertEqual(["key", "en", "pt"], ROWS[0])
        for row in ROWS:
            with self.subTest(row[0]):
                self.assertEqual((3, True), (len(row), all(map(str.strip, row))))
                self.assertEqual(*(re.findall("%.", form) for form in row[1:]))
                self.assertLessEqual(set(re.findall("%.", row[1])), {"%s"})
                self.assertNotIn("\\", "".join(row))  # bash would read it, and Python would not

    def test_the_keys_in_use_are_the_keys_of_the_table(self):
        used = {key for code in CODE.values() for key in re.findall(r"\b(?:text|reason)(?:\(\"| )([a-z]+(?:-[a-z]+)*)", code)}
        self.assertEqual(sorted(row[0] for row in ROWS[1:]), sorted(used))

    def test_no_text_with_an_accent_is_loose_in_the_code(self):
        self.assertEqual([], [(name, line.strip()) for name, code in CODE.items() for line in code.splitlines() if re.search("[\u00c0-\u024f]", line)])


if __name__ == "__main__":
    unittest.main()
