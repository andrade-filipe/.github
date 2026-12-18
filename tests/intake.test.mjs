// Runs the intake script from .github/workflows/intake.yml against fixture issues with a fake GitHub client.
// Usage: node tests/intake.test.mjs   (exits 1 on any failure)
import { readFileSync } from "node:fs";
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

const cases = [
  { name: "open assumption blocks", body: form("- [ ] A1: the screen lives inside the host app", CODE), labels: [], expectAdd: true },
  { name: "confirmed assumptions pass", body: form("- [x] A1: confirmado (issue #3)", CODE), labels: [], expectAdd: false },
  { name: "None passes", body: form("None", CODE), labels: [], expectAdd: false },
  { name: "empty assumptions block", body: form("_No response_", CODE), labels: [], expectAdd: true },
  { name: "no code block blocks", body: form("None", "the tests pass"), labels: [], expectAdd: true },
  { name: "open assumption removes agent-ready", body: form("- [ ] A1: x", CODE), labels: ["agent-ready"], expectAdd: true, expectRemove: "agent-ready" },
  { name: "fixed issue clears needs-clarification", body: form("None", CODE), labels: ["needs-clarification"], expectAdd: false, expectRemove: "needs-clarification" },
  { name: "spike with open assumption blocks", body: spike("- [ ] A1: the tool reads our frontmatter"), labels: [], expectAdd: true },
  { name: "spike with None passes (no acceptance section needed)", body: spike("None"), labels: [], expectAdd: false },
];

let failed = 0;
for (const c of cases) {
  const calls = { add: [], remove: [], comment: 0 };
  const github = { rest: { issues: {
    addLabels: async ({ labels }) => calls.add.push(...labels),
    removeLabel: async ({ name }) => calls.remove.push(name),
    createComment: async () => { calls.comment++; },
  } } };
  const context = { repo: { owner: "o", repo: "r" },
    payload: { issue: { number: 1, body: c.body, labels: c.labels.map(name => ({ name })) } } };
  await run(github, context);
  const added = calls.add.includes("needs-clarification");
  let ok = added === c.expectAdd && (!c.expectAdd || calls.comment === 1);
  if (c.expectRemove) ok = ok && calls.remove.includes(c.expectRemove);
  console.log(`${ok ? "PASS" : "FAIL"} ${c.name}`);
  if (!ok) { failed++; console.log("   ", JSON.stringify(calls)); }
}
process.exit(failed ? 1 : 0);
