// Plants bugs in copies of the checker, and shows whether the attack and the examples in `examples/verdicts` find them.
// A bug that nothing finds means that the attack is too weak at that spot. Usage: node scripts/plant-bugs.mjs [seconds] [name part]
import { spawn } from "node:child_process";
import { cpSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseProgram } from "../src/parser.ts";

const project = new URL("..", import.meta.url).pathname;
const [seconds = "40", namePart = ""] = process.argv.slice(2);
// Name, file, text, replacement.
const bugs = [
    ["stores of a call replace the old reference", "checker", "paths, names, false);", "paths, names, true);"],
    ["call: only the first place of a result counts", "checker", "...sources.map((source) =>", "...sources.slice(0, 1).map((source) =>"],
    ["arguments are not in use until the call", "checker", "return operation.arguments;", "return [];"],
    ["call: the caller does not use its references later", "checker", "[operation.result]), callerRoot];", "[operation.result])];"],
    ["foreign references are not reported", "checker", "if (foreign) {", "if (foreign && line < 0) {"],
    ["other ways to a result are not reported", "checker", "if (lock.step !== entryStep && canWriteThrough(lock.place, paths)) {", "if (line < 0) {"],
    ["a fold follows one reference only", "checker", "                pending.push(target);\n                routes", "                routes"],
    ["a fold gives no folded names", "checker", "                routes.push({ reference, rest: [step, ...rest] });\n", ""],
    ["a fold gives no direct names", "checker", "                    routes.push({ reference, rest: [...inner, ...rest] });\n", ""],
    ["a folded lock touches nothing else", "paths", "placeRest.length > 0 && !isFold(lockedRest[0] as string) && !isFold(placeRest[0] as string)", "placeRest.length > 0"],
    ["a fold counts as one place", "paths", " || isCellStep(step) || isFold(step))", " || isCellStep(step))"],
    ["an element counts as one place", "paths", '=> step === "_" || step === "[_]" || step === "?"', '=> step === "?"'],
    ["references behind a used one are not in use", "checker", "                pending.push(...reference.targets);\n                addAll(active", "                addAll(active"],
    ["closure: a result does not point into the closure", "operations", 'sources: [reached, ...(closureType.owns ? [[closure, "*", "^own"]] : [])],', "sources: [reached],"],
    ["closure: a place does not cover owned values", "paths", '            ...listInnerPlaces(type, (inner) => inner.kind === "function" && inner.owns).map(({ path }) => [...path, "^own"]),\n', ""],
    ["closure: a call is only a read", "operations", 'const access: Access = closureType.writes || (nameType.kind === "reference" && nameType.access === "write") ? "write" : "read";', 'const access: Access = "read";'],
    ["closure: a copy gets weaker locks", "checker", 'if (rest.length === 0 && path.at(-1) === "?") {', "if (rest.length < 0) {"],
    ["closure: a result can come from anywhere", "checker", "fromCaptures.has(holder) && capturedPlaces.some((place) => isInside(target, place))", "fromCaptures.has(holder)"],
    ["closure: moved references are forgotten", "checker", "const held = operation.parts.flatMap(", 'const held = operation.parts.filter((part) => paths.getPathType([part]).kind === "reference").slice(0, 1).flatMap('],
    ["closure: names behind a closure are lost", "checker", ".filter((held) => paths.hasPath(paths.getPathType(held.place), rest))", '.filter((held) => rest[0] !== "~*int" && paths.hasPath(paths.getPathType(held.place), rest))'],
    ["generic: `T` holds nothing in the body", "paths", 'export const isOpaque = (type: Type): boolean => type.kind === "function" || type.kind === "parameter";', 'export const isOpaque = (type: Type): boolean => type.kind === "function";'],
    ["generic: only the first reference of a value is stored", "operations", "return paths.listInnerReferences(getActualType(declaredType)).map((inner) => {", "return paths.listInnerReferences(getActualType(declaredType)).slice(0, 1).map((inner) => {"],
    ["free: names can end without a release", "checker", "if (forgotten !== undefined) {", "if (forgotten !== undefined && line < 0) {"],
    ["free: half-finished values are not looked at", "operations", "const failure = addStep({ kind: \"end\", names: lost }, line,", "const failure = addStep({ kind: \"end\", names: lost.slice(0, 0) }, line,"],
    ["free: an assignment may drop an owner", "checker", 'if (operation.kind === "store" && operation.mode === "assign") {', 'if (operation.kind === "store" && operation.mode === "assign" && line < 0) {'],
    ["free: an errdefer counts on every exit", "operations", 'deferred.filter((statement) => kind === "error" || !statement.onError)', "deferred"],
    ["free: a defer counts only at the normal end", "operations", 'deferred.filter((statement) => kind === "error" || !statement.onError)', 'deferred.filter((statement) => kind === "normal" && !statement.onError)'],
    ["free: an exit forgets the hidden list of a loop", "operations", "[...frames, { names: [hidden], deferred: [] }], [statement.binding]);", "frames, [statement.binding]);"],
    ["free: an exit leaves only the inner block", "operations", "frames.reduce((next, frame) => buildBlockEnd(kind, frame, line, next),", "frames.slice(-1).reduce((next, frame) => buildBlockEnd(kind, frame, line, next),"],
    ["free: a released value can still be used", "checker", "state.moved.add(operation.place[0] as string);", "state.moved.delete(operation.place[0] as string);"],
    ["new: a write to the owner leaves its hidden places alone", "checker", '(canOnlyRead && (lock.access === "read" || isHiddenPlace))', '(isHiddenPlace || (canOnlyRead && lock.access === "read"))'],
    ["new: all places of one call are one place", "paths", ' || step === "^own" || isCellStep(step) ||', ' || step === "^own" ||'],
    ["new: a new place forgets its references", "checker", "writeReferences(state, resolvePath(state, place, paths).cells, value, paths);", ""],
    ["reader: every reference on the way counts as a read reference", "checker", 'isPointer(type) && getAccess(type) === "read";', "isPointer(type);"],
    ["reader: a fold with one read reference is enough", "checker", ".every((reached) => !isPointer(reached) || isReader(reached))", ".some(isReader)"],
    ["call: an overwritten reference takes the places behind it along", "checker", "if (isInside(key, cell) && !leavesValue(parsePath(key.slice(cell.length + 1)))) {", "if (isInside(key, cell)) {"],
    ["call: a field named `own` counts as a value in a closure", "checker", 'cell.replace(/\\.\\^own$/, "")', 'cell.replace(/\\.\\^?own$/, "")'],
    ["call: a place also covers the places above it", "checker", "return isInside(target, place) && !leavesValue(parsePath(target.slice(place.length + 1)));", "return target === place || isInside(place, target);"],
    ["name: a reference does not trade places with itself further on", "operations", "createReferences(type, signature.listTargets(reference), toArgument(path)", "createReferences(type, signature.listTargets(reference).filter((target) => target.reference !== reference), toArgument(path)"],
    ["name: a moved reference keeps its whole target", "operations", ".map((part) => ({ holder, part }));", ".filter((part) => part.length === 0).map((part) => ({ holder, part }));"],
    ["name: a moved reference has no names", "checker", "locks: new Set(locks) };\n}\n\n// The reference that a call makes", "locks: new Set() };\n}\n\n// The reference that a call makes"],
    ["name: the caller forgets the other arguments with the name", "operations", "createReferences(type, signature.listTargets(reference), toArgument(path)", "createReferences(type, signature.listTargets(reference).filter((target) => target.reference?.parameter === reference.parameter), toArgument(path)"],
    ["name: the caller hears nothing about references behind others", "operations", "            .filter(({ isChangeable }) => isChangeable)\n            .flatMap(", "            .filter(({ isChangeable, path }) => isChangeable && !leavesValue(path.slice(2)))\n            .flatMap("],
    ["name: a function may make a second way to a writer", "checker", "return !isIn(paths.toCell(lock.place), handedOver ?? promised);", "return !isIn(paths.toCell(lock.place), promised);"],
    ["name: the caller thinks that unnamed references of one structure stay", "operations", "createReferences(type, signature.listTargets(reference), toArgument(path)", "createReferences(type, signature.listTargets(reference).filter((target) => target.reference === reference || ![...reference.names].some((name) => name.includes('#'))), toArgument(path)"],
    ["name: the caller thinks that value parameters change nothing", "operations", "            .filter(({ isChangeable }) => isChangeable)\n            .flatMap(", "            .filter(({ isChangeable, path }) => isChangeable && path[1] === '*')\n            .flatMap("],
    ["new: nobody asks what a function stored in new places", "operations", "stores: [...inArguments, ...inNewPlaces],", "stores: inArguments,"],
    ["new: a function may store anything in new places", "checker", "                    checkHolder(holder, new Set(places),", "                    if (line < 0) checkHolder(holder, new Set(places),"],
    ["generic: a value that is handed on loses its references", "operations", "...handedOn.map(({ path }) => (", "...handedOn.slice(0, 0).map(({ path }) => ("],
    ["generic: only the first `T` hands on a value", "operations", "...handedOn.map(({ path }) => (", "...handedOn.slice(0, 1).map(({ path }) => ("],
    ["generic: every reference comes from the first position", "operations", "holder: toArgument([...path.slice(0, -1), ...inner.path]), part: []", "holder: toArgument([...path.slice(0, -1), ...(paths.listInnerReferences(getActualType(declaredType))[0]?.path ?? [])]), part: []"],
    ["closure: a call does not mix folded places", "checker", "...stores, ...mixedByClosures]", "...stores]"],
].filter(([name]) => name.includes(namePart));

