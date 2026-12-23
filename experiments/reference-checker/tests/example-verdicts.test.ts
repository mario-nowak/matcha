import { readdirSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { interpret } from "../src/interpreter.ts";
import { checkProgram } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

// Hand-made programs in `examples/verdicts`. The first line says what the checker must answer, and why.
// "Strict" marks a program that is safe, but that the checker rejects.
const folder = new URL("../examples/verdicts/", import.meta.url).pathname;

// Runs the program with every combination of the first choices.
function breaksInSomeRun(source: string): boolean {
    const program = parseProgram(source);

    return Array.from({ length: 64 }, (_, run) => [1, 2, 4, 8, 16, 32].map((bit) => (run & bit) > 0)).some((choices) => interpret(program, choices).violations.length > 0);
}

describe("example verdicts", () => {
    it.each(readdirSync(folder).filter((file) => file.endsWith(".mt")))("gives the expected verdict for %s", (file) => {
        const source = readFileSync(`${folder}${file}`, "utf8");
        const isExpected = source.startsWith("// Accepted");

        const verdict = checkProgram(parseProgram(source));

        expect(verdict.accepted, JSON.stringify(verdict)).toBe(isExpected);
        // A typing mistake in an example would hide what it shows.
        expect(verdict).not.toMatchObject({ law: "types" });
        expect(breaksInSomeRun(source)).toBe(source.startsWith("// Rejected"));
    });
});
