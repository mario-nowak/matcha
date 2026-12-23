import fc from "fast-check";
import { arenaLibrary } from "./library.ts";

// Random programs for the model: numbers, structures, references, branches, loops, blocks, functions, boxes,
// lists, unions, trees and chains of nodes.
// Every program starts with a pool of names that point at each other, so a few statements already build aliases.

type HeapTypeName = "BoxInt" | "BoxWriter" | "Numbers" | "Writers" | "Readers" | "WriteBoxInt" | "ReadBoxWriter" | "WriteNumbers" | "WriteWriters" | "ReadReaders";
type SliceTypeName = "ReadSlice" | "WriteSlice" | "WriterSlice" | "ReaderSlice";
type RecursiveTypeName = "Shape" | "Tree" | "Fork" | "BoxFork" | "Node" | "Link" | "Cell" | "Rest";
type RecursivePointerName = "ReadShape" | "WriteShape" | "ReadReader" | "ReadTree" | "WriteTree" | "ReadBoxFork" | "WriteBoxFork" | "ReadNode" | "WriteNode" | "ReadReadNode" | "WriteReadNode" | "ReadCell" | "WriteCell" | "ReadWriteCell" | "WriteWriteCell";
type TypeName = RecursiveTypeName | RecursivePointerName | HeapTypeName | SliceTypeName | "int" | "Point" | "Pair" | "View" | "Nest" | "WriteNest" | "Bag" | "ReadInt" | "WriteInt" | "ReadPoint" | "WritePoint" | "WriteWriter" | "ReadWriter" | "WriteReader" | "WritePair" | "WriteView";
type KnownPlace = { text: string; type: TypeName; isWritable: boolean };
type Name = { name: string; type: TypeName; isMutable: boolean };
type GeneratedParameter = { name: string; type: TypeName; isOwned: boolean };
type GeneratedFunction = { name: string; parameters: GeneratedParameter[]; result: TypeName | "unit" };

const referenceTypes: Partial<Record<TypeName, { sign: "*" | "&"; target: TypeName }>> = {
    ReadInt: { sign: "*", target: "int" },
    WriteInt: { sign: "&", target: "int" },
    ReadPoint: { sign: "*", target: "Point" },
    WritePoint: { sign: "&", target: "Point" },
    WriteWriter: { sign: "&", target: "WriteInt" },
    ReadWriter: { sign: "*", target: "WriteInt" },
    WriteReader: { sign: "&", target: "ReadInt" },
    WritePair: { sign: "&", target: "Pair" },
    WriteView: { sign: "&", target: "View" },
    WriteNest: { sign: "&", target: "Nest" },
    WriteBoxInt: { sign: "&", target: "BoxInt" },
    ReadBoxWriter: { sign: "*", target: "BoxWriter" },
    WriteNumbers: { sign: "&", target: "Numbers" },
    WriteWriters: { sign: "&", target: "Writers" },
    ReadReaders: { sign: "*", target: "Readers" },
    ReadShape: { sign: "*", target: "Shape" },
    WriteShape: { sign: "&", target: "Shape" },
    ReadReader: { sign: "*", target: "ReadInt" },
    ReadTree: { sign: "*", target: "Tree" },
    WriteTree: { sign: "&", target: "Tree" },
    ReadBoxFork: { sign: "*", target: "BoxFork" },
    WriteBoxFork: { sign: "&", target: "BoxFork" },
    ReadNode: { sign: "*", target: "Node" },
    WriteNode: { sign: "&", target: "Node" },
    ReadReadNode: { sign: "*", target: "ReadNode" },
    WriteReadNode: { sign: "&", target: "ReadNode" },
    ReadCell: { sign: "*", target: "Cell" },
    WriteCell: { sign: "&", target: "Cell" },
    ReadWriteCell: { sign: "*", target: "WriteCell" },
    WriteWriteCell: { sign: "&", target: "WriteCell" },
};
const boxTypes: Partial<Record<TypeName, TypeName>> = { BoxInt: "int", BoxWriter: "WriteInt", BoxFork: "Fork" };
// The first case holds no recursive value.
const unionCases: Partial<Record<TypeName, [string, TypeName][]>> = {
    Shape: [["Circle", "int"], ["Spot", "ReadInt"]],
    Tree: [["Leaf", "WriteInt"], ["Branch", "BoxFork"]],
    Link: [["End", "int"], ["Next", "ReadNode"]],
    Rest: [["Stop", "int"], ["More", "WriteCell"]],
};
const listTypes: Partial<Record<TypeName, TypeName>> = { Numbers: "int", Writers: "WriteInt", Readers: "ReadInt" };
const sliceTypes: Partial<Record<TypeName, { sign: "" | "&"; element: TypeName; list: TypeName }>> = {
    ReadSlice: { sign: "", element: "int", list: "Numbers" },
    WriteSlice: { sign: "&", element: "int", list: "Numbers" },
    WriterSlice: { sign: "&", element: "WriteInt", list: "Writers" },
    ReaderSlice: { sign: "", element: "ReadInt", list: "Readers" },
};
const structureFields: Partial<Record<TypeName, [string, TypeName][]>> = {
    Point: [["a", "int"], ["b", "int"]],
    Pair: [["f", "WriteInt"], ["g", "WriteInt"]],
    View: [["u", "ReadInt"], ["v", "ReadInt"]],
    Nest: [["i", "View"], ["o", "WriteView"], ["w", "WriteInt"]],
    Bag: [["n", "Numbers"], ["b", "BoxInt"], ["ws", "Writers"]],
    Fork: [["left", "Tree"], ["right", "Tree"]],
    Node: [["data", "ReadInt"], ["next", "Link"]],
    Cell: [["data", "ReadInt"], ["next", "Rest"]],
};
const movingTypes: TypeName[] = ["WriteShape", "Tree", "Fork", "BoxFork", "WriteTree", "WriteBoxFork", "WriteNode", "WriteReadNode", "Cell", "Rest", "WriteCell", "WriteWriteCell", "BoxInt", "BoxWriter", "Numbers", "Writers", "Readers", "WriteBoxInt", "WriteNumbers", "WriteWriters", "WriteSlice", "WriterSlice", "Bag", "Pair", "Nest", "WriteNest", "WriteInt", "WritePoint", "WriteWriter", "WriteReader", "WritePair", "WriteView"];
const declarations = ["item Point = structure { a: int; b: int; };", "item Pair = moving structure { f: &int; g: &int; };", "item View = structure { u: *int; v: *int; };", "item Nest = moving structure { i: View; o: &View; w: &int; };", "item Bag = moving structure { n: List<int>; b: Box<int>; ws: List<&int>; };", "item Shape = union { Circle: int, Spot: *int };", "item Tree = moving union { Leaf: &int, Branch: Box<Fork> };", "item Fork = moving structure { left: Tree; right: Tree; };", "item Node = structure { data: *int; next: Link; };", "item Link = union { End: int, Next: *Node };", "item Cell = moving structure { data: *int; next: Rest; };", "item Rest = moving union { Stop: int, More: &Cell };", "item Room = moving structure { data: *int; next: Door; };", "item Door = moving union { Stop: int, More: &Hall };", "item Hall = moving structure { data: *int; next: Exit; };", "item Exit = moving union { Stop: int, More: &Room };"];
// The pool. A later entry may use the names of an earlier one.
const pool: [string, TypeName, string][] = [
    ["x", "int", "1"],
    ["y", "int", "2"],
    ["z", "int", "3"],
    ["p", "Point", "Point { a = 1, b = 2 }"],
    ["w1", "WriteInt", "&x"],
    ["w2", "WriteInt", "&y"],
    ["w3", "WriteInt", "&p.a"],
    ["ww1", "WriteWriter", "&w1"],
    ["ww2", "WriteWriter", "&w2"],
    ["r1", "ReadInt", "*z"],
    ["r2", "ReadInt", "*p.b"],
    ["wr", "WriteReader", "&r1"],
    ["q", "Pair", "Pair { f = &x, g = &y }"],
    ["wq", "WritePair", "&q"],
    ["v", "View", "View { u = *x, v = *y }"],
    ["wv", "WriteView", "&v"],
    ["t", "Nest", "Nest { i = View { u = *y, v = *z }, o = &v, w = &x }"],
    ["wt", "WriteNest", "&t"],
    ["b1", "BoxInt", "Box(1)"],
    ["b2", "BoxWriter", "Box(&x)"],
    ["l1", "Numbers", "List(1, 2)"],
    ["l2", "Writers", "List(&x, &y)"],
    ["l3", "Readers", "List(*x, *z)"],
    ["wb", "WriteBoxInt", "&b1"],
    ["wl1", "WriteNumbers", "&l1"],
    ["wl2", "WriteWriters", "&l2"],
    ["s1", "WriteSlice", "mutableItems(l1)"],
    ["s2", "WriterSlice", "mutableItems(l2)"],
    ["s3", "ReaderSlice", "items(l3)"],
    ["sh", "Shape", "Shape.Spot(*x)"],
    ["wsh", "WriteShape", "&sh"],
    ["tr1", "Tree", "Tree.Branch(Box(Fork { left = Tree.Leaf(&x), right = Tree.Leaf(&y) }))"],
    ["wtr", "WriteTree", "&tr1"],
    ["rtr", "ReadTree", "*tr1"],
    ["nd3", "Node", "Node { data = *z, next = Link.End(0) }"],
    ["nd2", "Node", "Node { data = *y, next = Link.Next(*nd3) }"],
    ["nd1", "Node", "Node { data = *x, next = Link.Next(*nd2) }"],
    ["wnd", "WriteNode", "&nd1"],
    ["rnd", "ReadNode", "*nd1"],
    ["ce3", "Cell", "Cell { data = *z, next = Rest.Stop(0) }"],
    ["ce2", "Cell", "Cell { data = *y, next = Rest.More(&ce3) }"],
    ["ce1", "Cell", "Cell { data = *x, next = Rest.More(&ce2) }"],
    ["wce", "WriteCell", "&ce1"],
    ["bag", "Bag", "Bag { n = List(3, 4), b = Box(5), ws = List(&x, &z) }"],
];

const parameterTypes: TypeName[] = ["ReadInt", "WriteInt", "WriteInt", "WriteReader", "WriteWriter", "WriteWriter", "WriteView", "ReadPoint", "WritePoint", "WriteWriter", "ReadWriter", "WriteReader", "WritePair", "WriteView", "WriteNest", "View", "Pair", "Nest", "BoxInt", "Writers", "WriteBoxInt", "WriteNumbers", "WriteWriters", "ReadReaders", "ReadSlice", "WriteSlice", "WriterSlice", "WriterSlice", "WriterSlice", "WriteWriters", "ReaderSlice", "WriteShape", "ReadShape", "WriteTree", "WriteTree", "ReadTree", "Tree", "WriteNode", "WriteNode", "ReadNode", "WriteCell", "WriteCell"];
const resultTypes: (TypeName | "unit")[] = ["ReadInt", "WriteInt", "WriteInt", "ReadPoint", "WritePoint", "WriteWriter", "ReadWriter", "View", "Pair", "WriteSlice", "WriterSlice", "ReaderSlice", "ReadSlice", "BoxWriter", "Writers", "Shape", "WriteTree", "ReadTree", "ReadNode", "ReadNode", "WriteCell", "unit", "unit", "unit", "unit", "unit", "unit"];
const typeTexts: Partial<Record<TypeName, string>> = { int: "int", Point: "Point", Pair: "Pair", View: "View", Nest: "Nest", Bag: "Bag" };

function formatTypeName(type: TypeName): string {
    const reference = referenceTypes[type];
    const slice = sliceTypes[type];
    if (reference || slice) {
        return reference ? `${reference.sign}${formatTypeName(reference.target)}` : `[${slice?.sign}]${formatTypeName(slice?.element as TypeName)}`;
    }
    const boxed = boxTypes[type];
    const element = listTypes[type];

    return boxed ? `Box<${formatTypeName(boxed)}>` : element ? `List<${formatTypeName(element)}>` : (typeTexts[type] ?? type);
}

