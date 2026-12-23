import fc from "fast-check";
import { formatType, getRootName, intType, isSameType, substituteType, type Access, type Argument, type Expression, type FunctionDeclaration, type MatchArm, type NamedPlace, type Parameter, type Place, type Program, type Statement, type StructureDeclaration, type Type } from "./ast.ts";
import { arenaLibrary } from "./library.ts";
import { parseProgram } from "./parser.ts";
import { checkTypes, findCaptures, type CaptureMode } from "./types.ts";
import { findCapturedPlaces } from "./captures.ts";
import { formatPlace, formatProgram, formatStructure } from "./printer.ts";
import { addPlaces, chooseOwnName, createPlaceNamer } from "./random-places.ts";

declare const process: { env: Record<string, string | undefined> };

// Slice 10 is on unless `FUZZ_ARENAS=0`, so slice 9 can be fuzzed alone.
const arenasEnabled = process.env.FUZZ_ARENAS !== "0";
// The last slice whose operations appear. Slice 11 adds early exits and errors, 12 unions, 13 recursion,
// 14 calls whose result names one field, 15 closures that capture places, 16 recursive types.
const sliceLimit = Number(process.env.FUZZ_SLICES ?? 16);

// `extra` picks an operation of slices 9 to 16 in a program that uses those features. Otherwise `kind` picks an older operation.
type Operation = { kind: number; first: number; second: number; third: number; extra: number };
// `flavor` 0 gives the function a file parameter, 1 an arena parameter, and 2 makes it recursive, if the program uses those features.
// `failMode` 0 and 1 make the function fallible in a program with errors.
type FunctionPlan = { parameterTypes: number[]; resultType: number; nameMode: number; seed: number; flavor: number; failMode: number; operations: Operation[] };
// `depth`: the number of open scopes at the declaration. `consumed`: moved, freed or closed. `deferred`: a `defer` releases it.
// `errorDeferred`: an `errdefer` releases it on an exit through an error. It must stay unconsumed until its scope ends,
// or the `errdefer` would release it twice.
// `external`: an outer name seen from a closure body, which must not consume it. `arena`: the arena place a `create` result points into.
// `hidden`: a value declared only to be moved into one call, which later operations do not use.
type Binding = { name: string; type: Type; mutable: boolean; depth: number; consumed: boolean; deferred: boolean; errorDeferred: boolean; external: boolean; hidden?: boolean; arena?: string };
// `writable`: the place can be assigned or borrowed with `&` (R2).
type TypedPlace = { place: Place; type: Type; writable: boolean };
type ScopeKind = "block" | "then" | "otherwise" | "while" | "for" | "arm";
// `holder`: an outer name that the arm of case `caseIndex` points at the payload, to test that the union stays locked.
type MatchState = { access: Access; place: Place; union: StructureDeclaration; arms: MatchArm[]; hold: { holder: string; caseIndex: number } | null };
// A `for` scope remembers its binding and what it iterates. An `arm` scope is one arm of `match`.
// `exited`: the scope ends with `return` or `fail;`, so its names need no release at its end.
type Scope = { kind: ScopeKind; bindings: Binding[]; statements: Statement[]; thenStatements: Statement[]; exited: boolean; loop?: { binding: string; iterable: Expression; drain: boolean }; match?: MatchState };
// `resources`: slice 9 operations. `arenas`: slice 10. `errors`: slice 11. `unions`: slice 12. `recursion`: slice 13.
// `fieldResults`: slice 14 operations. `placeClosures`: slice 15 operations. `capturesPlaces`: closures capture places, as in
// slice 15, instead of whole names, so that the closure types match the type pass. `recursiveTypes`: slice 16 operations.
// `chainsInArenas`: slice 16 builds chains of nodes in an arena, otherwise in local `var` names.
type Features = { explicitFrees: boolean; resources: boolean; arenas: boolean; errors: boolean; unions: boolean; recursion: boolean; fieldResults: boolean; placeClosures: boolean; capturesPlaces: boolean; recursiveTypes: boolean; chainsInArenas: boolean };
// `usedCarriers`: the names of the carrier templates and structures that the operations used, so the program declares them.
type Context = {
    functions: FunctionDeclaration[];
    arenaFunctions: FunctionDeclaration[];
    recursiveFunctions: FunctionDeclaration[];
    fieldResultFunctions: FunctionDeclaration[];
    recursiveTypeFunctions: FunctionDeclaration[];
    nameSource: NameSource;
    features: Features;
    usedCarriers: Set<string>;
};
// Only a function body can `return`, and only a fallible body can `fail;` or `try`. `self` is a recursive function's own declaration.
// `parameters`: the parameters that are not owned. An early `return` builds its value from them, because the locals are released first.
type Body = { kind: "program" | "function" | "closure"; fallible: boolean; self: FunctionDeclaration | null; parameters: Set<string> };
// The value a body returns. With `arena`, the result is a `create` in that arena.
type ResultRequest = { type: Type; arena: Place | null; seed: number };
type FeatureSeeds = { explicit: number; resources: number; arenas: number; errors: number; unions: number; recursion: number; fieldResults: number; placeClosures: number; recursiveTypes: number };

// `choices` decide every `?` when the interpreter runs the program.
export type GeneratedProgram = { program: Program; source: string; choices: boolean[] };

const maximumDepth = 3;
// Percentages for owners in explicit mode and for files: a `defer` right after the declaration, a forgotten release, and a release too early.
const deferPercent = 40;
const forgetPercent = 4;
const earlyPercent = 5;
const mistakePercent = 3;
// Percentages for slices 11 and 12: an `errdefer` right after the declaration of an owner, and a `match` that holds its binding.
const errorDeferPercent = 30;
const holdPercent = 30;

const pointType: Type = { kind: "structure", name: "Point" };
const lineType: Type = { kind: "structure", name: "Line" };
const pairType: Type = { kind: "structure", name: "Pair" };
const quadType: Type = { kind: "structure", name: "Quad" };
const cursorType: Type = { kind: "structure", name: "Cursor" };
const leverType: Type = { kind: "structure", name: "Lever" };
const holderType: Type = { kind: "structure", name: "Holder" };
const nodeType: Type = { kind: "structure", name: "Node" };
const linkType: Type = { kind: "structure", name: "Link" };
const treeType: Type = { kind: "structure", name: "Tree" };
const forkType: Type = { kind: "structure", name: "Fork" };
const refTreeType: Type = { kind: "structure", name: "RefTree" };
const refForkType: Type = { kind: "structure", name: "RefFork" };
const fileType: Type = { kind: "file" };
// The generator treats an arena as a value of its own kind. The printed program declares the library type `Arena`.
const arenaType: Type = { kind: "hidden" };
const newArena: Expression = { kind: "structure", typeName: "Arena", fields: [{ name: "used", value: { kind: "literal", value: 0 } }] };
const boxOf = (target: Type): Type => ({ kind: "box", target });
const listOf = (element: Type): Type => ({ kind: "list", element });
const sliceOf = (access: "read" | "write", element: Type): Type => ({ kind: "slice", access, element });
const readOf = (target: Type): Type => ({ kind: "reference", access: "read", target });
const writeOf = (target: Type): Type => ({ kind: "reference", access: "write", target });
const nameOf = (name: string): Place => ({ kind: "name", name });

const literalStructures: StructureDeclaration[] = [
    { name: "Point", places: [], moving: false, union: false, fields: [{ name: "x", type: intType }, { name: "y", type: intType }], line: 0 },
    { name: "Line", places: [], moving: false, union: false, fields: [{ name: "from", type: pointType }, { name: "to", type: pointType }], line: 0 },
    { name: "Pair", places: [], moving: false, union: false, fields: [{ name: "start", type: readOf(pointType) }, { name: "end", type: readOf(pointType) }], line: 0 },
    { name: "Cursor", places: [], moving: false, union: false, fields: [{ name: "target", type: readOf(intType) }, { name: "count", type: intType }], line: 0 },
    { name: "Lever", places: [], moving: true, union: false, fields: [{ name: "handle", type: writeOf(intType) }, { name: "spare", type: intType }], line: 0 },
    { name: "Holder", places: [], moving: true, union: false, fields: [{ name: "inner", type: boxOf(intType) }], line: 0 },
];
// Two pairs in an arena. Only programs with arenas declare it.
const quadStructure: StructureDeclaration = { name: "Quad", places: [], moving: false, union: false, fields: [{ name: "left", type: readOf(pairType) }, { name: "right", type: readOf(pairType) }], line: 0 };
// Only programs with unions declare them. `Slot` owns memory in its `Boxed` case.
const unionStructures: StructureDeclaration[] = [
    { name: "Shape", places: [], moving: false, union: true, fields: [{ name: "Circle", type: intType }, { name: "Spot", type: readOf(pointType) }], line: 0 },
    { name: "Slot", places: [], moving: true, union: true, fields: [{ name: "Count", type: intType }, { name: "Boxed", type: boxOf(intType) }, { name: "Spot", type: readOf(pointType) }], line: 0 },
];
// Slice 16: types that refer to themselves. `Node` and `Link` make a chain of references. `Tree` and `Fork` make an owned tree.
// `RefTree` and `RefFork` make an owned tree whose leaves hold references, so references sit inside summary places (R54).
const recursiveStructures: StructureDeclaration[] = [
    { name: "Node", places: [], moving: false, union: false, fields: [{ name: "value", type: intType }, { name: "next", type: linkType }], line: 0 },
    { name: "Link", places: [], moving: false, union: true, fields: [{ name: "End", type: intType }, { name: "Next", type: readOf(nodeType) }], line: 0 },
    { name: "Tree", places: [], moving: true, union: true, fields: [{ name: "Leaf", type: intType }, { name: "Branch", type: boxOf(forkType) }], line: 0 },
    { name: "Fork", places: [], moving: true, union: false, fields: [{ name: "left", type: treeType }, { name: "right", type: treeType }], line: 0 },
    { name: "RefTree", places: [], moving: true, union: true, fields: [{ name: "Spot", type: readOf(pointType) }, { name: "Branch", type: boxOf(refForkType) }], line: 0 },
    { name: "RefFork", places: [], moving: true, union: false, fields: [{ name: "left", type: refTreeType }, { name: "right", type: refTreeType }], line: 0 },
];
// `Hook` holds a write reference that a by-value parameter brings into a call. `Bag` holds a list of references in a field.
// Only programs whose operations use them declare them.
const hookType: Type = { kind: "structure", name: "Hook" };
const bagType: Type = { kind: "structure", name: "Bag" };
const carrierStructures: StructureDeclaration[] = [
    { name: "Hook", places: [], moving: true, union: false, fields: [{ name: "handle", type: writeOf(readOf(intType)) }, { name: "spare", type: intType }], line: 0 },
    { name: "Bag", places: [], moving: true, union: false, fields: [{ name: "values", type: listOf(readOf(intType)) }], line: 0 },
    // Slice 18: a list and a union next to another field, for `items` and `match` through a reference (LK4).
    { name: "Crate", places: [], moving: true, union: false, fields: [{ name: "values", type: listOf(intType) }, { name: "count", type: intType }], line: 0 },
    { name: "Figure", places: [], moving: false, union: false, fields: [{ name: "shape", type: { kind: "structure", name: "Shape" } }, { name: "count", type: intType }], line: 0 },
];
const crateType: Type = { kind: "structure", name: "Crate" };
const figureType: Type = { kind: "structure", name: "Figure" };
// The types as the program declares them.
const listDeclaredStructures = (declared: StructureDeclaration[]): StructureDeclaration[] => {
    placedStructures ??= addPlaces(structures, chooseOwnName);

    return declared.map(({ name }) => placedStructures?.get(name) as StructureDeclaration);
};
let placedStructures: Map<string, StructureDeclaration> | null = null;
const structures: StructureDeclaration[] = [...literalStructures, quadStructure, ...unionStructures, ...recursiveStructures, ...carrierStructures];

const typeArgumentPalette: Type[] = [intType, pointType, readOf(pointType), pairType, boxOf(intType), readOf(intType), boxOf(readOf(intType)), writeOf(intType)];
// The parser reads a written function type as owning, so a closure behind such a parameter cannot be copied out.
const readCallType: Type = { kind: "function", parameters: [intType], result: intType, writes: false, owns: true };
const writeCallType: Type = { kind: "function", parameters: [intType], result: { kind: "unit" }, writes: false, owns: true };
const parameterPalette: Type[] = [readOf(readCallType), writeOf(writeCallType), intType, pointType, readOf(intType), writeOf(intType), readOf(pointType), writeOf(pointType), readOf(pairType), writeOf(pairType), pairType, writeOf(cursorType), readOf(cursorType), leverType, boxOf(intType), readOf(boxOf(pointType)), writeOf(boxOf(intType)), holderType, sliceOf("read", pointType), sliceOf("write", intType), writeOf(listOf(intType)), sliceOf("read", readOf(intType))];
const recursiveParameterPalette: Type[] = [readOf(nodeType), writeOf(nodeType), readOf(treeType)];
const listElementPalette: Type[] = [intType, pointType, readOf(intType), readOf(pointType)];
const resultPalette: Type[] = [{ kind: "unit" }, intType, readOf(intType), readOf(pointType), writeOf(intType), writeOf(pointType), pairType, readOf(pairType), cursorType, boxOf(intType), readOf(intType)];
const fileParameterPalette: Type[] = [fileType, readOf(fileType), writeOf(fileType), sliceOf("read", fileType)];
const arenaResultPalette: Type[] = [readOf(pointType), writeOf(pointType), readOf(intType), readOf(pairType)];
// Type arguments for generic arena functions. A value in an arena must own nothing (R43).
const arenaTypeArgumentPalette: Type[] = [intType, pointType, readOf(pointType), pairType];

// Generic functions, written once. A value of `T` brings its places along, so they need no names.
const genericSource = [
    "item g0<T: Copyable>(g0a: []T): T = { return g0a[0]; };",
    "item g1<T>(g1a: []T): *T -> g1a.* = { return *g1a[0]; };",
    "item g2<T>(g2a: *T, g2b: *T): *T -> g2a.*, g2b.* = { if ? { val g2c = 1; } return g2a; };",
    "item g3<T: Copyable>(g3a: *T): T = { return g3a.*; };",
    "item g4<T>(g4a: &List<T>, ^g4b: T): unit = { append(g4a.*, g4b); };",
    "item g5<T: Copyable>(g5a: &T, g5b: *T): unit = { if ? { g5a.* = g5b.*; } };",
    "item g6<T: Copyable>(g6a: []T, g6b: []T): T = { return g6b[0]; };",
    "item g7<T: Copyable>(g7a: &T, g7b: *T): unit = { g7a.* = g7b.*; };",
].join("\n");

// Functions with an arena parameter. `an6` and `an7` wrongly return an existing value as a `new` place, to test R44.
const arenaSource = [
    "item an0(an0a: *Arena, an0b: int): *Point -> new an0a.* = { return create(*an0a.*, Point { x = an0b, y = 1 }); };",
    "item an1(an1a: &Arena): &Point -> new an1a.* = { return createMutable(*an1a.*, Point { x = 0, y = 0 }); };",
    "item an2[place](an2a: &Arena -> place, an2b: *Point -> place, an2c: *Point -> place): *Pair[place, place] -> new an2a.* = { return create(*an2a.*, Pair { start = an2b, end = an2c }); };",
    "item an3(an3a: *Arena, an3b: int): *int -> an3a.* = { val an3c = create(*an3a.*, an3b); return an3c; };",
    "item an4<T: Copyable>(an4a: &Arena, an4b: T): *T -> new an4a.* = { return create(*an4a.*, an4b); };",
    "item an5<T: Copyable>(an5a: &Arena, an5b: T): &T -> an5a.* = { return createMutable(*an5a.*, an5b); };",
    "item an6(an6a: *Arena, an6b: *Point): *Point -> new an6a.* = { return an6b; };",
    "item an7(an7a: &Arena, an7b: &Point): &Point -> new an7a.* = { return an7b; };",
].join("\n");
const brokenArenaFunctions = new Set(["an6", "an7"]);

// Recursive functions. Each recursive call sits behind a `?`, so a run without choices left ends.
// `r0`, `r1` and `r6` build a chain in an arena. `r2` to `r6` take and free a box. `r5` frees its box twice when its recursive call fails,
// because its `errdefer` still runs after the box was moved into the call, to test R46 and R48.
const recursiveSource = [
    "item r0(r0a: *Arena, r0b: int): *Point -> new r0a.* = { if ? { return create(*r0a.*, Point { x = r0b, y = 0 }); } if ? { val r0c = r0(r0a, r0b + 1); return create(*r0a.*, Point { x = r0c.*.x, y = r0b }); } return create(*r0a.*, Point { x = 0, y = r0b }); };",
    "item r1(r1a: *Arena): *Pair[new r1a.*, new r1a.*] -> new r1a.* = { val r1b = create(*r1a.*, Point { x = 1, y = 2 }); if ? { return create(*r1a.*, Pair { start = r1b, end = r1b }); } if ? { val r1c = r1(r1a); return create(*r1a.*, Pair { start = r1c.*.end, end = r1b }); } return create(*r1a.*, Pair { start = r1b, end = r1b }); };",
    "item r2(^r2a: Box<int>, r2b: int): int ! = { if ? { free(r2a); fail; } if ? { val r2c = r2a.* + r2b; free(r2a); return r2c; } if ? { return try r2(^r2a, r2b + 1); } free(r2a); return r2b; };",
    "item r3(^r3a: Box<int>, r3b: int): int ! = { errdefer free(r3a); if ? { fail; } val r3c = r3a.*; if ? { free(r3a); return r3c; } if ? { val r3d = Box(r3c + 1); val r3e = try r3(^r3d, r3b); free(r3a); return r3e; } free(r3a); return r3b; };",
    "item r4(^r4a: Box<int>, r4b: int): int = { if ? { val r4c = r4a.* + r4b; free(r4a); return r4c; } if ? { return r4(^r4a, r4b + 1); } free(r4a); return r4b; };",
    "item r5(^r5a: Box<int>): int ! = { errdefer free(r5a); if ? { fail; } if ? { val r5b = r5a.*; free(r5a); return r5b; } if ? { return try r5(^r5a); } free(r5a); return 0; };",
    "item r6(^r6a: Box<int>, r6b: *Arena): *Point -> new r6b.* ! = { if ? { free(r6a); fail; } val r6c = r6a.*; if ? { free(r6a); return create(*r6b.*, Point { x = r6c, y = 2 }); } if ? { val r6d = try r6(^r6a, r6b); return create(*r6b.*, Point { x = r6d.*.x, y = r6c }); } free(r6a); return create(*r6b.*, Point { x = r6c, y = 0 }); };",
].join("\n");
const brokenRecursiveFunctions = new Set(["r5"]);

// Slice 14: functions whose result names one field of a structure behind a parameter. After the call, the result keeps
// only that field in use (R52). `p6` and `p7` also write another field during the call. `p9` returns the other field, to test R21.
const fieldResultSource = [
    "item p0(p0a: &Point): &int -> p0a.*.x = { return &p0a.*.x; };",
    "item p1(p1a: *Point): *int -> p1a.*.y = { return *p1a.*.y; };",
    "item p2(p2a: &Line): &Point -> p2a.*.from = { return &p2a.*.from; };",
    "item p3(p3a: *Line): *int -> p3a.*.to.y = { return *p3a.*.to.y; };",
    "item p4(p4a: &Cursor): &int -> p4a.*.count = { return &p4a.*.count; };",
    "item p5(p5a: *Cursor): *int -> p5a.*.target.* = { return p5a.*.target; };",
    "item p6(p6a: &Point, p6b: int): &int -> p6a.*.y = { p6a.*.x = p6b; return &p6a.*.y; };",
    "item p7(p7a: &Point, p7b: *Point): *int -> p7b.*.x = { p7a.*.y = 1; return *p7b.*.x; };",
    "item p8(p8a: &Line): *int -> p8a.*.to.x = { return *p8a.*.to.x; };",
    "item p9(p9a: &Point): &int -> p9a.*.x = { return &p9a.*.y; };",
].join("\n");
const brokenFieldResultFunctions = new Set(["p9"]);

// Slice 16: functions over recursive types. `n0` returns the last node of a chain under the name of all nodes (R55).
// `n2` returns the next node, or the first one.
// `n4` calls itself behind a `?`, because a chain can be a cycle. `t0` sums an owned tree, and `t1` returns a subtree.
const recursiveTypeSource = [
    "item n0[place](n0a: *Node[place]): *Node -> n0a.*, place = { var n0b = n0a; while ? { match n0b.*.next { End(n0c) => { } Next(n0d) => { n0b = n0d.*; } } } return n0b; };",
    "item n1(n1a: &Node, n1b: int): unit = { n1a.*.value = n1b; };",
    "item n2[place](n2a: *Node[place]): *Node -> n2a.*, place = { match n2a.*.next { End(n2b) => { } Next(n2c) => { return n2c.*; } } return n2a; };",
    "item n3(n3a: *Node): int = { var n3b = n3a; var n3c = 0; while ? { n3c = n3c + n3b.*.value; match n3b.*.next { End(n3d) => { } Next(n3e) => { n3b = n3e.*; } } } return n3c; };",
    "item n4(n4a: *Node): int = { match n4a.*.next { End(n4b) => { } Next(n4c) => { if ? { return n4(n4c.*) + 1; } } } return 1; };",
    "item n5[place](n5a: &Node[place], n5b: *Node[place] -> place): unit = { n5a.*.next = Link.Next(n5b); };",
    "item t0(t0a: *Tree): int = { match t0a.* { Leaf(t0b) => { return t0b.*; } Branch(t0c) => { return t0(*t0c.*.*.left) + t0(*t0c.*.*.right); } } return 0; };",
    "item t1(t1a: *Tree): *Tree -> t1a.* = { match t1a.* { Leaf(t1b) => { } Branch(t1c) => { if ? { return t1(*t1c.*.*.left); } return *t1c.*.*.right; } } return t1a; };",
].join("\n");

