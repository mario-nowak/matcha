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
            /= create\(\*(v\d+), Node \{ value = \d, next = Link\.End\(\d\) \}\);\n\s*(?:var|val) v\d+ = create(?:Mutable)?\(\*\1, Node \{ value = \d, next = Link\.Next\(v\d+\) \}\);/,
            // A chain in local names.
            /var (v\d+) = Node \{ value = \d, next = Link\.End\(\d\) \};\n\s*var v\d+ = Node \{ value = \d, next = Link\.Next\(\*\1\) \};/,
            // A walk with `while ?` and `match`.
            /var (v\d+) = \*v\d+(?:\.\*)?;\n(?:\s*var v\d+ = 0;\n)?\s*while \? \{\n(?:[^\n]*\n)?\s*match \1\.\*\.next \{\n\s*End\(v\d+\) => \{\n\s*\}\n\s*Next\((v\d+)\) => \{\n\s*\1 = \2\.\*;/,
            // A write to a node, then a read through a reference to a node that was taken before.
            /val (v\d+) = \*v\d+(?:\.\*)?;\n\s*v\d+(?:\.\*)?\.value = \d;\n\s*val v\d+ = \1\.\*\.value;/,
            // A read of a node after its arena was freed.
            /create\(\*(v\d+), Node[\s\S]*?\n\s*free\(\1\);\n\s*val v\d+ = v\d+\.\*\.value;/,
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
            /val (v\d+) = createMutable\(\*v\d+, Point [^\n]*\n[\s\S]*?RefTree\.Spot\(\*\1\.\*\)/,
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

    it("uses list element results, write references in by-value parameters and closures passed to generic functions when sampling random programs and slices is 8", () => {
        const sources = fc.sample(createProgramArbitrary({ arenas: true, slices: 8 }), { numRuns: 2000, seed: 1 }).map(({ source }) => source);
        const patterns = [
            // A reference copied out of a list element result, a write to its target, then a use of the copy.
            /val (v\d+) = e[02]\(\*v\d+\);\n\s*val (v\d+) = \1\.\*;\n(?:\s*free\(v\d+\);\n)?\s*v\d+ = \d;\n\s*val v\d+ = \2\.\*;/,
            // A list of references in a field of a structure.
            /= Bag \{ values = List\(\*v\d+(?:, \*v\d+)?\) \};\n\s*val v\d+ = e[23]\(/,
            // A store through a write result, a write to the new target, then a read of the element.
            /val (v\d+) = e[13]\(&v\d+\);\n\s*\1\.\* = \*(v\d+);\n\s*\2 = \d;\n\s*val (v\d+) = items\(v\d+(?:\.values)?\);\n\s*val v\d+ = \3\[0\]\.\*;/,
            // A copy of the result passed on to a function after a write to the target.
            /val (v\d+) = e0\(\*v\d+\);\n\s*val (v\d+) = \1;\n\s*v\d+ = \d;\n\s*val v\d+ = e4\(\2\);/,
            // A callee that stores a reference to its local through a by-value parameter.
            /\bw[048]\(\^v\d+\);/,
            // A callee that stores another parameter through a by-value parameter, then a write to its target and a read.
            /\bw[159]\(\^v\d+, \*(v\d+)\);\n\s*\1 = \d;\n\s*val v\d+ = v\d+\.\*;/,
            // A closure with a by-value parameter that stores a reference to its local.
            /= \((v\d+): Hook\) => \{ val (v\d+) = 5; \1\.handle\.\* = \*\2; \};/,
            /= \((v\d+): Box<&\*int>(?:, v\d+: \*int)?\) => \{ [^\n]*free\(\1\); \};/,
            // A writing closure passed with `&` to a generic function, next to a reference to what it writes.
            /var (v\d+) = \((v\d+): int\) => \{ (v\d+) = \2 \+ \3; \};\n\s*(?:val v\d+ = )?c[12]\(&\1, \*\3\);/,
            // A reading closure passed with `*` to a generic function.
            /var (v\d+) = \((v\d+): int\) => \{ val v\d+ = \2 \+ v\d+; \};\n\s*c0\(\*\1, /,
            // A write reference passed through a generic function with `^`.
            /val (v\d+) = &(v\d+);\n\s*val v\d+ = c3\(\^\1\);/,
            // A reading closure passed through a plain function with `^`, a write to what it captured, then a call (R56).
            /val (v\d+) = \((v\d+): int\) => \2 \+ (v\d+);\n\s*val (v\d+) = c4\(\^\1\);\n(?:\s*defer free\(\4\);\n)?\s*\3 = \d;\n\s*val v\d+ = \4\(\d\);/,
            // A writing closure passed through a generic function with `^`, then a call of the closure that came back (R56).
            /val (v\d+) = \((v\d+): int\) => \{ (v\d+) = \2 \+ \3; \};\n\s*var (v\d+) = c3\(\^\1\);\n\s*\4\(\d\);/,
        ];

        for (const pattern of patterns) {
            expect(sources.some((source) => pattern.test(source))).toBe(true);
        }
    });

    it("uses borrows through a holder followed by another access through the holder when sampling random programs", () => {
        const sources = fc.sample(createProgramArbitrary({ arenas: true, slices: 16 }), { numRuns: 2000, seed: 1 }).map(({ source }) => source);
        const patterns = [
            // A write borrow of a field through a holder, then a write to another field through the holder.
            /val (v\d+) = &v\d+;\n\s*val v\d+ = &\1\.\*\.(x|y);\n\s*\1\.\*\.(?!\2)[xy] = \d;/,
            // A borrow of a field one level down, then an access to the borrowed field through the holder.
            /val (v\d+) = &v\d+;\n\s*val v\d+ = [&*]\1\.\*\.(from|to)\.([xy]);\n\s*(?:val v\d+ = )?\1\.\*\.(?:\2|\2\.\3)(?: = | ?;)/,
            // A borrow of a field, then a new value for the whole value through the holder.
            /val (v\d+) = &v\d+;\n\s*val v\d+ = [&*]\1\.\*\.[\w.]+;\n\s*\1\.\* = (?:Point|Line) \{/,
            // A `var` holder with a new target while the borrow is still in use.
            /var (v\d+) = [&*]v\d+;\n\s*val (v\d+) = [&*]\1\.\*\.[\w.]+;\n\s*var v\d+ = [^\n]*\n\s*\1 = [&*]v\d+;\n[^\n]*\n\s*(?:val v\d+ = )?\2\.\*/,
            // The holder moved into a call while the borrow is still in use.
            /val (v\d+) = &v\d+;\n\s*val (v\d+) = [&*]\1\.\*\.[\w.]+;\n\s*k[02]\(\1\);\n\s*(?:val v\d+ = )?\2\.\*/,
            // A reborrow through the holder passed to a call while the borrow is still in use.
            /val (v\d+) = [&*](v\d+)\.\*\.[\w.]+;\n\s*(?:val v\d+ = )?k[0-3]\([&*]\2\.\*\);\n\s*(?:val v\d+ = )?\1\.\*/,
            // `items` and `mutableItems` through a holder, then a use of another field, then a use of the slice.
            /val (v\d+) = (?:items|mutableItems)\((v\d+)\.\*\.values\);\n\s*(?:val v\d+ = )?\2\.\*\.count(?: = \d)?;\n\s*(?:val v\d+ = )?\1\[0\]/,
            /val v\d+ = mutableItems\(v\d+\.\*\.values\);/,
            // An append to the list while the slice is still in use.
            /val (v\d+) = (?:items|mutableItems)\((v\d+)\.\*\.values\);\n\s*append\(\2\.\*\.values, \d\);\n\s*(?:val v\d+ = )?\1\[0\]/,
            // `match` through a holder, then a use of another field, then a use of the binding.
            /match (v\d+)\.\*\.shape \{\n\s*Circle\((v\d+)\) => \{\n\s*\1\.\*\.count = \d;\n\s*val v\d+ = \2\.\*;/,
            /match &(v\d+)\.\*\.shape \{\n\s*Circle\((v\d+)\) => \{\n\s*(?:val v\d+ = )?\1\.\*\.count(?: = \d)?;\n\s*(?:val v\d+ = )?\2\.\*/,
            // A write to the union field inside the arm.
            /match &?(v\d+)\.\*\.shape \{\n\s*Circle\(v\d+\) => \{\n\s*\1\.\*\.shape = Shape\.Circle\(\d\);/,
            // A `for` binding kept after the loop and used while the list is alive.
            /var (v\d+) = \*v\d+;\n\s*for (v\d+) in items\(v\d+\) \{\n\s*\1 = \2;\n\s*\}\n\s*val v\d+ = \1\.\*;/,
            /var (v\d+) = &v\d+;\n\s*for (v\d+) in mutableItems\(v\d+\) \{\n\s*(?:if \? \{\n\s*)?\1 = \2;\n(?:\s*\}\n)+\s*\1\.\* = \d;/,
            // A change to the list between the loop and the use.
            /for (v\d+) in (?:items|mutableItems)\((v\d+)\) \{\n\s*(?:if \? \{\n\s*)?(v\d+) = \1;\n(?:\s*\}\n)+\s*append\(\2, \d\);\n\s*(?:val v\d+ = )?\3\.\*/,
        ];

        for (const pattern of patterns) {
            expect(sources.some((source) => pattern.test(source))).toBe(true);
        }
    });

    it("uses write references that are reached through each other when sampling random programs", () => {
        const sources = fc.sample(createProgramArbitrary({ arenas: true, slices: 16 }), { numRuns: 1000, seed: 1 }).map(({ source }) => source);
        const patterns = [
            // One direction in each branch.
            /\n\s*(v\d+) = &(v\d+)\.\*;\n(?:[^\n}]*\n)*\s*\} else \{\n(?:[^\n}]*\n)*\s*\2 = &\1\.\*;/,
            // One list element from another one.
            /(v\d+)\[(\d)\] = &\1\[(?!\2)\d\]\.\*;/,
        ];

        for (const pattern of patterns) {
            expect(sources.some((source) => pattern.test(source))).toBe(true);
        }
    });

    it("uses no match through a holder when sampling random programs and slices is 11", () => {
        fc.assert(
            fc.property(createProgramArbitrary({ arenas: true, slices: 11 }), ({ source }) => {
                expect(source).not.toMatch(/\bFigure\b/);
            }),
            { numRuns: 500 },
        );
    });

    it("passes only places with ^ when sampling random programs", () => {
        fc.assert(
            fc.property(programArbitrary, ({ source }) => {
                expect(source).not.toMatch(/\^(?![A-Za-z_])/);
            }),
            { numRuns: 500 },
        );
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
