#!/usr/bin/env python3
"""automations/*.md -> `cards=<json>` for this event. Env: EVENT_NAME, EVENT (JSON), NUMBER (merged PR). Stdlib only."""
import datetime, json, os, pathlib, re, sys
DAYS = "monday tuesday wednesday thursday friday saturday sunday".split()
REQUIRED = ("does", "when", "reader", "asks-owner", "expires", "writes")
WHEN = rf"every day|{'|'.join(DAYS)}|day ([1-9]|1\d|2[0-8])|label:[^,\s][^,]*|after merge|on call"
SHAPE = r"(?s)---\n(.*?)\n---\n\s*```sh\n(.*?)\n```[ \t]*(?:\n(.*))?"
COLUMN = 2 if os.environ.get("LINE_LANGUAGE") == "pt" else 1
TEXTS = {row[0]: row[COLUMN] for row in (line.split("\t") for line in (pathlib.Path(__file__).parent / "text.tsv").read_text(encoding="utf-8").splitlines())}
# What brings text from outside, or may: programs that use the network or run code this file does not see. Honest mistakes only; the owner reads the card.
OUTSIDE = r"(?<![\w./-])(?:gh|curl|wget|nc|ncat|ssh|scp|rsync|ftp|telnet|openssl|bash|sh|zsh|eval|source|python3?|node|npm|npx|pnpm|yarn|bun|deno|perl|ruby|php|go|cargo|pip3?|uvx?|make|just|docker|apt-get)(?![\w-])|/dev/tcp|\bgit\b[^\n|;&]*\b(?:fetch|pull|clone|ls-remote|submodule|remote)\b|(?:^|\s)(?!/dev/null)\.{0,2}/\S+|\S+\.(?:sh|py|m?js)\b"
def text(key, *values):  # what people read, in the language of the repository
    return TEXTS[key] % values
def read(path):  # one card as a dict, or ValueError saying what is wrong with it
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,44}", path.stem):
        raise ValueError(text("card-name"))
    found = re.fullmatch(SHAPE, path.read_text(encoding="utf-8").replace("\r\n", "\n"))
    if not found:
        raise ValueError(text("card-shape"))
    card = {}
    for line in filter(str.strip, found[1].split("\n")):
        key, colon, value = line.partition(":")
        if not colon or key not in (*REQUIRED, "label"):
            raise ValueError(text("card-unknown", key.strip()))
        card[key] = re.sub(r"^([\"'])(.*)\1$", r"\2", value.strip())
    card["asks-owner"] = "never" if card.get("asks-owner") == "nunca" else card.get("asks-owner", "")
    missing = [key for key in REQUIRED if not card.get(key)]
    wrong = (text("card-missing", ", ".join(missing)) if missing else
             text("card-when", card["when"]) if not re.fullmatch(WHEN, card["when"]) else
             text("card-writes", card["writes"]) if card["writes"] not in ("issue", "comment", "summary") else
             text("card-expires", card["expires"]) if not re.fullmatch(r"\d{4}-\d\d-\d\d", card["expires"]) else
             text("card-summary") if card["writes"] == "summary" and card["asks-owner"] != "never" else
             text("card-label") if card.get("label") and card["writes"] != "issue" else "")
    outside = re.search(OUTSIDE, re.sub(r"(?m)(^|\s)#.*$", "", found[2])) if card.get("label") == "agent-ready" else None
    wrong = wrong or (text("card-chain", outside[0].strip()) if outside else "")
    if wrong:
        raise ValueError(wrong)
    datetime.date.fromisoformat(card["expires"])
    return dict(card, card=path.stem, sh=found[2], prompt=(found[3] or "").strip())
def pick(name, event, number, today, folder):  # (cards, notes); a broken card comes with `error` and turns its job red
    inputs, issue, sent = (event.get(key) or {} for key in ("inputs", "issue", "client_payload"))
    asked = inputs.get("card") if name == "workflow_dispatch" else event.get("action") if name == "repository_dispatch" else None
    number = str(inputs.get("number") or issue.get("number") or sent.get("number") or number or "")
    if number and not number.isdigit():
        raise ValueError(text("card-number", number))
    now = {"schedule": ("every day", DAYS[today.weekday()], f"day {today.day}"), "repository_dispatch": ("on call",),
           "issues": (f"label:{(event.get('label') or {}).get('name')}",), "workflow_run": ("after merge",) if number else ()}
    now["workflow_dispatch"] = now["schedule"]
    cards, notes = [], []
    for path in (p for p in sorted(folder.glob("*.md")) if not asked or p.stem == asked):
        try:
            card = read(path)
        except ValueError as error:
            cards.append({"card": path.stem, "error": str(error)})
            continue
        if card["when"] not in now.get(name, ()) and not (asked and name == "workflow_dispatch"):
            continue
        if card["expires"] < today.isoformat():
            notes.append(text("card-expired", card["card"], card["expires"]))
        else:
            cards.append(dict(card, number=number))
    if asked and not cards and not notes:
        cards.append({"card": re.sub(r"[^\w-]", "?", asked), "error": text("card-unnamed")})
    return cards, notes
if __name__ == "__main__":
    today = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=-3))).date()  # Brasília
    cards, notes = pick(os.environ["EVENT_NAME"], json.loads(os.environ["EVENT"]), os.environ.get("NUMBER"), today, pathlib.Path("automations"))
    print(*(notes or ([] if cards else [text("card-none")])), sep="\n", file=sys.stderr)
    print(f"cards={json.dumps(cards)}")