// Functions whose result points into an element of a list, under the path of the whole list (slices 4 and 6).
// A reference read through the result points where the element points. `e4` follows a `**int` it gets.
const elementResultSource = [
    "item e0(e0a: *List<*int>): **int -> e0a.* = { val e0b = items(e0a.*); return *e0b[0]; };",
    "item e1(e1a: &List<*int>): &*int -> e1a.* = { val e1b = mutableItems(e1a.*); return &e1b[0]; };",
    "item e2(e2a: *Bag): **int -> e2a.* = { val e2b = items(e2a.*.values); return *e2b[0]; };",
    "item e3(e3a: &Bag): &*int -> e3a.* = { val e3b = mutableItems(e3a.*.values); return &e3b[0]; };",
    "item e4(e4a: **int): int = { return e4a.*.*; };",
].join("\n");
// Functions that take a write reference inside a by-value parameter and store through it (slices 4 and 5), for `Hook`, a box
// and a list. Per carrier, the first stores a reference to a local, which dies with the call. The second stores another
// parameter without a common name. The third stores nothing. `w3` and `w7` give the other parameter the name of the by-value
// parameter.
const ownedWriterSource = [
    "item w0(^w0a: Hook): unit = { val w0b = 5; w0a.handle.* = *w0b; };",
    "item w1(^w1a: Hook, w1b: *int): unit = { w1a.handle.* = w1b; };",
    "item w2(^w2a: Hook, w2b: int): unit = { val w2c = w2a.handle.*.* + w2b; };",
    "item w4(^w4a: Box<&*int>): unit = { val w4b = 5; w4a.*.* = *w4b; free(w4a); };",
    "item w5(^w5a: Box<&*int>, w5b: *int): unit = { w5a.*.* = w5b; free(w5a); };",
    "item w6(^w6a: Box<&*int>, w6b: int): unit = { val w6c = w6a.*.*.* + w6b; free(w6a); };",
    "item w8(^w8a: List<&*int>): unit = { val w8b = 5; var w8c = w8a; val w8d = mutableItems(w8c); w8d[0].* = *w8b; free(w8c); };",
    "item w9(^w9a: List<&*int>, w9b: *int): unit = { var w9c = w9a; val w9d = mutableItems(w9c); w9d[0].* = w9b; free(w9c); };",
    "item w10(^w10a: List<&*int>, w10b: int): unit = { val w10c = items(w10a); val w10d = w10c[0].*.* + w10b; free(w10a); };",
].join("\n");
const namedWriterSource = [
    "item w3[handle, handleTarget](^w3a: Hook[handle, handleTarget], w3b: *int -> handleTarget): unit = { w3a.handle.* = w3b; };",
    "item w7[w7aTarget](^w7a: Box<&(*int -> w7aTarget)>, w7b: *int -> w7aTarget): unit = { w7a.*.* = w7b; free(w7a); };",
].join("\n");
// Generic functions with a closure parameter (slices 7 and 8). `c3` passes a value through `^`. `c4` passes a closure
// through `^` without a type parameter, so its result needs the place of the closure (R56).
const closureGenericSource = [
    "item c0<T: Copyable>(c0a: *(int) => unit, c0b: T): unit = { c0a(1); };",
    "item c1<T>(c1a: &(int) => unit, c1b: *T): unit = { c1a(2); val c1c = c1b; };",
    "item c2<T: Copyable>(c2a: &(int) => unit, c2b: *T): T = { c2a(3); return c2b.*; };",
    "item c3<T>(^c3a: T): T = { return c3a; };",
    "item c4(^c4a: (int) => int): (int) => int -> c4a.* = { return c4a; };",
].join("\n");
// Slice 18: functions that a holder goes into while a borrow through it is still in use. Each one touches one field only,
// but the checker sees only the signature (FN1).
const borrowedHolderSource = [
    "item k0(k0a: &Point): unit = { k0a.*.y = 1; };",
    "item k1(k1a: *Point): int = { return k1a.*.x; };",
    "item k2(k2a: &Line): unit = { k2a.*.to.x = 2; };",
    "item k3(k3a: *Line): int = { return k3a.*.from.y; };",
].join("\n");

function isWellTyped(source: string): boolean {
    try {
        return checkTypes(parseProgram(source)).ok;
    } catch {
        return false;
    }
}

// Whether the type pass accepts a closure that writes its captures, passed with `*` to a generic function. R32 forbids it for
// other functions. The generator uses the form only while the type pass accepts it.
let acceptsWritingClosureByRead: boolean | null = null;

function isWritingClosureByReadAccepted(): boolean {
    acceptsWritingClosureByRead ??= isWellTyped(`${closureGenericSource}\nvar v0 = 0;\nvar v1 = (v2: int) => { v0 = v0 + v2; };\nc0(*v1, 1);`);

    return acceptsWritingClosureByRead;
}

// The type parameter `T` of each template, as the type pass would resolve it. Also turns `Arena` into the kind that the generator uses.
function resolveGeneric(declaration: FunctionDeclaration): FunctionDeclaration {
    const parameter = declaration.typeParameters[0];
    const resolve = (type: Type): Type => {
        if (type.kind === "structure" && type.name === "Arena") {
            return arenaType;
        }
        if (type.kind === "structure" && parameter && type.name === parameter.name) {
            return { kind: "parameter", name: parameter.name, copyable: parameter.copyable };
        }
        switch (type.kind) {
            case "reference":
            case "box":
                return { ...type, target: resolve(type.target) };
            case "list":
            case "slice":
                return { ...type, element: resolve(type.element) };
            default:
                return type;
        }
    };

    return { ...declaration, parameters: declaration.parameters.map((item) => ({ ...item, type: resolve(item.type) })), resultType: resolve(declaration.resultType) };
}

let genericTemplates: FunctionDeclaration[] | null = null;
let arenaTemplates: FunctionDeclaration[] | null = null;
let recursiveTemplates: FunctionDeclaration[] | null = null;
let fieldResultTemplates: FunctionDeclaration[] | null = null;
let recursiveTypeTemplates: FunctionDeclaration[] | null = null;

function listGenericTemplates(): FunctionDeclaration[] {
    genericTemplates ??= parseProgram(genericSource).functions.map(resolveGeneric);

    return genericTemplates;
}

function listArenaTemplates(): FunctionDeclaration[] {
    arenaTemplates ??= parseProgram(arenaSource).functions.map(resolveGeneric);

    return arenaTemplates;
}

function listRecursiveTemplates(): FunctionDeclaration[] {
    recursiveTemplates ??= parseProgram(recursiveSource).functions.map(resolveGeneric);

    return recursiveTemplates;
}

function listFieldResultTemplates(): FunctionDeclaration[] {
    fieldResultTemplates ??= parseProgram(fieldResultSource).functions;

    return fieldResultTemplates;
}

function listRecursiveTypeTemplates(): FunctionDeclaration[] {
    recursiveTypeTemplates ??= parseProgram(recursiveTypeSource).functions.map(resolveGeneric);

    return recursiveTypeTemplates;
}

// The functions of the operations for list element results, by-value writers and closures passed to generic functions.
// A program declares only the ones its operations call.
let carrierTemplates: FunctionDeclaration[] | null = null;

function listCarrierTemplates(): FunctionDeclaration[] {
    carrierTemplates ??= parseProgram([elementResultSource, ownedWriterSource, namedWriterSource, closureGenericSource, borrowedHolderSource].join("\n")).functions.map(resolveGeneric);

    return carrierTemplates;
}

function mentionsArena(declaration: FunctionDeclaration): boolean {
    return declaration.parameters.some((parameter) => parameter.type.kind === "reference" && parameter.type.target.kind === "hidden");
}

function listRootNames(expression: Expression): string[] {
    switch (expression.kind) {
        case "place":
        case "borrow":
        case "items":
        case "size":
            return [getRootName(expression.place)];
        case "add":
            return [...listRootNames(expression.left), ...listRootNames(expression.right)];
        case "structure":
            return expression.fields.flatMap((field) => listRootNames(field.value));
        case "box":
        case "variant":
            return listRootNames(expression.value);
        case "list":
            return expression.elements.flatMap(listRootNames);
        default:
            return [];
    }
}

// The places that the result of a function names.
const listResultPlaces = ({ resultType }: FunctionDeclaration): NamedPlace[] => ("places" in resultType ? (resultType.places ?? []) : []);

// The fields that a result place keeps in use: `x` for `p0a.*.x`, `to.y` for `p3a.*.to.y`, `target` for `p5a.*.target.*`.
function listKeptFields(resultPath: string): string[] {
    const segments = resultPath.split(".").slice(2);
    const end = segments.indexOf("*");

    return end === -1 ? segments : segments.slice(0, end);
}

function hasIndex(place: Place): boolean {
    return place.kind === "index" || (place.kind !== "name" && hasIndex(place.of));
}

// Overlapping paths: one is the other, or lies inside it (R12).
function isOverlapping(left: Place, right: Place): boolean {
    const [shorter, longer] = [formatPlace(left), formatPlace(right)].sort((a, b) => a.length - b.length) as [string, string];

    return longer === shorter || longer.startsWith(`${shorter}.`);
}

// The modes of a closure's captures. Until slice 15, a closure captures whole names (R31). From slice 15, it captures places (R53).
function listCaptureModes(closure: Extract<Expression, { kind: "closure" }>, outerBindings: Binding[], capturesPlaces: boolean): CaptureMode[] {
    const outerNames = new Set(outerBindings.map((binding) => binding.name));
    const writesWhenCalled = (name: string): boolean => {
        const type = outerBindings.find((binding) => binding.name === name)?.type;

        return (type?.kind === "function" && type.writes) || (type?.kind === "reference" && type.access === "write" && type.target.kind === "function");
    };
    const find = capturesPlaces ? findCapturedPlaces : findCaptures;

    return [...find(closure, (name) => outerNames.has(name), writesWhenCalled).values()];
}

function pick<T>(items: T[], index: number): T | undefined {
    return items.length === 0 ? undefined : items[index % items.length];
}

function findStructure(name: string): StructureDeclaration {
    return structures.find((structure) => structure.name === name) as StructureDeclaration;
}

// A name of a closure type that neither writes nor owns cannot take a closure that does.
function isClosureAssignable(expected: Type, actual: Type): boolean {
    if (expected.kind !== "function" || actual.kind !== "function") {
        return true;
    }

    return (expected.owns || !actual.owns) && (expected.writes || !actual.writes);
}

function isUnion(type: Type): boolean {
    return type.kind === "structure" && findStructure(type.name).union;
}

function isMoving(type: Type): boolean {
    if (type.kind === "function") {
        return type.writes || type.owns;
    }

    return (
        (type.kind === "reference" && type.access === "write") ||
        (type.kind === "slice" && type.access === "write") ||
        type.kind === "box" ||
        type.kind === "list" ||
        type.kind === "file" ||
        type.kind === "hidden" ||
        (type.kind === "structure" && findStructure(type.name).moving)
    );
}

function containsFile(type: Type): boolean {
    return type.kind === "file" || (type.kind === "list" && containsFile(type.element));
}

// Also through references and slices: `*File`, `[]File`.
function mentionsFile(type: Type): boolean {
    if (type.kind === "reference" || type.kind === "box") {
        return mentionsFile(type.target);
    }
    if (type.kind === "list" || type.kind === "slice") {
        return mentionsFile(type.element);
    }

    return type.kind === "file";
}

// R37: an owner must be consumed before its scope ends. Files are owners in both modes, memory owners only with `explicit frees;`.
// `seen`: the structures on the path, so a recursive type ends (R54).
function isOwner(type: Type, explicitFrees: boolean, seen: ReadonlySet<string> = new Set()): boolean {
    if (containsFile(type)) {
        return true;
    }
    if (!explicitFrees) {
        return false;
    }
    switch (type.kind) {
        case "box":
        case "list":
        case "hidden":
            return true;
        case "function":
            return type.owns;
        case "parameter":
            return !type.copyable;
        case "structure": {
            if (seen.has(type.name)) {
                return false;
            }
            const inner = new Set([...seen, type.name]);

            return findStructure(type.name).fields.some((field) => isOwner(field.type, true, inner));
        }
        default:
            return false;
    }
}

// A structure that already occurs on the path adds no paths, so a recursive type ends (R54).
function listReferencePaths(type: Type, prefix = "", seen: ReadonlySet<string> = new Set()): string[] {
    if (type.kind === "reference") {
        return [prefix];
    }
    if (type.kind === "box") {
        return listReferencePaths(type.target, prefix === "" ? "box" : `${prefix}.box`, seen);
    }
    if (type.kind === "slice") {
        return [prefix];
    }
    if (type.kind === "list") {
        return listReferencePaths(type.element, prefix === "" ? "_" : `${prefix}._`, seen);
    }
    if (type.kind !== "structure" || seen.has(type.name)) {
        return [];
    }
    const inner = new Set([...seen, type.name]);

    return findStructure(type.name).fields.flatMap((field) => listReferencePaths(field.type, prefix === "" ? field.name : `${prefix}.${field.name}`, inner));
}

// `writablePath`: every reference followed so far is a write reference.
function expandPlace(place: Place, type: Type, writable: boolean, writablePath: boolean, places: TypedPlace[]): void {
    places.push({ place, type, writable });
    // Source code cannot name the payload of a union case (R49), only `match` reaches it.
    if (type.kind === "structure" && !isUnion(type)) {
        for (const field of findStructure(type.name).fields) {
            expandPlace({ kind: "field", of: place, field: field.name }, field.type, writable, writablePath, places);
        }
    } else if (type.kind === "reference") {
        const isWritableTarget = type.access === "write" && writablePath;
        expandPlace({ kind: "dereference", of: place }, type.target, isWritableTarget, isWritableTarget, places);
    } else if (type.kind === "box") {
        // The value in a box can be written exactly when the box can.
        expandPlace({ kind: "dereference", of: place }, type.target, writable, writablePath, places);
    } else if (type.kind === "slice") {
        const isWritableElement = type.access === "write" && writablePath;
        expandPlace({ kind: "index", of: place, index: { kind: "literal", value: 0 } }, type.element, isWritableElement, isWritableElement, places);
    }
}

function hasDereference(place: Place): boolean {
    return place.kind === "dereference" || place.kind === "index" || (place.kind === "field" && hasDereference(place.of));
}

// The places right behind a parameter, which a result can name: `point.*`, `pair.start.*`, `holder.*.target.*`.
function listPathCandidates(parameter: Parameter): string[] {
    // Paths reach the value in a box with `.*`. Elements of a list have no path syntax, so they are skipped.
    const toPath = (base: string, relative: string): string | null => {
        if (relative.split(".").includes("_")) {
            return null;
        }

        return relative === "" ? `${base}.*` : `${base}.${relative.replaceAll("box", "*")}.*`;
    };
    const candidates: string[] = [];
    const type = parameter.type;
    if (type.kind === "reference" || type.kind === "slice") {
        candidates.push(`${parameter.name}.*`);
        for (const relative of listReferencePaths(type.kind === "reference" ? type.target : type.element)) {
            const path = toPath(`${parameter.name}.*`, relative);
            if (path) {
                candidates.push(path);
            }
        }
    } else if (type.kind === "structure" || type.kind === "box") {
        for (const relative of listReferencePaths(type)) {
            const path = toPath(parameter.name, relative);
            if (path) {
                candidates.push(path);
            }
        }
    }

    return candidates;
}

class NameSource {
    private counter = 0;

    createName(): string {
        const name = `v${this.counter}`;
        this.counter += 1;

        return name;
    }
}

function createBinding(name: string, type: Type, mutable: boolean, depth: number): Binding {
    return { name, type, mutable, depth, consumed: false, deferred: false, errorDeferred: false, external: false };
}

function listPlacesOfBindings(bindings: Binding[]): TypedPlace[] {
    const places: TypedPlace[] = [];
    for (const binding of bindings) {
        expandPlace(nameOf(binding.name), binding.type, binding.mutable, true, places);
    }

    return places;
}

// `canMove`: a place of this type may be used as a value, which moves an owner.
function listResultCandidates(resultType: Type, places: TypedPlace[], canMove: (typed: TypedPlace) => boolean): Expression[] {
    const candidates: Expression[] = places.filter((typed) => isSameType(typed.type, resultType) && canMove(typed)).map((typed) => ({ kind: "place", place: typed.place }));
    if (resultType.kind === "reference") {
        for (const typed of places) {
            if (isSameType(typed.type, resultType.target) && (resultType.access === "read" || typed.writable)) {
                candidates.push({ kind: "borrow", access: resultType.access, place: typed.place });
            }
        }
    }
    if (resultType.kind === "int") {
        candidates.push({ kind: "literal", value: 1 });
    }
    if (resultType.kind === "file") {
        candidates.push({ kind: "open" });
    }

    return candidates;
}

