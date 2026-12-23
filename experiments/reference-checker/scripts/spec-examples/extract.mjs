// Extracts every ```matcha block whose first line is a verdict comment, writes it to a file, and prints a manifest.
import { readFileSync, writeFileSync, mkdirSync, rmSync } from "node:fs";
import { arenaLibrary } from "../../src/library.ts";
const [spec, outDir] = process.argv.slice(2);
const text = readFileSync(spec, "utf8");
rmSync(outDir, { recursive: true, force: true });
mkdirSync(outDir, { recursive: true });
const blocks = [...text.matchAll(/```matcha\n([\s\S]*?)```/g)].map((m) => m[1]);
const manifest = [];
let count = 0;
for (const block of blocks) {
    const first = block.split("\n")[0];
    let expected;
    let m;
    if (/^\/\/ Accepted\./.test(first)) {
        expected = { accepted: true };
    } else if ((m = first.match(/^\/\/ Rejected on line (\d+): (\S+) \(checker (type )?([RL]\d+|type)\)\./))) {
        expected = { accepted: false, line: Number(m[1]), rule: m[2], typeRule: Boolean(m[3]) || m[4] === "type", checker: m[4] };
    } else {
        continue;
    }
    count += 1;
    const name = String(count).padStart(3, "0") + ".mt";
    writeFileSync(`${outDir}/${name}`, /\bArena\b/.test(block) ? `${block}${arenaLibrary.join("\n")}\n` : block);
    manifest.push({ name, first, expected });
}
writeFileSync(`${outDir}/manifest.json`, JSON.stringify(manifest, null, 2));
console.log(`${count} checked blocks of ${blocks.length}`);
