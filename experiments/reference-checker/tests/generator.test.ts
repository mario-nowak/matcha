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

    it("uses no field result calls and no closures over places when sampling random programs and slices is 13", () => {
        fc.assert(
            fc.property(createProgramArbitrary({ arenas: true, slices: 13 }), ({ source }) => {
                expect(source).not.toMatch(/\bitem p\d\(|=> \{ (v\d+(?:\.[\w*]+)*) = \1 \+ /);
            }),
            { numRuns: 500 },
        );
    });

    it("uses no closures over places when sampling random programs and slices is 14", () => {
        fc.assert(
            fc.property(createProgramArbitrary({ arenas: true, slices: 14 }), ({ source }) => {
                expect(source).not.toMatch(/=> \{ (v\d+(?:\.[\w*]+)*) = \1 \+ /);
            }),
            { numRuns: 500 },
        );
    });

    it("uses field result calls and closures over places when sampling random programs", () => {
        const sources = fc.sample(createProgramArbitrary({ arenas: true, slices: 15 }), { numRuns: 1000, seed: 1 }).map(({ source }) => source);
        const patterns = [
            // A reborrow argument, then a write to another field of the same value, then a use of the result.
            /val (v\d+) = p0\(&(v\d+)\.\*\);\n\s*\2\.\*\.y = \d;\n\s*(?:val v\d+ = )?\1\.\*/,
            // A direct argument.
            /= p\d\(&v\d+[,)]/,
            // A new target for the reference that the argument went through.
            /= p\d\(&(v\d+)\.\*[,)][\s\S]*?\n\s*\1 = &v\d+;/,
            // A closure that writes through a captured `val` write reference.
            /val (v\d+) = &v\d+;\n\s*var v\d+ = \(v\d+: int\) => \{ \1\.\* = \1\.\* \+ v\d+; \};/,
            // Closures over different fields of one structure.
            /=> \{ (v\d+)\.x = \1\.x \+ [^\n]*\n\s*var v\d+ = \(\w*:? ?\w*\) => \{ \1\.y = \1\.y \+ /,
            // A closure that reads a field while another one writes a different field.
            /=> \{ (v\d+)\.x = \1\.x \+ [^\n]*\n\s*val v\d+ = \(\) => \1\.y;/,
            // A closure over a path, a new value for the root name, then a later call.
            /var (v\d+) = &v\d+;\n\s*var (v\d+) = \(\w*:? ?\w*\) => \{ \1\.\*[.\w]* = [^\n]*\n(?:[^\n]*\n)*?\s*\1 = &v\d+;\n\s*\2\(\d?\);/,
        ];

        for (const pattern of patterns) {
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
