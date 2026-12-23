import { formatDeclaredType, formatType, type NamedPlace, type StructureDeclaration, type Type } from "./ast.ts";
import { getPointedType, isPointer, type PointerType } from "./paths.ts";
import { parseProgram } from "./parser.ts";
import { formatStructure } from "./printer.ts";

// Gives the generated types and signatures their places. The generators write them without any, as in `item f(a: &View): *int`.

const lowerFirst = (text: string): string => text.charAt(0).toLowerCase() + text.slice(1);
const upperFirst = (text: string): string => text.charAt(0).toUpperCase() + text.slice(1);
const createPlace = (path: string): NamedPlace => ({ path, fresh: false });

// Names the next reference in a group of types. `known`: the names so far. `wishes`: names that would tell what it is.
export type NameChooser = (known: string[], wishes: string[]) => string;

// One name for each reference, so that a signature can tell all of them apart.
export const chooseOwnName: NameChooser = (known, wishes) => {
    const base = wishes.find((wish) => !known.includes(wish)) ?? (wishes.at(-1) as string);
    let name = base;
    for (let count = 2; known.includes(name); count += 1) {
        name = `${base}${count}`;
    }

    return name;
};

// Adds a place to every reference in the types. Types that contain each other share all their names.
export function addPlaces(structures: StructureDeclaration[], chooseName: NameChooser): Map<string, StructureDeclaration> {
    const byName = new Map(structures.map((structure) => [structure.name, structure]));
    const listParts = (type: Type): string[] => {
        switch (type.kind) {
            case "structure":
                return byName.has(type.name) ? [type.name] : [];
            case "reference":
            case "box":
                return listParts(type.target);
            case "list":
            case "slice":
                return listParts(type.element);
            default:
                return [];
        }
    };
    const listReached = (name: string): Set<string> => {
        const reached = new Set<string>();
        const visit = (current: string): void =>
            (byName.get(current) as StructureDeclaration).fields.flatMap((field) => listParts(field.type)).forEach((part) => {
                if (!reached.has(part)) {
                    reached.add(part);
                    visit(part);
                }
            });
        visit(name);

        return reached;
    };
    const done = new Map<string, StructureDeclaration>();
    const solve = (name: string): StructureDeclaration => {
        const known = done.get(name);
        if (known) {
            return known;
        }
        const group = [...byName.keys()].filter((other) => other === name || (listReached(name).has(other) && listReached(other).has(name)));
        const names: string[] = [];
        const choose = (wishes: string[]): NamedPlace => {
            const chosen = chooseName(names, wishes);
            if (!names.includes(chosen)) {
                names.push(chosen);
            }

            return createPlace(chosen);
        };
        const addTo = (type: Type, owner: string, field: string, suffix: string): Type => {
            const wishes = [lowerFirst(field) + suffix, lowerFirst(owner) + upperFirst(field) + suffix];
            switch (type.kind) {
                case "reference": {
                    const places = [choose(wishes)];

                    return { ...type, places, target: addTo(type.target, owner, field, `${suffix}Target`) };
                }
                case "slice": {
                    const places = [choose(wishes)];

                    return { ...type, places, element: addTo(type.element, owner, field, `${suffix}Target`) };
                }
                case "function":
                    return { ...type, places: [choose(wishes)] };
                case "box":
                    return { ...type, target: addTo(type.target, owner, field, suffix) };
                case "list":
                    return { ...type, element: addTo(type.element, owner, field, suffix) };
                case "structure": {
                    if (!byName.has(type.name) || group.includes(type.name)) {
                        return type;
                    }
                    const inner = solve(type.name).places;

                    return inner.length === 0 ? type : { ...type, places: inner.map((place) => choose([place, lowerFirst(field) + upperFirst(place)])) };
                }
                default:
                    return type;
            }
        };
        const members = group.map((member) => byName.get(member) as StructureDeclaration).map((member) => ({ ...member, fields: member.fields.map((field) => ({ ...field, type: addTo(field.type, member.name, field.name, "") })) }));
        // Only now are all names of the group known.
        const close = (type: Type): Type => {
            switch (type.kind) {
                case "structure":
                    return group.includes(type.name) && names.length > 0 ? { ...type, places: names.map(createPlace) } : type;
                case "reference":
                case "box":
                    return { ...type, target: close(type.target) };
                case "list":
                case "slice":
                    return { ...type, element: close(type.element) };
                default:
                    return type;
            }
        };
        members.forEach((member) => done.set(member.name, { ...member, places: names, fields: member.fields.map((field) => ({ ...field, type: close(field.type) })) }));

        return done.get(name) as StructureDeclaration;
    };
    byName.forEach((_, name) => solve(name));

    return new Map([...byName.keys()].map((name) => [name, done.get(name) as StructureDeclaration]));
}