// Builds a sequence of statements from operations. Main code, function bodies and closure bodies use the same builder.
// `seed` starts the dice that decide releases. They also mix in every operation, so fast-check still controls them.
function buildStatements(
    operations: Operation[],
    initialBindings: Binding[],
    context: Context,
    seed: number,
    closureDepth: number,
    resultRequest: ResultRequest | null,
    body: Body,
): { statements: Statement[]; bindings: Binding[]; result: Expression | null; exitValues: Expression[] } {
    const { nameSource, features } = context;
    // A fallible function needs `try`, which only a fallible body can use (R47).
    const canCall = (callee: FunctionDeclaration): boolean => !callee.fallible || body.fallible;
    const functions = context.functions.filter(canCall);
    const createScope = (kind: ScopeKind, thenStatements: Statement[] = []): Scope => ({ kind, bindings: [], statements: [], thenStatements, exited: false });
    const scopes: Scope[] = [{ ...createScope("block"), bindings: [...initialBindings] }];

    let diceState = (seed % 2147483646) + 1;
    const roll = (percent: number): boolean => {
        diceState = (diceState * 48271) % 2147483647;

        return diceState % 100 < percent;
    };
    const mixIn = (operation: Operation): void => {
        diceState = ((diceState + operation.first * 7 + operation.second * 61 + operation.third * 3001 + operation.extra * 50021) % 2147483646) + 1;
    };

    const getCurrentScope = (): Scope => scopes[scopes.length - 1] as Scope;
    const listBindings = (): Binding[] => scopes.flatMap((scope) => scope.bindings);
    const findBinding = (name: string): Binding | undefined => {
        for (let index = scopes.length - 1; index >= 0; index -= 1) {
            const binding = (scopes[index] as Scope).bindings.find((candidate) => candidate.name === name);
            if (binding) {
                return binding;
            }
        }

        return undefined;
    };
    const isOwnerType = (type: Type): boolean => isOwner(type, features.explicitFrees);
    // A list of files is released with `drain`, which `defer` cannot run.
    const canDeferType = (type: Type): boolean => isOwnerType(type) && !(type.kind === "list" && containsFile(type));
    // An owner can be moved, freed or closed only in the scope that declares it. Otherwise it would be consumed on some paths only.
    const canConsume = (binding: Binding | undefined): boolean =>
        !!binding && !binding.consumed && !binding.deferred && !binding.errorDeferred && !binding.external && binding.depth === scopes.length;
    const canMove = (typed: TypedPlace): boolean => !isOwnerType(typed.type) || (typed.place.kind === "name" && canConsume(findBinding(typed.place.name)));
    // A consumed owner leaves no places to use.
    const isLive = (typed: TypedPlace): boolean => {
        const binding = findBinding(getRootName(typed.place));

        return !(binding && ((binding.consumed && isOwnerType(binding.type)) || binding.hidden));
    };
    // While an early `return` builds its value, only places behind the parameters that are not owned can be used,
    // because the locals are already released. A borrow must go through a reference, so it points outside the function.
    let isBuildingExitValue = false;
    const canBorrow = (typed: TypedPlace): boolean => !isBuildingExitValue || hasDereference(typed.place);
    const listPlaces = (): TypedPlace[] => listPlacesOfBindings(listBindings().filter((binding) => !isBuildingExitValue || body.parameters.has(binding.name))).filter(isLive);
    const listWritablePlaces = (): TypedPlace[] => listPlaces().filter((typed) => typed.writable);
    const isArenaCell = (typed: TypedPlace): boolean => findBinding(getRootName(typed.place))?.arena !== undefined;

    const markMoves = (expression: Expression): void => {
        switch (expression.kind) {
            case "place": {
                const binding = expression.place.kind === "name" ? findBinding(expression.place.name) : undefined;
                if (binding && isMoving(binding.type)) {
                    binding.consumed = true;
                }
                return;
            }
            case "add":
                markMoves(expression.left);
                markMoves(expression.right);
                return;
            case "structure":
                expression.fields.forEach((field) => markMoves(field.value));
                return;
            case "box":
            case "replace":
            case "create":
            case "variant":
                markMoves(expression.value);
                return;
            case "try":
                markMoves(expression.call);
                return;
            case "list":
                expression.elements.forEach(markMoves);
                return;
            case "call":
                expression.arguments.forEach((argument) => markMoves(argument.value));
                return;
            case "closure":
                for (const name of expression.moves) {
                    const binding = findBinding(name);
                    if (binding) {
                        binding.consumed = true;
                    }
                }
                return;
            default:
                return;
        }
    };
    const pushStatement = (statement: Statement): void => {
        if (statement.kind === "declare" || statement.kind === "assign" || statement.kind === "append" || statement.kind === "expression") {
            markMoves(statement.value);
        }
        getCurrentScope().statements.push(statement);
    };

    const buildLiteral = (name: string, seed: number, depth: number): Expression | undefined => {
        const fields: { name: string; value: Expression }[] = [];
        for (const [index, field] of findStructure(name).fields.entries()) {
            const value = pick(listValuesOfType(field.type, seed + index, depth + 1), seed + index * 7);
            if (!value) {
                return undefined;
            }
            fields.push({ name: field.name, value });
        }

        return { kind: "structure", typeName: name, fields };
    };
    // A value of one case of the union, trying the cases in turn from `seed`.
    const buildVariant = (union: StructureDeclaration, seed: number, depth: number): Expression | undefined => {
        for (let offset = 0; offset < union.fields.length; offset += 1) {
            const field = union.fields[(seed + offset) % union.fields.length] as { name: string; type: Type };
            const value = pick(listValuesOfType(field.type, seed + 1, depth + 1), seed);
            if (value) {
                return { kind: "variant", typeName: union.name, caseName: field.name, value };
            }
        }

        return undefined;
    };
    const listValuesOfType = (type: Type, seed: number, depth = 0): Expression[] => {
        const places = listPlaces();
        const values: Expression[] = places.filter((typed) => isSameType(typed.type, type) && canMove(typed) && isClosureAssignable(type, typed.type)).map((typed) => ({ kind: "place", place: typed.place }));
        if (type.kind === "int") {
            values.push({ kind: "literal", value: values.length % 10 });

            return values;
        }
        if (type.kind === "unit" || type.kind === "function" || type.kind === "parameter") {
            return values;
        }
        if (type.kind === "file") {
            values.push({ kind: "open" });

            return values;
        }
        if (type.kind === "hidden") {
            values.push(newArena);

            return values;
        }
        if (type.kind === "structure" && isUnion(type)) {
            const variant = depth < 3 ? buildVariant(findStructure(type.name), seed, depth) : undefined;
            if (variant) {
                values.push(variant);
            }

            return values;
        }
        if (type.kind === "structure") {
            const literal = depth < 3 ? buildLiteral(type.name, seed, depth) : undefined;
            if (literal) {
                values.push(literal);
            }

            return values;
        }
        if (type.kind === "box") {
            const inner = depth < 3 ? pick(listValuesOfType(type.target, seed + 1, depth + 1), seed) : undefined;
            if (inner) {
                values.push({ kind: "box", value: inner });
            }

            return values;
        }
        if (type.kind === "list") {
            const elementValues = depth < 3 ? listValuesOfType(type.element, seed + 1, depth + 1) : [];
            const first = pick(elementValues, seed);
            const second = pick(elementValues, seed + 3);
            if (first && second) {
                values.push({ kind: "list", elements: seed % 2 === 0 ? [first] : [first, second] });
            }

            return values;
        }
        if (type.kind === "slice") {
            const sources = type.access === "write" ? listWritablePlaces() : places;
            for (const typed of sources) {
                if (typed.type.kind === "list" && isSameType(typed.type.element, type.element) && canBorrow(typed)) {
                    values.push({ kind: "items", access: type.access, place: typed.place });
                }
            }

            return values;
        }
        const target = type.target;
        const sources = type.access === "write" ? listWritablePlaces() : places;
        for (const typed of sources) {
            // R32: a `*` reference to a function type cannot take a closure that writes its captures.
            if (isSameType(typed.type, target) && canBorrow(typed) && (type.access === "write" || isClosureAssignable(target, typed.type))) {
                values.push({ kind: "borrow", access: type.access, place: typed.place });
            }
        }

        return values;
    };
    const buildArguments = (parameters: Parameter[], typeArguments: Map<string, Type>, seed: number): Argument[] | undefined => {
        const callArguments: Argument[] = [];
        for (const [index, parameter] of parameters.entries()) {
            const parameterType = substituteType(parameter.type, typeArguments);
            const candidates = parameter.owned
                ? listPlaces()
                      .filter((typed) => isSameType(typed.type, parameterType) && canMove(typed))
                      .map((typed): Expression => ({ kind: "place", place: typed.place }))
                : listValuesOfType(parameterType, seed + index);
            const value = pick(candidates, seed + index * 5);
            if (!value) {
                return undefined;
            }
            callArguments.push({ moved: parameter.owned, value });
        }

        return callArguments;
    };
    // An owned parameter takes an unconsumed name of the current scope. If there is none, a new value, such as `Box(1)`,
    // is declared for the call and hidden afterwards.
    const buildArgumentsDeclaringOwned = (parameters: Parameter[], seed: number): Argument[] | undefined => {
        const callArguments: Argument[] = [];
        for (const [index, parameter] of parameters.entries()) {
            if (!parameter.owned) {
                const value = pick(listValuesOfType(parameter.type, seed + index), seed + index * 5);
                if (!value) {
                    return undefined;
                }
                callArguments.push({ moved: false, value });
                continue;
            }
            let chosen = pick(
                listBindings().filter((binding) => isSameType(binding.type, parameter.type) && canConsume(binding)),
                seed + index,
            );
            if (!chosen) {
                const fresh = pick(
                    listValuesOfType(parameter.type, seed + index).filter((value) => value.kind !== "place"),
                    seed,
                );
                if (!fresh) {
                    return undefined;
                }
                chosen = declare(false, fresh, parameter.type, undefined, false);
                chosen.hidden = true;
            }
            callArguments.push({ moved: true, value: { kind: "place", place: nameOf(chosen.name) } });
        }
        // An argument cannot read a name that an earlier argument moved (R4).
        const movedNames = new Set(callArguments.flatMap((argument) => (argument.moved && argument.value.kind === "place" ? [getRootName(argument.value.place)] : [])));
        const readsMovedName = callArguments.some((argument) => !argument.moved && listRootNames(argument.value).some((name) => movedNames.has(name)));

        return readsMovedName ? undefined : callArguments;
    };
    const registerErrorDefer = (binding: Binding): void => {
        getCurrentScope().statements.push({ kind: "defer", statement: { kind: binding.type.kind === "file" ? "close" : "free", name: binding.name, line: 0 }, line: 0, onError: true });
        binding.errorDeferred = true;
        // A mistake: the `errdefer` stands where a `defer` was needed, so the owner leaks on every other exit.
        if (roll(mistakePercent)) {
            binding.deferred = true;
        }
    };
    const declare = (mutable: boolean, value: Expression, type: Type, arena?: string, canBeDeferred = true): Binding => {
        const name = nameSource.createName();
        pushStatement({ kind: "declare", mutable, name, value, line: 0 });
        const binding: Binding = { ...createBinding(name, type, mutable, scopes.length), arena };
        getCurrentScope().bindings.push(binding);
        const canDefer = canBeDeferred && canDeferType(type);
        if (canDefer && roll(deferPercent)) {
            pushStatement({ kind: "defer", statement: { kind: type.kind === "file" ? "close" : "free", name, line: 0 }, line: 0, onError: false });
            binding.deferred = true;
        } else if (canDefer && body.fallible && roll(errorDeferPercent)) {
            registerErrorDefer(binding);
        }

        return binding;
    };
    const pushCallResult = (call: Expression, type: Type, mutable: boolean, arena?: string): void => {
        if (type.kind === "unit") {
            pushStatement({ kind: "expression", value: call, line: 0 });
        } else {
            declare(mutable, call, type, arena);
        }
    };

    // Owners that the body still holds on this path, from the outer scope to the inner one.
    const listHeldOwners = (): Binding[] => listBindings().filter((binding) => isOwnerType(binding.type) && !binding.consumed && !binding.external);
    // R45: an error leaves every enclosing block. Every owner must be covered by `defer` or `errdefer` before a `try`.
    // An owner of the current scope gets an `errdefer` now. Rarely, the `errdefer` is left out by mistake.
    // An uncovered owner of an outer scope skips the `try`, except rarely by mistake.
    const prepareErrorExit = (movedNames: Set<string>): boolean => {
        for (const binding of listHeldOwners()) {
            if (binding.deferred || binding.errorDeferred || movedNames.has(binding.name)) {
                continue;
            }
            if (binding.depth === scopes.length && canDeferType(binding.type) && !roll(mistakePercent)) {
                registerErrorDefer(binding);
            } else if (!roll(mistakePercent)) {
                return false;
            }
        }

        return true;
    };
    // Calls of a fallible function need `try`.
    let failingExitCount = 0;
    const pushFunctionCall = (callee: FunctionDeclaration, callArguments: Argument[], type: Type, mutable: boolean, arena?: string): void => {
        const call: Extract<Expression, { kind: "call" }> = { kind: "call", callee: callee.name, arguments: callArguments, id: 0 };
        if (!callee.fallible) {
            pushCallResult(call, type, mutable, arena);
            return;
        }
        const movedNames = new Set(callArguments.flatMap((argument) => (argument.value.kind === "place" && argument.value.place.kind === "name" ? [argument.value.place.name] : [])));
        if (!prepareErrorExit(movedNames)) {
            return;
        }
        failingExitCount += 1;
        pushCallResult({ kind: "try", call }, type, mutable, arena);
    };
    const buildCall = (operation: Operation, pool: FunctionDeclaration[], mutable: boolean): void => {
        const callee = pick(pool.filter(canCall), operation.second);
        const callArguments = callee ? buildArguments(callee.parameters, new Map(), operation.third) : undefined;
        if (callee && callArguments) {
            pushFunctionCall(callee, callArguments, callee.resultType, mutable);
        }
    };

    // The statements that consume an owner: `close`, a `drain` loop that closes every file, or `free`.
    const createRelease = (binding: Binding): Statement[] => {
        if (binding.type.kind === "file") {
            return [{ kind: "close", name: binding.name, line: 0 }];
        }
        if (containsFile(binding.type)) {
            const element = nameSource.createName();
            const body: Statement[] = roll(forgetPercent) ? [] : [{ kind: "close", name: element, line: 0 }];

            return [{ kind: "for", binding: element, iterable: { kind: "place", place: nameOf(binding.name) }, body, line: 0, endLine: 0, id: 0, drain: true }];
        }

        return [{ kind: "free", name: binding.name, line: 0 }];
    };
    const releaseNow = (binding: Binding): void => {
        binding.consumed = true;
        getCurrentScope().statements.push(...createRelease(binding));
    };
    // R37: consumes every owner that the scope still holds. Some releases are forgotten, and some land too early.
    const releaseScope = (scope: Scope): void => {
        for (const binding of [...scope.bindings].reverse()) {
            if (!isOwnerType(binding.type) || binding.consumed || binding.deferred || binding.external) {
                continue;
            }
            binding.consumed = true;
            if (roll(forgetPercent)) {
                continue;
            }
            const release = createRelease(binding);
            const declaration = scope.statements.findIndex((statement) => statement.kind === "declare" && statement.name === binding.name);
            const position = roll(earlyPercent) ? declaration + 1 + (diceState % (scope.statements.length - declaration)) : scope.statements.length;
            scope.statements.splice(position, 0, ...release);
        }
    };
    const closeScope = (): void => {
        if (!getCurrentScope().exited) {
            releaseScope(getCurrentScope());
        }
        const closed = scopes.pop() as Scope;
        const parent = getCurrentScope();
        switch (closed.kind) {
            case "block":
                parent.statements.push({ kind: "block", body: closed.statements, line: 0, endLine: 0 });
                break;
            case "then":
                parent.statements.push({ kind: "if", then: closed.statements, otherwise: null, line: 0, thenEndLine: 0, otherwiseEndLine: 0 });
                break;
            case "otherwise":
                parent.statements.push({ kind: "if", then: closed.thenStatements, otherwise: closed.statements, line: 0, thenEndLine: 0, otherwiseEndLine: 0 });
                break;
            case "while":
                parent.statements.push({ kind: "while", body: closed.statements, line: 0, endLine: 0 });
                break;
            case "for": {
                const loop = closed.loop as { binding: string; iterable: Expression; drain: boolean };
                parent.statements.push({ kind: "for", binding: loop.binding, iterable: loop.iterable, body: closed.statements, line: 0, endLine: 0, id: 0, drain: loop.drain });
                break;
            }
            case "arm": {
                // Each case needs one arm (R50). The arms that the operations did not reach get a short body.
                const match = closed.match as MatchState;
                recordArm(match, closed);
                while (match.arms.length < match.union.fields.length) {
                    openArm(match);
                    releaseScope(getCurrentScope());
                    recordArm(match, scopes.pop() as Scope);
                }
                parent.statements.push({ kind: "match", access: match.access, place: match.place, arms: match.arms, line: 0, endLine: 0 });
                finishHold(match);
                break;
            }
        }
    };
    const recordArm = (match: MatchState, scope: Scope): void => {
        const field = match.union.fields[match.arms.length] as { name: string };
        match.arms.push({ caseName: field.name, binding: (scope.bindings[0] as Binding).name, body: scope.statements, line: 0, endLine: 0 });
    };
    // Starts the arm of the next case. Its body starts by reading or writing through the binding, or by storing it in the holder.
    const openArm = (match: MatchState): void => {
        const field = match.union.fields[match.arms.length] as { name: string; type: Type };
        const binding = createBinding(nameSource.createName(), { kind: "reference", access: match.access, target: field.type }, false, scopes.length + 1);
        scopes.push({ ...createScope("arm"), bindings: [binding], match });
        if (match.hold && match.hold.caseIndex === match.arms.length) {
            pushStatement({ kind: "assign", target: nameOf(match.hold.holder), value: { kind: "place", place: nameOf(binding.name) }, line: 0 });
            return;
        }
        if (!roll(70)) {
            return;
        }
        const places: TypedPlace[] = [];
        expandPlace(nameOf(binding.name), binding.type, false, true, places);
        if (match.access === "write") {
            const target = pick(
                places.filter((typed) => typed.writable && !isOwnerType(typed.type)),
                diceState,
            );
            const value = target ? pick(listValuesOfType(target.type, diceState), diceState) : undefined;
            if (target && value) {
                pushStatement({ kind: "assign", target: target.place, value, line: 0 });
            }
            return;
        }
        const read = pick(
            places.filter((typed) => hasDereference(typed.place) && !isMoving(typed.type)),
            diceState,
        );
        if (read) {
            declare(false, { kind: "place", place: read.place }, read.type);
        }
    };
    // `match` on a union, as the start of its first arm. Rarely, an outer name holds the binding of one arm past the `match`.
    const openMatch = (access: Access, operation: Operation): void => {
        if (scopes.length > maximumDepth) {
            return;
        }
        const sources = (access === "write" ? listWritablePlaces() : listPlaces()).filter((typed) => isUnion(typed.type));
        let matched = pick(sources, operation.second);
        if (!matched) {
            const declared = declareUnion(operation, true);
            if (!declared) {
                return;
            }
            matched = { place: nameOf(declared.name), type: declared.type, writable: true };
        }
        const union = findStructure((matched.type as { name: string }).name);
        const match: MatchState = { access, place: matched.place, union, arms: [], hold: null };
        if (access === "read" && matched.place.kind === "name" && roll(holdPercent)) {
            const caseIndex = diceState % union.fields.length;
            const holderType = readOf((union.fields[caseIndex] as { type: Type }).type);
            const value = pick(listValuesOfType(holderType, operation.third), operation.third);
            if (value) {
                match.hold = { holder: declare(true, value, holderType).name, caseIndex };
            }
        }
        openArm(match);
    };
    // After a `match` that stored a binding in a holder: sometimes reassigns or frees the union, then reads through the holder.
    const finishHold = (match: MatchState): void => {
        if (!match.hold) {
            return;
        }
        const holder = findBinding(match.hold.holder) as Binding;
        const target = match.place.kind === "name" ? findBinding(match.place.name) : undefined;
        if (target && roll(50)) {
            if (isOwnerType(target.type)) {
                if (canConsume(target)) {
                    releaseNow(target);
                }
            } else if (target.mutable) {
                const value = buildVariant(match.union, diceState, 0);
                if (value) {
                    pushStatement({ kind: "assign", target: match.place, value, line: 0 });
                }
            }
        }
        const places: TypedPlace[] = [];
        expandPlace(nameOf(holder.name), holder.type, false, true, places);
        const read = pick(
            places.filter((typed) => typed.type.kind === "int"),
            diceState,
        );
        if (read) {
            declare(false, { kind: "place", place: read.place }, intType);
        }
    };
    const declareUnion = (operation: Operation, mutable: boolean): Binding | undefined => {
        const union = pick(unionStructures, operation.second) as StructureDeclaration;
        const value = buildVariant(union, operation.third, 0);

        return value ? declare(mutable, value, { kind: "structure", name: union.name }) : undefined;
    };
    // R45: an exit leaves every enclosing block. Releases every owner that no `defer` releases on this exit, from the inner block out.
    // Rarely, one is forgotten.
    const releaseForExit = (isError: boolean): void => {
        for (const binding of listHeldOwners().reverse()) {
            if (binding.deferred || (isError && binding.errorDeferred) || roll(forgetPercent)) {
                continue;
            }
            getCurrentScope().statements.push(...createRelease(binding));
        }
    };
    // The value of an early `return`. The locals are released before it, so it reads only the parameters that are not owned.
    const exitValues: Expression[] = [];
    const buildExitValue = (seed: number): Expression | undefined => {
        const request = resultRequest as ResultRequest;
        isBuildingExitValue = true;
        try {
            if (request.arena && request.type.kind === "reference") {
                const target = request.type.target;
                const value = target.kind === "structure" ? buildLiteral(target.name, seed, 0) : pick(listValuesOfType(target, seed), seed);

                return value ? { kind: "create", access: request.type.access, owner: request.arena, value, id: 0 } : undefined;
            }
            // A moving value can be moved out of a name only (R3, R18).
            const candidates = listResultCandidates(request.type, listPlaces(), canMove).filter(
                (candidate) => (candidate.kind !== "borrow" || hasDereference(candidate.place)) && (candidate.kind !== "place" || candidate.place.kind === "name" || !isMoving(request.type)),
            );
            if (request.type.kind === "box") {
                candidates.push(...listValuesOfType(request.type, seed).filter((value) => value.kind === "box"));
            }

            return pick(candidates, seed);
        } finally {
            isBuildingExitValue = false;
        }
    };
    // `return` or `fail;`, after the releases that the exit needs. Wrapped in `if ? { }`, or at the end of the current scope, which it closes.
    const emitExit = (kind: "return" | "fail", isWrapped: boolean, seed: number): boolean => {
        if ((kind === "return" && body.kind !== "function") || (kind === "fail" && !body.fallible)) {
            return false;
        }
        let value: Expression | null = null;
        if (kind === "return" && resultRequest) {
            value = buildExitValue(seed) ?? null;
            if (!value) {
                return false;
            }
            exitValues.push(value);
        }
        // An exit at the end of a plain block would make the code after the block unreachable.
        if (isWrapped || scopes.length === 1 || getCurrentScope().kind === "block") {
            scopes.push(createScope("then"));
        }
        releaseForExit(kind === "fail");
        getCurrentScope().statements.push(kind === "return" ? { kind: "return", value, line: 0 } : { kind: "fail", line: 0 });
        getCurrentScope().exited = true;
        closeScope();
        if (kind === "fail") {
            failingExitCount += 1;
        }

        return true;
    };

    const openScope = (kind: ScopeKind): void => {
        if (scopes.length <= maximumDepth) {
            scopes.push(createScope(kind));
        }
    };
    const openLoop = (binding: string, type: Type, iterable: Expression, drain: boolean): void => {
        if (scopes.length <= maximumDepth) {
            scopes.push({ ...createScope("for"), bindings: [createBinding(binding, type, false, scopes.length + 1)], loop: { binding, iterable, drain } });
        }
    };

    const applyResourceOperation = (operation: Operation, mutable: boolean): void => {
        switch (operation.extra % 8) {
            case 0:
                declare(mutable, { kind: "open" }, fileType);
                break;
            case 1: {
                // Releases an owner now. If a reference into it is used later, this is a release too early.
                const chosen = pick(
                    listBindings().filter((binding) => isOwnerType(binding.type) && canConsume(binding)),
                    operation.second,
                );
                if (chosen) {
                    releaseNow(chosen);
                }
                break;
            }
            case 2: {
                const first = pick(listValuesOfType(fileType, operation.third), operation.second) as Expression;
                const elements: Expression[] = operation.third % 2 === 0 ? [first] : [first, { kind: "open" }];
                declare(mutable, { kind: "list", elements }, listOf(fileType));
                break;
            }
            case 3: {
                const list = pick(
                    listWritablePlaces().filter((typed) => isSameType(typed.type, listOf(fileType))),
                    operation.second,
                );
                if (list) {
                    pushStatement({ kind: "append", list: list.place, value: pick(listValuesOfType(fileType, operation.third), operation.third) as Expression, line: 0 });
                }
                break;
            }
            case 4: {
                const lists = listBindings().filter((binding) => binding.type.kind === "list" && canConsume(binding));
                const fileLists = lists.filter((binding) => containsFile(binding.type));
                const chosen = pick(operation.first % 3 === 0 || fileLists.length === 0 ? lists : fileLists, operation.second);
                if (chosen && chosen.type.kind === "list" && scopes.length <= maximumDepth) {
                    chosen.consumed = true;
                    openLoop(nameSource.createName(), chosen.type.element, { kind: "place", place: nameOf(chosen.name) }, true);
                }
                break;
            }
            case 5: {
                // `replace` is the way to overwrite an owner (R38). Sometimes its result is dropped, which leaks an owner (R37).
                const targets = listWritablePlaces().filter((typed) => typed.type.kind !== "function" && typed.type.kind !== "parameter");
                const owners = targets.filter((typed) => isOwnerType(typed.type));
                const target = pick(owners.length > 0 && operation.first % 3 !== 0 ? owners : targets, operation.second);
                const value = target
                    ? pick(
                          listValuesOfType(target.type, operation.third).filter((candidate) => candidate.kind !== "place" || formatPlace(candidate.place) !== formatPlace(target.place)),
                          operation.third,
                      )
                    : undefined;
                if (!target || !value) {
                    break;
                }
                const replace: Expression = { kind: "replace", place: target.place, value };
                if (roll(10)) {
                    pushStatement({ kind: "expression", value: replace, line: 0 });
                } else {
                    declare(mutable, replace, target.type);
                }
                break;
            }
            case 6: {
                const file = pick(
                    listPlaces().filter((typed) => typed.type.kind === "file"),
                    operation.second,
                );
                if (file) {
                    const size: Expression = { kind: "size", place: file.place };
                    declare(mutable, operation.third % 3 === 0 ? { kind: "add", left: size, right: { kind: "literal", value: 1 } } : size, intType);
                }
                break;
            }
            default: {
                const pool = functions.filter((candidate) => candidate.typeParameters.length === 0 && (mentionsFile(candidate.resultType) || candidate.parameters.some((parameter) => mentionsFile(parameter.type))));
                buildCall(operation, pool, mutable);
                break;
            }
        }
    };

    const findOrDeclareArena = (operation: Operation): TypedPlace => {
        const arena = pick(
            listPlaces().filter((typed) => typed.type.kind === "hidden"),
            operation.second,
        );
        if (arena) {
            return arena;
        }
        const binding = declare(true, newArena, arenaType);

        return { place: nameOf(binding.name), type: arenaType, writable: true };
    };
    // Creates one to three leaves in an arena, then maybe a `Pair` over two of them, then maybe a `Quad` over two pairs.
    const buildArenaTree = (operation: Operation, mutable: boolean): void => {
        const arena = findOrDeclareArena(operation);
        const arenaPath = formatPlace(arena.place);
        const leaves: Expression[] = [];
        for (let index = 0; index < 1 + (operation.first % 3); index += 1) {
            const access = (operation.second + index) % 3 === 0 ? "write" : "read";
            const isInt = (operation.third + index) % 5 === 0;
            const value = isInt ? pick(listValuesOfType(intType, operation.third + index), operation.third + index) : buildLiteral("Point", operation.third + index, 0);
            if (!value) {
                continue;
            }
            const leaf = declare(mutable, { kind: "create", access, owner: arena.place, value, id: 0 }, { kind: "reference", access, target: isInt ? intType : pointType }, arenaPath);
            if (!isInt) {
                leaves.push(access === "read" ? { kind: "place", place: nameOf(leaf.name) } : { kind: "borrow", access: "read", place: { kind: "dereference", of: nameOf(leaf.name) } });
            }
        }
        const [start, end] = leaves;
        if (!start || !end || operation.first % 2 !== 0) {
            return;
        }
        const pairs = listPlaces().filter((typed) => typed.place.kind === "name" && isSameType(typed.type, readOf(pairType)) && findBinding(typed.place.name)?.arena === arenaPath);
        const pair = declare(false, { kind: "create", access: "read", owner: arena.place, value: { kind: "structure", typeName: "Pair", fields: [{ name: "start", value: start }, { name: "end", value: end }] }, id: 0 }, readOf(pairType), arenaPath);
        const other = pick(pairs, operation.third)?.place ?? nameOf(pair.name);
        if (operation.third % 2 === 0) {
            const fields = [
                { name: "left", value: { kind: "place", place: other } as Expression },
                { name: "right", value: { kind: "place", place: nameOf(pair.name) } as Expression },
            ];
            declare(false, { kind: "create", access: operation.second % 4 === 0 ? "write" : "read", owner: arena.place, value: { kind: "structure", typeName: "Quad", fields }, id: 0 }, operation.second % 4 === 0 ? writeOf(quadType) : readOf(quadType), arenaPath);
        }
    };
    const applyArenaOperation = (operation: Operation, mutable: boolean): void => {
        const arenaBindings = (): Binding[] => listBindings().filter((binding) => binding.type.kind === "hidden" && canConsume(binding));
        switch (operation.extra % 6) {
            case 0:
                declare(mutable, newArena, arenaType);
                break;
            case 1:
                buildArenaTree(operation, mutable);
                break;
            case 2: {
                // Holds several values of the arena at once: reads two, or writes one through a `createMutable` result.
                if (operation.first % 2 === 0) {
                    const ints = listPlaces().filter((typed) => typed.type.kind === "int" && isArenaCell(typed));
                    const left = pick(ints, operation.second);
                    const right = pick(ints, operation.third);
                    if (left && right) {
                        declare(mutable, { kind: "add", left: { kind: "place", place: left.place }, right: { kind: "place", place: right.place } }, intType);
                    }
                } else {
                    const target = pick(
                        listWritablePlaces().filter((typed) => typed.type.kind === "int" && isArenaCell(typed)),
                        operation.second,
                    );
                    if (target) {
                        pushStatement({ kind: "assign", target: target.place, value: pick(listValuesOfType(intType, operation.third), operation.third) as Expression, line: 0 });
                    }
                }
                break;
            }
            case 3: {
                // Frees an arena. A later read of one of its values is a use after free.
                const arena = pick(arenaBindings(), operation.second);
                if (!arena) {
                    break;
                }
                releaseNow(arena);
                const cell = pick(
                    listPlaces().filter((typed) => typed.type.kind === "int" && findBinding(getRootName(typed.place))?.arena === arena.name),
                    operation.third,
                );
                if (cell && roll(30)) {
                    declare(mutable, { kind: "place", place: cell.place }, intType);
                }
                break;
            }
            case 4: {
                const arena = pick(arenaBindings(), operation.second);
                if (arena) {
                    declare(mutable, { kind: "place", place: nameOf(arena.name) }, arenaType);
                }
                break;
            }
            default: {
                const pool = [...context.arenaFunctions, ...functions.filter(mentionsArena)];
                const broken = context.arenaFunctions.find((candidate) => brokenArenaFunctions.has(candidate.name));
                const callee = broken && operation.first % 4 === 0 ? broken : pick(pool, operation.second);
                if (!callee) {
                    break;
                }
                findOrDeclareArena(operation);
                const typeParameter = callee.typeParameters[0];
                const typeArguments = typeParameter ? new Map([[typeParameter.name, pick(arenaTypeArgumentPalette, operation.first) as Type]]) : new Map<string, Type>();
                const callArguments = buildArguments(callee.parameters, typeArguments, operation.third);
                if (callArguments) {
                    pushFunctionCall(callee, callArguments, substituteType(callee.resultType, typeArguments), mutable, "call");
                }
                break;
            }
        }
    };

    const applyExitOperation = (operation: Operation, mutable: boolean): void => {
        const isWrapped = operation.first % 3 !== 0;
        switch (operation.kind % 6) {
            case 0:
            case 1:
                if (!emitExit("return", isWrapped, operation.third)) {
                    emitExit("fail", isWrapped, operation.third);
                }
                break;
            case 2:
                emitExit("fail", isWrapped, operation.third);
                break;
            case 3:
            case 4: {
                const pool = [...functions, ...context.recursiveFunctions].filter((candidate) => candidate.fallible && canCall(candidate));
                const callee = pick(pool, operation.second);
                const callArguments = callee ? buildArgumentsDeclaringOwned(callee.parameters, operation.third) : undefined;
                if (callee && callArguments) {
                    pushFunctionCall(callee, callArguments, callee.resultType, mutable);
                } else {
                    emitExit("return", isWrapped, operation.third);
                }
                break;
            }
            default: {
                const chosen = pick(
                    listBindings().filter((binding) => canConsume(binding) && canDeferType(binding.type)),
                    operation.second,
                );
                if (chosen && body.fallible) {
                    registerErrorDefer(chosen);
                }
                break;
            }
        }
    };
    const applyUnionOperation = (operation: Operation, mutable: boolean): void => {
        switch (operation.kind % 6) {
            case 0:
                declareUnion(operation, mutable);
                break;
            case 1: {
                // Another case replaces the whole value. An owner is overwritten only by mistake (R38).
                const allowMistake = roll(mistakePercent);
                const target = pick(
                    listWritablePlaces().filter((typed) => isUnion(typed.type) && (allowMistake || !isOwnerType(typed.type))),
                    operation.second,
                );
                const value = target ? buildVariant(findStructure((target.type as { name: string }).name), operation.third, 0) : undefined;
                if (target && value) {
                    pushStatement({ kind: "assign", target: target.place, value, line: 0 });
                }
                break;
            }
            case 5: {
                const chosen = pick(
                    listBindings().filter((binding) => isUnion(binding.type) && isOwnerType(binding.type) && canConsume(binding)),
                    operation.second,
                );
                if (chosen) {
                    releaseNow(chosen);
                } else {
                    declareUnion(operation, mutable);
                }
                break;
            }
            default:
                openMatch(operation.first % 2 === 0 ? "read" : "write", operation);
                break;
        }
    };
    // A call of a recursive function. A body calls itself behind `if ? { }`, so a run without choices left ends.
    const pushSelfCall = (self: FunctionDeclaration, seed: number, mutable: boolean): void => {
        scopes.push(createScope("then"));
        const callArguments = buildArgumentsDeclaringOwned(self.parameters, seed);
        if (callArguments) {
            pushFunctionCall(self, callArguments, self.resultType, mutable);
        }
        closeScope();
    };
    const applyRecursionOperation = (operation: Operation, mutable: boolean): void => {
        if (body.self && operation.first % 2 === 0) {
            pushSelfCall(body.self, operation.third, mutable);
            return;
        }
        const callee = pick(context.recursiveFunctions.filter(canCall), operation.second);
        if (!callee) {
            return;
        }
        if (mentionsArena(callee)) {
            findOrDeclareArena(operation);
        }
        const callArguments = buildArgumentsDeclaringOwned(callee.parameters, operation.third);
        if (callArguments) {
            pushFunctionCall(callee, callArguments, callee.resultType, mutable, listResultPlaces(callee).some(({ fresh }) => fresh) ? "call" : undefined);
        }
    };

    // A simple value of a type for the operations of slices 14 and 15: literals, so the value reads no place that a reference
    // of the operation still holds. A reference points at a new `var`.
    const buildSimpleValue = (type: Type, seed: number): Expression | undefined => {
        if (type.kind === "int") {
            return { kind: "literal", value: seed % 10 };
        }
        if (type.kind === "structure" && !isUnion(type)) {
            const fields: { name: string; value: Expression }[] = [];
            for (const [index, field] of findStructure(type.name).fields.entries()) {
                const value = buildSimpleValue(field.type, seed + index);
                if (!value) {
                    return undefined;
                }
                fields.push({ name: field.name, value });
            }

            return { kind: "structure", typeName: type.name, fields };
        }
        if (type.kind === "reference") {
            const target = buildSimpleValue(type.target, seed);

            return target ? { kind: "borrow", access: type.access, place: nameOf(declare(true, target, type.target).name) } : undefined;
        }

        return pick(listValuesOfType(type, seed), seed);
    };
    const assignSimpleValue = (typed: TypedPlace, seed: number): void => {
        const value = buildSimpleValue(typed.type, seed);
        if (value) {
            pushStatement({ kind: "assign", target: typed.place, value, line: 0 });
        }
    };
    const readPlace = (typed: TypedPlace): void => {
        declare(false, { kind: "place", place: typed.place }, typed.type);
    };
    // `writable`: the base can be written. The places behind a write reference in it can be written anyway.
    const listPlacesUnder = (base: Place, type: Type, writable: boolean): TypedPlace[] => {
        const places: TypedPlace[] = [];
        expandPlace(base, type, writable, true, places);

        return places.filter((typed) => !isOwnerType(typed.type) && typed.type.kind !== "function");
    };
    // The structure that a reference parameter of a slice 14 function points at: an existing place, or a new `var`.
    // Sometimes the argument goes through a reference to it, which is a reborrow such as `&v5.*`.
    type FieldResultTarget = { base: Place; type: Type; writable: boolean; holder: Binding | null };
    const holders: Binding[] = [];
    const chooseFieldResultTarget = (access: Access, type: Type, seed: number): FieldResultTarget | undefined => {
        if (type.kind !== "structure") {
            return undefined;
        }
        const existing = (access === "write" ? listWritablePlaces() : listPlaces()).filter((typed) => isSameType(typed.type, type) && canBorrow(typed) && !hasIndex(typed.place));
        // A place behind a reference, such as a `&Point` parameter, makes the argument a reborrow: `&v0.*`.
        let chosen = seed % 3 === 0 ? pick(existing.filter((typed) => hasDereference(typed.place)), seed) ?? pick(existing, seed) : undefined;
        if (!chosen) {
            const literal = buildSimpleValue(type, seed);
            if (!literal) {
                return undefined;
            }
            chosen = { place: nameOf(declare(true, literal, type).name), type, writable: true };
        }
        if (roll(40)) {
            // A `var` write reference mostly, so the code can reuse it or give it a new target later.
            const holder = declare(access === "write" ? !roll(25) : roll(50), { kind: "borrow", access, place: chosen.place }, { kind: "reference", access, target: type });
            holders.push(holder);

            return { base: { kind: "dereference", of: nameOf(holder.name) }, type, writable: access === "write", holder };
        }

        return { base: chosen.place, type, writable: chosen.writable, holder: null };
    };
    // Slice 14: a call whose result names one field, such as `val v3 = p0(&v2.*);`. While the result is still in use,
    // the code writes another field of the same value (allowed by R52), the named field or the whole value (rejected), or gives
    // the reference that the argument went through a new target. Then it uses the result, and then reuses the reference.
    const applyFieldResultOperation = (operation: Operation): void => {
        const callee = pick(context.fieldResultFunctions, operation.second);
        const kept = callee && listResultPlaces(callee)[0];
        if (!callee || !kept) {
            return;
        }
        const subjectName = kept.path.split(".")[0];
        let subject: FieldResultTarget | undefined;
        const callArguments: Argument[] = [];
        for (const [index, parameter] of callee.parameters.entries()) {
            const seed = operation.first + index * 11;
            if (parameter.type.kind !== "reference") {
                const value = buildSimpleValue(parameter.type, seed);
                if (!value) {
                    return;
                }
                callArguments.push({ moved: false, value });
                continue;
            }
            const target = chooseFieldResultTarget(parameter.type.access, parameter.type.target, seed);
            if (!target) {
                return;
            }
            callArguments.push({ moved: false, value: { kind: "borrow", access: parameter.type.access, place: target.base } });
            if (parameter.name === subjectName) {
                subject = target;
            }
        }
        if (!subject) {
            return;
        }
        const held = declare(false, { kind: "call", callee: callee.name, arguments: callArguments, id: 0 }, callee.resultType);
        const keptPlace = listKeptFields(kept.path).reduce((place: Place, field): Place => ({ kind: "field", of: place, field }), subject.base);
        const under = listPlacesUnder(subject.base, subject.type, subject.writable);
        const keptPlaces = under.filter((typed) => isOverlapping(typed.place, keptPlace) && formatPlace(typed.place).length >= formatPlace(keptPlace).length);
        const disjoint = under.filter((typed) => !isOverlapping(typed.place, keptPlace) && formatPlace(typed.place) !== formatPlace(subject.base));
        const writeOrRead = (typed: TypedPlace | undefined): void => {
            if (typed && typed.writable) {
                assignSimpleValue(typed, operation.third);
            } else if (typed) {
                readPlace(typed);
            }
        };
        // Out of 20: 11 another field, 2 the named field, 1 the whole value, 2 a new target for the reference, 4 nothing.
        const variant = (operation.kind + operation.third) % 20;
        if (variant <= 10) {
            writeOrRead(pick(disjoint, operation.second));
        } else if (variant <= 12) {
            writeOrRead(pick(keptPlaces, operation.second));
        } else if (variant === 13 && subject.writable) {
            assignSimpleValue({ place: subject.base, type: subject.type, writable: true }, operation.third);
        } else if (variant <= 15 && subject.holder?.mutable) {
            const holderType = subject.holder.type as Extract<Type, { kind: "reference" }>;
            const literal = buildSimpleValue(holderType.target, operation.third);
            if (literal) {
                const fresh = declare(true, literal, holderType.target);
                pushStatement({ kind: "assign", target: nameOf(subject.holder.name), value: { kind: "borrow", access: holderType.access, place: nameOf(fresh.name) }, line: 0 });
            }
        }
        const use = pick(
            listPlacesUnder(nameOf(held.name), held.type, false).filter((typed) => typed.type.kind === "int" && hasDereference(typed.place)),
            operation.second,
        );
        if (use && use.writable && roll(50)) {
            assignSimpleValue(use, operation.third + 1);
        } else if (use) {
            readPlace(use);
        }
        // Later operations leave the result and the references alone, so the statements above decide the verdict.
        held.hidden = true;
        if (subject.holder && roll(60)) {
            writeOrRead(pick(keptPlaces, operation.third));
        }
        for (const holder of holders) {
            holder.hidden = true;
        }
    };

    // Slice 15: closures that capture places. The root is a counter behind a write reference (`v1.* = v1.* + v4`), a structure,
    // a structure behind a write reference, or an existing place. One closure writes a leaf. A second one writes or reads another
    // leaf, or rarely the same one (rejected). Between the calls, the code uses a third leaf, reads the written leaf (rejected),
    // or gives the root a new value: a new target for a reference (allowed), or a new structure (rejected).
    const applyPlaceClosureOperation = (operation: Operation, mutable: boolean): void => {
        const structureType = operation.third % 2 === 0 ? pointType : lineType;
        const setup = operation.second % 4;
        let base: TypedPlace | undefined;
        let holder: Binding | null = null;
        let root: Binding | null = null;
        if (setup === 3) {
            base = pick(
                listWritablePlaces().filter((typed) => (typed.type.kind === "int" || isSameType(typed.type, pointType) || isSameType(typed.type, lineType)) && typed.place.kind !== "name" && !hasIndex(typed.place)),
                operation.first,
            );
        }
        if (!base && setup === 0) {
            const counter = declare(true, { kind: "literal", value: operation.first % 10 }, intType);
            holder = declare(mutable || roll(20), { kind: "borrow", access: "write", place: nameOf(counter.name) }, writeOf(intType));
            base = { place: { kind: "dereference", of: nameOf(holder.name) }, type: intType, writable: true };
        }
        if (!base) {
            const literal = buildSimpleValue(structureType, operation.third);
            if (!literal) {
                return;
            }
            root = declare(true, literal, structureType);
            base = { place: nameOf(root.name), type: structureType, writable: true };
            if (setup === 2) {
                holder = declare(mutable || roll(20), { kind: "borrow", access: "write", place: base.place }, writeOf(structureType));
                base = { place: { kind: "dereference", of: nameOf(holder.name) }, type: structureType, writable: true };
                root = null;
            }
        }
        const leaves = listPlacesUnder(base.place, base.type, base.writable).filter((typed) => typed.type.kind === "int" && typed.writable);
        const first = pick(leaves, operation.first);
        if (!first) {
            return;
        }
        // Out of 20: 6 use a third leaf between the calls, 1 reads the written leaf, 4 give the root a new value, 7 do nothing,
        // 2 let the second closure share the leaf of the first.
        const mode = (operation.kind + operation.third) % 20;
        const isShared = mode >= 18;
        const others = leaves.filter((typed) => formatPlace(typed.place) !== formatPlace(first.place));
        const second = isShared || others.length === 0 ? first : (pick(others, operation.second) as TypedPlace);
        const third = pick(
            others.filter((typed) => formatPlace(typed.place) !== formatPlace(second.place)),
            operation.third,
        );
        const declareClosure = (closure: Extract<Expression, { kind: "closure" }>, result: Type): Binding => {
            const writes = listCaptureModes(closure, listBindings(), features.capturesPlaces).some((captureMode) => captureMode === "write");

            return declare(writes, closure, { kind: "function", parameters: closure.parameters.map((parameter) => parameter.type), result, writes, owns: false });
        };
        const declareWriter = (target: Place, withParameter: boolean): Binding => {
            const parameter = withParameter ? nameSource.createName() : null;
            const amount: Expression = parameter ? { kind: "place", place: nameOf(parameter) } : { kind: "literal", value: 1 };
            const body: Statement[] = [{ kind: "assign", target, value: { kind: "add", left: { kind: "place", place: target }, right: amount }, line: 0 }];

            return declareClosure({ kind: "closure", moves: [], parameters: parameter ? [{ name: parameter, type: intType }] : [], body, result: null, line: 0, endLine: 0 }, { kind: "unit" });
        };
        const callClosure = (closure: Binding, seed: number): void => {
            const type = closure.type as Extract<Type, { kind: "function" }>;
            const callArguments: Argument[] = type.parameters.map((_, index) => ({ moved: false, value: { kind: "literal", value: (seed + index) % 10 } }));
            pushCallResult({ kind: "call", callee: closure.name, arguments: callArguments, id: 0 }, type.result, false);
        };
        const writer = declareWriter(first.place, operation.first % 3 !== 0);
        // With one leaf only, a second closure shares it, so it comes only in the rejected mode.
        const secondKind = others.length === 0 && !isShared ? 3 : operation.first % 4;
        let partner: Binding | null = null;
        if (secondKind <= 1) {
            partner = declareWriter(second.place, secondKind === 0);
        } else if (secondKind === 2) {
            partner = declareClosure({ kind: "closure", moves: [], parameters: [], body: [], result: { kind: "place", place: second.place }, line: 0, endLine: 0 }, intType);
        }
        callClosure(writer, operation.second);
        if (partner) {
            callClosure(partner, operation.third);
        }
        if (mode <= 5 && third) {
            if (roll(50)) {
                assignSimpleValue(third, operation.second);
            } else {
                readPlace(third);
            }
        } else if (mode === 6) {
            readPlace(first);
        } else if (mode >= 7 && mode <= 10 && holder?.mutable) {
            const holderType = holder.type as Extract<Type, { kind: "reference" }>;
            const fresh = buildSimpleValue(holderType.target, operation.second);
            if (fresh) {
                const target = declare(true, fresh, holderType.target);
                pushStatement({ kind: "assign", target: nameOf(holder.name), value: { kind: "borrow", access: "write", place: nameOf(target.name) }, line: 0 });
            }
        } else if (mode >= 7 && mode <= 10 && root) {
            assignSimpleValue({ place: nameOf(root.name), type: root.type, writable: true }, operation.second);
        }
        callClosure(writer, operation.third + 1);
        if (partner && roll(50)) {
            callClosure(partner, operation.first);
        }
        readPlace(first);
    };

    // Slice 16: chains of `Node` and owned trees of `Tree`. A chain is built from its end to its head, in an arena or in local
    // `var` names. The operations walk a chain, call the `n` functions, write a node while a reference to some node is still
    // used, and free the arena, sometimes before a last read through a node.
    const derefOf = (place: Place): Place => ({ kind: "dereference", of: place });
    const fieldOf = (place: Place, field: string): Place => ({ kind: "field", of: place, field });
    const valueOf = (place: Place): Expression => ({ kind: "place", place });
    const borrowOf = (place: Place): Expression => ({ kind: "borrow", access: "read", place });
    const callOf = (callee: string, values: Expression[]): Expression => ({ kind: "call", callee, arguments: values.map((value) => ({ moved: false, value })), id: 0 });
    const linkOf = (caseName: "End" | "Next", value: Expression): Expression => ({ kind: "variant", typeName: "Link", caseName, value });
    const arenaOf = (place: Place): string | undefined => findBinding(getRootName(place))?.arena;
    const listNodePlaces = (writable: boolean): TypedPlace[] => (writable ? listWritablePlaces() : listPlaces()).filter((typed) => isSameType(typed.type, nodeType) && !hasIndex(typed.place));
    const readNodeValue = (reference: Binding): void => {
        declare(false, valueOf(fieldOf(derefOf(nameOf(reference.name)), "value")), intType);
    };
    // One to three nodes. The first one ends the chain or points at an existing node, each later one points at the one before.
    // Returns the head. In an arena, the head is sometimes a `createMutable` result, so it can be written.
    // An arena that was moved away is skipped.
    const findChainArena = (operation: Operation): TypedPlace => {
        const arena = pick(
            listPlaces().filter((typed) => typed.type.kind === "hidden" && !findBinding(getRootName(typed.place))?.consumed),
            operation.second,
        );

        return arena ?? { place: nameOf(declare(true, newArena, arenaType).name), type: arenaType, writable: true };
    };
    const buildChain = (operation: Operation, mutable: boolean, writableHead: boolean, arena?: TypedPlace): TypedPlace | undefined => {
        const pool = arena ?? (features.chainsInArenas ? findChainArena(operation) : undefined);
        const arenaPath = pool ? formatPlace(pool.place) : undefined;
        const existing = operation.third % 3 === 0 ? pick(listNodePlaces(false).filter((typed) => arenaOf(typed.place) === arenaPath), operation.third) : undefined;
        let next = existing ? linkOf("Next", borrowOf(existing.place)) : linkOf("End", { kind: "literal", value: operation.first % 10 });
        let head: TypedPlace | undefined;
        const length = 1 + (operation.first % 3);
        for (let index = 0; index < length; index += 1) {
            const value: Expression = { kind: "structure", typeName: "Node", fields: [{ name: "value", value: { kind: "literal", value: (operation.second + index) % 10 } }, { name: "next", value: next }] };
            if (pool) {
                const access: Access = index === length - 1 && writableHead ? "write" : "read";
                const node = declare(mutable, { kind: "create", access, owner: pool.place, value, id: 0 }, { kind: "reference", access, target: nodeType }, arenaPath);
                head = { place: derefOf(nameOf(node.name)), type: nodeType, writable: access === "write" };
                next = linkOf("Next", access === "read" ? valueOf(nameOf(node.name)) : borrowOf(head.place));
            } else {
                const node = declare(true, value, nodeType);
                head = { place: nameOf(node.name), type: nodeType, writable: true };
                next = linkOf("Next", borrowOf(head.place));
            }
        }

        return head;
    };
    // `var c = *head; while ? { match c.*.next { End(e) => { } Next(n) => { c = n.*; } } }`. Sometimes the loop also sums the values.
    // The cursor stays visible, so later operations keep using it.
    const walkChain = (operation: Operation, mutable: boolean): Binding | undefined => {
        const start = pick(listNodePlaces(false), operation.second) ?? buildChain(operation, mutable, false);
        if (!start) {
            return undefined;
        }
        const cursor = declare(true, borrowOf(start.place), readOf(nodeType), arenaOf(start.place));
        const body: Statement[] = [];
        if (operation.third % 2 === 0) {
            const total = declare(true, { kind: "literal", value: 0 }, intType);
            body.push({ kind: "assign", target: nameOf(total.name), value: { kind: "add", left: valueOf(nameOf(total.name)), right: valueOf(fieldOf(derefOf(nameOf(cursor.name)), "value")) }, line: 0 });
        }
        const end = nameSource.createName();
        const step = nameSource.createName();
        const arms: MatchArm[] = [
            { caseName: "End", binding: end, body: [], line: 0, endLine: 0 },
            { caseName: "Next", binding: step, body: [{ kind: "assign", target: nameOf(cursor.name), value: valueOf(derefOf(nameOf(step))), line: 0 }], line: 0, endLine: 0 },
        ];
        body.push({ kind: "match", access: "read", place: fieldOf(derefOf(nameOf(cursor.name)), "next"), arms, line: 0, endLine: 0 });
        getCurrentScope().statements.push({ kind: "while", body, line: 0, endLine: 0 });

        return cursor;
    };
    // A call of one of the `n` functions. A result that points into an arena is tagged with it.
    const callChainFunction = (operation: Operation, mutable: boolean): Binding | undefined => {
        const callee = pick(
            context.recursiveTypeFunctions.filter((candidate) => candidate.name.startsWith("n")),
            operation.second,
        );
        if (!callee) {
            return undefined;
        }
        const needsWriter = callee.parameters.some((parameter) => isSameType(parameter.type, writeOf(nodeType)));
        if (listNodePlaces(needsWriter).length === 0) {
            buildChain(operation, mutable, needsWriter);
        }
        const callArguments = buildArguments(callee.parameters, new Map(), operation.third);
        if (!callArguments) {
            return undefined;
        }
        const call: Expression = { kind: "call", callee: callee.name, arguments: callArguments, id: 0 };
        if (callee.resultType.kind === "unit") {
            pushStatement({ kind: "expression", value: call, line: 0 });
            return undefined;
        }
        const arena = callArguments.flatMap((argument) => listRootNames(argument.value)).map((name) => findBinding(name)?.arena).find((path) => path !== undefined);

        return declare(mutable, call, callee.resultType, arena);
    };
    // A write to a node: its value, or sometimes its link. Then a read through a reference to some node that was taken before,
    // so the write conflicts if that reference may point at the written node (R9).
    const writeNode = (operation: Operation, mutable: boolean, kept?: Binding): void => {
        const target = pick(listNodePlaces(true), operation.first) ?? buildChain(operation, mutable, true);
        if (!target || !target.writable) {
            return;
        }
        let reader = kept;
        if (!reader && roll(80)) {
            const source = pick(listNodePlaces(false), operation.third);
            reader = source ? declare(false, borrowOf(source.place), readOf(nodeType), arenaOf(source.place)) : undefined;
        }
        const literal: Expression = { kind: "literal", value: operation.third % 10 };
        if (operation.kind % 4 === 0) {
            const other = pick(
                listPlaces().filter((typed) => typed.place.kind === "name" && isSameType(typed.type, readOf(nodeType))),
                operation.second,
            );
            pushStatement({ kind: "assign", target: fieldOf(target.place, "next"), value: other && roll(50) ? linkOf("Next", valueOf(other.place)) : linkOf("End", literal), line: 0 });
        } else {
            pushStatement({ kind: "assign", target: fieldOf(target.place, "value"), value: literal, line: 0 });
        }
        if (reader) {
            readNodeValue(reader);
        }
    };
    // Frees an arena with a chain in it. Sometimes a node is read afterwards, which is a use after free. Later operations
    // leave the nodes of a freed arena alone.
    const freeChainArena = (operation: Operation, mutable: boolean): void => {
        if (!features.chainsInArenas) {
            writeNode(operation, mutable, walkChain(operation, mutable));
            return;
        }
        const isNodeCell = (binding: Binding, arenaName: string): boolean => binding.arena === arenaName && !binding.hidden && isSameType(binding.type, readOf(nodeType));
        let arena = pick(
            listBindings().filter((binding) => binding.type.kind === "hidden" && canConsume(binding) && listBindings().some((cell) => isNodeCell(cell, binding.name))),
            operation.second,
        );
        if (!arena) {
            arena = declare(true, newArena, arenaType, undefined, false);
            buildChain(operation, mutable, false, { place: nameOf(arena.name), type: arenaType, writable: true });
            if (roll(50)) {
                walkChain(operation, mutable);
            }
        }
        const arenaName = arena.name;
        const cells = listBindings().filter((binding) => isNodeCell(binding, arenaName));
        releaseNow(arena);
        const late = pick(cells, operation.third);
        if (late && roll(30)) {
            readNodeValue(late);
        }
        for (const binding of listBindings()) {
            if (binding.arena === arenaName) {
                binding.hidden = true;
            }
        }
    };
    // Generic calls with a recursive type as `T`: `g2(*a, *b)` with `T = Node`, `g3(*cursor)` with `T = *Node`, which follows
    // what it points at, and `g0(items(list))` with `T = *Node`.
    const callGenericOnChain = (operation: Operation, mutable: boolean): void => {
        const source = pick(listNodePlaces(false), operation.second) ?? buildChain(operation, mutable, false);
        if (!source) {
            return;
        }
        const arena = arenaOf(source.place);
        let result: Binding;
        switch (operation.third % 3) {
            case 0: {
                const other = pick(listNodePlaces(false), operation.third) ?? source;
                result = declare(mutable, callOf("g2", [borrowOf(source.place), borrowOf(other.place)]), readOf(nodeType), arena ?? arenaOf(other.place));
                break;
            }
            case 1: {
                const holder = declare(false, borrowOf(source.place), readOf(nodeType), arena);
                result = declare(mutable, callOf("g3", [borrowOf(nameOf(holder.name))]), readOf(nodeType), arena);
                break;
            }
            default: {
                const list = declare(false, { kind: "list", elements: [borrowOf(source.place)] }, listOf(readOf(nodeType)), arena);
                result = declare(mutable, callOf("g0", [{ kind: "items", access: "read", place: nameOf(list.name) }]), readOf(nodeType), arena);
                break;
            }
        }
        if (roll(60)) {
            readNodeValue(result);
        }
    };
    const leafOf = (seed: number): Expression => ({ kind: "variant", typeName: "Tree", caseName: "Leaf", value: { kind: "literal", value: seed % 10 } });
    // An owned tree, built from the leaves up. Rarely, an existing tree of the current scope is moved in as a subtree.
    const buildTreeValue = (seed: number, depth: number): Expression => {
        if (depth > 0) {
            const existing = roll(15) ? pick(listBindings().filter((binding) => isSameType(binding.type, treeType) && canConsume(binding) && !binding.hidden), seed) : undefined;
            if (existing) {
                existing.consumed = true;
                return valueOf(nameOf(existing.name));
            }
            if (depth >= 2 || seed % 3 === 0) {
                return leafOf(seed);
            }
        }
        const fork: Expression = { kind: "structure", typeName: "Fork", fields: [{ name: "left", value: buildTreeValue(seed * 7 + 1, depth + 1) }, { name: "right", value: buildTreeValue(seed * 13 + 2, depth + 1) }] };

        return { kind: "variant", typeName: "Tree", caseName: "Branch", value: { kind: "box", value: fork } };
    };
    // A new value for a tree: an assignment in automatic mode, `replace` in explicit mode (R38). The old tree is freed later.
    const replaceTree = (place: Place, value: Expression): void => {
        if (isOwnerType(treeType)) {
            declare(false, { kind: "replace", place, value }, treeType);
        } else {
            pushStatement({ kind: "assign", target: place, value, line: 0 });
        }
    };
    // An owned tree in a `var`: a sum with `t0`, a `match`, a subtree from `t1` while the tree gets a new value or a write
    // through `match &`, a `free` in explicit mode, or a generic call with `T = Tree`. A subtree is used before or after the
    // change, so the change conflicts only sometimes (R9, R4).
    const applyTreeOperation = (operation: Operation, mutable: boolean): void => {
        const mode = operation.second % 6;
        const existing = operation.first % 3 === 0 ? pick(listBindings().filter((binding) => isSameType(binding.type, treeType) && binding.mutable && !binding.consumed && !binding.hidden && !binding.external && binding.depth === scopes.length), operation.second) : undefined;
        // A tree that a `defer` frees cannot be freed now, so the `free` mode declares its own.
        const tree = existing && (mode !== 4 || canConsume(existing)) ? existing : declare(true, buildTreeValue(operation.third, 0), treeType, undefined, mode !== 4);
        const place = nameOf(tree.name);
        const sum = (value: Expression): void => {
            declare(false, callOf("t0", [value]), intType);
        };
        const declareSubtree = (): Binding => declare(false, callOf("t1", [borrowOf(place)]), readOf(treeType));
        // The arms of a `match` on the tree. `fork` is a reference to the box of a branch.
        const createArms = (leafBody: (leaf: string) => Statement[], branchBody: (forkSide: (side: string) => Place) => Statement[]): MatchArm[] => {
            const leaf = nameSource.createName();
            const fork = nameSource.createName();

            return [
                { caseName: "Leaf", binding: leaf, body: leafBody(leaf), line: 0, endLine: 0 },
                { caseName: "Branch", binding: fork, body: branchBody((side) => fieldOf(derefOf(derefOf(nameOf(fork))), side)), line: 0, endLine: 0 },
            ];
        };
        switch (mode) {
            case 0:
                sum(borrowOf(place));
                break;
            case 1: {
                const arms = createArms(
                    (leaf) => [{ kind: "declare", mutable: false, name: nameSource.createName(), value: valueOf(derefOf(nameOf(leaf))), line: 0 }],
                    (forkSide) => [{ kind: "declare", mutable: false, name: nameSource.createName(), value: callOf("t0", [borrowOf(forkSide(operation.third % 2 === 0 ? "left" : "right"))]), line: 0 }],
                );
                getCurrentScope().statements.push({ kind: "match", access: "read", place, arms, line: 0, endLine: 0 });
                break;
            }
            case 2: {
                const subtree = declareSubtree();
                const isLate = roll(50);
                if (!isLate) {
                    sum(valueOf(nameOf(subtree.name)));
                }
                replaceTree(place, operation.first % 2 === 0 ? leafOf(operation.third) : buildTreeValue(operation.first, 0));
                if (isLate) {
                    sum(valueOf(nameOf(subtree.name)));
                }
                subtree.hidden = true;
                break;
            }
            case 3: {
                const subtree = roll(60) ? declareSubtree() : undefined;
                // The new left subtree: an assignment in automatic mode, `replace` and `free` in explicit mode (R38).
                const replaceLeft = (forkSide: (side: string) => Place): Statement[] => {
                    if (!isOwnerType(treeType)) {
                        return [{ kind: "assign", target: forkSide("left"), value: leafOf(operation.third), line: 0 }];
                    }
                    const old = nameSource.createName();

                    return [
                        { kind: "declare", mutable: false, name: old, value: { kind: "replace", place: forkSide("left"), value: leafOf(operation.third) }, line: 0 },
                        { kind: "free", name: old, line: 0 },
                    ];
                };
                const arms = createArms((leaf) => [{ kind: "assign", target: derefOf(nameOf(leaf)), value: { kind: "literal", value: operation.first % 10 }, line: 0 }], replaceLeft);
                getCurrentScope().statements.push({ kind: "match", access: "write", place, arms, line: 0, endLine: 0 });
                if (subtree && roll(70)) {
                    sum(valueOf(nameOf(subtree.name)));
                }
                if (subtree) {
                    subtree.hidden = true;
                }
                break;
            }
            case 4: {
                if (!isOwnerType(treeType) || !canConsume(tree)) {
                    sum(borrowOf(place));
                    break;
                }
                const subtree = roll(50) ? declareSubtree() : undefined;
                releaseNow(tree);
                if (subtree && roll(40)) {
                    sum(valueOf(nameOf(subtree.name)));
                }
                if (subtree) {
                    subtree.hidden = true;
                }
                break;
            }
            default: {
                const other = pick(
                    listPlaces().filter((typed) => typed.place.kind === "name" && isSameType(typed.type, treeType)),
                    operation.third,
                );
                const picked = declare(false, callOf("g2", [borrowOf(place), borrowOf(other?.place ?? place)]), readOf(treeType));
                sum(valueOf(nameOf(picked.name)));
                picked.hidden = true;
                break;
            }
        }
    };
    // An owned tree of `RefTree`, whose leaves point at points. Every fork in a box is the summary place `tree.Branch.box**`,
    // so the leaves below the first fork hold their references in a summary. A store into a subtree of such a fork must
    // keep the old references there (R54). A target is the `*Point` value for a leaf, and the place to write if the point
    // can be written: a `var`, a place behind a write reference, or a cell of an arena from `createMutable`.
    type RefTarget = { leaf: Expression; written: Place | null };
    const pointOf = (seed: number): Expression => ({
        kind: "structure",
        typeName: "Point",
        fields: [
            { name: "x", value: { kind: "literal", value: seed % 10 } },
            { name: "y", value: { kind: "literal", value: (seed + 1) % 10 } },
        ],
    });
    const spotOf = (target: RefTarget): Expression => ({ kind: "variant", typeName: "RefTree", caseName: "Spot", value: target.leaf });
    // Three targets: existing points that can be written, sometimes an existing `*Point`, new cells of an arena, or new points.
    const listRefTargets = (operation: Operation): RefTarget[] => {
        const writable = listWritablePlaces().filter((typed) => isSameType(typed.type, pointType) && !hasIndex(typed.place));
        const readable = listPlaces().filter((typed) => isSameType(typed.type, readOf(pointType)) && !hasIndex(typed.place));
        const used = new Set<string>();
        const targets: RefTarget[] = [];
        for (let index = 0; index < 3; index += 1) {
            const seed = operation.third + index * 17;
            const existing = roll(50) ? pick(writable, seed) : undefined;
            if (existing && !used.has(formatPlace(existing.place))) {
                used.add(formatPlace(existing.place));
                targets.push({ leaf: borrowOf(existing.place), written: existing.place });
                continue;
            }
            const reference = roll(15) ? pick(readable, seed) : undefined;
            if (reference) {
                targets.push({ leaf: valueOf(reference.place), written: null });
                continue;
            }
            if (features.arenas && roll(25)) {
                const pool = findChainArena(operation);
                const cell = declare(false, { kind: "create", access: "write", owner: pool.place, value: pointOf(seed), id: 0 }, writeOf(pointType), formatPlace(pool.place));
                targets.push({ leaf: borrowOf(derefOf(nameOf(cell.name))), written: derefOf(nameOf(cell.name)) });
                continue;
            }
            const point = declare(true, pointOf(seed), pointType);
            targets.push({ leaf: borrowOf(nameOf(point.name)), written: nameOf(point.name) });
        }

        return targets;
    };
    // A tree with one to three levels of forks. The leaves pick their targets by the seed.
    const buildRefTreeValue = (targets: RefTarget[], seed: number, depth: number): Expression => {
        if (depth >= 3 || (depth >= 1 && seed % 3 === 0) || (depth === 2 && seed % 2 === 0)) {
            return spotOf(targets[seed % targets.length] as RefTarget);
        }
        const fork: Expression = {
            kind: "structure",
            typeName: "RefFork",
            fields: [
                { name: "left", value: buildRefTreeValue(targets, seed * 7 + 1, depth + 1) },
                { name: "right", value: buildRefTreeValue(targets, seed * 13 + 2, depth + 1) },
            ],
        };

        return { kind: "variant", typeName: "RefTree", caseName: "Branch", value: { kind: "box", value: fork } };
    };
    const sideOf = (bits: number, index: number): string => (Math.floor(bits / 2 ** index) % 2 === 0 ? "left" : "right");
    // `fork` is a reference to the box of a branch.
    const forkSideOf = (fork: string, side: string): Place => fieldOf(derefOf(derefOf(nameOf(fork))), side);
    // `match fork.*.*.left { Spot(s) => { ... } Branch(f) => { match f.*.*.right { ... } } }` down the sides. The innermost
    // leaf, and sometimes a leaf on the way, is used.
    const readRefLeaf = (fork: string, sides: string[], use: (spot: string) => Statement[]): Statement => {
        const [side, ...rest] = sides;
        const spot = nameSource.createName();
        const inner = nameSource.createName();
        const arms: MatchArm[] = [
            { caseName: "Spot", binding: spot, body: rest.length === 0 || roll(30) ? use(spot) : [], line: 0, endLine: 0 },
            { caseName: "Branch", binding: inner, body: rest.length > 0 ? [readRefLeaf(inner, rest, use)] : [], line: 0, endLine: 0 },
        ];

        return { kind: "match", access: "read", place: forkSideOf(fork, side as string), arms, line: 0, endLine: 0 };
    };
    const readRefPoint = (spot: string): Statement[] => [{ kind: "declare", mutable: false, name: nameSource.createName(), value: valueOf(fieldOf(derefOf(derefOf(nameOf(spot))), "x")), line: 0 }];
    // A new subtree: an assignment in automatic mode, `replace` and `free` in explicit mode (R38).
    const storeRefSubtree = (place: Place, value: Expression): Statement[] => {
        if (!isOwnerType(refTreeType)) {
            return [{ kind: "assign", target: place, value, line: 0 }];
        }
        const old = nameSource.createName();

        return [
            { kind: "declare", mutable: false, name: old, value: { kind: "replace", place, value }, line: 0 },
            { kind: "free", name: old, line: 0 },
        ];
    };
    const writeRefTarget = (target: RefTarget, seed: number): Statement => ({ kind: "assign", target: fieldOf(target.written as Place, "x"), value: { kind: "literal", value: seed % 10 }, line: 0 });
    // Builds a tree, then stores a new leaf or subtree one or two forks deep through `match &`. Inside the arm that stores, a
    // target is written before or after a read of a leaf, so the write conflicts only if that leaf may point at the target
    // (R8). Other modes keep a reference read out of the tree in a `var`, or write a target after the `match` and use the
    // tree again.
    const applyRefTreeOperation = (operation: Operation): void => {
        const targets = listRefTargets(operation);
        const written = pick(
            targets.filter((target) => target.written !== null),
            operation.extra,
        );
        const existing =
            operation.first % 3 === 0 ? pick(listBindings().filter((binding) => isSameType(binding.type, refTreeType) && binding.mutable && !binding.consumed && !binding.hidden && !binding.external), operation.second) : undefined;
        const tree = existing ?? declare(true, buildRefTreeValue(targets, operation.first + 3, 0), refTreeType);
        const mode = operation.second % 4;
        const storeSides = [sideOf(operation.first, 0), ...(operation.third % 2 === 0 ? [sideOf(operation.first, 1)] : [])];
        const readSides = Array.from({ length: 1 + (operation.extra % 3) }, (_, index) => sideOf(operation.third, index));
        // Mode 0 and 1: the statements after the store, in the arm that stores. `fork` is the first fork.
        const createAfterStore = (fork: string): Statement[] => {
            if (mode >= 2) {
                return [];
            }
            const read = roll(85) ? [readRefLeaf(fork, readSides, readRefPoint)] : [];
            if (!written) {
                return read;
            }
            const write = [writeRefTarget(written, operation.extra)];

            return mode === 0 ? [...write, ...read] : [...read, ...write];
        };
        const buildStore = (first: string, fork: string, sides: string[]): Statement[] => {
            const [side, ...rest] = sides;
            const place = forkSideOf(fork, side as string);
            if (rest.length === 0) {
                const value = roll(75) ? spotOf(pick(targets, operation.second + 1) as RefTarget) : buildRefTreeValue(targets, operation.second, 1);

                return [...storeRefSubtree(place, value), ...createAfterStore(first)];
            }
            const spot = nameSource.createName();
            const inner = nameSource.createName();
            const arms: MatchArm[] = [
                { caseName: "Spot", binding: spot, body: [], line: 0, endLine: 0 },
                { caseName: "Branch", binding: inner, body: buildStore(first, inner, rest), line: 0, endLine: 0 },
            ];

            return [{ kind: "match", access: "write", place, arms, line: 0, endLine: 0 }];
        };
        const pushStoreMatch = (): void => {
            const spot = nameSource.createName();
            const fork = nameSource.createName();
            const spotBody: Statement[] = roll(30) ? [{ kind: "assign", target: derefOf(nameOf(spot)), value: (pick(targets, operation.third) as RefTarget).leaf, line: 0 }] : [];
            const arms: MatchArm[] = [
                { caseName: "Spot", binding: spot, body: spotBody, line: 0, endLine: 0 },
                { caseName: "Branch", binding: fork, body: buildStore(fork, fork, storeSides), line: 0, endLine: 0 },
            ];
            getCurrentScope().statements.push({ kind: "match", access: "write", place: nameOf(tree.name), arms, line: 0, endLine: 0 });
        };
        // `match tree { Spot(s) => { ... } Branch(f) => { match f.*.*.left { ... } } }`.
        const pushReadMatch = (use: (spot: string) => Statement[]): void => {
            const spot = nameSource.createName();
            const fork = nameSource.createName();
            const arms: MatchArm[] = [
                { caseName: "Spot", binding: spot, body: use(spot), line: 0, endLine: 0 },
                { caseName: "Branch", binding: fork, body: [readRefLeaf(fork, readSides, use)], line: 0, endLine: 0 },
            ];
            getCurrentScope().statements.push({ kind: "match", access: "read", place: nameOf(tree.name), arms, line: 0, endLine: 0 });
        };
        switch (mode) {
            case 0:
            case 1:
                pushStoreMatch();
                break;
            case 2: {
                // A reference read out of the tree into a `var`, sometimes after a store. Then a write to a target, and a use of it.
                const found = declare(true, (targets[0] as RefTarget).leaf, readOf(pointType));
                if (roll(60)) {
                    pushStoreMatch();
                }
                pushReadMatch((spot) => [{ kind: "assign", target: nameOf(found.name), value: valueOf(derefOf(nameOf(spot))), line: 0 }]);
                if (written && roll(70)) {
                    pushStatement(writeRefTarget(written, operation.extra));
                }
                if (roll(80)) {
                    declare(false, valueOf(fieldOf(derefOf(nameOf(found.name)), "x")), intType);
                }
                break;
            }
            default: {
                // A store, then a write to a target after the `match`, then a read of the tree, a `free` of it, or nothing.
                pushStoreMatch();
                if (written && roll(70)) {
                    pushStatement(writeRefTarget(written, operation.extra));
                }
                if (roll(50)) {
                    pushReadMatch(readRefPoint);
                } else if (isOwnerType(refTreeType) && canConsume(tree) && roll(50)) {
                    releaseNow(tree);
                }
                break;
            }
        }
    };
    const applyRecursiveTypeOperation = (operation: Operation, mutable: boolean): void => {
        switch (operation.kind % 11) {
            case 0:
                buildChain(operation, mutable, operation.second % 3 === 0);
                break;
            case 1: {
                const cursor = walkChain(operation, mutable);
                if (cursor && roll(50)) {
                    readNodeValue(cursor);
                }
                break;
            }
            case 2: {
                const result = callChainFunction(operation, mutable);
                if (result && isSameType(result.type, readOf(nodeType)) && roll(50)) {
                    writeNode(operation, mutable, result);
                }
                break;
            }
            case 3:
                writeNode(operation, mutable, roll(40) ? walkChain(operation, mutable) : undefined);
                break;
            case 4:
                freeChainArena(operation, mutable);
                break;
            case 5:
                callGenericOnChain(operation, mutable);
                break;
            case 9:
            case 10:
                applyRefTreeOperation(operation);
                break;
            default:
                applyTreeOperation(operation, mutable);
                break;
        }
    };

    // The operations below call carrier templates. The program declares a template or structure once an operation uses it.
    const useCarriers = (...names: string[]): void => {
        for (const name of names) {
            context.usedCarriers.add(name);
        }
    };
    const literalOf = (value: number): Expression => ({ kind: "literal", value: value % 10 });
    const assignLiteral = (binding: Binding, value: number): void => {
        pushStatement({ kind: "assign", target: nameOf(binding.name), value: literalOf(value), line: 0 });
    };
    const firstElementOf = (place: Place): Place => ({ kind: "index", of: place, index: { kind: "literal", value: 0 } });
    const declareRead = (value: Expression, type: Type, locals: Binding[]): Binding => {
        const binding = declare(false, value, type);
        locals.push(binding);

        return binding;
    };
    const declareCarrierClosure = (closure: Extract<Expression, { kind: "closure" }>, mutable: boolean): Binding => {
        const writes = listCaptureModes(closure, listBindings(), features.capturesPlaces).some((captureMode) => captureMode === "write");

        return declare(mutable, closure, { kind: "function", parameters: closure.parameters.map((parameter) => parameter.type), result: { kind: "unit" }, writes, owns: false });
    };

    // Slices 4 and 6: a call whose result points into a list element under the path of the whole list, such as
    // `val v4 = e0(*v3);` for `var v3 = List(*v1, *v2);`. The code follows the result, copies a reference out of it, passes
    // it on, or stores a new reference through it. It writes the target of an element before or after the last use of a
    // value read through the result, so some orders conflict (R8, R9).
    const applyElementResultOperation = (operation: Operation): void => {
        const left = declare(true, literalOf(operation.first), intType);
        const right = declare(true, literalOf(operation.second), intType);
        const order = operation.third % 3;
        const elements = order === 0 ? [left] : order === 1 ? [left, right] : [right, left];
        const front = elements[0] as Binding;
        const back = front === left ? right : left;
        const list: Expression = { kind: "list", elements: elements.map((binding) => borrowOf(nameOf(binding.name))) };
        const inBag = operation.second % 2 === 1;
        // No `defer`: in explicit mode, the code frees the list before a write that comes after its last use, because the
        // checker counts a `free` of the list as a use of the references in it.
        const holder = inBag ? declare(true, { kind: "structure", typeName: "Bag", fields: [{ name: "values", value: list }] }, bagType, undefined, false) : declare(true, list, listOf(readOf(intType)), undefined, false);
        const freeHolder = (): void => {
            if (isOwnerType(holder.type) && canConsume(holder)) {
                releaseNow(holder);
            }
        };
        const listPlace = inBag ? fieldOf(nameOf(holder.name), "values") : nameOf(holder.name);
        const access: Access = (operation.first + operation.third) % 2 === 0 ? "read" : "write";
        const callee = `e${(inBag ? 2 : 0) + (access === "write" ? 1 : 0)}`;
        useCarriers(callee, ...(inBag ? ["Bag"] : []));
        const locals: Binding[] = [];
        const result = declareRead({ kind: "call", callee, arguments: [{ moved: false, value: { kind: "borrow", access, place: nameOf(holder.name) } }], id: 0 }, { kind: "reference", access, target: readOf(intType) }, locals);
        const resultPlace = nameOf(result.name);
        // Mostly the target of the first element, which the result points at.
        const written = roll(75) ? front : back;
        const writeTarget = (): void => assignLiteral(written, operation.third + 1);
        const copyOut = (): Binding => declareRead(valueOf(derefOf(resultPlace)), readOf(intType), locals);
        const follow = (reference: Binding): void => {
            declareRead(valueOf(derefOf(nameOf(reference.name))), intType, locals);
        };
        const followResult = (): void => {
            declareRead(valueOf(derefOf(derefOf(resultPlace))), intType, locals);
        };
        const passOn = (reference: Expression): void => {
            useCarriers("e4");
            declareRead(callOf("e4", [reference]), intType, locals);
        };
        const readFirstElement = (): void => {
            const view = declareRead({ kind: "items", access: "read", place: listPlace }, sliceOf("read", readOf(intType)), locals);
            declareRead(valueOf(derefOf(firstElementOf(nameOf(view.name)))), intType, locals);
        };
        // The modes that use neither the list nor the result after the write free the list before it, in explicit mode.
        const mode = (operation.first * 7 + operation.second * 3 + operation.third + operation.extra) % 6;
        if (access === "read") {
            if (mode === 0) {
                const inner = copyOut();
                freeHolder();
                writeTarget();
                follow(inner);
            } else if (mode === 1) {
                writeTarget();
                followResult();
            } else if (mode === 2) {
                const inner = copyOut();
                follow(inner);
                freeHolder();
                writeTarget();
            } else if (mode === 3) {
                const copy = declareRead(valueOf(resultPlace), result.type, locals);
                writeTarget();
                passOn(valueOf(nameOf(copy.name)));
            } else if (mode === 4) {
                passOn(valueOf(resultPlace));
                freeHolder();
                writeTarget();
            } else {
                readFirstElement();
                freeHolder();
                writeTarget();
            }
        } else {
            // The store points the first element at `back`.
            const store = (): void => pushStatement({ kind: "assign", target: derefOf(resultPlace), value: borrowOf(nameOf(back.name)), line: 0 });
            if (mode === 0) {
                store();
                assignLiteral(back, operation.third + 1);
                readFirstElement();
            } else if (mode === 1) {
                store();
                readFirstElement();
                freeHolder();
                assignLiteral(back, operation.third + 1);
            } else if (mode === 2) {
                const inner = copyOut();
                freeHolder();
                writeTarget();
                follow(inner);
            } else if (mode === 3) {
                store();
                assignLiteral(front, operation.third + 1);
                readFirstElement();
            } else if (mode === 4) {
                followResult();
                freeHolder();
                writeTarget();
            } else {
                store();
                const inner = copyOut();
                freeHolder();
                assignLiteral(back, operation.third + 1);
                follow(inner);
            }
        }
        // Later operations leave the result and what was read through it alone, so the statements above decide the verdict.
        for (const binding of locals) {
            binding.hidden = true;
        }
    };

    // Slices 4, 5 and 7: a write reference inside a value that a call takes by value, such as `Hook { handle = &v3 }` for
    // `var v3 = *v1;`. The callee, or a closure with a by-value parameter, stores through it: a reference to its own local,
    // which dies with the call, a reference to the target of another parameter, with or without a common name, or nothing. Then
    // the code reads through `v3`, before or after it writes that other target.
    const applyOwnedWriterOperation = (operation: Operation): void => {
        const target = declare(true, literalOf(operation.first), intType);
        const other = declare(true, literalOf(operation.second), intType);
        const slot = declare(true, borrowOf(nameOf(target.name)), readOf(intType));
        const handle: Expression = { kind: "borrow", access: "write", place: nameOf(slot.name) };
        // 0: a `Hook`, 1: a box, 2: a list.
        const carrier = operation.second % 3;
        const carrierType = carrier === 0 ? hookType : carrier === 1 ? boxOf(writeOf(readOf(intType))) : listOf(writeOf(readOf(intType)));
        const value: Expression =
            carrier === 0
                ? { kind: "structure", typeName: "Hook", fields: [{ name: "handle", value: handle }, { name: "spare", value: literalOf(operation.third) }] }
                : carrier === 1
                  ? { kind: "box", value: handle }
                  : { kind: "list", elements: [handle] };
        // A `defer` would release the value after the call moved it.
        const moved = declare(false, value, carrierType, undefined, false);
        if (carrier === 0) {
            useCarriers("Hook");
        }
        const viaClosure = carrier !== 2 && operation.first % 3 === 0;
        // Only `w3` and `w7` give the two references a common name, and a closure cannot.
        const canName = carrier !== 2 && !viaClosure;
        // Out of 5: 1 a local, 1 another parameter without a common name, 3 another parameter with one, or nothing.
        const storeRoll = operation.third % 5;
        const store = storeRoll === 0 ? "local" : storeRoll === 1 ? "other" : canName && operation.first % 2 === 1 ? "named" : "nothing";
        const otherArgument: Argument = { moved: false, value: borrowOf(nameOf(other.name)) };
        if (viaClosure) {
            const parameter = nameSource.createName();
            const otherParameter = nameSource.createName();
            const local = nameSource.createName();
            const through: Place = carrier === 0 ? derefOf(fieldOf(nameOf(parameter), "handle")) : derefOf(derefOf(nameOf(parameter)));
            const body: Statement[] =
                store === "local"
                    ? [
                          { kind: "declare", mutable: false, name: local, value: literalOf(5), line: 0 },
                          { kind: "assign", target: through, value: borrowOf(nameOf(local)), line: 0 },
                      ]
                    : store === "other"
                      ? [{ kind: "assign", target: through, value: valueOf(nameOf(otherParameter)), line: 0 }]
                      : [{ kind: "declare", mutable: false, name: local, value: valueOf(derefOf(through)), line: 0 }];
            if (carrier === 1) {
                body.push({ kind: "free", name: parameter, line: 0 });
            }
            const parameters = [{ name: parameter, type: carrierType }, ...(store === "other" ? [{ name: otherParameter, type: readOf(intType) }] : [])];
            const callable = declareCarrierClosure({ kind: "closure", moves: [], parameters, body, result: null, line: 0, endLine: 0 }, false);
            const callArguments: Argument[] = [{ moved: false, value: valueOf(nameOf(moved.name)) }, ...(store === "other" ? [otherArgument] : [])];
            pushStatement({ kind: "expression", value: { kind: "call", callee: callable.name, arguments: callArguments, id: 0 }, line: 0 });
        } else {
            const callees: Record<typeof store, string[]> = { local: ["w0", "w4", "w8"], other: ["w1", "w5", "w9"], nothing: ["w2", "w6", "w10"], named: ["w3", "w7"] };
            const callee = callees[store][carrier] as string;
            useCarriers(callee);
            const rest: Argument[] = store === "other" || store === "named" ? [otherArgument] : store === "nothing" ? [{ moved: false, value: literalOf(operation.first) }] : [];
            pushStatement({ kind: "expression", value: { kind: "call", callee, arguments: [{ moved: true, value: valueOf(nameOf(moved.name)) }, ...rest], id: 0 }, line: 0 });
        }
        const readSlot = (): void => {
            declare(false, valueOf(derefOf(nameOf(slot.name))), intType).hidden = true;
        };
        const mode = (operation.first + operation.third * 3) % 4;
        if (mode === 0) {
            readSlot();
        } else if (mode === 1) {
            assignLiteral(other, operation.third + 1);
            readSlot();
        } else if (mode === 2) {
            readSlot();
            assignLiteral(other, operation.third + 1);
        }
    };

    // Slices 7 and 8: a generic function with a closure parameter. The closure reads or writes a counter and goes in with `*`
    // or `&`, next to a `T` argument: the counter, a reference to it, a reference to another value, or a reference to a
    // reference to the counter. Then the code reads or writes the counter, or calls the closure again.
    const applyClosureGenericOperation = (operation: Operation): void => {
        const counter = declare(true, literalOf(operation.first), intType);
        if (operation.second % 4 === 3) {
            if (operation.first % 2 === 1) {
                passClosureThrough(operation, counter);
            } else {
                passThroughGeneric(operation, counter);
            }
            return;
        }
        const amount = nameSource.createName();
        // The amount comes first, so the body differs from the closures over places of slice 15, which the tests look for.
        const sum: Expression = { kind: "add", left: valueOf(nameOf(amount)), right: valueOf(nameOf(counter.name)) };
        const body: Statement[] = [
            (operation.first + operation.second) % 2 === 1 ? { kind: "assign", target: nameOf(counter.name), value: sum, line: 0 } : { kind: "declare", mutable: false, name: nameSource.createName(), value: sum, line: 0 },
        ];
        const callable = declareCarrierClosure({ kind: "closure", moves: [], parameters: [{ name: amount, type: intType }], body, result: null, line: 0, endLine: 0 }, true);
        const writes = (callable.type as Extract<Type, { kind: "function" }>).writes;
        // `c0` takes the closure with `*`. A writing closure goes there only while the type pass accepts it (R32).
        let callee = `c${operation.third % 3}`;
        if (callee === "c0" && writes && !isWritingClosureByReadAccepted()) {
            callee = "c1";
        }
        useCarriers(callee);
        const locals: Binding[] = [];
        const choice = (operation.second + operation.third) % 3;
        let typeArgument: Expression = literalOf(operation.second);
        let resultType: Type = { kind: "unit" };
        if (callee === "c0") {
            typeArgument = choice === 0 ? valueOf(nameOf(counter.name)) : literalOf(operation.second);
        } else if (callee === "c2" && choice === 2) {
            const pointer = declareRead(borrowOf(nameOf(counter.name)), readOf(intType), locals);
            typeArgument = borrowOf(nameOf(pointer.name));
            resultType = readOf(intType);
        } else {
            const pointee = choice === 1 ? declare(true, literalOf(operation.second), intType) : counter;
            typeArgument = borrowOf(nameOf(pointee.name));
            resultType = callee === "c2" ? intType : { kind: "unit" };
        }
        const closureArgument: Expression = { kind: "borrow", access: callee === "c0" ? "read" : "write", place: nameOf(callable.name) };
        const call: Expression = { kind: "call", callee, arguments: [{ moved: false, value: closureArgument }, { moved: false, value: typeArgument }], id: 0 };
        const result = resultType.kind === "unit" ? null : declareRead(call, resultType, locals);
        if (!result) {
            pushStatement({ kind: "expression", value: call, line: 0 });
        }
        const mode = operation.extra % 3;
        if (mode === 0) {
            declareRead(valueOf(nameOf(counter.name)), intType, locals);
        } else if (mode === 1) {
            pushStatement({ kind: "expression", value: { kind: "call", callee: callable.name, arguments: [{ moved: false, value: literalOf(operation.third) }], id: 0 }, line: 0 });
        } else {
            assignLiteral(counter, operation.third + 1);
        }
        if (result && result.type.kind === "reference") {
            declareRead(valueOf(derefOf(nameOf(result.name))), intType, locals);
        }
        for (const binding of locals) {
            binding.hidden = true;
        }
    };
    // `c3` with `^`: a write reference to the counter, a read reference to it, a box, or the counter itself. The argument is
    // always a place, because `^` needs one. The code uses the result before or after it writes or reads the counter.
    const passThroughGeneric = (operation: Operation, counter: Binding): void => {
        useCarriers("c3");
        const counterPlace = nameOf(counter.name);
        const kind = operation.third % 4;
        const passed =
            kind === 0
                ? declare(false, { kind: "borrow", access: "write", place: counterPlace }, writeOf(intType))
                : kind === 1
                  ? declare(false, borrowOf(counterPlace), readOf(intType))
                  : kind === 2
                    ? declare(false, { kind: "box", value: valueOf(counterPlace) }, boxOf(intType), undefined, false)
                    : counter;
        const result = declare(false, { kind: "call", callee: "c3", arguments: [{ moved: true, value: valueOf(nameOf(passed.name)) }], id: 0 }, passed.type);
        const resultPlace = nameOf(result.name);
        const useResult = (): void => {
            if (kind === 0) {
                pushStatement({ kind: "assign", target: derefOf(resultPlace), value: literalOf(operation.first + 2), line: 0 });
            } else if (kind === 3) {
                declare(false, valueOf(resultPlace), intType).hidden = true;
            } else {
                declare(false, valueOf(derefOf(resultPlace)), intType).hidden = true;
            }
        };
        const useCounter = (): void => {
            if (kind === 0) {
                declare(false, valueOf(counterPlace), intType).hidden = true;
            } else {
                assignLiteral(counter, operation.first + 3);
            }
        };
        if (operation.extra % 2 === 0) {
            useCounter();
            useResult();
        } else {
            useResult();
            useCounter();
        }
        result.hidden = true;
    };
    // R56: a closure over the counter goes into `c3` or `c4` with `^` and comes back. A reading closure goes through either
    // one, a writing closure only through the generic `c3`. The code writes the counter, or reads it next to a writing
    // closure, before or after it calls the closure that came back. Before the call, the result still holds its loan.
    const passClosureThrough = (operation: Operation, counter: Binding): void => {
        const writes = operation.first % 3 === 0;
        const amount = nameSource.createName();
        // The amount comes first, so the body differs from the closures over places of slice 15, which the tests look for.
        const sum: Expression = { kind: "add", left: valueOf(nameOf(amount)), right: valueOf(nameOf(counter.name)) };
        const parameters = [{ name: amount, type: intType }];
        const closure: Expression = writes
            ? { kind: "closure", moves: [], parameters, body: [{ kind: "assign", target: nameOf(counter.name), value: sum, line: 0 }], result: null, line: 0, endLine: 0 }
            : { kind: "closure", moves: [], parameters, body: [], result: sum, line: 0, endLine: 0 };
        const closureType: Type = { kind: "function", parameters: [intType], result: writes ? { kind: "unit" } : intType, writes, owns: false };
        const callable = declare(false, closure, closureType);
        const callee = writes || operation.second % 2 === 0 ? "c3" : "c4";
        useCarriers(callee);
        callable.consumed = true;
        callable.hidden = true;
        const call: Expression = { kind: "call", callee, arguments: [{ moved: true, value: valueOf(nameOf(callable.name)) }], id: 0 };
        // A call of a writing closure writes it, so the result needs a `var` (R32).
        const result = declare(writes, call, callee === "c3" ? closureType : readCallType);
        result.hidden = true;
        const useResult = (): void => {
            const callResult: Expression = { kind: "call", callee: result.name, arguments: [{ moved: false, value: literalOf(operation.third) }], id: 0 };
            if (writes) {
                pushStatement({ kind: "expression", value: callResult, line: 0 });
            } else {
                declare(false, callResult, intType).hidden = true;
            }
        };
        const useCounter = (): void => {
            if (writes && operation.third % 2 === 0) {
                declare(false, valueOf(nameOf(counter.name)), intType).hidden = true;
            } else {
                assignLiteral(counter, operation.first + 3);
            }
        };
        if (operation.extra % 2 === 0) {
            useCounter();
            useResult();
        } else {
            useResult();
            useCounter();
        }
    };

    // Slice 18: a borrow through a reference, then another access through the same reference while the borrow is still in
    // use. A direct borrow takes a loan on its target only, and a keep loan on the references on its way (LK4, K1, K2, K13).
    // The middle access mostly hits another place. Sometimes it hits the borrowed place or the whole value, which stays
    // rejected when one of the two accesses writes.
    const touchPlace = (typed: TypedPlace, seed: number, locals: Binding[]): void => {
        if (typed.writable && seed % 5 < 3) {
            assignSimpleValue(typed, seed);
        } else {
            locals.push(declare(false, valueOf(typed.place), typed.type));
        }
    };
    // `val v3 = &v2.*.x;` for `val v2 = &v1;` and a `Point` or a `Line`. Between the borrow and its use, the code uses another
    // field through `v2`, the borrowed field, or the whole value, gives a `var` holder a new target, moves the holder into a
    // call, or passes a reborrow `&v2.*` to a call.
    const applyFieldBorrowOperation = (operation: Operation): void => {
        const isLine = operation.third % 2 === 1;
        const structureType = isLine ? lineType : pointType;
        const literal = buildSimpleValue(structureType, operation.first);
        if (!literal) {
            return;
        }
        const root = declare(true, literal, structureType);
        const locals: Binding[] = [];
        const holderAccess: Access = operation.second % 6 === 0 ? "read" : "write";
        // Out of 20: 9 another field, 2 the borrowed field, 1 the whole value, 3 a new target for the holder, 2 a move of the
        // holder into a call, 2 a reborrow passed to a call, 1 nothing.
        const variant = (operation.extra + operation.first + operation.third) % 20;
        const isRetarget = variant >= 12 && variant <= 14;
        const holder = declare(isRetarget, { kind: "borrow", access: holderAccess, place: nameOf(root.name) }, { kind: "reference", access: holderAccess, target: structureType });
        locals.push(holder);
        const base = derefOf(nameOf(holder.name));
        const under = listPlacesUnder(base, structureType, holderAccess === "write").filter((typed) => formatPlace(typed.place) !== formatPlace(base));
        const borrowed = pick(under, operation.second + operation.extra) as TypedPlace;
        const borrowAccess: Access = holderAccess === "write" && operation.first % 2 === 0 ? "write" : "read";
        const held = declare(false, { kind: "borrow", access: borrowAccess, place: borrowed.place }, { kind: "reference", access: borrowAccess, target: borrowed.type });
        locals.push(held);
        const overlapping = under.filter((typed) => isOverlapping(typed.place, borrowed.place));
        const disjoint = under.filter((typed) => !isOverlapping(typed.place, borrowed.place));
        const writerCallee = isLine ? "k2" : "k0";
        const readerCallee = isLine ? "k3" : "k1";
        const callWith = (argument: Expression, access: Access): void => {
            const callee = access === "write" ? writerCallee : readerCallee;
            useCarriers(callee);
            const call: Expression = { kind: "call", callee, arguments: [{ moved: false, value: argument }], id: 0 };
            if (access === "write") {
                pushStatement({ kind: "expression", value: call, line: 0 });
            } else {
                locals.push(declare(false, call, intType));
            }
        };
        let holderAlive = true;
        if (variant <= 8) {
            touchPlace(pick(disjoint, operation.third) as TypedPlace, operation.third, locals);
        } else if (variant <= 10) {
            touchPlace(pick(overlapping, operation.third) as TypedPlace, operation.third, locals);
        } else if (variant === 11) {
            touchPlace({ place: base, type: structureType, writable: holderAccess === "write" }, operation.third, locals);
        } else if (isRetarget) {
            const fresh = buildSimpleValue(structureType, operation.third);
            if (fresh) {
                const other = declare(true, fresh, structureType);
                pushStatement({ kind: "assign", target: nameOf(holder.name), value: { kind: "borrow", access: holderAccess, place: nameOf(other.name) }, line: 0 });
            }
            // Mostly the borrowed field again, through the new target. Sometimes the borrowed field through the root name.
            const rootPlaces = listPlacesUnder(nameOf(root.name), structureType, true);
            const throughRoot = rootPlaces.find((typed) => formatPlace(typed.place) === formatPlace(borrowed.place).replace(`${holder.name}.*`, root.name));
            touchPlace(throughRoot && roll(30) ? throughRoot : borrowed, operation.third, locals);
        } else if (variant <= 16) {
            // A write reference moves into the call. A read reference is copied.
            callWith(valueOf(nameOf(holder.name)), holderAccess);
            holderAlive = holderAccess === "read";
        } else if (variant <= 18) {
            callWith({ kind: "borrow", access: holderAccess, place: base }, holderAccess);
        }
        const uses = listPlacesUnder(nameOf(held.name), held.type, false).filter((typed) => typed.type.kind === "int" && hasDereference(typed.place));
        touchPlace(pick(uses, operation.extra) as TypedPlace, operation.extra + 1, locals);
        // The holder stays usable after the borrow ends.
        if (holderAlive && roll(40)) {
            touchPlace(pick(under, operation.extra) as TypedPlace, operation.second + 1, locals);
        }
        for (const binding of locals) {
            binding.hidden = true;
        }
    };
    // `val v4 = items(v3.*.values);` for `val v3 = &v2;` and a `Crate`. While the slice is still in use, the code uses
    // `count` through `v3` or the root name, reads the list through a second slice, or appends to the list (rejected).
    const applyListFieldOperation = (operation: Operation): void => {
        useCarriers("Crate");
        const elements = operation.first % 2 === 0 ? [literalOf(operation.first)] : [literalOf(operation.first), literalOf(operation.second)];
        const crate = declare(true, { kind: "structure", typeName: "Crate", fields: [{ name: "values", value: { kind: "list", elements } }, { name: "count", value: literalOf(operation.third) }] }, crateType);
        const locals: Binding[] = [];
        const holderAccess: Access = operation.second % 5 === 0 ? "read" : "write";
        const holder = declare(false, { kind: "borrow", access: holderAccess, place: nameOf(crate.name) }, { kind: "reference", access: holderAccess, target: crateType });
        locals.push(holder);
        const base = derefOf(nameOf(holder.name));
        const sliceAccess: Access = holderAccess === "write" && operation.first % 3 !== 0 ? "write" : "read";
        const view = declare(false, { kind: "items", access: sliceAccess, place: fieldOf(base, "values") }, sliceOf(sliceAccess, intType));
        locals.push(view);
        const count: TypedPlace = { place: fieldOf(base, "count"), type: intType, writable: holderAccess === "write" };
        // Out of 20: 10 `count` through the holder, 2 `count` through the root name, 3 an append, 2 a second slice, 3 nothing.
        const variant = (operation.extra + operation.second + operation.third) % 20;
        if (variant <= 9) {
            touchPlace(count, operation.third, locals);
        } else if (variant <= 11) {
            touchPlace({ place: fieldOf(nameOf(crate.name), "count"), type: intType, writable: true }, operation.third, locals);
        } else if (variant <= 14 && holderAccess === "write") {
            pushStatement({ kind: "append", list: fieldOf(base, "values"), value: literalOf(operation.third), line: 0 });
        } else if (variant <= 16) {
            const second = declare(false, { kind: "items", access: "read", place: fieldOf(base, "values") }, sliceOf("read", intType));
            locals.push(second, declare(false, valueOf(firstElementOf(nameOf(second.name))), intType));
        }
        touchPlace({ place: firstElementOf(nameOf(view.name)), type: intType, writable: sliceAccess === "write" }, operation.extra, locals);
        if (roll(30)) {
            touchPlace(count, operation.second + 1, locals);
        }
        for (const binding of locals) {
            binding.hidden = true;
        }
    };
    // `match v3.*.shape { ... }` for `val v3 = &v2;` and a `Figure`. In the arm of the case that the value has, the code uses
    // `count` through `v3` or the root name, the union field, or the whole value, and then the binding.
    const applyUnionFieldOperation = (operation: Operation): void => {
        useCarriers("Figure");
        const isSpot = operation.first % 4 === 0;
        let payload: Expression = literalOf(operation.first);
        if (isSpot) {
            const point = buildSimpleValue(pointType, operation.second);
            if (!point) {
                return;
            }
            payload = borrowOf(nameOf(declare(true, point, pointType).name));
        }
        const shapeOf = (caseName: string, value: Expression): Expression => ({ kind: "variant", typeName: "Shape", caseName, value });
        const figure = declare(true, { kind: "structure", typeName: "Figure", fields: [{ name: "shape", value: shapeOf(isSpot ? "Spot" : "Circle", payload) }, { name: "count", value: literalOf(operation.third) }] }, figureType);
        const holderAccess: Access = operation.second % 6 === 0 ? "read" : "write";
        const holder = declare(false, { kind: "borrow", access: holderAccess, place: nameOf(figure.name) }, { kind: "reference", access: holderAccess, target: figureType });
        const base = derefOf(nameOf(holder.name));
        const matchAccess: Access = holderAccess === "write" && operation.first % 3 === 1 ? "write" : "read";
        const rawRead = (place: Place): Statement => ({ kind: "declare", mutable: false, name: nameSource.createName(), value: valueOf(place), line: 0 });
        const rawTouch = (place: Place, writable: boolean, value: Expression, seed: number): Statement =>
            writable && seed % 5 < 3 ? { kind: "assign", target: place, value, line: 0 } : rawRead(place);
        const middle: Statement[] = [];
        // Out of 20: 11 `count` through the holder, 2 `count` through the root name, 3 the union field, 1 the whole value, 3 nothing.
        const variant = (operation.extra + operation.second + operation.third) % 20;
        if (variant <= 10) {
            middle.push(rawTouch(fieldOf(base, "count"), holderAccess === "write", literalOf(operation.third), operation.third));
        } else if (variant <= 12) {
            middle.push(rawTouch(fieldOf(nameOf(figure.name), "count"), true, literalOf(operation.third), operation.third));
        } else if (variant <= 15) {
            middle.push(rawTouch(fieldOf(base, "shape"), holderAccess === "write", shapeOf("Circle", literalOf(operation.third)), operation.third));
        } else if (variant === 16) {
            const fresh: Expression = { kind: "structure", typeName: "Figure", fields: [{ name: "shape", value: shapeOf("Circle", literalOf(operation.second)) }, { name: "count", value: literalOf(operation.third) }] };
            middle.push(rawTouch(base, holderAccess === "write", fresh, operation.third));
        }
        const arms: MatchArm[] = ["Circle", "Spot"].map((caseName) => {
            const binding = nameSource.createName();
            const isTaken = (caseName === "Spot") === isSpot;
            const use: Statement =
                caseName === "Circle"
                    ? rawTouch(derefOf(nameOf(binding)), matchAccess === "write", literalOf(operation.extra), operation.extra)
                    : rawRead(fieldOf(derefOf(derefOf(nameOf(binding))), "x"));
            const body = isTaken ? [...middle, use] : roll(50) ? [use] : [];

            return { caseName, binding, body, line: 0, endLine: 0 };
        });
        pushStatement({ kind: "match", access: matchAccess, place: fieldOf(base, "shape"), arms, line: 0, endLine: 0 });
        if (roll(30)) {
            pushStatement(rawTouch(fieldOf(base, "count"), holderAccess === "write", literalOf(operation.second), operation.second));
        }
        holder.hidden = true;
    };
    // `for v5 in items(v2) { v4 = v5; }` for `var v4 = *v3;`, then a use of `v4` after the loop, while the list is still
    // alive. Sometimes the code appends to the list or writes an element in between (rejected), or writes the first target.
    const applyKeptLoopBindingOperation = (operation: Operation): void => {
        const elements = operation.first % 3 === 0 ? [literalOf(operation.first)] : [literalOf(operation.first), literalOf(operation.second)];
        const list = declare(true, { kind: "list", elements }, listOf(intType));
        const access: Access = operation.second % 3 === 0 ? "write" : "read";
        const zero = declare(true, literalOf(operation.third), intType);
        const kept = declare(true, { kind: "borrow", access, place: nameOf(zero.name) }, { kind: "reference", access, target: intType });
        const locals: Binding[] = [kept];
        const element = nameSource.createName();
        const store: Statement = { kind: "assign", target: nameOf(kept.name), value: valueOf(nameOf(element)), line: 0 };
        const loopBody: Statement[] = operation.third % 4 === 0 ? [{ kind: "if", then: [store], otherwise: null, line: 0, thenEndLine: 0, otherwiseEndLine: 0 }] : [store];
        pushStatement({ kind: "for", binding: element, iterable: { kind: "items", access, place: nameOf(list.name) }, body: loopBody, line: 0, endLine: 0, id: 0, drain: false });
        // Out of 20: 10 nothing, 3 a read through a new slice, 3 an append, 2 a write through a new slice, 2 a write to the first target.
        const variant = (operation.extra + operation.first + operation.third) % 20;
        if (variant <= 9) {
            // Nothing between the loop and the use.
        } else if (variant <= 12) {
            const view = declare(false, { kind: "items", access: "read", place: nameOf(list.name) }, sliceOf("read", intType));
            locals.push(view, declare(false, valueOf(firstElementOf(nameOf(view.name))), intType));
        } else if (variant <= 15) {
            pushStatement({ kind: "append", list: nameOf(list.name), value: literalOf(operation.third), line: 0 });
        } else if (variant <= 17) {
            const view = declare(false, { kind: "items", access: "write", place: nameOf(list.name) }, sliceOf("write", intType));
            locals.push(view);
            pushStatement({ kind: "assign", target: firstElementOf(nameOf(view.name)), value: literalOf(operation.third), line: 0 });
        } else {
            assignLiteral(zero, operation.third);
        }
        touchPlace({ place: derefOf(nameOf(kept.name)), type: intType, writable: access === "write" }, operation.extra, locals);
        for (const binding of locals) {
            binding.hidden = true;
        }
    };
    // R58, R59: write references that are reached through each other, in both directions.
    // Mostly two branches with different directions, such as `v5 = &v4.*;` in one and `v4 = &v5.*;` in the other, then a
    // write through two of the references. Sometimes two elements of a list, such as `v4[1] = &v4[0].*;`.
    const applyCrossedBorrowOperation = (operation: Operation): void => {
        const roots = [0, 1, 2].map((offset) => declare(true, literalOf(operation.first + offset), intType));
        const writerType: Type = { kind: "reference", access: "write", target: intType };
        const borrowPlace = (place: Place): Expression => ({ kind: "borrow", access: "write", place });
        const locals: Binding[] = [];
        const slots: Place[] = [];
        if (roll(25)) {
            const list = declare(true, { kind: "list", elements: [borrowPlace(nameOf((roots[0] as Binding).name)), borrowPlace(nameOf((roots[1] as Binding).name))] }, { kind: "list", element: writerType });
            const view = declare(false, { kind: "items", access: "write", place: nameOf(list.name) }, sliceOf("write", writerType));
            locals.push(list, view);
            slots.push(...[0, 1].map((value): Place => ({ kind: "index", of: nameOf(view.name), index: { kind: "literal", value } })));
        } else {
            for (const root of roots) {
                const holder = declare(true, borrowPlace(nameOf(root.name)), writerType);
                locals.push(holder);
                slots.push(nameOf(holder.name));
            }
        }
        const pickSlot = (): Place => slots[roll(50) ? 0 : roll(50) ? 1 : slots.length - 1] as Place;
        const buildStores = (count: number): Statement[] =>
            Array.from({ length: count }, (): Statement => {
                const source = roll(30) ? nameOf((roots[roll(50) ? 0 : 2] as Binding).name) : derefOf(pickSlot());

                return { kind: "assign", target: pickSlot(), value: borrowPlace(source), line: 0 };
            });
        if (roll(80)) {
            pushStatement({ kind: "if", then: buildStores(1 + (operation.second % 3)), otherwise: buildStores(1 + (operation.third % 3)), line: 0, thenEndLine: 0, otherwiseEndLine: 0 });
        } else {
            buildStores(1 + (operation.second % 3)).forEach(pushStatement);
        }
        for (const offset of [0, 1]) {
            pushStatement({ kind: "assign", target: derefOf(pickSlot()), value: literalOf(operation.extra + offset), line: 0 });
        }
        for (const binding of locals) {
            binding.hidden = true;
        }
    };
    // Picks one of the slice 18 patterns. The `match` pattern needs the unions of slice 12.
    const applyBorrowThroughHolderOperation = (operation: Operation): void => {
        if (features.unions && roll(60)) {
            applyUnionFieldOperation(operation);
            return;
        }
        const choice = operation.second % 10;
        if (choice <= 3) {
            applyFieldBorrowOperation(operation);
        } else if (choice <= 6) {
            applyListFieldOperation(operation);
        } else {
            applyKeptLoopBindingOperation(operation);
        }
    };

    // A recursive function starts with its base case, then calls itself.
    if (body.self) {
        emitExit("return", true, seed);
        pushSelfCall(body.self, seed, false);
    }
    // A closure takes the operations that follow it as its body, so the loop walks an index.
    let operationIndex = 0;
    while (operationIndex < operations.length) {
        const operation = operations[operationIndex] as Operation;
        operationIndex += 1;
        mixIn(operation);
        const mutable = operation.first % 2 === 0;
        if (closureDepth === 0 && features.resources && operation.extra < 22) {
            applyResourceOperation(operation, mutable);
            continue;
        }
        if (closureDepth === 0 && features.arenas && operation.extra >= 78) {
            applyArenaOperation(operation, mutable);
            continue;
        }
        if (closureDepth === 0 && features.errors && operation.extra >= 22 && operation.extra < 34) {
            applyExitOperation(operation, mutable);
            continue;
        }
        if (closureDepth === 0 && features.unions && operation.extra >= 34 && operation.extra < 46) {
            applyUnionOperation(operation, mutable);
            continue;
        }
        if (closureDepth === 0 && features.recursion && operation.extra >= 46 && operation.extra < 56) {
            applyRecursionOperation(operation, mutable);
            continue;
        }
        if (closureDepth === 0 && features.fieldResults && operation.extra >= 56 && operation.extra < 62) {
            applyFieldResultOperation(operation);
            continue;
        }
        if (closureDepth === 0 && features.placeClosures && operation.extra >= 62 && operation.extra < 68) {
            applyPlaceClosureOperation(operation, mutable);
            continue;
        }
        if (closureDepth === 0 && features.recursiveTypes && operation.extra >= 68 && operation.extra < 78) {
            applyRecursiveTypeOperation(operation, mutable);
            continue;
        }
        switch (operation.kind) {
            case 29:
                // List element results, write references in by-value parameters, and closures passed to generic functions.
                // Most of these operations do nothing, because many of the patterns end in a rejection on purpose.
                // Slice 18 borrows through a holder take a part of the operations that did nothing, so the others keep their share.
                if (closureDepth > 0) {
                    break;
                }
                if (roll(12)) {
                    applyCrossedBorrowOperation(operation);
                    break;
                }
                if (roll(25)) {
                    applyBorrowThroughHolderOperation(operation);
                    break;
                }
                if (roll(53)) {
                    break;
                }
                if (roll(34)) {
                    applyElementResultOperation(operation);
                } else if (roll(50)) {
                    applyOwnedWriterOperation(operation);
                } else {
                    applyClosureGenericOperation(operation);
                }
                break;
            case 24: {
                if (closureDepth >= 1) {
                    break;
                }
                const bodyLength = operation.first % 4;
                const bodyOperations = operations.slice(operationIndex, operationIndex + bodyLength);
                operationIndex += bodyLength;
                const outerBindings = listBindings();
                const parameters = operation.second % 2 === 0 ? [{ name: nameSource.createName(), type: intType }] : [];
                const resultKind = operation.third % 3;
                const resultType: Type = resultKind === 0 ? { kind: "unit" } : resultKind === 1 ? intType : readOf(intType);
                const innerBindings = [...outerBindings.map((binding) => ({ ...binding, external: true })), ...parameters.map((parameter) => createBinding(parameter.name, parameter.type, false, 1))];
                const built = buildStatements(bodyOperations, innerBindings, context, operation.third + 1, closureDepth + 1, resultKind === 0 ? null : { type: resultType, arena: null, seed: operation.third }, {
                    kind: "closure",
                    fallible: false,
                    self: null,
                    parameters: new Set(),
                });
                // R40: a file cannot be captured with `^`.
                const movable = outerBindings.filter((binding) => (binding.type.kind === "box" || binding.type.kind === "list") && !containsFile(binding.type) && !binding.hidden && (!isOwnerType(binding.type) || canConsume(binding)));
                const moved = operation.third % 5 === 0 ? pick(movable, operation.second) : undefined;
                const closure: Extract<Expression, { kind: "closure" }> = {
                    kind: "closure",
                    moves: moved ? [moved.name] : [],
                    parameters,
                    body: built.statements,
                    result: built.result,
                    line: 0,
                    endLine: 0,
                };
                const writes = listCaptureModes(closure, outerBindings, features.capturesPlaces).some((mode) => mode === "write");
                declare(true, closure, { kind: "function", parameters: parameters.map((parameter) => parameter.type), result: built.result ? resultType : { kind: "unit" }, writes, owns: closure.moves.length > 0 });
                break;
            }
            case 27:
            case 28:
            case 26: {
                // A call of a generic function with one of several type arguments.
                const callee = pick(
                    functions.filter((candidate) => candidate.typeParameters.length > 0),
                    operation.second,
                );
                const typeArgument = pick(typeArgumentPalette, operation.first);
                if (!callee || !typeArgument) {
                    break;
                }
                const typeParameter = callee.typeParameters[0] as { name: string; copyable: boolean };
                if (typeParameter.copyable && isMoving(typeArgument)) {
                    break;
                }
                const typeArguments = new Map([[typeParameter.name, typeArgument]]);
                const callArguments = buildArguments(callee.parameters, typeArguments, operation.third);
                if (callArguments) {
                    pushCallResult({ kind: "call", callee: callee.name, arguments: callArguments, id: 0 }, substituteType(callee.resultType, typeArguments), mutable);
                }
                break;
            }
            case 25: {
                const callable = listPlaces().filter((typed) => typed.place.kind === "name" && (typed.type.kind === "function" || (typed.type.kind === "reference" && typed.type.target.kind === "function")));
                const chosen = pick(callable, operation.second);
                if (!chosen || chosen.place.kind !== "name") {
                    break;
                }
                const closureType = (chosen.type.kind === "reference" ? chosen.type.target : chosen.type) as Extract<Type, { kind: "function" }>;
                const callArguments: Argument[] = [];
                for (const [index, parameterType] of closureType.parameters.entries()) {
                    const value = pick(listValuesOfType(parameterType, operation.third + index), operation.third + index);
                    if (!value) {
                        break;
                    }
                    callArguments.push({ moved: false, value });
                }
                if (callArguments.length !== closureType.parameters.length) {
                    break;
                }
                pushCallResult({ kind: "call", callee: chosen.place.name, arguments: callArguments, id: 0 }, closureType.result, mutable);
                break;
            }
            case 0:
                openScope("block");
                break;
            case 1:
                openScope("then");
                break;
            case 2:
                openScope("while");
                break;
            case 3: {
                const current = getCurrentScope();
                if (current.kind === "then") {
                    releaseScope(current);
                    const then = scopes.pop() as Scope;
                    scopes.push(createScope("otherwise", then.statements));
                } else if (current.kind === "arm" && current.match && current.match.arms.length + 1 < current.match.union.fields.length) {
                    releaseScope(current);
                    recordArm(current.match, scopes.pop() as Scope);
                    openArm(current.match);
                }
                break;
            }
            case 4:
                if (scopes.length > 1) {
                    closeScope();
                }
                break;
            case 20: {
                const listType = listOf(pick(listElementPalette, operation.second) as Type);
                const value = pick(listValuesOfType(listType, operation.third), operation.third);
                if (value) {
                    declare(mutable, value, listType);
                }
                break;
            }
            case 21: {
                const list = pick(
                    listWritablePlaces().filter((candidate) => candidate.type.kind === "list"),
                    operation.second,
                );
                const value = list && list.type.kind === "list" ? pick(listValuesOfType(list.type.element, operation.third), operation.third) : undefined;
                if (list && value) {
                    pushStatement({ kind: "append", list: list.place, value, line: 0 });
                }
                break;
            }
            case 22:
            case 23: {
                const access = operation.first % 2 === 0 ? "read" : "write";
                const lists = (access === "write" ? listWritablePlaces() : listPlaces()).filter((candidate) => candidate.type.kind === "list");
                const slices = listPlaces().filter((candidate) => candidate.type.kind === "slice" && candidate.type.access === access);
                const sourceIndex = operation.second % (lists.length + slices.length || 1);
                const list = lists[sourceIndex];
                const slice = slices[sourceIndex - lists.length];
                const element = list && list.type.kind === "list" ? list.type.element : slice && slice.type.kind === "slice" ? slice.type.element : undefined;
                const iterable: Expression | undefined = list ? { kind: "items", access, place: list.place } : slice ? { kind: "place", place: slice.place } : undefined;
                if (!element || !iterable) {
                    break;
                }
                if (operation.kind === 22) {
                    declare(mutable, iterable, sliceOf(access, element));
                } else {
                    openLoop(nameSource.createName(), { kind: "reference", access, target: element }, iterable, false);
                }
                break;
            }
            case 19: {
                const boxType = boxOf(operation.second % 2 === 0 ? intType : pointType);
                const value = pick(listValuesOfType(boxType, operation.third), operation.third);
                if (value) {
                    declare(mutable, value, boxType);
                }
                break;
            }
            case 5:
            case 16:
            case 17:
            case 18:
                buildCall(operation, functions, mutable);
                break;
            case 6: {
                const ints = listValuesOfType(intType, operation.third);
                const value = pick(ints, operation.second) as Expression;
                declare(mutable, operation.third % 3 === 0 ? { kind: "add", left: value, right: { kind: "literal", value: 1 } } : value, intType);
                break;
            }
            case 7: {
                const typed = pick(listPlaces(), operation.second);
                if (typed) {
                    declare(mutable, { kind: "borrow", access: "read", place: typed.place }, readOf(typed.type));
                }
                break;
            }
            case 8: {
                const typed = pick(listWritablePlaces(), operation.second);
                if (typed) {
                    declare(mutable, { kind: "borrow", access: "write", place: typed.place }, writeOf(typed.type));
                }
                break;
            }
            case 9: {
                const typed = pick(listPlaces().filter(canMove), operation.second);
                if (typed) {
                    declare(mutable, { kind: "place", place: typed.place }, typed.type);
                }
                break;
            }
            case 10:
            case 11: {
                // R38: an owner is overwritten only after it was consumed in the same scope, or rarely by mistake.
                const isThroughReference = operation.kind === 11;
                const allowMistake = roll(mistakePercent);
                const consumedOwners = isThroughReference
                    ? []
                    : listBindings()
                          .filter((binding) => binding.mutable && binding.consumed && !binding.deferred && !binding.external && binding.depth === scopes.length && isOwnerType(binding.type))
                          .map((binding): TypedPlace => ({ place: nameOf(binding.name), type: binding.type, writable: true }));
                const typed = pick(
                    [...listWritablePlaces().filter((candidate) => hasDereference(candidate.place) === isThroughReference && (allowMistake || !isOwnerType(candidate.type))), ...consumedOwners],
                    operation.second,
                );
                const value = typed ? pick(listValuesOfType(typed.type, operation.third), operation.third) : undefined;
                if (typed && value) {
                    pushStatement({ kind: "assign", target: typed.place, value, line: 0 });
                    const binding = typed.place.kind === "name" ? findBinding(typed.place.name) : undefined;
                    if (binding && binding.depth === scopes.length) {
                        binding.consumed = false;
                    }
                }
                break;
            }
            case 12: {
                const structure = pick(literalStructures, operation.second) as StructureDeclaration;
                const literal = buildLiteral(structure.name, operation.third, 0);
                if (literal) {
                    declare(mutable, literal, { kind: "structure", name: structure.name });
                }
                break;
            }
            default: {
                const typed = pick(
                    listPlaces().filter((candidate) => candidate.type.kind === "int"),
                    operation.second,
                );
                if (typed) {
                    declare(true, { kind: "place", place: typed.place }, intType);
                }
                break;
            }
        }
    }
    while (scopes.length > 1) {
        closeScope();
    }
    // A fallible function fails on some path.
    if (body.kind === "function" && body.fallible && failingExitCount === 0) {
        emitExit("fail", true, seed);
    }

    const root = getCurrentScope();
    let result: Expression | null = null;
    if (resultRequest && resultRequest.arena && resultRequest.type.kind === "reference") {
        const arenaPath = formatPlace(resultRequest.arena);
        const made = root.bindings.filter((binding) => binding.arena === arenaPath && !binding.consumed && isSameType(binding.type, resultRequest.type));
        const chosen = pick(made, resultRequest.seed);
        const target = resultRequest.type.target;
        const value = chosen ? undefined : target.kind === "structure" ? buildLiteral(target.name, resultRequest.seed, 0) : pick(listValuesOfType(target, resultRequest.seed), resultRequest.seed);
        if (chosen) {
            result = { kind: "place", place: nameOf(chosen.name) };
        } else if (value) {
            result = { kind: "create", access: resultRequest.type.access, owner: resultRequest.arena, value, id: 0 };
        }
    } else if (resultRequest) {
        result = pick(listResultCandidates(resultRequest.type, listPlacesOfBindings(root.bindings).filter(isLive), canMove), resultRequest.seed) ?? null;
    }
    if (result) {
        markMoves(result);
    }
    releaseScope(root);

    return { statements: root.statements, bindings: root.bindings, result, exitValues };
}

