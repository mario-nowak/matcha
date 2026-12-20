// Checks one program with the checker and runs it with the interpreter.
// Usage: npm run check -- <file.mt> [choices], where choices is a string such as "tft" for the `?` conditions.
import { readFileSync } from "node:fs";
import { checkProgram } from "../src/checker.ts";
import { interpret } from "../src/interpreter.ts";
import { parseProgram } from "../src/parser.ts";

const [path, choiceText = ""] = process.argv.slice(2);
if (!path) {
    console.error("usage: npm run check -- <file.mt> [choices such as tft]");
    process.exit(2);
}
const program = parseProgram(readFileSync(path, "utf8"));
const choices = [...choiceText].map((character) => character === "t");
const verdict = checkProgram(program);
console.log(verdict.accepted ? "checker: accepted" : `checker: rejected by ${verdict.rule} at line ${verdict.line}: ${verdict.message}`);
const violations = interpret(program, choices).violations;
console.log(violations.length === 0 ? "interpreter: no violation" : violations.map((violation) => `interpreter: ${violation.kind} at line ${violation.line}: ${violation.message}`).join("\n"));
if (verdict.accepted && violations.length > 0) {
    console.log("=> a hole: the checker accepts a program that breaks at run time");
    process.exit(1);
}
