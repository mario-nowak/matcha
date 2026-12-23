import fc from "fast-check";
import { describe, expect, it } from "vitest";
import type { Type } from "../src/ast.ts";
import { createPathTools, formatPath, getFollowingStep, isPointer, type Path, type PathTools } from "../src/paths.ts";
import type { Structures } from "../src/types.ts";

const createStructure = (index: number): Type => ({ kind: "structure", name: `S${index}` });

// A field that holds the structure directly, in a box, in a list, or behind a reference. A direct field must lead to a later
// structure, because a type cannot contain itself directly.
function createFieldType(owner: number, count: number, kind: number, target: number): Type {
    const structure = createStructure(target % count);
    switch (kind) {
        case 0:
            return owner + 1 < count ? createStructure(owner + 1 + (target % (count - owner - 1))) : { kind: "int" };
        case 1:
            return { kind: "box", target: structure };
        case 2:
            return { kind: "list", element: structure };
        case 3:
            return { kind: "reference", access: "write", target: structure };
        default:
            return { kind: "reference", access: "read", target: structure };
    }
}

// Up to four structures that lead to each other in random ways.
const structuresArbitrary = fc.array(fc.array(fc.record({ kind: fc.nat({ max: 4 }), target: fc.nat({ max: 11 }) }), { minLength: 1, maxLength: 3 }), { minLength: 1, maxLength: 4 }).map(
    (declarations): Structures =>
        new Map(
            declarations.map((fields, owner) => [
                `S${owner}`,
                { name: `S${owner}`, places: [], moving: true, union: false, line: 1, fields: fields.map(({ kind, target }, index) => ({ name: `f${index}`, type: createFieldType(owner, declarations.length, kind, target) })) },
            ]),
        ),
);
const programArbitrary = fc.record({ structures: structuresArbitrary, choices: fc.array(fc.nat({ max: 11 }), { maxLength: 24, size: "max" }), cut: fc.nat({ max: 24 }) });
const root = createStructure(0);

function listNextSteps(tools: PathTools, type: Type): string[] {
    if (isPointer(type)) {
        return [getFollowingStep(type)];
    }

    return type.kind === "box" ? ["box"] : type.kind === "list" ? ["_"] : type.kind === "structure" ? (tools.structures.get(type.name)?.fields ?? []).map((field) => field.name) : [];
}

// A path that really exists in a value of the first structure.
function walk(tools: PathTools, choices: number[]): Path {
    const path: Path = [];
    for (const choice of choices) {
        const steps = listNextSteps(tools, tools.getTypeAt(root, path));
        if (steps.length === 0) {
            break;
        }
        path.push(steps[choice % steps.length] as string);
    }

    return path;
}

describe("folded paths", () => {
    it("gives the same path when folding a path in two parts, as in a call", () => {
        fc.assert(
            fc.property(programArbitrary, ({ structures, choices, cut }) => {
                const tools = createPathTools(new Map(), structures);
                const path = walk(tools, choices);
                const first = path.slice(0, cut);
                const rest = tools.foldSteps(tools.getTypeAt(root, first), path.slice(cut));

                const folded = formatPath(tools.foldSteps(root, path));

                expect(formatPath(tools.foldSteps(root, [...first, ...rest]))).toBe(folded);
                expect(formatPath(tools.foldSteps(root, [...tools.foldSteps(root, first), ...rest]))).toBe(folded);
            }),
            { numRuns: 20000 },
        );

        expect(true).toBe(true);
    });

    it("keeps the type of the place when folding a path", () => {
        fc.assert(
            fc.property(programArbitrary, ({ structures, choices }) => {
                const tools = createPathTools(new Map(), structures);
                const path = walk(tools, choices);

                const folded = tools.foldSteps(root, path);

                expect(tools.getTypeAt(root, folded)).toEqual(tools.getTypeAt(root, path));
            }),
            { numRuns: 5000 },
        );

        expect(true).toBe(true);
    });

    it("gives no longer paths when folding a path that goes round and round", () => {
        fc.assert(
            fc.property(programArbitrary, ({ structures, choices }) => {
                const tools = createPathTools(new Map(), structures);
                const path = walk(tools, choices.concat(choices, choices, choices, choices));

                const folded = tools.foldSteps(root, path);

                // Each of the four structures adds at most a few steps.
                expect(folded.length).toBeLessThan(24);
            }),
            { numRuns: 5000 },
        );

        expect(true).toBe(true);
    });
});
