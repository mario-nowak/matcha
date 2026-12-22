import fc from "fast-check";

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
        const callees = functions.filter((candidate) => candidate.result === type);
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
        const callArguments = parameters.map((parameter) => {
            if (!parameter.isOwned) {
                return createValue(parameter.type);
            }
            const owners = names.filter((known) => known.type === parameter.type);

            return owners.length > 0 ? `^${pick(owners).name}` : null;
        });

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

// `isKept` can grow a program along the border of what a checker accepts. Without it, most programs have a conflict early.
export function createCoreProgramArbitrary(isKept: StatementFilter): fc.Arbitrary<CoreProgram> {
    return fc
        .record({ numbers: fc.array(fc.nat({ max: 5039 }), { minLength: 400, maxLength: 900, size: "max" }), choices: fc.array(fc.boolean(), { minLength: 10, maxLength: 10 }) })
        .map(({ numbers, choices }) => ({ source: (numbers[0] ?? 0) % 4 === 1 ? createChainSource(numbers.slice(1), isKept) : createSource(numbers, isKept), choices }));
}