// The references directly inside a value, by field. "" is the value itself.
function listReferenceFields(type: TypeName): [string, TypeName][] {
    if (referenceTypes[type] || sliceTypes[type]) {
        return [["", type]];
    }
    // Arrows of a chain name the field of the first node. A single arrow covers every reference in a tree.
    const chained: Partial<Record<TypeName, [string, TypeName][]>> = { Node: [["data", "ReadInt"], ["next", "ReadNode"]], Cell: [["data", "ReadInt"], ["next", "WriteCell"]], Shape: [["", "ReadInt"]], Tree: [["", "WriteInt"]] };
    if (chained[type]) {
        return chained[type] as [string, TypeName][];
    }
    const inner = boxTypes[type] ?? listTypes[type];

    return inner ? listReferenceFields(inner) : (structureFields[type] ?? []).filter(([, fieldType]) => referenceTypes[fieldType]);
}

export type CoreProgram = { source: string; choices: boolean[] };

// `walked`: functions of the theme also walk a few steps into a chain or a tree, and change something there.
const themes: { pool: string[]; parameters: TypeName[]; results: (TypeName | "unit")[]; walked?: "Node" | "Cell" | "Tree" }[] = [
    { pool: ["w1", "w2", "r1", "ww1", "wr", "v", "wv", "p"], parameters: ["WriteInt", "WriteWriter", "WriteReader", "ReadInt", "WriteView"], results: ["unit", "WriteInt", "ReadInt"] },
    { pool: ["l1", "l2", "s1", "s2", "wl2", "w1", "l3"], parameters: ["WriterSlice", "WriteWriters", "WriteInt", "WriteNumbers", "ReaderSlice"], results: ["unit", "WriteInt", "WriterSlice", "Writers"] },
    { pool: ["tr1", "wtr", "w1", "w2"], parameters: ["WriteTree", "WriteTree", "ReadTree", "WriteInt", "Tree"], results: ["unit", "WriteTree", "ReadTree", "WriteInt", "ReadInt"], walked: "Tree" },
    { pool: ["nd1", "nd2", "nd3", "wnd", "rnd", "r1"], parameters: ["WriteNode", "WriteNode", "ReadNode", "ReadInt", "WriteReader"], results: ["unit", "unit", "ReadNode", "ReadInt"], walked: "Node" },
    { pool: ["ce1", "ce2", "ce3", "wce", "r1"], parameters: ["WriteCell", "WriteCell", "ReadCell", "ReadInt", "WriteReader"], results: ["unit", "unit", "WriteCell", "ReadInt"], walked: "Cell" },
    { pool: ["sh", "wsh", "r1", "wr"], parameters: ["WriteShape", "ReadShape", "ReadInt", "WriteReader"], results: ["unit", "Shape", "ReadInt"] },
];

// Whether the program may keep the statement that was added last.
export type StatementFilter = (source: string) => boolean;