// A reference in a parameter that can get a name. `targets`: the types that it may point at. A place of a structure can
// stand for several references.
type Slot = { targets: Set<string>; name: string | null };

// `declarations`: the types, with their places. `nameSignature`: gives a signature random names, some of them wrong.
// `listPaths`: paths such as `a.*.count` that a result can use for a reference to the type.
// It returns null if a reference in the result has no possible place.
export type PlaceNamer = { declarations: string[]; nameSignature: (signature: string, listPaths: (target: string) => string[]) => string | null };

export function createPlaceNamer(declarations: string[], roll: (count: number) => number, chooseName: NameChooser): PlaceNamer {
    const structures = addPlaces(parseProgram(declarations.join("\n")).structures, chooseName);
    const pick = <T>(items: T[]): T => items[roll(items.length)] as T;
    // The types that the references with this place in the structure point at.
    const listPlaceTargets = (structure: string, place: string, visited = new Set<string>()): string[] => {
        const key = `${structure} ${place}`;
        if (visited.has(key)) {
            return [];
        }
        visited.add(key);
        const visit = (type: Type): string[] => {
            if (type.kind === "structure") {
                return (type.places ?? []).flatMap(({ path }, index) => (path === place ? listPlaceTargets(type.name, (structures.get(type.name) as StructureDeclaration).places[index] as string, visited) : []));
            }
            if (type.kind === "box" || type.kind === "list") {
                return visit(type.kind === "box" ? type.target : type.element);
            }
            if (!isPointer(type) || type.kind === "parameter") {
                return [];
            }

            return [...(type.places?.[0]?.path === place ? [formatType(getPointedType(type))] : []), ...(type.kind === "function" ? [] : visit(getPointedType(type)))];
        };

        return (structures.get(structure)?.fields ?? []).flatMap((field) => visit(field.type));
    };

    const nameSignature = (signature: string, listPaths: (target: string) => string[]): string | null => {
        const declaration = parseProgram(`${signature} = { };`).functions[0];
        if (!declaration) {
            throw new Error(`internal: '${signature}' is no signature`);
        }
        const typeParameters = new Set(declaration.typeParameters.map(({ name }) => name));
        const slots: Slot[] = [];
        const createSlot = (targets: string[]): Slot => {
            const slot = { targets: new Set(targets), name: null };
            slots.push(slot);

            return slot;
        };
        // A type whose slots get their names later.
        const prepare = (type: Type): (() => Type) => {
            switch (type.kind) {
                case "reference":
                case "slice":
                case "function": {
                    const slot = createSlot([formatType(getPointedType(type as PointerType))]);
                    const inner = type.kind === "function" ? null : prepare(getPointedType(type));

                    return () => ({ ...type, ...(type.kind === "reference" ? { target: inner?.() } : type.kind === "slice" ? { element: inner?.() } : {}), ...(slot.name === null ? {} : { places: [createPlace(slot.name)] }) }) as Type;
                }
                case "box": {
                    const inner = prepare(type.target);

                    return () => ({ ...type, target: inner() });
                }
                case "list": {
                    const inner = prepare(type.element);

                    return () => ({ ...type, element: inner() });
                }
                case "structure": {
                    const names = typeParameters.has(type.name) ? [] : (structures.get(type.name)?.places ?? []);
                    const own = names.map((place) => createSlot(listPlaceTargets(type.name, place)));

                    return () => {
                        if (own.every(({ name }) => name === null)) {
                            return type;
                        }
                        own.filter(({ name }) => name === null).forEach((slot) => (slot.name = createName()));

                        return { ...type, places: own.map(({ name }) => createPlace(name as string)) };
                    };
                }
                default:
                    return () => type;
            }
        };
        let nameCount = 0;
        const createName = (): string => `place${(nameCount += 1)}`;
        const parameters = declaration.parameters.map((parameter) => ({ parameter, build: prepare(parameter.type) }));
        // No names, one name for all references to the same type, one name for everything, or random names.
        const mode = pick(["none", "types", "types", "types", "one", "random"]);
        const nameByTarget = new Map<string, string>();
        const randomNames = Array.from({ length: 1 + roll(3) }, createName);
        for (const slot of mode === "none" ? [] : slots) {
            const target = [...slot.targets].find((candidate) => nameByTarget.has(candidate)) ?? [...slot.targets][0] ?? "";
            if (mode === "types" && !nameByTarget.has(target)) {
                nameByTarget.set(target, createName());
            }
            slot.name = roll(5) === 0 ? null : mode === "types" ? (nameByTarget.get(target) as string) : mode === "one" ? (randomNames[0] as string) : pick(randomNames);
        }

        const choosePlace = (targets: string[]): NamedPlace | null => {
            const paths = targets.flatMap(listPaths);
            const fitting = slots.filter((slot) => targets.some((target) => slot.targets.has(target)));
            if (fitting.length > 0 && (paths.length === 0 || roll(2) === 0)) {
                const slot = pick(fitting);
                slot.name ??= createName();

                return createPlace(slot.name);
            }
            const path = paths.length > 0 ? pick(paths) : null;

            return path === null ? null : { path: path.replace(/^new /, ""), fresh: path.startsWith("new ") };
        };
        // A name can also stand for an owner of new places. The namer does not know the type of such an owner.
        const leadsToNewPlace = ({ fresh, path }: NamedPlace): boolean => {
            const owner = declaration.parameters.find(({ name }) => path === `${name}.*`)?.type;

            return fresh || !path.includes(".") || (owner?.kind === "reference" && owner.target.kind === "structure" && !structures.has(owner.target.name));
        };
        let isPossible = true;
        const place = (targets: string[], count: number): NamedPlace[] => {
            const places = Array.from({ length: count }, () => choosePlace(targets)).filter((chosen) => chosen !== null);
            isPossible = isPossible && places.length > 0;

            return places;
        };
        // `isNeeded`: whether the signature must say where the references in the value point.
        const buildResult = (type: Type, isTop: boolean, isNeeded: boolean): Type => {
            switch (type.kind) {
                case "reference":
                case "slice": {
                    const places = isNeeded ? place([formatType(getPointedType(type))], isTop ? 1 + (roll(3) === 0 ? 1 : 0) : 1) : undefined;
                    // Behind a reference to a new place, nothing can be left out.
                    const inner = buildResult(getPointedType(type), false, places?.some(leadsToNewPlace) === true);

                    return { ...type, ...(type.kind === "reference" ? { target: inner } : { element: inner }), ...(places ? { places } : {}) } as Type;
                }
                case "function":
                    return isNeeded ? { ...type, places: place([formatType(getPointedType(type))], 1) } : type;
                case "box":
                    return { ...type, target: buildResult(type.target, false, isNeeded) };
                case "list":
                    return { ...type, element: buildResult(type.element, false, isNeeded) };
                case "structure": {
                    const names = typeParameters.has(type.name) || !isNeeded ? [] : (structures.get(type.name)?.places ?? []);

                    return names.length === 0 ? type : { ...type, places: names.flatMap((name) => place(listPlaceTargets(type.name, name), 1)) };
                }
                default:
                    return type;
            }
        };
        const result = buildResult(declaration.resultType, true, true);
        const parameterTexts = parameters.map(({ parameter, build }) => `${parameter.owned ? "^" : ""}${parameter.name}: ${formatDeclaredType(build())}`);
        const used = [...new Set([...slots.flatMap(({ name }) => (name === null ? [] : [name]))])];
        const generics = signature.match(/^item \w+(<[^>]*>)?/)?.[1] ?? "";

        return isPossible ? `item ${declaration.name}${generics}${used.length > 0 ? `[${used.join(", ")}]` : ""}(${parameterTexts.join(", ")}): ${formatDeclaredType(result)}${declaration.fallible ? " !" : ""}` : null;
    };

    return { declarations: [...structures.values()].map(formatStructure), nameSignature };
}

// Names for the types of a program: each reference has its own, all share one, or random ones.
export function createRandomChooser(roll: (count: number) => number): NameChooser {
    const mode = roll(3);

    return mode === 0 ? chooseOwnName : mode === 1 ? () => "place" : (known, wishes) => (known.length > 0 && roll(2) === 0 ? (known[roll(known.length)] as string) : chooseOwnName(known, wishes));
}
