// Checks one Matcha program with the reference checker, then runs it with the interpreter on every path.
// Usage: node check-matcha.mts <file.mt>
// It runs the interpreter once for each string of `?` choices of length `choiceCount`, so it covers every path
// that reaches at most that many `?` conditions. Missing choices are false, as in `npm run check`.
import { readFileSync } from "node:fs";
import { checkProgram } from "../../reference-checker/src/checker.ts";
import { interpret } from "../../reference-checker/src/interpreter.ts";
import { arenaLibrary } from "../../reference-checker/src/library.ts";
import { parseProgram } from "../../reference-checker/src/parser.ts";

const choiceCount = 10;

// The test programs were written when `Arena` was built in, with `create(arena, value)`. Now it is a library type.
const declareArena = (source: string): string =>
    /\bArena\(\)/.test(source) ? [source.replaceAll("Arena()", "Arena { used = 0 }").replace(/\b(create|createMutable)\((?=[a-z])/g, "$1(*"), ...arenaLibrary].join("\n") : source;

const path = process.argv[2];
if (!path) {
    console.error("usage: check-matcha.sh <file.mt>");
    process.exit(2);
}

let program;
try {
    program = parseProgram(declareArena(readFileSync(path, "utf8")));
} catch (error) {
    console.log(`checker: rejected by the parser: ${(error as Error).message}`);
    process.exit(1);
}

const verdict = checkProgram(program);
console.log(verdict.accepted ? "checker: accepted" : `checker: rejected by ${verdict.law} at line ${verdict.line}: ${verdict.message}`);

// One line per distinct violation, with the first choice string that shows it.
const firstChoicesByViolation = new Map<string, string>();
for (let pattern = 0; pattern < 2 ** choiceCount; pattern++) {
    const choiceText = [...Array(choiceCount).keys()].map((index) => ((pattern >> index) & 1 ? "t" : "f")).join("");
    const choices = [...choiceText].map((character) => character === "t");
    let violations;
    try {
        violations = interpret(program, choices).violations;
    } catch (error) {
        violations = [{ kind: "crash", line: 0, message: (error as Error).message }];
    }
    for (const violation of violations) {
        const key = `${violation.kind} at line ${violation.line}: ${violation.message.replace(/^line \d+: /, "")}`;
        if (!firstChoicesByViolation.has(key)) {
            firstChoicesByViolation.set(key, choiceText.replace(/f+$/, "") || "(all false)");
        }
    }
}
if (firstChoicesByViolation.size === 0) {
    console.log(`interpreter: no violation on any path (${2 ** choiceCount} runs, up to ${choiceCount} '?' choices each)`);
} else {
    for (const [key, choiceText] of firstChoicesByViolation) {
        console.log(`interpreter: ${key} (choices: ${choiceText})`);
    }
}

// The final values of top-level integer names, on the path where every `?` is false.
let finalValues = new Map<string, number>();
try {
    finalValues = interpret(program, []).finalValues;
} catch {
    // The loop above already reported the crash.
}
if (finalValues.size > 0) {
    console.log(`final values when every '?' is false: ${[...finalValues].map(([name, value]) => `${name} = ${value}`).join(", ")}`);
}

const accepted = verdict.accepted && firstChoicesByViolation.size === 0;
process.exit(accepted ? 0 : 1);