// Gives the functions of the program that `buildFunction` made random places. The bodies do not know them, so some do not fit.
function addRandomPlaces(source: string, functions: FunctionDeclaration[], seed: number): string {
    let state = seed + 1;
    // A small generator of numbers, so that the same plan always gives the same program.
    const roll = (count: number): number => {
        state = (state * 48271) % 2147483647;

        return state % count;
    };
    const isDeclaration = (line: string): boolean => /^item [A-Z]\w* ?[[=]/.test(line);
    const lines = source.split("\n");
    const namer = createPlaceNamer(structures.map(formatStructure), roll, chooseOwnName);
    const signatureByName = new Map(
        functions.map((declaration) => {
            const parameters = declaration.parameters.map(({ name, owned, type }) => `${owned ? "^" : ""}${name}: ${formatType(type)}`.replaceAll(formatType(arenaType), "Arena"));
            const inArena = listResultPlaces(declaration).map(({ path, fresh }) => `${fresh ? "new " : ""}${path}`);
            const paths = inArena.length > 0 ? inArena : declaration.parameters.flatMap(listPathCandidates);

            return [declaration.name, namer.nameSignature(`item ${declaration.name}(${parameters.join(", ")}): ${formatType(declaration.resultType)}`, () => paths)] as const;
        }),
    );

    return lines
        .map((line) => {
            const name = isDeclaration(line) ? undefined : line.match(/^item (\w+)\(/)?.[1];
            const signature = name === undefined ? undefined : signatureByName.get(name);

            return signature ? `${signature}${functions.find((declaration) => declaration.name === name)?.fallible ? " !" : ""} = {` : line;
        })
        .join("\n");
}

function buildFunction(plan: FunctionPlan, index: number, context: Context): FunctionDeclaration {
    const { nameSource, features } = context;
    // With slice 16, a function may also take a chain or a tree.
    const palette = features.recursiveTypes ? [...parameterPalette, ...recursiveParameterPalette] : parameterPalette;
    const parameters: Parameter[] = plan.parameterTypes.map((typeIndex) => {
        const type = palette[typeIndex % palette.length] as Type;

        return { name: nameSource.createName(), owned: type.kind !== "reference" && type.kind !== "slice" && isMoving(type), type };
    });
    const isFileFunction = plan.flavor === 0 && features.resources;
    const isArenaFunction = plan.flavor === 1 && features.arenas;
    if (isFileFunction) {
        const type = pick(fileParameterPalette, plan.seed) as Type;
        parameters.splice(plan.seed % (parameters.length + 1), 0, { name: nameSource.createName(), owned: type.kind === "file", type });
    }
    const arenaParameter: Parameter | null = isArenaFunction ? { name: nameSource.createName(), owned: false, type: plan.seed % 2 === 0 ? readOf(arenaType) : writeOf(arenaType) } : null;
    if (arenaParameter) {
        parameters.unshift(arenaParameter);
    }
    const candidates = parameters.flatMap(listPathCandidates);
    const bindings: Binding[] = parameters.map((parameter) => createBinding(parameter.name, parameter.type, false, 1));

    let resultType = resultPalette[plan.resultType % resultPalette.length] as Type;
    let resultRequest: ResultRequest | null = { type: resultType, arena: null, seed: plan.seed };
    if (arenaParameter) {
        // A result in the arena, in any place or in a `new` one (R44).
        resultType = { ...(arenaResultPalette[plan.resultType % arenaResultPalette.length] as Extract<Type, { kind: "reference" }>), places: [{ path: `${arenaParameter.name}.*`, fresh: plan.nameMode % 2 === 0 }] };
        resultRequest = { type: resultType, arena: { kind: "dereference", of: nameOf(arenaParameter.name) }, seed: plan.seed };
    } else if (isFileFunction && plan.resultType % 3 === 0) {
        resultType = fileType;
        resultRequest = { type: resultType, arena: null, seed: plan.seed };
    }
    const fallible = features.errors && plan.failMode < 2;
    const isRecursive = features.recursion && plan.flavor === 2;
    if (isRecursive) {
        resultType = intType;
        resultRequest = { type: resultType, arena: null, seed: plan.seed };
    }
    if (resultType.kind === "unit" || (listReferencePaths(resultType).length > 0 && candidates.length === 0)) {
        resultRequest = null;
    }
    const name = `f${index}`;
    const self: FunctionDeclaration | null = isRecursive ? { name, trusted: false, typeParameters: [], places: [], parameters, resultType, body: [], result: null, fallible, line: 0, resultLine: 0, endLine: 0 } : null;
    const unownedParameters = new Set(parameters.filter((parameter) => !parameter.owned).map((parameter) => parameter.name));
    const built = buildStatements(plan.operations, bindings, context, plan.seed, 0, resultRequest, { kind: "function", fallible, self, parameters: unownedParameters });
    // Early returns already give the result type. If no final result was found, the value of one of them can stand at the end too.
    built.result ??= built.exitValues[0] ?? null;
    if (!built.result) {
        resultType = { kind: "unit" };
    }
    // A file behind a reference parameter is read once, so `size` through a reference appears in every such function.
    for (const parameter of parameters) {
        if (parameter.type.kind === "reference" && parameter.type.target.kind === "file") {
            built.statements.unshift({ kind: "declare", mutable: false, name: nameSource.createName(), value: { kind: "size", place: { kind: "dereference", of: nameOf(parameter.name) } }, line: 0 });
        }
    }

    return { name, trusted: false, typeParameters: [], places: [], parameters, resultType, body: built.statements, result: built.result, fallible, line: 0, resultLine: 0, endLine: 0 };
}

type ProgramOptions = { arenas: boolean; slices: number };

function chooseFeatures(seeds: FeatureSeeds, options: ProgramOptions): Features {
    return {
        explicitFrees: options.slices >= 9 && seeds.explicit % 2 === 0,
        resources: options.slices >= 9 && seeds.resources < 30,
        arenas: options.arenas && options.slices >= 10 && seeds.arenas < 30,
        errors: options.slices >= 11 && seeds.errors < 25,
        unions: options.slices >= 12 && seeds.unions < 25,
        recursion: options.slices >= 13 && seeds.recursion < 25,
        fieldResults: options.slices >= 14 && seeds.fieldResults < 25,
        placeClosures: options.slices >= 15 && seeds.placeClosures < 25,
        capturesPlaces: options.slices >= 15,
        recursiveTypes: options.slices >= 16 && seeds.recursiveTypes < 25,
        chainsInArenas: options.arenas && options.slices >= 16 && seeds.recursiveTypes % 4 !== 0,
    };
}

function buildProgram(plans: FunctionPlan[], operations: Operation[], choices: boolean[], seeds: FeatureSeeds, options: ProgramOptions): GeneratedProgram {
    const nameSource = new NameSource();
    const features = chooseFeatures(seeds, options);
    const generics = listGenericTemplates();
    // Some programs with arenas also get one arena function that breaks its `new` place.
    const brokenArenaFunction = seeds.arenas % 16 === 3 ? (seeds.arenas === 3 ? "an6" : "an7") : null;
    const arenaFunctions = features.arenas ? listArenaTemplates().filter((template) => !brokenArenaFunctions.has(template.name) || template.name === brokenArenaFunction) : [];
    // Some programs with recursion and errors also get the recursive function that frees its box twice.
    const brokenRecursiveFunction = features.errors && seeds.recursion % 8 === 1 ? "r5" : null;
    const allowsArenas = options.arenas && options.slices >= 10;
    const recursiveFunctions = features.recursion
        ? listRecursiveTemplates().filter(
              (template) => (!template.fallible || features.errors) && (allowsArenas || !mentionsArena(template)) && (!brokenRecursiveFunctions.has(template.name) || template.name === brokenRecursiveFunction),
          )
        : [];
    // Some programs with slice 14 calls also get the function that returns a field that its signature does not name.
    const brokenFieldResultFunction = seeds.fieldResults === 1 ? "p9" : null;
    const fieldResultFunctions = features.fieldResults ? listFieldResultTemplates().filter((template) => !brokenFieldResultFunctions.has(template.name) || template.name === brokenFieldResultFunction) : [];
    const recursiveTypeFunctions = features.recursiveTypes ? listRecursiveTypeTemplates() : [];
    const functions: FunctionDeclaration[] = [...generics];
    const usedCarriers = new Set<string>();
    for (const [index, plan] of plans.entries()) {
        functions.push(buildFunction(plan, index, { functions: [...functions], arenaFunctions, recursiveFunctions, fieldResultFunctions, recursiveTypeFunctions, nameSource, features, usedCarriers }));
    }
    const built = buildStatements(operations, [], { functions, arenaFunctions, recursiveFunctions, fieldResultFunctions, recursiveTypeFunctions, nameSource, features, usedCarriers }, choices.length + operations.length, 0, null, {
        kind: "program",
        fallible: features.errors,
        self: null,
        parameters: new Set(),
    });
    const source = addRandomPlaces(declareArena(formatProgram({
        explicitFrees: features.explicitFrees,
        structures: listDeclaredStructures([
            ...literalStructures,
            ...(features.arenas ? [quadStructure] : []),
            ...(features.unions ? unionStructures : []),
            ...(features.recursiveTypes ? recursiveStructures : []),
            ...carrierStructures.filter((structure) => usedCarriers.has(structure.name)),
        ]),
        functions: [
            ...generics,
            ...arenaFunctions,
            ...recursiveFunctions,
            ...fieldResultFunctions,
            ...recursiveTypeFunctions,
            ...listCarrierTemplates().filter((template) => usedCarriers.has(template.name)),
            ...functions.slice(generics.length),
        ],
        body: built.statements,
    })), functions.slice(generics.length), plans.reduce((sum, plan) => sum * 31 + plan.seed * 8 + plan.nameMode, choices.length) % 2147483646);

    // Parsing the printed text gives every statement its real line number and every call its id.
    try {
        return { program: parseProgram(source), source, choices };
    } catch (error) {
        throw new Error(`${String(error)}\n${source}`);
    }
}

// Puts the library arena into a printed program that uses it, where the printer puts structures and functions.
function declareArena(source: string): string {
    const printed = source.replaceAll(formatType(arenaType), "Arena");
    if (!/\bArena\b/.test(printed)) {
        return printed;
    }
    const lines = printed.split("\n");
    const start = lines[0] === "explicit frees;" ? 1 : 0;
    const functionStart = lines.length - [...lines].reverse().findIndex((line) => /^item \w+(\[[\w, ]*\])? = /.test(line));
    const [structure, ...functions] = arenaLibrary;

    return [...lines.slice(0, start), structure as string, ...lines.slice(start, Math.max(functionStart, start)), ...functions, ...lines.slice(Math.max(functionStart, start))].join("\n");
}

// Without `noBias`, fast-check prefers 0 and 1, which open scopes and leave them empty.
const operationArbitrary = fc.record({
    kind: fc.noBias(fc.nat({ max: 29 })),
    first: fc.noBias(fc.nat({ max: 60 })),
    second: fc.noBias(fc.nat({ max: 60 })),
    third: fc.noBias(fc.nat({ max: 60 })),
    extra: fc.noBias(fc.nat({ max: 99 })),
});

const functionPlanArbitrary = fc.record({
    parameterTypes: fc.array(fc.noBias(fc.nat({ max: 60 })), { minLength: 1, maxLength: 3 }),
    resultType: fc.noBias(fc.nat({ max: 60 })),
    nameMode: fc.noBias(fc.nat({ max: 7 })),
    seed: fc.noBias(fc.nat({ max: 1000 })),
    flavor: fc.noBias(fc.nat({ max: 5 })),
    failMode: fc.noBias(fc.nat({ max: 3 })),
    operations: fc.array(operationArbitrary, { maxLength: 10, size: "max" }),
});

const featureSeedsArbitrary = fc.record({
    explicit: fc.noBias(fc.nat({ max: 1 })),
    resources: fc.noBias(fc.nat({ max: 99 })),
    arenas: fc.noBias(fc.nat({ max: 99 })),
    errors: fc.noBias(fc.nat({ max: 99 })),
    unions: fc.noBias(fc.nat({ max: 99 })),
    recursion: fc.noBias(fc.nat({ max: 99 })),
    fieldResults: fc.noBias(fc.nat({ max: 99 })),
    placeClosures: fc.noBias(fc.nat({ max: 99 })),
    recursiveTypes: fc.noBias(fc.nat({ max: 99 })),
});

// `arenas: false` leaves out every slice 10 feature. `slices` leaves out the features of every later slice.
export function createProgramArbitrary(options: { arenas: boolean; slices?: number }): fc.Arbitrary<GeneratedProgram> {
    const programOptions: ProgramOptions = { arenas: options.arenas, slices: options.slices ?? sliceLimit };

    return fc
        .tuple(fc.array(functionPlanArbitrary, { minLength: 1, maxLength: 3 }), fc.array(operationArbitrary, { minLength: 1, maxLength: 30, size: "max" }), fc.array(fc.boolean(), { maxLength: 24 }), featureSeedsArbitrary)
        .map(([plans, operations, choices, seeds]) => buildProgram(plans, operations, choices, seeds, programOptions));
}

export const programArbitrary: fc.Arbitrary<GeneratedProgram> = createProgramArbitrary({ arenas: arenasEnabled });
