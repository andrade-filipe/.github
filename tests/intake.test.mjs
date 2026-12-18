// Runs the intake script from .github/workflows/intake.yml against fixture issues with a fake GitHub client.
// Usage: node tests/intake.test.mjs   (exits 1 on any failure)
import { execFileSync } from "node:child_process";

const yamlJson = execFileSync("python3", ["-c",
  "import yaml,json,sys; print(json.dumps(yaml.safe_load(open(sys.argv[1]))))",
  new URL("../.github/workflows/intake.yml", import.meta.url).pathname]).toString();
const script = JSON.parse(yamlJson).jobs.intake.steps[0].with.script;
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
const run = new AsyncFunction("github", "context", script);

const form = (assumptions, acceptance) =>
  `### Problem\n\nX\n\n### Acceptance (runnable)\n\n${acceptance}\n\n### Assumptions to confirm\n\n${assumptions}\n`;
const CODE = "```sh\ncargo test\n# expected: ok\n```";
const spike = (assumptions) =>
  `### Question\n\nCan X do Y?\n\n### Time box\n\n4 h\n\n### Exit criterion\n\nAn ADR\n\n### Assumptions to confirm\n\n${assumptions}\n\n### Spec source\n\n_No response_\n`;
const MARK = "<!-- intake-check -->";

// expect: add = labels that must be added, remove = labels that must be removed,
//         create / update = number of intake comments created / updated
const cases = [
  { name: "open assumption blocks", body: form("- [ ] A1: the screen lives inside the host app", CODE), expect: { add: ["needs-clarification"], create: 1 } },
  { name: "confirmed assumptions pass", body: form("- [x] A1: confirmed (issue #3)", CODE), expect: { add: [], create: 0 } },
  { name: "None passes", body: form("None", CODE), expect: { add: [], create: 0 } },
  { name: "empty assumptions block", body: form("_No response_", CODE), expect: { add: ["needs-clarification"], create: 1 } },
  { name: "no code block blocks", body: form("None", "the tests pass"), expect: { add: ["needs-clarification"], create: 1 } },
  { name: "open assumption removes agent-ready", body: form("- [ ] A1: x", CODE), labels: ["agent-ready"], expect: { add: ["needs-clarification"], remove: ["agent-ready"], create: 1 } },
  { name: "fixed issue swaps needs-clarification for needs-triage", body: form("None", CODE), labels: ["needs-clarification"], expect: { add: ["needs-triage"], remove: ["needs-clarification"], create: 0 } },
  { name: "fixed issue already agent-ready does not get needs-triage", body: form("None", CODE), labels: ["needs-clarification", "agent-ready"], expect: { add: [], remove: ["needs-clarification"], create: 0 } },
  { name: "spike with open assumption blocks", body: spike("- [ ] A1: the tool reads our frontmatter"), expect: { add: ["needs-clarification"], create: 1 } },
  { name: "spike with None passes (no acceptance section needed)", body: spike("None"), expect: { add: [], create: 0 } },
  { name: "task without an acceptance section blocks (fail closed)", body: "### Problem\n\nX\n\n### Assumptions to confirm\n\nNone\n", expect: { add: ["needs-clarification"], create: 1 } },
  { name: "issue opened without a form blocks", body: "please fix the thing", expect: { add: ["needs-clarification"], create: 1 } },
  { name: "edit while still blocked updates the one intake comment", body: form("- [ ] A1: x", "no code"), labels: ["needs-clarification"],
    comments: [{ id: 7, body: `${MARK}\nIntake check: this issue cannot go to an agent yet.\n\n- old reason` }], expect: { add: [], create: 0, update: 1 } },
  { name: "edit with the same problems posts nothing", body: form("- [ ] A1: x", CODE), labels: ["needs-clarification"],
    comments: [{ id: 7, body: `${MARK}\nIntake check: this issue cannot go to an agent yet.\n\n- There are unconfirmed assumptions (\`- [ ]\`). Confirm each one with its source, or remove it.` }],
    expect: { add: [], create: 0, update: 0 } },
  { name: "a pasted 'Assumptions: None' cannot hide the real open one",
    body: `### Problem\n\nX\n\n### Scope and out of scope\n\n### Assumptions to confirm\n\nNone\n\n### Acceptance (runnable)\n\n${CODE}\n\n### Assumptions to confirm\n\n- [ ] A1: real one\n`,
    expect: { add: ["needs-clarification"], create: 1 } },
  { name: "a 'Question' heading alone does not make a spike", body: "### Question\n\nwhy?\n\n### Assumptions to confirm\n\nNone\n",
    expect: { add: ["needs-clarification"], create: 1 } },
  { name: "label already removed (404) does not fail the run", body: form("None", CODE), labels: ["needs-clarification"], removeFails404: true,
    expect: { add: ["needs-triage"], create: 0 } },
];

let failed = 0;
for (const c of cases) {
  const calls = { add: [], remove: [], create: 0, update: 0 };
  const issue = { number: 1, body: c.body, labels: (c.labels || []).map(name => ({ name })) };
  const listComments = async () => ({ data: c.comments || [] });
  const github = {
    paginate: async (fn, args) => (await fn(args)).data,
    rest: { issues: {
      get: async () => ({ data: issue }),
      listComments,
      addLabels: async ({ labels }) => { calls.add.push(...labels); },
      removeLabel: async ({ name }) => {
        if (c.removeFails404) { const e = new Error("Not Found"); e.status = 404; throw e; }
        calls.remove.push(name);
      },
      createComment: async () => { calls.create++; },
      updateComment: async () => { calls.update++; },
    } },
  };
  // The payload is deliberately stale (no labels): the script must read the issue itself.
  const context = { repo: { owner: "o", repo: "r" }, payload: { issue: { number: 1, body: "", labels: [] } } };
  let ok = true;
  try { await run(github, context); } catch (e) { ok = false; calls.error = String(e); }
  const e = c.expect;
  const same = (a, b) => JSON.stringify([...a].sort()) === JSON.stringify([...b].sort());
  ok = ok && same(calls.add, e.add) && calls.create === e.create && calls.update === (e.update ?? 0);
  if (e.remove) ok = ok && e.remove.every(r => calls.remove.includes(r));
  console.log(`${ok ? "PASS" : "FAIL"} ${c.name}`);
  if (!ok) { failed++; console.log("   ", JSON.stringify(calls)); }
}
console.log(`${cases.length - failed}/${cases.length} passed`);
process.exit(failed ? 1 : 0);