// `numbers` decide every choice. Fast-check shrinks them, and with that the program.
function createSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    let valueDepth = 0;
    let callDepth = 0;
    let names: Name[] = [];
    let functions: GeneratedFunction[] = [];
    // The result type of the function whose body is under construction.
    let returned: TypeName | "unit" | null = null;
    const roll = (count: number): number => {
        const number = numbers[position] ?? 0;
        position += 1;

        return number % count;
    };
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;

    const listPlaces = (): KnownPlace[] => {
        const places: KnownPlace[] = [];
        const visit = (text: string, type: TypeName, isWritable: boolean, isBehindRead: boolean): void => {
            places.push({ text, type, isWritable: isWritable && !isBehindRead });
            const reference = referenceTypes[type];
            if (reference) {
                visit(`${text}.*`, reference.target, reference.sign === "&", isBehindRead || reference.sign === "*");
            }
            for (const [field, fieldType] of structureFields[type] ?? []) {
                visit(`${text}.${field}`, fieldType, isWritable, isBehindRead);
            }
            const boxed = boxTypes[type];
            if (boxed) {
                visit(`${text}.*`, boxed, isWritable, isBehindRead);
            }
            const slice = sliceTypes[type];
            if (slice) {
                for (const index of [0, 1]) {
                    visit(`${text}[${index}]`, slice.element, slice.sign === "&", isBehindRead || slice.sign === "");
                }
            }
        };
        names.forEach(({ name, type, isMutable }) => visit(name, type, isMutable, false));

        return places;
    };

    // Returns null if no name in scope can give a value of the type.
    const createValue = (type: TypeName): string | null => {
        const places = listPlaces();
        const isMoving = movingTypes.includes(type);
        const sameType = places.filter((place) => place.type === type && !(isMoving && /[.[]/.test(place.text)));
        // Calls inside the arguments of calls stop at the third level.
        const callees = callDepth < 3 ? functions.filter((candidate) => candidate.result === type) : [];
        if (callees.length > 0 && roll(3) === 1) {
            const call = createCall(pick(callees));
            if (call !== null) {
                return call;
            }
        }
        if (type === "int") {
            if (sameType.length === 0) {
                return String(roll(9));
            }

            return roll(3) === 0 ? pick(sameType).text : String(roll(9));
        }
        if (isMoving && roll(8) === 1) {
            const replaced = places.filter((place) => place.type === type && place.isWritable);
            const value = replaced.length > 0 ? createValue(type) : null;
            if (value !== null) {
                return `replace(&${pick(replaced).text}, ${value})`;
            }
        }
        const cases = unionCases[type];
        if (cases) {
            if (sameType.length > 0 && roll(3) === 1) {
                return pick(sameType).text;
            }
            valueDepth += 1;
            const [caseName, caseType] = (valueDepth > 3 ? cases[0] : pick(cases)) as [string, TypeName];
            const payload = createValue(caseType);
            valueDepth -= 1;

            return payload === null ? null : `${type}.${caseName}(${payload})`;
        }
        const boxed = boxTypes[type];
        const element = listTypes[type];
        if (boxed || element) {
            if (sameType.length > 0 && roll(3) === 1) {
                return pick(sameType).text;
            }
            const values = Array.from({ length: element ? 1 + roll(2) : 1 }, () => createValue((boxed ?? element) as TypeName));

            return values.includes(null) ? null : `${boxed ? "Box" : "List"}(${values.join(", ")})`;
        }
        const slice = sliceTypes[type];
        if (slice) {
            const lists = places.filter((place) => place.type === slice.list && (slice.sign === "" || place.isWritable));
            if (lists.length === 0 || (sameType.length > 0 && roll(4) === 1)) {
                return sameType.length > 0 ? pick(sameType).text : null;
            }

            return `${slice.sign === "&" ? "mutableItems" : "items"}(${pick(lists).text})`;
        }
        const reference = referenceTypes[type];
        if (reference) {
            const sources = places.filter((place) => place.type === reference.target && (reference.sign === "*" || place.isWritable));
            const behind = sources.filter((place) => /[*[]/.test(place.text));
            if (sources.length === 0 || (sameType.length > 0 && roll(isMoving ? 8 : 4) === 1)) {
                return sameType.length > 0 ? pick(sameType).text : null;
            }

            return `${reference.sign}${pick(behind.length > 0 && roll(4) > 0 ? behind : sources).text}`;
        }
        if (sameType.length > 0 && roll(4) === 1) {
            return pick(sameType).text;
        }

        const fields = (structureFields[type] ?? []).map(([field, fieldType]) => ({ field, value: createValue(fieldType) }));

        return fields.some(({ value }) => value === null) ? null : `${type} { ${fields.map(({ field, value }) => `${field} = ${value}`).join(", ")} }`;
    };

    const createCall = ({ name, parameters }: GeneratedFunction): string | null => {
        callDepth += 1;
        const callArguments = parameters.map((parameter) => {
            if (!parameter.isOwned) {
                return createValue(parameter.type);
            }
            const owners = names.filter((known) => known.type === parameter.type);

            return owners.length > 0 ? `^${pick(owners).name}` : null;
        });

        callDepth -= 1;

        return callArguments.includes(null) ? null : `${name}(${callArguments.join(", ")})`;
    };

    const createAssignment = (): string[] => {
        const targets = listPlaces().filter((place) => place.isWritable);
        if (targets.length === 0) {
            return [];
        }
        const holders = targets.filter((place) => place.type !== "int");
        const target = pick(holders.length > 0 && roll(3) > 0 ? holders : targets);

        const value = createValue(target.type);

        return value === null ? [] : [`${target.text} = ${value};`];
    };

    const createBlock = (depth: number): string[] => {
        const outer = names;
        names = [...names];
        const lines = Array.from({ length: 1 + roll(3) }, () => createStatement(depth)).flat();
        names = outer;

        return ["{", ...lines.map((line) => `    ${line}`), "}"];
    };

    // A loop over a slice, or one that takes every element out of a list.
    const createLoop = (depth: number): string[] => {
        const type = pick(Object.keys(sliceTypes) as SliceTypeName[]);
        const { sign, element, list } = sliceTypes[type] as { sign: string; element: TypeName; list: TypeName };
        const drained = names.filter((known) => known.type === list);
        const isDrain = drained.length > 0 && roll(3) === 1;
        const iterable = isDrain ? `drain(${pick(drained).name})` : createValue(type);
        const bindingType = isDrain ? element : (Object.keys(referenceTypes) as TypeName[]).find((name) => referenceTypes[name]?.sign === (sign || "*") && referenceTypes[name]?.target === element);
        if (iterable === null || !bindingType) {
            return [];
        }
        nameCount += 1;
        const name = `n${nameCount}`;
        const outer = names;
        names = [...names, { name, type: bindingType, isMutable: false }];
        const [first, ...rest] = createBlock(depth - 1);
        names = outer;

        return [`for ${name} in ${iterable} ${first}`, ...rest];
    };

    const findPointerType = (sign: "*" | "&", target: TypeName): TypeName | undefined => (Object.keys(referenceTypes) as TypeName[]).find((type) => referenceTypes[type]?.sign === sign && referenceTypes[type]?.target === target);

    // A `match` with one arm for each case.
    const createMatch = (depth: number, place: KnownPlace): string[] => {
        const sign = place.isWritable && roll(3) > 0 ? "&" : "*";
        const arms = (unionCases[place.type] as [string, TypeName][]).flatMap(([caseName, caseType]) => {
            nameCount += 1;
            const name = `n${nameCount}`;
            const bindingType = findPointerType(sign, caseType) as TypeName;
            const outer = names;
            names = [...names, { name, type: bindingType, isMutable: false }];
            const [first, ...rest] = createBlock(depth - 1);
            names = outer;

            return [`    ${caseName}(${name}) => ${first}`, ...rest.map((line) => `    ${line}`)];
        });

        return [`match ${sign === "&" ? "&" : ""}${place.text} {`, ...arms, "}"];
    };

    // Moves a cursor along a chain or down a tree, any number of times.
    const createWalk = (): string[] => {
        const walks: Partial<Record<TypeName, { match: string; other: string; step: string; next: string }>> = {
            WriteTree: { match: "&C.*", other: "Leaf", step: "Branch", next: `&S.*.*.${pick(["left", "right"])}` },
            ReadTree: { match: "C.*", other: "Leaf", step: "Branch", next: `*S.*.*.${pick(["left", "right"])}` },
            ReadNode: { match: "C.*.next", other: "End", step: "Next", next: "S.*" },
            WriteCell: { match: "&C.*.next", other: "Stop", step: "More", next: "&S.*.*" },
        };
        const cursors = names.filter((known) => known.isMutable && walks[known.type]);
        if (cursors.length === 0) {
            return [];
        }
        const cursor = pick(cursors);
        const walk = walks[cursor.type] as { match: string; other: string; step: string; next: string };
        nameCount += 2;

        return ["while ? {", `    match ${walk.match.replace("C", cursor.name)} {`, `        ${walk.other}(n${nameCount - 1}) => {`, "        }", `        ${walk.step}(n${nameCount}) => {`, `            ${cursor.name} = ${walk.next.replace("S", `n${nameCount}`)};`, "        }", "    }", "}"];
    };

    const createStatement = (depth: number): string[] => {
        if (functions.length > 0 && roll(5) < 2) {
            const callee = pick(functions);
            const call = createCall(callee);
            if (call === null || callee.result === "unit") {
                return call === null ? [] : [`${call};`];
            }
            const targets = listPlaces().filter((place) => place.isWritable && place.type === callee.result);
            if (targets.length > 0 && roll(3) === 1) {
                return [`${pick(targets).text} = ${call};`];
            }
            nameCount += 1;
            names.push({ name: `n${nameCount}`, type: callee.result, isMutable: true });

            return [`var n${nameCount} = ${call};`];
        }
        if (returned !== null && depth < 2 && roll(8) === 1) {
            const value = returned === "unit" ? "" : createValue(returned);

            return value === null ? [] : [`return${value === "" ? "" : ` ${value}`};`];
        }
        if (roll(7) === 1) {
            const lists = listPlaces().filter((place) => listTypes[place.type] && place.isWritable);
            const list = lists.length > 0 ? pick(lists) : null;
            const value = list && createValue(listTypes[list.type] as TypeName);

            return list && value !== null ? [`append(${list.text}, ${value});`] : [];
        }
        const unions = depth > 0 ? listPlaces().filter((place) => unionCases[place.type]) : [];
        if (unions.length > 0 && roll(3) === 1) {
            return createMatch(depth, pick(unions));
        }
        if (roll(12) === 1) {
            return createWalk();
        }
        if (depth > 0 && roll(6) === 1) {
            return createLoop(depth);
        }
        const choice = roll(depth > 0 ? 14 : 9);
        if (choice < 7) {
            return createAssignment();
        }
        if (choice < 9) {
            const type = pick(Object.keys({ ...referenceTypes, ...structureFields, ...boxTypes, ...listTypes, ...sliceTypes, ...unionCases, int: true }) as TypeName[]);
            const value = createValue(type);
            const isMutable = roll(3) > 0;
            if (value === null) {
                return [];
            }
            nameCount += 1;
            names.push({ name: `n${nameCount}`, type, isMutable });

            return [`${isMutable ? "var" : "val"} n${nameCount} = ${value};`];
        }
        const [first, ...rest] = createBlock(depth - 1);
        if (choice < 12) {
            const [otherwiseFirst, ...otherwiseRest] = createBlock(depth - 1);

            return [`if ? ${first}`, ...rest.slice(0, -1), `} else ${otherwiseFirst}`, ...otherwiseRest];
        }

        return [choice < 13 ? `while ? ${first}` : (first as string), ...rest];
    };

    // Most programs have a theme, so that their few names meet more often and fit the functions.
    const theme = roll(4) > 0 ? pick(themes) : null;
    let lines = [...declarations];
    // Adds a statement if `isKept` allows it. `wrap` puts the statements into a whole program.
    const grow = (statements: string[], create: () => string[], wrap: (statements: string[]) => string[]): string[] => {
        const namesBefore = names;
        names = [...names];
        const extended = [...statements, ...create()];
        if (isKept(wrap(extended).join("\n"))) {
            return extended;
        }
        names = namesBefore;

        return statements;
    };
    const addStatement = (create: () => string[]): void => {
        lines = grow(lines, create, (extended) => extended);
    };

    // An arrow to a place behind a parameter that can hold a value of the type, such as `f1a.*.a`. Sometimes the arrow names
    // the whole place around it, or everything that a structure reaches.
    const createArrow = (target: TypeName): string | null => {
        // An arrow has no index: it names an element of a slice with `.*`, and an element of a list by the list itself.
        const places = listPlaces()
            .filter((place) => (place.type === target || listTypes[place.type] === target || boxTypes[place.type] === target) && /[*[]/.test(place.text))
            .map((place) => ({ text: place.text.replace(/\[\d\]/g, ".*") }));
        // An arrow can name a union case, and everything that a chain or a tree reaches.
        for (const { name, type } of names) {
            const pointed = referenceTypes[type]?.target;
            if (pointed === "Node" || pointed === "Cell" || pointed === "Tree" || pointed === "Shape") {
                places.push({ text: `${name}.*.*` });
            }
            if ((pointed === "Node" || pointed === "Cell") && target === pointed) {
                places.push({ text: `${name}.*.next.${pointed === "Node" ? "Next" : "More"}.*` });
            }
        }
        if (places.length === 0) {
            return null;
        }
        const { text } = pick(places);
        const choice = roll(6);
        if (choice === 1 && /\*\.\w+$/.test(text)) {
            return text.replace(/\.\w+$/, "");
        }
        if (choice === 2 && /\.\w+\.\*$/.test(text)) {
            return text.replace(/\.\w+\.\*$/, ".*");
        }

        return text;
    };
    // Arrows for every reference inside a value of the type, or null if some reference has no possible target.
    const createArrows = (type: TypeName): string | null => {
        const parts = listReferenceFields(type).map(([field, fieldType]) => {
            const target = (referenceTypes[fieldType]?.target ?? sliceTypes[fieldType]?.element) as TypeName;
            const arrows = Array.from({ length: 1 + (roll(3) === 1 ? 1 : 0) }, () => createArrow(target));

            return arrows.includes(null) ? null : field === "" ? `-> ${arrows.join(", ")}` : arrows.map((arrow) => `${field} -> ${arrow}`).join(", ");
        });
        if (parts.includes(null)) {
            return null;
        }

        return structureFields[type] ? ` { ${parts.join(", ")} }` : ` ${parts[0]}`;
    };
    // The statements of a walk into a chain: each step binds the next node. `nodes` are the nodes that the walk has reached.
    const createChainWalk = (nodes: string[], stopName: string, moreName: string, sign: string, depth: number): string[] => {
        const node = (): string => pick(nodes);
        const changes = Array.from({ length: roll(3) }, () =>
            pick([`${node()}.data = ${node()}.data;`, `${node()}.data = *${node()}.data.*;`, `${node()}.next = ${node()}.next;`, `${node()}.data = *${node()}.data.*;`, ...(returned === "ReadInt" ? [`return ${node()}.data;`, `return *${node()}.data.*;`] : [])]),
        );
        if (depth === 0) {
            return changes;
        }
        nameCount += 2;
        const [stop, more] = [`n${nameCount - 1}`, `n${nameCount}`];
        const inner = createChainWalk([...nodes, `${more}.*.*`], stopName, moreName, sign, depth - 1);

        return [`match ${sign}${nodes.at(-1)}.next {`, `    ${stopName}(${stop}) => {`, "    }", `    ${moreName}(${more}) => {`, ...inner.map((line) => `        ${line}`), "    }", "}", ...changes];
    };
    const createTreeWalk = (tree: string, leaves: string[], depth: number): string[] => {
        nameCount += 2;
        const [leaf, branch] = [`n${nameCount - 1}`, `n${nameCount}`];
        const known = [...leaves, `${leaf}.*.*`];
        const leafChanges = [pick([`${tree} = Tree.Leaf(&${pick(known)});`, `${pick(known)} = 1;`, ...(returned === "WriteInt" ? [`return &${pick(known)};`] : [])])];
        const fork = `${branch}.*.*`;
        const [first, second] = roll(2) === 0 ? ["left", "right"] : ["right", "left"];
        const inner = depth === 0 ? [] : createTreeWalk(`${fork}.${first}`, known, depth - 1);
        const change = depth === 0 ? [] : [`${fork}.${second} = Tree.Leaf(&${pick(known)});`];
        // The change of the other side sits next to the leaf of this side, so it can use that leaf.
        const placed = inner.flatMap((line, index) => (index === 1 && roll(2) === 0 ? [line, ...change.map((text) => `        ${text.replace(/&.*\)/, `&${line.trim().split(/[()]/)[1]}.*.*)`)}`)] : [line]));

        return [`match &${tree} {`, `    Leaf(${leaf}) => {`, ...(roll(2) === 0 ? leafChanges : []).map((line) => `        ${line}`), "    }", `    Branch(${branch}) => {`, ...placed.map((line) => `        ${line}`), "    }", "}"];
    };
    const createWalkBody = (walked: "Node" | "Cell" | "Tree"): string[] => {
        const start = names.filter((known) => known.type === `Write${walked}`);
        if (start.length === 0) {
            return [];
        }
        const { name } = pick(start);
        const depth = 1 + roll(3);
        if (walked === "Tree") {
            return createTreeWalk(`${name}.*`, [], depth);
        }

        return createChainWalk([`${name}.*`], walked === "Node" ? "End" : "Stop", walked === "Node" ? "Next" : "More", walked === "Node" ? "" : "&", depth);
    };
    // Reads of single nodes or leaves around a write to a number. They show whether the caller knows what a function changed.
    const createWalkProbe = (walked: "Node" | "Cell" | "Tree"): string[] => {
        const number = (): string => pick(["x", "y", "z"]);
        if (walked === "Tree") {
            const [f, a, b, i1, i2, i3] = Array.from({ length: 6 }, () => `n${(nameCount += 1)}`);

            return [
                "match &tr1 {", `    Leaf(${i1}) => {`, "    }", `    Branch(${f}) => {`, `        match &${f}.*.*.left {`, `            Leaf(${a}) => {`, `                match &${f}.*.*.right {`, `                    Leaf(${b}) => {`,
                `                        ${pick([`${a}.*.* = 1;`, `${number()} = 1;`])}`, `                        ${pick([`${b}.*.* = 2;`, `${a}.*.* = 3;`])}`, "                    }", `                    Branch(${i2}) => {`, "                    }", "                }", "            }", `            Branch(${i3}) => {`, "            }", "        }", "    }", "}",
            ];
        }
        nameCount += 1;
        const node = `${walked === "Node" ? "nd" : "ce"}${1 + roll(3)}`;

        return [`val n${nameCount} = ${node}.data;`, `${number()} = 1;`, `${number()} = n${nameCount}.*;`];
    };
    // Adds a function if some random `return` keeps its promises, then grows its body.
    const addFunction = (): void => {
        const name = `f${functions.length + 1}`;
        const parameters = Array.from({ length: 1 + roll(3) }, (_, index): GeneratedParameter => {
            const type = pick(theme && roll(4) > 0 ? theme.parameters : parameterTypes);

            return { name: `${name}${"abc"[index]}`, type, isOwned: type === "Pair" || type === "Nest" || type === "BoxInt" || type === "Writers" || type === "Tree" };
        });
        names = parameters.map((parameter) => ({ name: parameter.name, type: parameter.type, isMutable: false }));
        const result = pick(theme && roll(2) > 0 ? theme.results : resultTypes);
        const resultArrows = result === "unit" ? "" : createArrows(result);
        const parameterTexts = parameters.map((parameter) => {
            const reference = referenceTypes[parameter.type];
            const canStore = reference?.sign === "&" && listReferenceFields(reference.target).length > 0 && roll(6) > 0;

            return `${parameter.isOwned ? "^" : ""}${parameter.name}: ${formatTypeName(parameter.type)}${(canStore && createArrows((reference as { target: TypeName }).target)) || ""}`;
        });
        const resultText = result === "unit" ? "unit" : formatTypeName(result);
        const header = `item ${name}(${parameterTexts.join(", ")}): ${resultText}${resultArrows} = {`;
        const wrap = (ending: string[]) => (body: string[]): string[] => [...lines, header, ...body.map((line) => `    ${line}`), ...ending, "};"];
        const generated: GeneratedFunction = { name, parameters, result };
        const callees = functions;
        const createEnding = (): string[] | null => {
            const value = result === "unit" ? "" : createValue(result);

            return value === null ? null : value === "" ? [] : [`    return ${value};`];
        };
        let ending: string[] | null = null;
        for (let attempt = 0; attempt < 6 && ending === null && resultArrows !== null; attempt += 1) {
            const candidate = createEnding();
            ending = candidate !== null && isKept(wrap(candidate)([]).join("\n")) ? candidate : null;
        }
        if (ending !== null) {
            returned = result;
            functions = roll(4) === 1 ? [...callees, generated] : callees;
            let body: string[] = [];
            const walked = theme?.walked;
            for (let count = walked ? roll(4) : 0; count > 0; count -= 1) {
                body = grow(body, () => createWalkBody(walked as "Node" | "Cell" | "Tree"), wrap(ending));
            }
            for (let count = roll(6); count > 0; count -= 1) {
                body = grow(body, () => createStatement(2), wrap(ending));
            }
            const lateEnding = createEnding();
            if (lateEnding !== null && isKept(wrap(lateEnding)(body).join("\n"))) {
                ending = lateEnding;
            }
            lines = wrap(ending)(body);
            functions = [...callees, generated];
            returned = null;
        }
        names = [];
    };
    for (let count = roll(4); count > 0; count -= 1) {
        addFunction();
    }
    for (const [name, type, value] of pool) {
        // Leaving out names keeps the program small. An entry that needs a left out name goes too.
        const needs = [...value.matchAll(/[&*]([a-z]\w*)|tems\((\w+)/g)].map((match) => (match[1] ?? match[2]) as string);
        const isWanted = type === "int" || (theme ? theme.pool.includes(name) && roll(5) > 0 : roll(3) === 0);
        if (isWanted && needs.every((need) => names.some((known) => known.name === need))) {
            names.push({ name, type, isMutable: true });
            lines.push(`var ${name} = ${value};`);
        }
    }
    for (let count = 4 + roll(12); count > 0; count -= 1) {
        addStatement(() => createStatement(2));
    }
    for (let count = theme?.walked ? 1 + roll(4) : 0; count > 0; count -= 1) {
        const probe = createWalkProbe(theme?.walked as "Node" | "Cell" | "Tree");
        if (theme?.walked !== "Tree" || names.some((known) => known.name === "tr1")) {
            const isKnown = theme?.walked === "Tree" || names.some((known) => probe[0]?.includes(` ${known.name}.`));
            if (isKnown) {
                addStatement(() => probe);
            }
        }
    }
    // Writes through two elements of a list show whether the elements point at the same place.
    const writerLists = listPlaces().filter((place) => place.type === "Writers" && place.isWritable);
    if (writerLists.length > 0 && roll(2) === 1) {
        const list = pick(writerLists).text;
        nameCount += 1;
        const slice = `n${nameCount}`;
        addStatement(() => [`val ${slice} = mutableItems(${list});`, `${slice}[0].* = 1;`, `${slice}[1].* = 2;`]);
    }
    // A write to a number, then a read through a reference. The checker must know whether the reference points there.
    for (let count = roll(5); count > 0; count -= 1) {
        const followed = listPlaces().filter((place) => place.type === "int" && /[*\]]$/.test(place.text));
        if (followed.length > 0) {
            addStatement(() => [`${pick(["x", "y", "z"])} = 1;`, `${pick(["x", "y", "z"])} = ${pick(followed).text};`]);
        }
    }
    // Accesses at the end keep more references in use.
    for (let count = 2 + roll(6); count > 0; count -= 1) {
        const numberPlaces = listPlaces().filter((place) => place.type === "int");
        const written = numberPlaces.filter((place) => place.isWritable);
        addStatement(() => [roll(2) === 0 ? `${pick(written).text} = ${roll(9)};` : `${pick(["x", "y", "z"])} = ${pick(numberPlaces).text};`]);
    }

    return lines.join("\n");
}

// One function that walks into a chain of three nodes and changes something there, a call, and then reads of the nodes
// around writes to the numbers. Random statements rarely do all of that in one program.
function createChainSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    const isMutable = roll(3) > 0;
    // In an alternating chain, the second node has a type of its own: `Room`, `Hall`, `Room`.
    const isAlternating = isMutable && roll(3) === 0;
    const [node, link, stop, more, sign] = isAlternating ? ["Room", "Door", "Stop", "More", "&"] : isMutable ? ["Cell", "Rest", "Stop", "More", "&"] : ["Node", "Link", "End", "Next", "*"];
    const [middleNode, middleLink] = isAlternating ? ["Hall", "Exit"] : [node, link];
    const matchSign = isMutable ? "&" : "";

    const createFunction = (): { lines: string[]; result: string; hasExtra: boolean } => {
        const result = pick(["unit", "unit", "*int", `${sign}${node}`]);
        const hasExtra = roll(2) === 0;
        const numberArrows = ["a.*.data.*", `a.*.next.${more}.*.data.*`, "a.*.*", ...(hasExtra ? ["b.*"] : [])];
        const nodeArrows = [...(isAlternating ? [] : [`a.*.next.${more}.*`]), "a.*.*"];
        const fields = [...(roll(2) === 0 ? [`data -> ${pick(numberArrows)}`] : []), ...(roll(3) === 0 ? [`next -> ${pick(nodeArrows)}`] : [])];
        const returnValues = (nodes: string[]): string[] => (result === "*int" ? nodes.flatMap((name) => [`${name}.data`, `*${name}.data.*`]) : result === "unit" ? [] : nodes.map((name) => `${sign}${name}`));
        const createWalk = (nodes: string[], depth: number): string[] => {
            const lines = Array.from({ length: roll(3) }, () => {
                const [target, source] = [pick(nodes), pick(nodes)];

                return pick([`${target}.data = ${source}.data;`, `${target}.data = *${source}.data.*;`, ...(isMutable ? [`${target}.next = ${pick([link, middleLink])}.${more}(&${source});`] : [`${target}.next = ${source}.next;`]), ...(hasExtra ? [`${target}.data = b;`] : []), ...returnValues(nodes).map((value) => `return ${value};`)]);
            });
            if (depth === 0) {
                return lines;
            }
            const [end, next] = [createName(), createName()];
            const inner = createWalk([...nodes, `${next}.*.*`], depth - 1);

            return [`match ${matchSign}${nodes.at(-1)}.next {`, `    ${stop}(${end}) => {`, "    }", `    ${more}(${next}) => {`, ...inner.map((line) => `        ${line}`), "    }", "}", ...lines];
        };
        const createLoop = (): string[] => {
            const [cursor, end, next] = [createName(), createName(), createName()];
            if (isAlternating) {
                return [];
            }
            const lines = [`var ${cursor} = ${sign}a.*;`, "while ? {", `    match ${matchSign}${cursor}.*.next {`, `        ${stop}(${end}) => {`, "        }", `        ${more}(${next}) => {`, `            ${cursor} = ${sign}${next}.*.*;`, "        }", "    }", "}"];

            return [...lines, pick([...(hasExtra && isMutable ? [`${cursor}.*.data = b;`] : []), ...returnValues([`${cursor}.*`]).map((value) => `return ${value};`), "x0 = 1;"]).replace("x0 = 1;", `val ${createName()} = ${cursor}.*.data;`)];
        };
        const walk = [...(roll(3) === 0 ? createLoop() : []), ...createWalk(["a.*"], 1 + roll(3))];
        const arrows = result === "unit" ? "" : ` -> ${pick(result === "*int" ? numberArrows : [...nodeArrows, "a.*"])}`;
        const ending = result === "unit" ? [] : [`return ${result === "*int" ? pick(["a.*.data", ...(hasExtra ? ["b"] : [])]) : `${sign}a.*`};`];

        return { lines: [`item walk(a: &${node}${fields.length > 0 ? ` { ${fields.join(", ")} }` : ""}${hasExtra ? ", b: *int" : ""}): ${result}${arrows} = {`, ...[...walk, ...ending].map((line) => `    ${line}`), "};"], result, hasExtra };
    };

    let made = createFunction();
    for (let attempt = 0; attempt < 12 && !isKept([...declarations, ...made.lines].join("\n")); attempt += 1) {
        made = createFunction();
    }
    let lines = [...declarations, ...made.lines, "var x = 1;", "var y = 2;", "var z = 3;", "var u = 4;"];
    const add = (...added: string[]): boolean => {
        const extended = [...lines, ...added];
        const isAccepted = isKept(extended.join("\n"));
        lines = isAccepted ? extended : lines;

        return isAccepted;
    };
    add(`var c3 = ${node} { data = *z, next = ${link}.${stop}(0) };`, `var c2 = ${middleNode} { data = *y, next = ${middleLink}.${more}(${sign}c3) };`, `var c1 = ${node} { data = *x, next = ${link}.${more}(${sign}c2) };`);
    const readers = ["c1.data", "c2.data", "c3.data"];
    const start = isAlternating ? "c1" : pick(["c1", "c1", "c2"]);
    const call = `walk(&${start}${made.hasExtra ? ", *u" : ""})`;
    if (add(made.result === "unit" ? `${call};` : `val got = ${call};`) && made.result !== "unit") {
        readers.push(...(made.result === "*int" ? ["got", "got"] : ["got.*.data", "got.*.data"]));
    }
    // A write to a node under its own name or through the chain, then a write through the result.
    if (made.result.startsWith("&")) {
        for (let count = roll(4); count > 0; count -= 1) {
            const [end, next] = [createName(), createName()];
            const node = pick(["c1", "c2"]);
            const around = roll(2) === 0 ? [`${pick(["c1", "c2", "c3"])}.data = *u;`] : [`match &${node}.next {`, `    ${stop}(${end}) => {`, "    }", `    ${more}(${next}) => {`, `        ${next}.*.*.data = *u;`, "        got.*.data = *u;", "    }", "}"];
            add(...around, "got.*.data = *u;");
        }
    }
    for (let count = 2 + roll(4); count > 0; count -= 1) {
        const seen = createName();
        const number = pick(["x", "y", "z", "u"]);
        if (roll(4) === 0) {
            add(`${pick(["c1", "c2", "c3"])}.data = *${number};`);
        }
        add(`val ${seen} = ${pick(readers)};`, `${number} = 1;`, `x = ${seen}.*;`);
    }

    return lines.join("\n");
}

