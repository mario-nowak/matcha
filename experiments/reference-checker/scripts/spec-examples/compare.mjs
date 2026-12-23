import { readFileSync } from "node:fs";
const dir = process.argv[2];
const manifest = JSON.parse(readFileSync(`${dir}/manifest.json`, "utf8"));
const results = readFileSync(`${dir}/results.txt`, "utf8").split(/^== /m).filter(Boolean);
let failures = 0;
for (const [index, entry] of manifest.entries()) {
    const chunk = results[index];
    const verdict = chunk.split("\n").find((line) => line.startsWith("checker:")) ?? "checker: (crash) " + chunk;
    const extra = chunk.split("\n").filter((line) => line.startsWith("interpreter:") || line.startsWith("=>")).join(" | ");
    let ok;
    if (entry.expected.accepted) {
        ok = verdict === "checker: accepted";
    } else {
        const m = verdict.match(/^checker: rejected by (\S+)[a-z ]* at line (\d+): (.*)$/);
        ok = m !== null && Number(m[2]) === entry.expected.line && (entry.expected.typeRule ? m[1] === "types" && (entry.expected.checker === "type" || m[3].startsWith(entry.expected.checker + ":")) : m[1] === entry.expected.checker);
    }
    if (!ok) failures += 1;
    console.log(`${ok ? "ok  " : "FAIL"} ${entry.name} ${entry.first}\n      ${verdict}${extra ? "\n      " + extra : ""}`);
}
console.log(`${manifest.length - failures} of ${manifest.length} match`);
