# andrade-filipe/.github

The shared engineering standard for every repository owned by `andrade-filipe`.

- **Community defaults:** issue forms (task, bug, spike), the PR template and the security policy apply to
  every repo that does not define its own. `SPEC_TEMPLATE.md` is the one-page spec a task links to.
- **Reusable workflows** (call them by commit SHA, never by branch):
  - `rust-ci.yml`: fmt, clippy, nextest (JUnit report uploaded as an artifact), doctests, cargo-deny
    (`deny-checks` picks the subset), an optional coverage ratchet and an optional semgrep job
    (`semgrep: true`; the caller's own rules in `semgrep-rules` block, the `p/rust` registry pack only
    informs until `semgrep-registry-blocking` is set; registry rules need semgrep's default usage
    metrics, project rules run with metrics off). Call it twice to add a feature column: turn off
    `lint`, `deny` and `run-doctests` on the second call and give it its own `junit-artifact`.
  - `intake.yml`: blocks agents on issues with unconfirmed assumptions or no runnable acceptance.
- **Repo tooling:** `labels.yml` + `label-sync.yml` (manual, dry-run by default); `self-check.yml` audits
  these workflows with zizmor.
- **Projects** (user level): [All](https://github.com/users/andrade-filipe/projects/5) (private, every
  repo) and [Relativist Roadmap](https://github.com/users/andrade-filipe/projects/6) (public).
  - `scripts/project-schema.sh <n>`: fields Horizon, Area, Week (iteration), AI cost; idempotent.
  - `scripts/project-views.sh <n> [owner] [all|roadmap]`: the standard views with their filters; idempotent.
  - `scripts/sync-project.sh <n> <owner> <repo...>` + `sync-project.yml` (every 15 min): adds open issues
    and PRs to the Projects; needs the secret `PROJECT_TOKEN` (classic PAT: `project`, `repo`).

Rules behind it (short form):
1. Every piece of work is an issue; acceptance is a command, and assumptions are confirmed before code.
2. Deterministic gates first, AI review second, human merge last.
3. No harness change without an eval result: better, worse, or inconclusive (the default).
4. Actions pinned by SHA, least-privilege `permissions:`, no secrets in workflows triggered by untrusted events.

Status: pilot. The first repository on this standard is `andrade-filipe/relativist`; the others follow
once the pilot has numbers.
