# Spec: <title>

> One page at most. A spec that needs more is an architecture doc or several issues. Link this file from
> the issue's **Spec source** field, or paste its sections into the task form.

## Intent

What should be true when this is done, for whom, and why now (2–4 lines).

## Out of scope

What this change must not touch or change (files, APIs, formats, behaviour).

## When not to act

Conditions under which the implementer (human or agent) stops and asks instead of guessing, e.g. the change
would alter a public API, a wire or file format, or a security surface, or an assumption below is still open.

## Acceptance (runnable)

One block per criterion: the command and the output that means it passed.

```sh
cargo test -p <crate> <filter>
# expected: test result: ok. N passed; 0 failed
```

## Assumption register

| # | Assumption | Who or where confirms | Status |
|---|---|---|---|
| A1 | <what is taken as true without proof> | <person, doc, issue> | open / confirmed (source) / wrong (what changed) |

Open assumptions block agents: the intake check labels the issue `needs-clarification` until each one is
confirmed with its source or removed.
