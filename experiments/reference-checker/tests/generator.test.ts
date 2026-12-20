import { describe, expect, it } from "vitest";
import fc from "fast-check";
import { checkTypes } from "../src/types.ts";
import { formatProgram } from "../src/printer.ts";
import { createProgramArbitrary, programArbitrary } from "../src/generator.ts";

describe("generator", () => {
    it("produces only well-typed programs when sampling random programs", () => {
        fc.assert(
            fc.property(programArbitrary, ({ program, source }) => {
                const result = checkTypes(program);
                if (!result.ok) {
                    throw new Error(`ill-typed program at line ${result.line}: ${result.message}\n${source}`);
                }
            }),
            { numRuns: 2000 },
        );

        expect(true).toBe(true);
    });

    it("prints the parsed program back to its source when sampling random programs", () => {
        fc.assert(
            fc.property(programArbitrary, ({ program, source }) => {
                expect(formatProgram(program)).toBe(source);
            }),
            { numRuns: 500 },
        );
    });

    it("uses no syntax of slices 11 to 13 when sampling random programs and slices is 10", () => {
        fc.assert(
            fc.property(createProgramArbitrary({ arenas: true, slices: 10 }), ({ source }) => {
                expect(source).not.toMatch(/\bfail;|\btry |errdefer|\bunion\b|\bmatch |\bitem r\d\(| ! = \{/);
            }),
            { numRuns: 500 },
        );
    });

    it("uses early exits, unions and recursion when sampling random programs", () => {
        const sources = fc.sample(createProgramArbitrary({ arenas: true, slices: 13 }), { numRuns: 1000, seed: 1 }).map(({ source }) => source);

        for (const pattern of [/\bfail;/, /\btry /, /errdefer/, /\n\s+return [^\n]*;\n\s+\}/, /\bmatch &/, /\bmatch v/, /= (try )?r\d\(/, /item (f\d+)\(.*\n(?:(?!^\};)[\s\S])*?[ (]\1\(/m]) {
            expect(sources.some((source) => pattern.test(source))).toBe(true);
        }
    });

    it("uses no arena when sampling random programs and arenas are off", () => {
        fc.assert(
            fc.property(createProgramArbitrary({ arenas: false }), ({ source }) => {
                expect(source).not.toMatch(/Arena|create\(|createMutable\(/);
            }),
            { numRuns: 500 },
        );
    });
});