type ClosureName = { name: string; result: string; takesNumber: boolean };

// Closures over a few names: their results, their calls in functions, closures that make closures, and writes around them.
function createClosureSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    const functions = [
        "item askReader(ask1: &() => *int): *int -> ask1.*, ask1.*.* = { return ask1(); };",
        "item askWriter(ask2: &() => &int): &int -> ask2.*, ask2.*.* = { return ask2(); };",
        "item askNumber(ask3: &() => int, ask4: *int): int = { val ask5 = ask3(); return ask4.* + ask5; };",
        "item askTwice(ask6: &() => *int): int = { val ask7 = ask6(); val ask8 = ask7.*; val ask9 = ask6(); return ask9.*; };",
        "item keepReader(keep1: &List<() => *int> -> keep2.*, ^keep2: () => *int): unit = { append(keep1.*, keep2); };",
        "item passReader(^pass1: () => *int): () => *int -> pass1.* = { return pass1; };",
        "item makeReader(make1: *int): () => *int -> make1.* = { return () => { return *make1.*; }; };",
    ];
    let lines = [...functions, "var x = 1;", "var y = 2;", "var z = 3;"];
    const add = (...added: string[]): boolean => {
        const extended = [...lines, ...added];
        const isAccepted = isKept(extended.join("\n"));
        lines = isAccepted ? extended : lines;

        return isAccepted;
    };
    const readers: string[] = ["r"];
    const writers: string[] = ["w"];
    const boxes: string[] = ["b", "c"];
    const closures: ClosureName[] = [];
    const lists: string[] = [];
    add(`var w = &${pick(["x", "y"])};`, "var r = *z;", "var b = Box(4);", "var c = Box(5);");
    const number = (): string => pick(["x", "y", "z"]);

    const createResult = (depth: number): { result: string; value: string } => {
        const inner = closures.length > 0 ? pick(closures) : null;
        const call = inner ? [{ result: inner.result, value: `${inner.name}(${inner.takesNumber ? "1" : ""})` }] : [];
        const nested = depth > 0 ? [createClosure(depth - 1)].map(({ text, result }) => ({ result: `() => ${result}`, value: text })) : [];

        return pick([
            { result: "int", value: `${number()} + 1` },
            { result: "*int", value: `*${number()}` },
            { result: "*int", value: `*${number()}` },
            { result: "&int", value: `&${number()}` },
            { result: "*int", value: `*${pick(writers)}.*` },
            { result: "&int", value: `&${pick(writers)}.*` },
            { result: "*int", value: pick(readers) },
            { result: "*int", value: `*${pick(boxes)}.*` },
            ...call,
            ...nested,
        ]);
    };
    const createClosure = (depth: number): { text: string; result: string; takesNumber: boolean } => {
        const takesNumber = roll(5) === 0 && depth > 0;
        const parameter = createName();
        const body = Array.from({ length: roll(3) }, () => {
            const inner = closures.length > 0 ? pick(closures) : null;

            return pick([
                `${number()} = ${takesNumber ? parameter : "7"};`,
                `${pick(writers)}.* = 8;`,
                `val ${createName()} = ${pick(readers)}.*;`,
                `${pick(boxes)}.* = 9;`,
                ...(inner ? [`val ${createName()} = ${inner.name}(${inner.takesNumber ? "1" : ""});`] : []),
            ]);
        });
        const { result, value } = createResult(depth);
        const used = [...new Set([...`${body.join(" ")} ${value}`.matchAll(/\b\w+\b/g)].map((match) => match[0]))];
        const moved = used.filter((name) => [...readers, ...writers, ...boxes].includes(name) && roll(3) === 0);

        return { text: `${moved.length > 0 ? `[${moved.map((name) => `^${name}`).join(", ")}] ` : ""}(${takesNumber ? `${parameter}: int` : ""}) => { ${body.join(" ")} return ${value}; }`, result, takesNumber };
    };
    const noteResult = (name: string, result: string): void => {
        if (result === "*int") {
            readers.push(name);
        } else if (result === "&int") {
            writers.push(name);
        } else if (result.startsWith("() => ")) {
            closures.push({ name, result: result.slice(6), takesNumber: false });
        }
    };

    for (let count = 6 + roll(14); count > 0; count -= 1) {
        const name = createName();
        const closure = closures.length > 0 ? pick(closures) : null;
        const call = closure ? `${closure.name}(${closure.takesNumber ? number() : ""})` : "";
        switch (roll(closure ? 12 : 2)) {
            case 0:
            case 1: {
                const { text, result, takesNumber } = createClosure(1);
                if (add(`var ${name} = ${text};`)) {
                    closures.push({ name, result, takesNumber });
                }
                break;
            }
            case 2:
            case 3:
            case 4:
                if (closure && add(`var ${name} = ${call};`)) {
                    noteResult(name, closure.result);
                }
                break;
            case 5:
                if (closure && !closure.takesNumber) {
                    const argument = `&${closure.name}`;
                    const asked = closure.result === "*int" ? pick([`askReader(${argument})`, `askTwice(${argument})`]) : closure.result === "&int" ? `askWriter(${argument})` : closure.result === "int" ? `askNumber(${argument}, *${number()})` : "0";
                    if (add(`var ${name} = ${asked};`)) {
                        noteResult(name, asked.startsWith("askReader") ? "*int" : asked.startsWith("askWriter") ? "&int" : "int");
                    }
                }
                break;
            case 6:
                if (closure && closure.result === "*int" && !closure.takesNumber) {
                    const list = lists.length > 0 && roll(2) === 0 ? pick(lists) : null;
                    if (list) {
                        add(`keepReader(&${list}, ^${closure.name});`);
                    } else if (roll(2) === 0 ? add(`var ${name} = List(${closure.name});`) : false) {
                        lists.push(name);
                    } else if (add(`var ${name} = passReader(^${closure.name});`)) {
                        closures.push({ ...closure, name });
                    }
                }
                break;
            case 7:
                if (add(`var ${name} = makeReader(${pick(readers)});`)) {
                    closures.push({ name, result: "*int", takesNumber: false });
                }
                break;
            case 8:
                add(pick([`${pick(writers)} = &${number()};`, `${pick(readers)} = *${number()};`, `${pick(boxes)} = Box(6);`, ...(closure ? [`${closure.name} = ${createClosure(0).text};`] : [])]));
                break;
            case 9:
                if (lists.length > 0) {
                    add(`for ${name} in items(${pick(lists)}) {`, `    ${pick(readers)} = ${name}();`, "}");
                }
                break;
            default:
                add(pick([`${number()} = 3;`, `${pick(writers)}.* = 4;`, `z = ${pick(readers)}.*;`, `{ val ${name} = ${number()}; ${pick(readers)} = *${name}; }`, `{ val ${name} = Box(7); val ${createName()} = [^${name}] () => { return *${name}.*; }; ${pick(readers)} = n${nameCount}(); }`]));
        }
        // A write to a number, and then a read through an earlier result.
        if (roll(3) === 0) {
            add(`${number()} = 1;`, roll(2) === 0 ? `z = ${pick(readers)}.*;` : `${pick(writers)}.* = 2;`);
        }
    }

    return lines.join("\n");
}

