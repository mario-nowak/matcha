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

    it("uses no recursive types when sampling random programs and slices is 15", () => {
        fc.assert(
            fc.property(createProgramArbitrary({ arenas: true, slices: 15 }), ({ source }) => {
                expect(source).not.toMatch(/\bNode\b|\bFork\b|\bLink\.|\bRefTree\b/);
            }),
            { numRuns: 500 },
        );
    });

    it("uses chains, walks and owned trees when sampling random programs", () => {
        const sources = fc.sample(createProgramArbitrary({ arenas: true, slices: 16 }), { numRuns: 1000, seed: 1 }).map(({ source }) => source);
        const patterns = [
            // A chain in an arena, built from the end to the head.
            /= create\((v\d+), Node \{ value = \d, next = Link\.End\(\d\) \}\);\n\s*(?:var|val) v\d+ = create(?:Mutable)?\(\1, Node \{ value = \d, next = Link\.Next\(v\d+\) \}\);/,
            // A chain in local names.
            /var (v\d+) = Node \{ value = \d, next = Link\.End\(\d\) \};\n\s*var v\d+ = Node \{ value = \d, next = Link\.Next\(\*\1\) \};/,
            // A walk with `while ?` and `match`.
            /var (v\d+) = \*v\d+(?:\.\*)?;\n(?:\s*var v\d+ = 0;\n)?\s*while \? \{\n(?:[^\n]*\n)?\s*match \1\.\*\.next \{\n\s*End\(v\d+\) => \{\n\s*\}\n\s*Next\((v\d+)\) => \{\n\s*\1 = \2\.\*;/,
            // A write to a node, then a read through a reference to a node that was taken before.
            /val (v\d+) = \*v\d+(?:\.\*)?;\n\s*v\d+(?:\.\*)?\.value = \d;\n\s*val v\d+ = \1\.\*\.value;/,
            // A read of a node after its arena was freed.
            /create\((v\d+), Node[\s\S]*?\n\s*free\(\1\);\n\s*val v\d+ = v\d+\.\*\.value;/,
            // `last` and a function that walks a chain.
            /= n0\(/,
            /= n3\(/,
            // A new value for a tree while a subtree reference is still used.
            /val (v\d+) = t1\(\*(v\d+)\);\n\s*(?:\2 = Tree\.|val v\d+ = replace\(&\2, Tree\.)[^\n]*\n\s*val v\d+ = t0\(\1\);/,
            // A write through `match &` into a tree.
            /match &v\d+ \{\n\s*Leaf\((v\d+)\) => \{\n\s*\1\.\* = \d;/,
            // A tree freed in explicit mode while a subtree reference exists.
            /val v\d+ = t1\(\*(v\d+)\);\n\s*free\(\1\);/,
            // Generic calls with a recursive type as `T`.
            /= g3\(\*v\d+\);/,
            /= g2\(\*v\d+, \*v\d+\);\n\s*val v\d+ = t0\(/,
            // A generated function that takes a chain.
            /^item f\d+\([^\n]*: [*&]Node\b/m,
        ];

        for (const pattern of patterns) {
            expect(sources.some((source) => pattern.test(source))).toBe(true);
        }
    });

    it("uses owned trees with references in their leaves when sampling random programs", () => {
        const sources = fc.sample(createProgramArbitrary({ arenas: true, slices: 16 }), { numRuns: 1000, seed: 1 }).map(({ source }) => source);
        const patterns = [
            // A tree whose leaves point at points.
            /= RefTree\.Branch\(Box\(RefFork \{ left = RefTree\.(?:Spot\(\*v\d+(?:\.\*)?\)|Branch)/,
            // A leaf that points at a cell of an arena.
            /val (v\d+) = createMutable\(v\d+, Point [^\n]*\n[\s\S]*?RefTree\.Spot\(\*\1\.\*\)/,
            // A store into a subtree of the first fork, then a write to a target, then a read of a leaf.
            /Branch\((v\d+)\) => \{\n\s*\1\.\*\.\*\.(?:left|right) = RefTree\.[^\n]*\n\s*v\d+(?:\.\*)?\.x = \d;\n\s*match \1\.\*\.\*\./,
            // A store one fork deeper, through a second `match &`.
            /Branch\((v\d+)\) => \{\n\s*match &v\d+\.\*\.\*\.(?:left|right) \{\n\s*Spot\(v\d+\) => \{\n\s*\}\n\s*Branch\((v\d+)\) => \{\n\s*(?:\2\.\*\.\*\.(?:left|right) = |val v\d+ = replace\(&\2\.\*\.\*\.)/,
            // `replace` of a subtree in explicit mode.
            /val (v\d+) = replace\(&v\d+\.\*\.\*\.(?:left|right), RefTree\.[^\n]*\n\s*free\(\1\);/,
            // A reference read out of the tree into a `var`, then a write to a target, then a use of the reference.
            /(v\d+) = v\d+\.\*;\n(?:\s*(?:\}|Branch\(v\d+\) => \{)\n)+\s*v\d+(?:\.\*)?\.x = \d;\n\s*val v\d+ = \1\.\*\.x;/,
        ];

        for (const pattern of patterns) {
            expect(sources.some((source) => pattern.test(source))).toBe(true);
        }
    });

    it("uses no arena when sampling random programs and arenas are off", () => {
        fc.assert(
            fc.property(createProgramArbitrary({ arenas: false, slices: 16 }), ({ source }) => {
                expect(source).not.toMatch(/Arena|create\(|createMutable\(/);
            }),
            { numRuns: 500 },
        );
    });
});
