import fc from "fast-check";

// Random programs for the model: numbers, structures, references, branches, loops, blocks, functions, boxes and
// lists.
// Every program starts with a pool of names that point at each other, so a few statements already build aliases.

type HeapTypeName = "BoxInt" | "BoxWriter" | "Numbers" | "Writers" | "Readers" | "WriteBoxInt" | "ReadBoxWriter" | "WriteNumbers" | "WriteWriters" | "ReadReaders";
type SliceTypeName = "ReadSlice" | "WriteSlice" | "WriterSlice" | "ReaderSlice";
type TypeName = HeapTypeName | SliceTypeName | "int" | "Point" | "Pair" | "View" | "Nest" | "WriteNest" | "Bag" | "ReadInt" | "WriteInt" | "ReadPoint" | "WritePoint" | "WriteWriter" | "ReadWriter" | "WriteReader" | "WritePair" | "WriteView";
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
};
const boxTypes: Partial<Record<TypeName, TypeName>> = { BoxInt: "int", BoxWriter: "WriteInt" };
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
};
const movingTypes: TypeName[] = ["BoxInt", "BoxWriter", "Numbers", "Writers", "Readers", "WriteBoxInt", "WriteNumbers", "WriteWriters", "WriteSlice", "WriterSlice", "Bag", "Pair", "Nest", "WriteNest", "WriteInt", "WritePoint", "WriteWriter", "WriteReader", "WritePair", "WriteView"];
const declarations = ["item Point = structure { a: int; b: int; };", "item Pair = moving structure { f: &int; g: &int; };", "item View = structure { u: *int; v: *int; };", "item Nest = moving structure { i: View; o: &View; w: &int; };", "item Bag = moving structure { n: List<int>; b: Box<int>; ws: List<&int>; };"];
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
    ["bag", "Bag", "Bag { n = List(3, 4), b = Box(5), ws = List(&x, &z) }"],
];

const parameterTypes: TypeName[] = ["ReadInt", "WriteInt", "WriteInt", "WriteReader", "WriteWriter", "WriteWriter", "WriteView", "ReadPoint", "WritePoint", "WriteWriter", "ReadWriter", "WriteReader", "WritePair", "WriteView", "WriteNest", "View", "Pair", "Nest", "BoxInt", "Writers", "WriteBoxInt", "WriteNumbers", "WriteWriters", "ReadReaders", "ReadSlice", "WriteSlice", "WriterSlice", "WriterSlice", "WriterSlice", "WriteWriters", "ReaderSlice"];
const resultTypes: (TypeName | "unit")[] = ["ReadInt", "WriteInt", "WriteInt", "ReadPoint", "WritePoint", "WriteWriter", "ReadWriter", "View", "Pair", "WriteSlice", "WriterSlice", "ReaderSlice", "ReadSlice", "BoxWriter", "Writers", "unit", "unit", "unit", "unit"];
const typeTexts: Partial<Record<TypeName, string>> = { int: "int", Point: "Point", Pair: "Pair", View: "View", Nest: "Nest", Bag: "Bag" };

function formatTypeName(type: TypeName): string {
    const reference = referenceTypes[type];
    const slice = sliceTypes[type];
    if (reference || slice) {
        return reference ? `${reference.sign}${formatTypeName(reference.target)}` : `[${slice?.sign}]${formatTypeName(slice?.element as TypeName)}`;
    }
    const boxed = boxTypes[type];
    const element = listTypes[type];

    return boxed ? `Box<${formatTypeName(boxed)}>` : element ? `List<${formatTypeName(element)}>` : (typeTexts[type] as string);
}

// The references directly inside a value, by field. "" is the value itself.
function listReferenceFields(type: TypeName): [string, TypeName][] {
    if (referenceTypes[type] || sliceTypes[type]) {
        return [["", type]];
    }
    const inner = boxTypes[type] ?? listTypes[type];

    return inner ? listReferenceFields(inner) : (structureFields[type] ?? []).filter(([, fieldType]) => referenceTypes[fieldType]);
}

export type CoreProgram = { source: string; choices: boolean[] };

// Whether the program may keep the statement that was added last.
export type StatementFilter = (source: string) => boolean;

// `numbers` decide every choice. Fast-check shrinks them, and with that the program.
function createSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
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
        if (depth > 0 && roll(6) === 1) {
            return createLoop(depth);
        }
        const choice = roll(depth > 0 ? 14 : 9);
        if (choice < 7) {
            return createAssignment();
        }
        if (choice < 9) {
            const type = pick(Object.keys({ ...referenceTypes, ...structureFields, ...boxTypes, ...listTypes, ...sliceTypes, int: true }) as TypeName[]);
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
    // Adds a function if some random `return` keeps its promises, then grows its body.
    const addFunction = (): void => {
        const name = `f${functions.length + 1}`;
        const parameters = Array.from({ length: 1 + roll(3) }, (_, index): GeneratedParameter => {
            const type = pick(parameterTypes);

            return { name: `${name}${"abc"[index]}`, type, isOwned: type === "Pair" || type === "Nest" || type === "BoxInt" || type === "Writers" };
        });
        names = parameters.map((parameter) => ({ name: parameter.name, type: parameter.type, isMutable: false }));
        const result = pick(resultTypes);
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
    // Some programs leave out most of the pool, so that their few names meet more often.
    const isFocused = roll(3) === 1;
    const focusedPool = pick([["l1", "l2", "s1", "s2", "wl2", "w1"], ["w1", "w2", "r1", "v", "ww1"]]);
    for (let count = roll(4); count > 0; count -= 1) {
        addFunction();
    }
    for (const [name, type, value] of pool) {
        // Leaving out names keeps the program small. An entry that needs a left out name goes too.
        const needs = [...value.matchAll(/[&*]([a-z]\w*)|tems\((\w+)/g)].map((match) => (match[1] ?? match[2]) as string);
        const isWanted = type === "int" || (isFocused ? focusedPool.includes(name) && roll(4) > 0 : roll(2) > 0);
        if (isWanted && needs.every((need) => names.some((known) => known.name === need))) {
            names.push({ name, type, isMutable: true });
            lines.push(`var ${name} = ${value};`);
        }
    }
    for (let count = 4 + roll(12); count > 0; count -= 1) {
        addStatement(() => createStatement(2));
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

// `isKept` can grow a program along the border of what a checker accepts. Without it, most programs have a conflict early.
export function createCoreProgramArbitrary(isKept: StatementFilter): fc.Arbitrary<CoreProgram> {
    return fc
        .record({ numbers: fc.array(fc.nat({ max: 5039 }), { minLength: 400, maxLength: 900, size: "max" }), choices: fc.array(fc.boolean(), { minLength: 10, maxLength: 10 }) })
        .map(({ numbers, choices }) => ({ source: createSource(numbers, isKept), choices }));
}