const folder = mkdtempSync(join(tmpdir(), "planted-"));
const examples = readdirSync(join(project, "examples/verdicts")).filter((file) => file.endsWith(".mt"));
const run = async ([name, file, text, replacement], index) => {
    const sources = join(folder, String(index), "src");
    cpSync(join(project, "src"), sources, { recursive: true });
    const path = join(sources, `${file}.ts`);
    const original = readFileSync(path, "utf8");
    if (original.split(text).length !== 2) {
        return `${name}: the text to replace does not occur exactly once`;
    }
    writeFileSync(path, original.replace(text, () => replacement));
    const { checkProgram } = await import(`${sources}/checker.ts`);
    const wrong = examples.filter((example) => {
        const source = readFileSync(join(project, "examples/verdicts", example), "utf8");
        try {
            return source.startsWith("// Rejected") && checkProgram(parseProgram(source)).accepted;
        } catch {
            // A crash shows the bug too.
            return true;
        }
    });
    const output = await new Promise((resolve) => {
        const child = spawn(process.execPath, [join(project, "scripts/hunt.mjs"), "7", seconds, sources]);
        let collected = "";
        child.stdout.on("data", (data) => (collected += data));
        child.stderr.on("data", (data) => (collected += data));
        child.on("close", () => resolve(collected.split("\n").find((line) => /hole|Error/.test(line)) ?? "no output"));
    });

    return `${name}\n    attack: ${output}\n    examples: ${wrong.join(", ") || "-"}`;
};
for (let start = 0; start < bugs.length; start += 10) {
    (await Promise.all(bugs.slice(start, start + 10).map((bug, index) => run(bug, start + index)))).forEach((line) => console.log(line));
}
rmSync(folder, { recursive: true });