// Generic functions that get values of many types: references, structures, boxes, lists and closures.
function createGenericSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    const functions = [
        "item Pair = structure { f: *int; g: *int; };",
        "item Two = moving structure { f: &int; g: &int; };",
        "item pass<T>(^pass1: T): T -> pass1.* = { return pass1; };",
        "item copy<T: Copyable>(copy1: *T): T -> copy1.*.* = { return copy1.*; };",
        "item take<T>(take1: &T -> take2.*, ^take2: T): T -> take1.*.* = { return replace(&take1.*, take2); };",
        "item swap<T>(swap1: &T -> swap2.*.*, swap3.*, swap2: &T -> swap1.*.*, ^swap3: T): T -> swap1.*.*, swap2.*.*, swap3.* = { val swap4 = replace(&swap1.*, swap3); val swap5 = replace(&swap2.*, swap4); return replace(&swap1.*, swap5); };",
        "item put<T>(put1: &List<T> -> put2.*, ^put2: T): unit = { append(put1.*, put2); };",
        "item first<T: Copyable>(first1: []T): T -> first1[_].* = { return first1[0]; };",
        "item choose<T>(choose1: *T, choose2: *T): *T -> choose1.*, choose2.* = { if ? { return choose2; } return choose1; };",
        "item edit<T>(edit1: &T): &T -> edit1.* = { return &edit1.*; };",
        "item wrap<T>(^wrap1: T): Box<T> -> wrap1.* = { return Box(wrap1); };",
        "item other<T, U>(^other1: T, ^other2: U): U -> other2.* = { return other2; };",
        "item twice<T>(^twice1: T): T -> twice1.* = { return pass(^twice1); };",
        "item set<T: Copyable>(set1: &T -> set2.*.*, set2: *T): unit = { if ? { set1.* = set2.*; } };",
    ];
    let lines = [...functions, "var x = 1;", "var y = 2;", "var z = 3;"];
    const add = (...added: string[]): boolean => {
        const extended = [...lines, ...added];
        const isAccepted = isKept(extended.join("\n"));
        lines = isAccepted ? extended : lines;

        return isAccepted;
    };
    const names: { name: string; type: string }[] = [];
    const number = (): string => pick(["x", "y", "z"]);
    const copyable = ["*int", "Pair"];
    const create = (type: string): string => {
        const same = names.filter((known) => known.type === type && copyable.includes(type));
        if (same.length > 0 && roll(3) === 0) {
            return pick(same).name;
        }
        switch (type) {
            case "*int":
                return `*${number()}`;
            case "&int":
                return `&${number()}`;
            case "Pair":
                return `Pair { f = *${number()}, g = *${number()} }`;
            case "Two":
                return `Two { f = &${number()}, g = &${number()} }`;
            case "() => *int":
                return `() => { return *${number()}; }`;
            default:
                return type.startsWith("Box<") ? `Box(${create(type.slice(4, -1))})` : type.startsWith("List<") ? `List(${create(type.slice(5, -1))})` : "1";
        }
    };
    // A path from a value of the type to a number.
    const reachNumber = (name: string, type: string): string | null => {
        switch (type) {
            case "*int":
            case "&int":
                return `${name}.*`;
            case "Pair":
            case "Two":
                return `${name}.${pick(["f", "g"])}.*`;
            default:
                return type.startsWith("Box<") || type.startsWith("*") || type.startsWith("&") ? reachNumber(`${name}.*`, type.startsWith("Box<") ? type.slice(4, -1) : type.slice(1)) : null;
        }
    };
    const types = ["*int", "&int", "&int", "Pair", "Two", "Box<&int>", "Box<*int>", "List<&int>", "() => *int"];
    const declare = (type: string, value: string): void => {
        const name = createName();
        if (add(`var ${name} = ${value};`)) {
            names.push({ name, type });
        }
    };
    for (let count = 8 + roll(16); count > 0; count -= 1) {
        const known = names.length > 0 ? pick(names) : null;
        const choice = roll(known ? 14 : 1);
        if (!known || choice === 0) {
            const type = pick(types);
            declare(type, create(type));
            continue;
        }
        const { name, type } = known;
        const partners = names.filter((candidate) => candidate.type === type && candidate.name !== name);
        const partner = partners.length > 0 ? pick(partners) : null;
        const fresh = createName();
        const isOwned = !type.startsWith("*") || type === "*int";
        switch (choice) {
            case 1:
                declare(type, `${pick(["pass", "twice"])}(^${name})`);
                break;
            case 2:
                if (copyable.includes(type)) {
                    declare(type, `copy(*${name})`);
                }
                break;
            case 3:
            case 4:
                if (isOwned && add(`var ${fresh} = ${create(type)};`)) {
                    names.push({ name: fresh, type });
                    if (partner && roll(2) === 0) {
                        declare(type, `swap(&${name}, &${partner.name}, ^${fresh})`);
                    } else {
                        declare(type, `take(&${name}, ^${fresh})`);
                    }
                }
                break;
            case 5:
                if (type.startsWith("List<")) {
                    const element = type.slice(5, -1);
                    if (add(`var ${fresh} = ${create(element)};`)) {
                        names.push({ name: fresh, type: element });
                        add(`put(&${name}, ^${fresh});`);
                    }
                }
                break;
            case 6:
                if (partner) {
                    declare(`*${type}`, `choose(*${name}, *${partner.name})`);
                }
                break;
            case 7:
                declare(`&${type}`, `edit(&${name})`);
                break;
            case 8:
                if (!type.startsWith("Box<Box<")) {
                    declare(`Box<${type}>`, `wrap(^${name})`);
                }
                break;
            case 9: {
                const second = pick(names);
                if (second.name !== name) {
                    declare(second.type, `other(^${name}, ^${second.name})`);
                }
                break;
            }
            case 10:
                if (partner && copyable.includes(type)) {
                    add(`set(&${name}, *${partner.name});`);
                }
                break;
            case 11:
                if (type === "() => *int") {
                    declare("*int", `${name}()`);
                } else if (type === "List<&int>") {
                    add(`for ${fresh} in mutableItems(${name}) {`, `    ${fresh}.*.* = 5;`, "}");
                }
                break;
            default: {
                const reached = reachNumber(name, type);
                add(`${number()} = 1;`, ...(reached ? [`${number()} = ${reached};`] : []));
            }
        }
    }
    for (const { name, type } of names) {
        const reached = reachNumber(name, type);
        if (reached && roll(2) === 0) {
            add(`${number()} = 2;`, `${number()} = ${reached};`);
        }
    }

    return lines.join("\n");
}

