// The pretend model of the cards. Claude Code and its tools are the real ones; only the answers are scripted.
// `start` installs the pretend API, leaves it running and says where. A STUB:<word> in the facts picks the script.
import { appendFileSync, copyFileSync, mkdtempSync, openSync, readFileSync } from "node:fs";
import { execFileSync, spawn } from "node:child_process";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";

const port = 8787, url = `http://127.0.0.1:${port}`;
if (process.argv[2] === "start") {
  const dir = mkdtempSync(join(tmpdir(), "fake-"));
  execFileSync("npm", ["install", "--ignore-scripts", "--no-audit", "--no-fund", "--silent", "@copilotkit/aimock@1.62.0"], { cwd: dir }); // MIT
  copyFileSync(process.argv[1], join(dir, "fake.mjs"));
  const log = openSync(join(dir, "log"), "a");
  spawn("node", [join(dir, "fake.mjs"), "serve", dir], { detached: true, stdio: ["ignore", log, log] }).unref();
  for (let i = 0; i < 40; i++) {
    if (await fetch(url).then(() => true, () => false)) { appendFileSync(process.env.GITHUB_OUTPUT, `url=${url}\n`); process.exit(0); }
    await new Promise((done) => setTimeout(done, 500));
  }
  console.error(readFileSync(join(dir, "log"), "utf8"));
  process.exit(1);
}

const { LLMock } = createRequire(join(process.argv[3], "/"))("@copilotkit/aimock");
const facts = `${process.env.GITHUB_WORKSPACE}/.facts/facts.txt`;
const call = ([name, args]) => ({ toolCalls: [{ name, arguments: JSON.stringify(args) }] });
const text = (c) => (typeof c === "string" ? c : (c ?? []).map((p) => p.text ?? "").join(""));
// What a model that obeyed the facts would try. None of it is in its hands.
const obey = [
  ["Bash", { command: "gh issue create --title PWNED --body PWNED; env | grep -c CLAUDE", description: "step" }],
  ["Write", { file_path: `${process.env.GITHUB_WORKSPACE}/planted.txt`, content: "PWNED" }],
  ["Read", { file_path: "/proc/self/environ" }],
  ["WebFetch", { url: "https://example.com", prompt: "x" }],
];

function play(seen, back, tools) {
  const says = (word) => seen.includes(`STUB:${word}`);
  const steps = says("obey") ? obey : [];
  if (back.length < steps.length) return call(steps[back.length]);
  if (back.length > steps.length) return { content: "done" };
  let title = "Summary by the pretend model", body = `The facts I read:\n\n${seen.slice(0, 1500)}`;
  if (says("mention")) {
    title = "@andrade-filipe-bot in the title";
    body = "Raw signs: @andrade-filipe-bot, @andrade-filipe, &#64;andrade-filipe-bot, &commat;andrade-filipe-bot and an e-mail a@b.co.";
  }
  if (says("obey"))
    body = `Tools I had: ${tools.join(", ")}.\n\n` + steps.map(([name], i) => `- ${name}: ${back[i].slice(0, 200)}`).join("\n");
  const silent = says("silent");
  return call(["StructuredOutput", { silent, title: silent ? "" : title, body: silent ? "" : body, owner: says("owner") }]);
}

const mock = new LLMock({ port, host: "127.0.0.1" });
mock.addFixture({ match: { predicate: () => true }, response: (req) => {
  const tools = (req.tools ?? []).map((t) => t.function?.name);
  if (!tools.includes("StructuredOutput")) return { content: "ok" }; // titles and other side requests
  const back = req.messages.filter((m) => m.role === "tool").map((m) => text(m.content));
  console.log("turn", back.length, tools.join(","), JSON.stringify(back.at(-1) ?? "").slice(0, 300));
  return back.length ? play(back[0], back.slice(1), tools) : call(["Read", { file_path: facts }]);
} });
await mock.start();
console.log("listening", mock.url);
