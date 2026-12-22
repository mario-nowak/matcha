import fc from "fast-check";

// Random programs for the core of the model: numbers, structures, references, branches, loops and blocks.
// Every program starts with a pool of names that point at each other, so a few statements already build aliases.

type TypeName = "int" | "Point" | "Pair" | "View" | "ReadInt" | "WriteInt" | "ReadPoint" | "WritePoint" | "WriteWriter" | "ReadWriter" | "WriteReader" | "WritePair" | "WriteView";
type KnownPlace = { text: string; type: TypeName; isWritable: boolean };
type Name = { name: string; type: TypeName; isMutable: boolean };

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
};
const structureFields: Partial<Record<TypeName, [string, TypeName][]>> = {
    Point: [["a", "int"], ["b", "int"]],
    Pair: [["f", "WriteInt"], ["g", "WriteInt"]],
    View: [["u", "ReadInt"], ["v", "ReadInt"]],
};
const movingTypes: TypeName[] = ["Pair", "WriteInt", "WritePoint", "WriteWriter", "WriteReader", "WritePair", "WriteView"];
const declarations = ["item Point = structure { a: int; b: int; };", "item Pair = moving structure { f: &int; g: &int; };", "item View = structure { u: *int; v: *int; };"];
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
];

export type CoreProgram = { source: string; choices: boolean[] };

// Whether the program may keep the statement that was added last.
export type StatementFilter = (source: string) => boolean;

// `numbers` decide every choice. Fast-check shrinks them, and with that the program.
function createSource(numbers: number[], isKept: StatementFilter): string {
    let position = 0;
    let nameCount = 0;
    let names: Name[] = [];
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
        };
        names.forEach(({ name, type, isMutable }) => visit(name, type, isMutable, false));

        return places;
    };

    // Returns null if no name in scope can give a value of the type.
    const createValue = (type: TypeName): string | null => {
        const places = listPlaces();
        const isMoving = movingTypes.includes(type);
        const sameType = places.filter((place) => place.type === type && !(isMoving && place.text.includes(".")));
        if (type === "int") {
            return roll(3) === 0 ? pick(sameType).text : String(roll(9));
        }
        const reference = referenceTypes[type];
        if (reference) {
            const sources = places.filter((place) => place.type === reference.target && (reference.sign === "*" || place.isWritable));
            const behind = sources.filter((place) => place.text.includes("*"));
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

    const createAssignment = (): string[] => {
        const targets = listPlaces().filter((place) => place.isWritable);
        const holders = targets.filter((place) => referenceTypes[place.type] || structureFields[place.type]);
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

    const createStatement = (depth: number): string[] => {
        const choice = roll(depth > 0 ? 14 : 9);
        if (choice < 7) {
            return createAssignment();
        }
        if (choice < 9) {
            const type = pick(Object.keys({ ...referenceTypes, ...structureFields, int: true }) as TypeName[]);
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
    const addStatement = (create: () => string[]): void => {
        const namesBefore = names;
        names = [...names];
        const extended = [...lines, ...create()];
        if (isKept(extended.join("\n"))) {
            lines = extended;
        } else {
            names = namesBefore;
        }
    };
    for (const [name, type, value] of pool) {
        // Leaving out names keeps the program small. An entry that needs a left out name goes too.
        const needs = [...value.matchAll(/[&*](\w+)/g)].map((match) => match[1] as string);
        const isWanted = type === "int" || type === "Point" || roll(3) > 0;
        if (isWanted && needs.every((need) => names.some((known) => known.name === need))) {
            names.push({ name, type, isMutable: true });
            lines.push(`var ${name} = ${value};`);
        }
    }
    for (let count = 4 + roll(12); count > 0; count -= 1) {
        addStatement(() => createStatement(2));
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
        .record({ numbers: fc.array(fc.nat({ max: 5039 }), { minLength: 80, maxLength: 240, size: "max" }), choices: fc.array(fc.boolean(), { minLength: 10, maxLength: 10 }) })
        .map(({ numbers, choices }) => ({ source: createSource(numbers, isKept), choices }));
}