// Programs with `explicit frees;`. Every owner needs a release, so a program cannot grow line by line. Instead, each step
// changes a valid function body somewhere: a new owner with its release, a new statement, or a block around some lines.
function createFreeSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    const isExplicit = roll(5) > 0;
    const before = [
        ...(isExplicit ? ["explicit frees;"] : []),
        "item Both = moving structure { left: Box<int>; right: Box<int>; };",
        "item Slot = moving union { Count: int, Boxed: Box<int> };",
        "item may(): int ! = { if ? { fail; } return 1; };",
        "item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };",
        "item drop(^drop1: Box<int>): unit = { free(drop1); };",
        "item pass(^pass1: Box<int>): Box<int> = { return pass1; };",
        "item mayPass(^mayPass1: Box<int>): Box<int> ! = { errdefer free(mayPass1); val mayPass2 = try may(); return mayPass1; };",
        "item second(^second1: Box<int>, second2: int): Box<int> = { return second1; };",
        "item join(^join1: Box<int>, ^join2: Box<int>): Both = { return Both { left = join1, right = join2 }; };",
        "item look(look1: *Box<int>): *int -> look1.* = { return *look1.*.*; };",
        "item hand<T>(^hand1: T): T -> hand1.* = { return hand1; };",
        "item run(given: *int): unit ! = {",
    ];
    const after = ["};", "var x = 1;", "try run(*x);", "try run(*x);"];
    let body: string[] = ["var seen = given;"];
    const format = (lines: string[]): string => [...before, ...lines, ...after].join("\n");
    const change = (lines: string[]): boolean => {
        const isAccepted = isKept(format(lines));
        body = isAccepted ? lines : body;

        return isAccepted;
    };
    const insert = (lines: string[], at: number, ...added: string[]): string[] => [...lines.slice(0, at), ...added, ...lines.slice(at)];
    const boxes: string[] = [];
    const lists: string[] = [];
    const others: string[] = [];
    const owners = (): string[] => [...boxes, ...lists, ...others];

    const addOwner = (): void => {
        const name = createName();
        const element = createName();
        const box = (): string => pick(["Box(1)", "Box(2)", "try mayBox()", ...(boxes.length > 0 ? [`pass(^${pick(boxes)})`, `try mayPass(^${pick(boxes)})`, `second(^${pick(boxes)}, try may())`, `hand(^${pick(boxes)})`] : [])]);
        const kind = roll(8);
        const [value, group] =
            kind < 4 ? [box(), boxes]
            : kind === 4 ? [`List(${box()}, ${box()})`, lists]
            : kind === 5 ? [pick([`Both { left = ${box()}, right = ${box()} }`, `Slot.Boxed(${box()})`, "Slot.Count(1)"]), others]
            : kind === 6 ? ["List(open(), open())", lists]
            : [boxes.length > 0 ? `[^${pick(boxes)}] () => { return 1; }` : "List(1, 2)", others];
        const isFile = value.includes("open()");
        const release = isFile ? `for ${element} in drain(${name}) { close(${element}); }` : group === lists ? `for ${element} in drain(${name}) { free(${element}); }` : pick([`free(${name});`, `free(${name});`, group === boxes ? `drop(^${name});` : `free(${name});`]);
        const at = 1 + roll(body.length);
        const later = at + 1 + roll(body.length - at + 1);
        const declared = insert(body, at, `var ${name} = ${value};`);
        const lines = roll(4) === 0 && group !== lists ? insert(declared, at + 1, `defer free(${name});`) : roll(5) === 0 && group === boxes ? insert(insert(declared, at + 1, `errdefer free(${name});`), later + 1, release) : insert(declared, later, release);
        if (change(lines)) {
            group.push(name);
        }
    };
    const createStatement = (): string => {
        const name = createName();
        const box = boxes.length > 0 ? pick(boxes) : "none";
        const other = boxes.length > 0 ? pick(boxes) : "none";
        const owner = owners().length > 0 ? pick(owners()) : "none";

        return pick([
            "if ? { fail; }",
            "if ? { return; }",
            `val ${name} = try may();`,
            `seen = *${box}.*;`,
            `seen = look(*${box});`,
            "seen = given;",
            `val ${name} = seen.*;`,
            `${box}.* = 5;`,
            `${box} = pass(^${box});`,
            `${box} = try mayPass(^${box});`,
            `${box} = second(^${box}, try may());`,
            `${box} = Box(3);`,
            `free(${owner});`,
            `val ${name} = replace(&${box}, Box(4)); free(${name});`,
            `val ${name} = replace(&${box}, try mayBox()); free(${name});`,
            `val ${name} = join(^${box}, ^${other}); free(${name});`,
            `val ${name} = ${box}; free(${name});`,
            `if ? { free(${box}); ${box} = Box(6); }`,
            `if ? { free(${box}); return; }`,
            `if ? { free(${box}); fail; }`,
            ...(lists.length > 0 ? [`append(${pick(lists)}, ${pick(["Box(7)", "try mayBox()", `^${box}`.slice(1)])});`, `for ${name} in items(${pick(lists)}) { seen = *${name}.*.*; }`] : []),
            `val ${name} = List(${box}, try mayBox()); for ${name}e in drain(${name}) { if ? { free(${name}e); } else { drop(^${name}e); } }`,
            `for ${name} in drain(${lists.length > 0 ? pick(lists) : "none"}) { free(${name}); ${pick(["", "val " + name + "m = try may();", "if ? { fail; }"])} }`,
        ]);
    };
    for (let count = 10 + roll(22); count > 0; count -= 1) {
        const choice = roll(10);
        if (choice < 4 || boxes.length === 0) {
            addOwner();
        } else if (choice < 7) {
            change(insert(body, 1 + roll(body.length), createStatement()));
        } else if (choice === 7) {
            // Without this line, the program is mostly wrong. The checker must see that.
            const complete = body.flatMap((line, index) => (index > 0 && line.split("{").length === line.split("}").length && line !== "} else {" ? [index] : []));
            if (complete.length > 0) {
                const removed = pick(complete);
                change(body.filter((_, index) => index !== removed));
            }
        } else {
            const start = 1 + roll(body.length);
            const end = start + roll(body.length - start + 1);
            change([...body.slice(0, start), pick(["if ? {", "while ? {", "{"]), ...body.slice(start, end), "}", ...body.slice(end)]);
        }
    }

    return format(body);
}

// Arenas, functions that make and link cells, and nodes that lead from one cell to the next.
function createArenaSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    const functions = [
        ...arenaLibrary,
        "item Node = structure { data: *int; next: Next; };",
        "item Next = union { End: int, More: *Node };",
        "item Hold = moving structure { w: &int; };",
        "item Pool = moving structure { inner: Arena; count: int; seen: *int; };",
        "item make(make1: *Arena): &int -> new make1.* = { return createMutable(*make1.*, 1); };",
        "item node(node1: *Arena -> node2.*, node2: *int): &Node -> new node1.* = { return createMutable(*node1.*, Node { data = node2, next = Next.End(0) }); };",
        "item push(push1: *Arena -> push2.*, push2.*.*, push3.*, push2: *Node, push3: *int): *Node -> new push1.* = { return create(*push1.*, Node { data = push3, next = Next.More(push2) }); };",
        "item build(build1: *Arena -> build2.*, build2: *int): *Node -> new build1.* = { if ? { return create(*build1.*, Node { data = build2, next = Next.End(0) }); } val build3 = build(build1, build2); return create(*build1.*, Node { data = build2, next = Next.More(build3) }); };",
        "item hold(hold1: *Arena -> hold2.*, hold2: &int): &Hold -> new hold1.* = { return createMutable(*hold1.*, Hold { w = hold2 }); };",
        "item link(link1: &Node { next -> link2.*, data -> link1.*.data.* }, link2: *Node): unit = { if ? { link1.*.next = Next.More(link2); } };",
        "item grow(grow1: &Node { next -> grow2.*, data -> grow1.*.data.* }, grow2: *Arena -> grow3.*, grow3: *int): unit = { grow1.*.next = Next.More(create(*grow2.*, Node { data = grow3, next = Next.End(0) })); };",
        "item last(last1: *Node): *Node -> last1.*, last1.*.* = { match last1.*.next { End(last2) => { } More(last3) => { return last(last3.*); } } return last1; };",
        "item keep<T: Copyable>(keep1: *Arena -> keep2.*, keep2: T): *T -> new keep1.* = { return create(*keep1.*, keep2); };",
    ];
    // Some functions lose an arrow. An honest checker rejects them, and then the program does without them.
    const honest = functions.reduce((kept: string[], line) => {
        const [first, ...others] = line.match(/(?<=\*Arena -> |, )\w+(?:\.\*)+(?=[,)])/g) ?? [];
        const changed = first && roll(4) === 0 ? line.replace(others.length > 0 ? `, ${pick(others)}` : ` -> ${first},`, others.length > 0 ? "" : ",") : line;

        return changed === line || isKept([...kept, changed].join("\n")) ? [...kept, changed] : kept;
    }, []);
    let lines = [...honest, "var x = 1;", "var y = 2;", "var z = 3;", "var a = Arena { used = 0 };", "var b = Arena { used = 0 };", "var p = Pool { inner = Arena { used = 0 }, count = 0, seen = *z };"];
    const add = (...added: string[]): boolean => {
        const extended = [...lines, ...added];
        const isAccepted = isKept(extended.join("\n"));
        lines = isAccepted ? extended : lines;

        return isAccepted;
    };
    const readers: string[] = [];
    const writers: string[] = [];
    const readNodes: string[] = [];
    const writeNodes: string[] = [];
    const number = (): string => pick(["x", "y", "z"]);
    const anyOf = (items: string[]): string => (items.length > 0 ? pick(items) : "none");
    const arena = (): string => pick(["a", "a", "b", "p.inner", "p.inner"]);
    const nodeReference = (): string => (writeNodes.length > 0 && roll(2) === 0 ? `*${pick(writeNodes)}.*` : anyOf(readNodes));
    const declare = (list: string[], value: string): void => {
        const name = createName();
        if (add(`var ${name} = ${value};`)) {
            list.push(name);
        }
    };
    for (let count = 8 + roll(18); count > 0; count -= 1) {
        const name = createName();
        const node = (): string => anyOf([...readNodes, ...writeNodes]);
        switch (roll(18)) {
            case 0:
                declare(writers, pick([`createMutable(*${arena()}, 4)`, `make(*${arena()})`]));
                break;
            case 1:
                declare(readers, pick([`create(*${arena()}, 5)`, `*${anyOf(writers)}.*`, `${node()}.*.data`, `*${number()}`]));
                break;
            case 2:
            case 3:
                declare(writeNodes, pick([`node(*${arena()}, *${number()})`, `createMutable(*${arena()}, Node { data = *${number()}, next = Next.End(0) })`, `createMutable(*${arena()}, Node { data = ${anyOf(readers)}, next = Next.More(${nodeReference()}) })`]));
                break;
            case 4:
            case 5:
                declare(readNodes, pick([`push(*${arena()}, ${nodeReference()}, *${number()})`, `build(*${arena()}, *${number()})`, `create(*${arena()}, Node { data = *${number()}, next = Next.More(${nodeReference()}) })`, `last(${nodeReference()})`]));
                break;
            case 6:
                add(`link(&${anyOf(writeNodes)}.*, ${nodeReference()});`);
                break;
            case 7:
                add(`grow(&${anyOf(writeNodes)}.*, *${arena()}, *${number()});`);
                break;
            case 8:
                add(`match ${node()}.*.next { End(${name}) => { } More(${name}m) => { ${pick([`${anyOf(readNodes)} = ${name}m.*;`, `${anyOf(readers)} = ${name}m.*.*.data;`, `${number()} = ${name}m.*.*.data.*;`])} } }`);
                break;
            case 9:
                add(`${anyOf(writeNodes)}.*.${pick([`data = *${number()}`, `data = ${anyOf(readers)}`, `next = Next.More(${nodeReference()})`, "next = Next.End(1)"])};`);
                break;
            case 10:
                add(pick([`${arena()} = Arena { used = 0 };`, "p.count = 2;", "val whole = *p; x = whole.*.count;", "p.seen = *y;", "p = Pool { inner = Arena { used = 0 }, count = 0, seen = *x };", `{ val ${name} = Arena { used = 0 }; ${anyOf(readers)} = create(*${name}, 6); }`, `{ var ${name} = Arena { used = 0 }; ${anyOf(readNodes)} = build(&${name}, *x); }`, `{ var ${name} = Arena { used = 0 }; grow(&${anyOf(writeNodes)}.*, &${name}, *x); }`]));
                break;
            case 11:
                if (add(`val ${name} = hold(*${arena()}, &${number()});`)) {
                    add(`${name}.*.w.* = 7;`);
                    writers.push(`${name}.*.w`);
                }
                break;
            case 12:
                if (add(`val ${name} = keep(*${arena()}, *${number()});`)) {
                    readers.push(`${name}.*`);
                }
                break;
            case 13:
                add("while ? {", `    ${pick([`${anyOf(writeNodes)} = node(*${arena()}, *${number()});`, `${anyOf(readNodes)} = push(*${arena()}, ${anyOf(readNodes)}, *${number()});`, `${anyOf(writers)} = createMutable(*${arena()}, 8);`, `match ${anyOf(readNodes)}.*.next { End(${name}) => { } More(${name}m) => { ${anyOf(readNodes)} = ${name}m.*; } }`])}`, "}");
                break;
            default:
                add(`${number()} = 1;`, pick([`${number()} = ${anyOf(readers)}.*;`, `${anyOf(writers)}.* = 2;`, `${number()} = ${node()}.*.data.*;`, `match ${node()}.*.next { End(${name}) => { } More(${name}m) => { ${number()} = ${name}m.*.*.data.*; } }`]));
        }
    }
    for (let count = 1 + roll(4); count > 0; count -= 1) {
        const name = createName();
        add(`${number()} = 3;`, `match ${anyOf([...readNodes, ...writeNodes])}.*.next { End(${name}) => { } More(${name}m) => { ${number()} = ${name}m.*.*.data.*; } }`);
    }

    return lines.join("\n");
}

