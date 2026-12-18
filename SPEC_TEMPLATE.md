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

One line per assumption, in this exact shape, so it can be pasted into the issue as is:

```
- [ ] A1: <what is taken as true without proof> (confirms: <person, doc or issue>)
- [x] A2: <assumption> (confirmed: <source and date>)
```

A wrong assumption is not ticked: rewrite the spec and say what changed. The intake check reads only the
issue's own **Assumptions to confirm** field, not a linked document, so copy every open line there; while
one `- [ ]` line is open, the issue is labelled `needs-clarification` and does not go to an agent.
