// Plants bugs in copies of the model checker, and shows whether the attack and the examples in `examples/model` find them.
// A bug that nothing finds means that the attack is too weak at that spot. Usage: node scripts/model/plant-bugs.mjs [seconds] [name part]
import { spawn } from "node:child_process";
import { cpSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseProgram } from "../../src/parser.ts";

const project = new URL("../..", import.meta.url).pathname;
const [seconds = "40", namePart = ""] = process.argv.slice(2);
// Name, file, text, replacement.
const bugs = [
    ["stores of a call replace the old reference", "checker", "paths, names, false);", "paths, names, true);"],
    ["only the first arrow counts", "checker", "mergeReferences(sources.map(", "mergeReferences(sources.slice(0, 1).map("],
    ["arguments are not in use until the call", "checker", "return operation.arguments;", "return [];"],
    ["the caller does not use its references later", "checker", "return [operation.result, callerRoot];", "return [operation.result];"],
    ["foreign references are not reported", "checker", "if (foreign) {", "if (foreign && line < 0) {"],
    ["other ways to a result are not reported", "checker", "if (lock.step !== entryStep && canWriteThrough(lock.place, paths)) {", "if (line < 0) {"],
    ["folded places are not mixed by a call", "checker", "[...results, ...stores, ...mixed]", "[...results, ...stores]"],
    ["a fold follows one reference only", "checker", "                pending.push(target);\n                routes", "                routes"],
    ["a fold gives no folded names", "checker", "                routes.push({ reference, rest: [step, ...rest] });\n", ""],
    ["a fold gives no direct names", "checker", "                    routes.push({ reference, rest: [...inner, ...rest] });\n", ""],
    ["arrows are not folded", "operations", 'const fold = (path: Path): Path => paths.foldSteps(parameter.type, path, "place");\n    const reached', 'const fold = (path: Path): Path => (path.length > 6 ? paths.foldSteps(parameter.type, path, "place") : path);\n    const reached'],
    ["a folded lock touches nothing else", "paths", "placeRest.length > 0 && !isFold(lockedRest[0] as string) && !isFold(placeRest[0] as string)", "placeRest.length > 0"],
    ["a fold counts as one place", "paths", ' || step === "[_]" || isFold(step))', ' || step === "[_]")'],
    ["an element counts as one place", "paths", 'step === "_" || step === "[_]" || isFold(step)', "isFold(step)"],
    ["references behind a used one are not in use", "checker", "                pending.push(...reference.targets);\n                addAll(active", "                addAll(active"],
].filter(([name]) => name.includes(namePart));

const folder = mkdtempSync(join(tmpdir(), "planted-"));
const examples = readdirSync(join(project, "examples/model")).filter((file) => file.endsWith(".mt"));
const run = async ([name, file, text, replacement], index) => {
    const sources = join(folder, String(index), "src");
    cpSync(join(project, "src"), sources, { recursive: true });
    const path = join(sources, "model", `${file}.ts`);
    const original = readFileSync(path, "utf8");
    if (original.split(text).length !== 2) {
        return `${name}: the text to replace does not occur exactly once`;
    }
    writeFileSync(path, original.replace(text, () => replacement));
    const { checkProgram } = await import(`${sources}/model/checker.ts`);
    const wrong = examples.filter((example) => {
        const source = readFileSync(join(project, "examples/model", example), "utf8");

        return source.startsWith("// Rejected") && checkProgram(parseProgram(source)).accepted;
    });
    const output = await new Promise((resolve) => {
        const child = spawn(process.execPath, [join(project, "scripts/model/hunt.mjs"), "7", seconds, sources]);
        let collected = "";
        child.stdout.on("data", (data) => (collected += data));
        child.stderr.on("data", (data) => (collected += data));
        child.on("close", () => resolve(collected.split("\n")[0]));
    });

    return `${name}\n    attack: ${output}\n    examples: ${wrong.join(", ") || "-"}`;
};
for (let start = 0; start < bugs.length; start += 10) {
    (await Promise.all(bugs.slice(start, start + 10).map((bug, index) => run(bug, start + index)))).forEach((line) => console.log(line));
}
rmSync(folder, { recursive: true });