// Values that hold read references next to write references, functions that change such values, and readers of what is behind them.
function createViewSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    const functions = [
        "item View = moving structure { cells: []int; seen: *int; slot: &int; count: int; };",
        "item Outer = moving structure { view: *View; count: int; };",
        "item Keeper = moving structure { view: &View; count: int; };",
        "item Node = structure { value: int; next: Next; };",
        "item Next = union { End: int, More: *Node };",
        "item Ring = moving structure { value: int; link: Link; };",
        "item Link = moving union { Stop: int, Read: *Ring, Write: &Ring };",
        "item step(step1: &View): *int -> step1.*.cells.* = { step1.*.count = step1.*.count + 1; return *step1.*.cells[0]; };",
        "item look(look1: &View): *int -> look1.*.seen.* = { step(&look1.*); return look1.*.seen; };",
        "item poke(poke1: &View): unit = { poke1.*.count = 1; if ? { poke1.*.slot.* = 5; } };",
        "item turn(turn1: &View { cells -> turn2.*, seen -> turn3.* }, turn2: []int, turn3: *int): unit = { if ? { turn1.*.cells = turn2; } turn1.*.seen = turn3; };",
        "item count(count1: &Outer): *int -> count1.*.view.*.slot.* = { count1.*.count = 3; return *count1.*.view.*.slot.*; };",
        "item keep(keep1: &Keeper): *int -> keep1.*.view.*.slot.* = { poke(&keep1.*.view.*); return *keep1.*.view.*.slot.*; };",
        "item cut(cut1: &Node { next -> cut2.* }, cut2: *Node): unit = { cut1.*.value = 9; cut1.*.next = Next.More(cut2); };",
        "item spin(spin1: &Ring): unit = { spin1.*.value = 9; match &spin1.*.link { Stop(spin2) => { } Read(spin3) => { } Write(spin4) => { spin(&spin4.*.*); } } };",
    ];
    let lines = [...functions, "var x = 1;", "var y = 2;", "var z = 3;", "var a = List(1, 2);", "var b = List(3, 4);", "var d = Node { value = 1, next = Next.End(0) };", "var e = Node { value = 2, next = Next.End(0) };", "var r = *z;"];
    const add = (...added: string[]): boolean => {
        const extended = [...lines, ...added];
        const isAccepted = isKept(extended.join("\n"));
        lines = isAccepted ? extended : lines;

        return isAccepted;
    };
    const readers: string[] = ["r"];
    const views: string[] = [];
    const outers: string[] = [];
    const keepers: string[] = [];
    const nodes: string[] = ["d", "e"];
    const rings: string[] = [];
    const number = (): string => pick(["x", "y", "z"]);
    const list = (): string => pick(["a", "b"]);
    const anyOf = (items: string[]): string => (items.length > 0 ? pick(items) : "none");
    const declare = (group: string[], value: string): void => {
        const name = createName();
        if (add(`var ${name} = ${value};`)) {
            group.push(name);
        }
    };
    const createReader = (): string =>
        pick([
            `step(&${anyOf(views)})`,
            `look(&${anyOf(views)})`,
            `*${anyOf(views)}.cells[1]`,
            `${anyOf(views)}.seen`,
            `*${anyOf(views)}.slot.*`,
            `count(&${anyOf(outers)})`,
            `keep(&${anyOf(keepers)})`,
            `*${anyOf(outers)}.view.*.${pick(["slot.*", "seen.*", "count"])}`,
            `*${anyOf(keepers)}.view.*.${pick(["slot.*", "seen.*", "count"])}`,
            `*${anyOf(nodes)}.value`,
            `*${anyOf(rings)}.value`,
            `*${number()}`,
        ]);
    for (let count = 10 + roll(18); count > 0; count -= 1) {
        const name = createName();
        const reader = pick(readers);
        switch (roll(14)) {
            case 0:
            case 1:
                declare(views, `View { cells = items(${list()}), seen = *${number()}, slot = &${number()}, count = 0 }`);
                break;
            case 2:
                declare(outers, `Outer { view = *${anyOf(views)}, count = 0 }`);
                break;
            case 3:
                declare(keepers, `Keeper { view = &${anyOf(views)}, count = 0 }`);
                break;
            case 4:
                declare(nodes, `Node { value = 3, next = Next.More(*${anyOf(nodes)}) }`);
                break;
            case 5:
                declare(rings, `Ring { value = 1, link = ${pick(["Link.Stop(0)", `Link.Read(*${anyOf(rings)})`, `Link.Write(&${anyOf(rings)})`])} }`);
                break;
            case 6:
            case 7:
                declare(readers, createReader());
                break;
            case 8:
                add(`match ${anyOf(nodes)}.next { End(${name}) => { } More(${name}m) => { ${reader} = ${pick([`*${name}m.*.*.value`, `*${name}m.*.*.value`])}; } }`);
                break;
            case 9:
                add(`match ${anyOf(rings)}.link { Stop(${name}) => { } Read(${name}r) => { ${reader} = *${name}r.*.*.value; } Write(${name}w) => { ${reader} = *${name}w.*.*.value; } }`);
                break;
            case 10:
                add(`${reader} = ${createReader()};`);
                break;
            default: {
                // The value of `reader` stays in use over the change.
                const change = pick([
                    `step(&${anyOf(views)});`,
                    `poke(&${anyOf(views)});`,
                    `turn(&${anyOf(views)}, items(${list()}), *${number()});`,
                    `val ${name} = &${anyOf([...views, ...outers, ...keepers])};`,
                    `count(&${anyOf(outers)});`,
                    `keep(&${anyOf(keepers)});`,
                    `cut(&${anyOf(nodes)}, *${anyOf(nodes)});`,
                    `spin(&${anyOf(rings)});`,
                    `val ${name} = ${anyOf([...views, ...outers, ...keepers, ...rings])};`,
                    `${number()} = 7;`,
                    `append(${list()}, 5);`,
                    `${anyOf(nodes)}.value = 8;`,
                ]);
                add(change, `val ${name}v = ${reader}.*;`);
            }
        }
    }
    for (const reader of readers) {
        add(pick([`append(${list()}, 6);`, `${number()} = 4;`, `poke(&${anyOf(views)});`]), `val ${createName()} = ${reader}.*;`);
    }

    return lines.join("\n");
}

// One function with a random body and random arrows. The caller then looks at everything that the function could reach.
// An arrow that the body needs and the checker does not ask for shows up as a read of a changed number.
function createSignatureSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    // `own`, `box` and `_` are also names of steps in the checker.
    const field = pick(["mine", "own", "box", "_"]);
    const isOwned = roll(4) === 0;
    const house = isOwned ? "a" : "a.*";
    const listArrows = (places: string[], targets: string[]): string => {
        const arrows = places.flatMap((place) => targets.filter(() => roll(2) === 0).map((target) => `${place} -> ${target}`));

        return arrows.length > 0 ? ` { ${arrows.join(", ")} }` : "";
    };
    const houseArrows = isOwned ? "" : listArrows(["near", field], ["b.*", "c.*"]);
    const roomArrows = listArrows(["data"], ["c.*"]);
    const types = [
        "item Room = moving structure { data: *int; };",
        `item House = moving structure { near: &Room; ${field}: *int; };`,
        `item walk(${isOwned ? "^a: House" : `a: &House${houseArrows}`}, b: &Room${roomArrows}, c: *int): unit = {`,
    ];
    const call = isOwned ? "walk(^home, &other, *z);" : "walk(&home, &other, *z);";
    const main = ["};", "var x = 1;", "var y = 2;", "var z = 3;", "var room = Room { data = *y };", "var other = Room { data = *y };", `var home = House { near = &room, ${field} = *x };`, call];
    let body: string[] = [];
    let after: string[] = [];
    const change = (nextBody: string[], nextAfter: string[]): void => {
        if (isKept([...types, ...nextBody, ...main, ...nextAfter].join("\n"))) {
            body = nextBody;
            after = nextAfter;
        }
    };
    for (let count = 2 + roll(6); count > 0; count -= 1) {
        const name = createName();
        const reader = (): string => pick([`${house}.${field}`, `${house}.near.*.data`, "b.*.data", "c"]);
        const statement = pick([
            `${house}.near.*.data = ${reader()};`,
            `${house}.near.*.data = ${reader()};`,
            `${house}.near = &b.*;`,
            `${house}.${field} = ${reader()};`,
            `b.*.data = ${reader()};`,
            `val ${name} = replace(&${house}.near, &b.*);`,
            isOwned ? `val ${name} = a;` : `a.* = House { near = &b.*, ${field} = ${reader()} };`,
            `val ${name} = &${house}.near.*; ${name}.*.data = ${reader()};`,
        ]);
        const line = roll(4) === 0 ? `if ? { ${statement} }` : statement;
        const at = roll(3) === 0 ? roll(body.length + 1) : body.length;
        change([...body.slice(0, at), line, ...body.slice(at)], after);
    }
    for (let count = 3 + roll(4); count > 0; count -= 1) {
        const name = createName();
        const place = pick(["room.data", "room.data", "other.data", ...(isOwned ? [] : ["home.near.*.data", `home.${field}`])]);
        change(body, [...after, `val ${name} = ${place};`, `${pick(["x", "y", "z"])} = 4;`, `val ${name}v = ${name}.*;`]);
    }

    return [...types, ...body, ...main, ...after].join("\n");
}

// Trees whose leaves hold references. Functions get a fork or a tree, change it, and return a part of it. The caller uses the
// other side in between.
function createTreeSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    const side = (): string => pick(["left", "right"]);
    const types = ["item Tree = moving union { Leaf: *int, Branch: Box<Fork> };", "item Fork = moving structure { left: Tree; right: Tree; };"];
    const createFunction = (name: string): { header: string; end: string; isWriter: boolean } => {
        const isWriter = roll(2) === 0;
        const [access, borrow] = isWriter ? ["&", "&"] : ["*", "*"];
        const arrows = pick([["a.*.left"], ["a.*.right"], ["a.*.left", "a.*.right"], ["a.*"]]).map((arrow) => arrow.replace("a", `${name}a`));
        const stores = isWriter ? pick(["", ` { left -> ${name}c.* }`, ` { left -> ${name}c.*, right -> ${name}c.* }`, ` { left -> ${name}a.*.right.* }`]) : "";

        return { header: `item ${name}(${name}a: ${access}Fork${stores}, ${name}c: *int): ${access}Tree -> ${arrows.join(", ")} = {`, end: `return ${borrow}${name}a.*.${side()}; };`, isWriter };
    };
    // A function that breaks its own signature would make every program wrong.
    const functions = ["f", "g"].map((name) => ({ name, body: [] as string[], ...createFunction(name) })).filter(({ header, end }) => isKept([...types, header, end].join("\n")));
    const main = [
        "var x = 1;", "var y = 2;", "var z = 3;",
        "var pair = Fork { left = Tree.Branch(Box(Fork { left = Tree.Leaf(*x), right = Tree.Leaf(*y) })), right = Tree.Branch(Box(Fork { left = Tree.Leaf(*y), right = Tree.Leaf(*x) })) };",
        "var tree = Tree.Branch(Box(Fork { left = Tree.Leaf(*x), right = Tree.Branch(Box(Fork { left = Tree.Leaf(*y), right = Tree.Leaf(*y) })) }));",
        "var seen = *z;",
    ];
    let after: string[] = [];
    const format = (): string => [...types, ...functions.flatMap(({ header, body, end }) => [header, ...body, end]), ...main, ...after].join("\n");
    const keepIfAccepted = (change: () => () => void): void => {
        const undo = change();
        if (!isKept(format())) {
            undo();
        }
    };
    for (const declared of functions) {
        const { name, isWriter } = declared;
        for (let count = 1 + roll(4); count > 0; count -= 1) {
            const n = createName();
            const inner = pick([`return ${isWriter ? "&" : "*"}${n}.*.*.${side()};`, ...(isWriter ? [`${n}.*.*.${side()} = Tree.Leaf(${name}c);`, `${name}a.*.${side()} = Tree.Leaf(${name}c);`] : [])]);
            const borrow = isWriter ? "&" : "";
            const statement = pick([
                `match ${borrow}${name}a.*.${side()} { Leaf(${n}l) => { } Branch(${n}) => { ${inner} } }`,
                `match ${borrow}${name}a.*.${side()} { Leaf(${n}l) => { } Branch(${n}) => { ${inner} } }`,
                ...(isWriter
                    ? [`${name}a.*.${side()} = Tree.Leaf(${name}c);`, `match ${name}a.*.${side()} { Leaf(${n}l) => { val ${n}v = ${n}l.*; ${name}a.*.${side()} = Tree.Leaf(${n}v); } Branch(${n}) => { } }`, `val ${n} = replace(&${name}a.*.${side()}, Tree.Leaf(${name}c)); ${name}a.*.${side()} = ${n};`]
                    : []),
            ]);
            keepIfAccepted(() => {
                declared.body.push(pick([statement, `if ? { ${statement} }`]));

                return () => declared.body.pop();
            });
        }
    }
    const references: string[] = [];
    for (let count = 5 + roll(9); count > 0; count -= 1) {
        const n = createName();
        const declared = functions.length > 0 ? pick(functions) : null;
        const reference = references.length > 0 ? pick(references) : "none";
        const call = declared ? `${declared.name}(${declared.isWriter ? "&" : "*"}PLACE, *${pick(["x", "y", "z"])})` : "none";
        const isCall = roll(3) === 0;
        const lines = isCall
            ? [pick([`val ${n} = ${call.replace("PLACE", "pair")};`, `val ${n} = ${pick(["*", "&"])}pair.${side()};`])]
            : pick([
                  [`pair.${side()} = Tree.Leaf(*${pick(["x", "y", "z"])});`],
                  [`match &pair.${side()} { Leaf(${n}l) => { } Branch(${n}) => { ${n}.*.*.${side()} = Tree.Leaf(*z); } }`],
                  [`match &tree { Leaf(${n}l) => { } Branch(${n}) => { val ${n}r = ${call.replace("PLACE", `${n}.*.*`)}; ${n}.*.*.${side()} = Tree.Leaf(*z); match ${n}r.* { Leaf(${n}s) => { seen = ${n}s.*; } Branch(${n}t) => { } } } }`],
                  [`match ${reference}.* { Leaf(${n}l) => { seen = ${n}l.*; } Branch(${n}) => { match ${n}.*.*.${side()} { Leaf(${n}m) => { seen = ${n}m.*; } Branch(${n}b) => { } } } }`],
                  [`match pair.${side()} { Leaf(${n}l) => { seen = ${n}l.*; } Branch(${n}) => { match ${n}.*.*.${side()} { Leaf(${n}m) => { seen = ${n}m.*; } Branch(${n}b) => { } } } }`],
                  [`${pick(["x", "y", "z"])} = 5;`, `val ${n} = seen.*;`],
                  [`${reference}.* = Tree.Leaf(*${pick(["x", "y", "z"])});`],
              ]);
        keepIfAccepted(() => {
            const previous = after;
            after = [...after, ...lines];
            if (isCall) {
                references.push(n);
            }

            return () => {
                after = previous;
                if (isCall) {
                    references.pop();
                }
            };
        });
    }
    for (const reference of references) {
        const n = createName();
        keepIfAccepted(() => {
            const previous = after;
            after = [...after, pick([`pair.${side()} = Tree.Leaf(*z);`, "x = 6;"]), `match ${reference}.* { Leaf(${n}l) => { val ${n}v = ${n}l.*.*; } Branch(${n}) => { } }`];

            return () => {
                after = previous;
            };
        });
    }

    return format();
}

// Functions that change references at any depth: in a chain of nodes, and in a structure that leads to the chain. Their arrows
// have a field or not, and some are wrong. The caller looks at every node afterwards.
function createDeepSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    const roll = (count: number): number => (numbers[position++] ?? 0) % count;
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    const createName = (): string => `n${(nameCount += 1)}`;
    const listArrows = (fields: string[], targets: string[]): string => {
        const chosen = targets.filter((_, index) => index === 0 || roll(2) === 0);
        if (roll(2) === 0) {
            return ` -> ${chosen.join(", ")}`;
        }

        return ` { ${fields.filter((_, index) => index === 0 || roll(2) === 0).flatMap((field) => chosen.map((target) => `${field} -> ${target}`)).join(", ")} }`;
    };
    const types = [
        "item Node = moving structure { name: *int; mark: *int; w: &int; next: Next; };",
        "item Next = moving union { End: int, More: &Node };",
        "item Wrap = moving structure { node: &Node; name: *int; look: *Node; };",
    ];
    const isWrap = roll(3) === 0;
    const root = isWrap ? "a.*.node.*" : "a.*";
    const nodeArrows = listArrows(pick([["name", "mark"], ["mark", "name"], ["next", "name"], ["w", "name"]]), pick([["b.*", "a.*.name.*"], ["b.*", "a.*.mark.*"], ["c.*"], ["b.*", "c.*"], ["b.*", "a.*.*"]]));
    const header = `item change(a: &${isWrap ? "Wrap" : "Node"}${isWrap ? listArrows(["node", "name"], pick([["b.*", "a.*.name.*"], ["b.*", "a.*.*"], ["b.*", "c.*"]])) : nodeArrows}, b: *int, c: &int): unit = {`;
    const node = (name: string, next: string, color: string, own: string): string => `var ${name} = Node { name = *${color}, mark = *${color}, w = &${own}, next = ${next} };`;
    const main = [
        "};", "var x = 1;", "var y = 2;", "var z = 3;", "var o1 = 1;", "var o2 = 2;", "var o3 = 3;", "var o4 = 4;", "var o5 = 5;", "var o6 = 6;",
        node("third", "Next.End(0)", "y", "o3"), node("second", "Next.More(&third)", "y", "o2"), node("first", "Next.More(&second)", "z", "o1"), node("side", "Next.End(0)", "y", "o4"),
        ...(isWrap ? ["var wrap = Wrap { node = &first, name = *z, look = *side };"] : []),
    ];
    const call = (): string => `change(&${isWrap ? "wrap" : pick(["first", "first", "second"])}, *x, &${pick(["o5", "o6"])});`;
    let body: string[] = [];
    let after: string[] = [call()];
    const change = (nextBody: string[], nextAfter: string[]): void => {
        if (isKept([...types, header, ...nextBody, ...main, ...nextAfter].join("\n"))) {
            body = nextBody;
            after = nextAfter;
        }
    };
    for (let count = 2 + roll(6); count > 0; count -= 1) {
        const n = createName();
        const value = (at: string): string => pick(["b", "b", `${at}.name`, `${at}.mark`, `${root}.name`]);
        const store = (at: string): string => pick([`${at}.name = ${value(at)};`, `${at}.mark = ${value(at)};`, `${at}.w = &c.*;`, `${at}.next = Next.End(1);`, `${at}.w.* = 4;`]);
        const recursive = isWrap ? store(`${n}m.*.*`) : `change(&${n}m.*.*, ${pick(["b", "b", "a.*.name"])}, &c.*);`;
        const statement = pick([
            store(root),
            `match &${root}.next { End(${n}) => { } More(${n}m) => { ${pick([store(`${n}m.*.*`), store(`${n}m.*.*`), recursive])} } }`,
            `match &${root}.next { End(${n}) => { } More(${n}m) => { ${pick([store(`${n}m.*.*`), recursive])} } }`,
            `match &${root}.next { End(${n}) => { } More(${n}m) => { match &${n}m.*.*.next { End(${n}e) => { } More(${n}q) => { ${store(`${n}q.*.*`)} } } } }`,
            ...(isWrap ? ["a.*.name = b;", `a.*.name = ${root}.name;`] : []),
        ]);
        const line = roll(3) === 0 ? `if ? { ${statement} }` : statement;
        change(roll(3) === 0 ? [line, ...body] : [...body, line], after);
    }
    for (let count = 4 + roll(5); count > 0; count -= 1) {
        const n = createName();
        const reader = pick(["first", "second", "third", "third", "second", ...(isWrap ? ["wrap", "wrap.node.*"] : [])]);
        const field = reader === "wrap" ? "name" : pick(["name", "mark"]);
        change(body, [
            ...after,
            ...pick([
                [`val ${n} = ${reader}.${field};`, `${pick(["x", "y", "z"])} = 4;`, `val ${n}v = ${n}.*;`],
                [`val ${n} = ${reader}.${field};`, `${pick(["x", "y", "z"])} = 4;`, `val ${n}v = ${n}.*;`],
                [`${pick(["first", "second", "third"])}.w.* = 7;`, `${pick(["o1", "o2", "o5", "o6", "z"])} = 8;`, `${pick(["second", "third"])}.w.* = 9;`],
                [call()],
            ]),
        ]);
    }

    return [...types, header, ...body, ...main, ...after].join("\n");
}

function createAnySource([kind = 0, ...numbers]: number[], isKept: StatementFilter): string {
    switch (kind % 12) {
        case 1:
            return createChainSource(numbers, isKept);
        case 2:
            return createClosureSource(numbers, isKept);
        case 3:
            return createGenericSource(numbers, isKept);
        case 4:
            return createFreeSource(numbers, isKept);
        case 5:
            return createArenaSource(numbers, isKept);
        case 6:
            return createViewSource(numbers, isKept);
        case 7:
            return createSignatureSource(numbers, isKept);
        case 8:
            return createTreeSource(numbers, isKept);
        case 9:
            return createDeepSource(numbers, isKept);
        default:
            return createSource(numbers, isKept);
    }
}

// `isKept` can grow a program along the border of what a checker accepts. Without it, most programs have a conflict early.
export function createCoreProgramArbitrary(isKept: StatementFilter): fc.Arbitrary<CoreProgram> {
    return fc
        .record({ numbers: fc.array(fc.nat({ max: 5039 }), { minLength: 400, maxLength: 900, size: "max" }), choices: fc.array(fc.boolean(), { minLength: 10, maxLength: 10 }) })
        .map(({ numbers, choices }) => ({ source: createAnySource(numbers, isKept), choices }));
}
