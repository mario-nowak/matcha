import { formatType, isSameType, type Access, type Type } from "../ast.ts";
import { getFieldType, type NameInfo, type Structures } from "../types.ts";

// A place as a name and the steps after it. `writer.*.count` is `writer`, `*`, `count`.
// - A field, a union case, `box` (the value in a box) and `_` (the elements of a list) stay inside the value.
// - `*` follows a reference, and `[_]` follows a slice to an element. These two steps leave the value.
// - `_` and `[_]` stand for any element, because the checker cannot tell indexes apart.
// - `~Tree` stands for any `Tree` deeper inside the value, through one step or many.
// - `~*Node` stands for any `Node` further on, where at least one step on the way leaves the value.
// The last two are folds. They keep the paths into a recursive type finite.
// - `?` stands for any place that a closure captured, and `own` for the values that were moved into it. In a generic
//   function, `?` also stands for any place that a value of `T` points at. The type does not say what is there, so a path
//   has no further steps behind them.
// - `#3:Point` stands for the cells that one `create` made in an arena, and `#any:Point` for the cells that functions made.
export type Path = string[];

// A closure counts as a pointer: it holds references to the places it captured. So does a value of a type parameter,
// which may hold references that the generic function cannot see.
export type PointerType = Extract<Type, { kind: "reference" | "slice" | "function" | "parameter" }>;

// The type of a place that nothing is known about.
const unknownType: Type = { kind: "unit" };

export const isUnknown = (type: Type): boolean => type.kind === "unit";

// The memory of the caller that a function body can reach. `@caller.p.*` is what the parameter `p` pointed at first.
export const callerRoot = "@caller";

// A cell of an arena. The arena itself offers no way to reach its cells: only the reference from `create` leads there.
export const isCellStep = (step: string): boolean => step.startsWith("#");

const isFold = (step: string): boolean => step.startsWith("~");

export const isFollowing = (step: string): boolean => step === "*" || step === "[_]" || step === "?" || step.startsWith("~*");

export const leavesValue = (path: Path): boolean => path.some(isFollowing);

// Whether the path names one place. An element step or a fold may name another place each time.
export const isSinglePlace = (path: Path): boolean => !path.some((step) => step === "_" || step === "[_]" || step === "?" || step === "own" || isCellStep(step) || isFold(step));

export const formatPath = (path: Path): string => path.join(".");

export const parsePath = (path: string): Path => (path === "" ? [] : path.split("."));

export const isPrefix = (prefix: Path, path: Path): boolean => prefix.length <= path.length && prefix.every((step, index) => step === path[index]);

// Whether every place that `path` names is behind a reference inside `place`.
export const isBehind = (place: Path, path: Path): boolean => isPrefix(place, path) && leavesValue(path.slice(place.length));

// Whether an access to `place` may touch the locked place: one of them may contain the other.
// `reach`: "place" covers only the memory of the place. "behind" also covers everything behind its references.
export function mayTouch(locked: Path, place: Path, reach: "place" | "behind"): boolean {
    let shared = 0;
    while (shared < locked.length && shared < place.length && locked[shared] === place[shared]) {
        shared += 1;
    }
    const lockedRest = locked.slice(shared);
    const placeRest = place.slice(shared);
    if (lockedRest.length > 0 && placeRest.length > 0 && !isFold(lockedRest[0] as string) && !isFold(placeRest[0] as string)) {
        return false;
    }
    // Here the paths are equal, one starts with the other, or a fold hides how they go on.
    return lockedRest.length === 0 || reach === "behind" || !leavesValue(lockedRest) || leavesValue(placeRest);
}

// What a reference points at, or the element type of a slice.
export const getPointedType = (type: PointerType): Type => (type.kind === "reference" ? type.target : type.kind === "slice" ? type.element : unknownType);

export const getFollowingStep = (type: PointerType): string => (type.kind === "reference" ? "*" : type.kind === "slice" ? "[_]" : "?");

export const isPointer = (type: Type): type is PointerType => type.kind === "reference" || type.kind === "slice" || isOpaque(type);

// The type does not show which references a value holds.
export const isOpaque = (type: Type): boolean => type.kind === "function" || type.kind === "parameter";

// An opaque type does not say whether its references write. So it counts as a writer.
export const getAccess = (type: PointerType): Access => (type.kind === "reference" || type.kind === "slice" ? type.access : "write");

export type TypedPath = { path: Path; type: Type };

export type PathTools = ReturnType<typeof createPathTools>;

// `names` gives the types of the names. Temporaries can be added later.
// `captured`: the names that a closure body captured. They stand for places of the caller.
export function createPathTools(names: Map<string, NameInfo>, structures: Structures, captured: Set<string> = new Set()) {
    // The step to the cells of an arena that hold a value of the type. `site` is the id of a `create`, or "any".
    const typeByCell = new Map<string, Type>();
    const getCellStep = (site: string, type: Type): string => {
        const step = `#${site}:${formatType(type)}`;
        typeByCell.set(step, type);

        return step;
    };
    // The step to any place of the type that is reached through at least one reference.
    const typeByFold = new Map<string, Type>();
    const getReachStep = (type: Type): string => {
        const step = `~*${formatType(type)}`;
        typeByFold.set(step, type);

        return step;
    };
    // The steps that stay inside a value of the type.
    const listInnerSteps = (type: Type): string[] => {
        switch (type.kind) {
            case "structure":
                return (structures.get(type.name)?.fields ?? []).map((field) => field.name);
            case "box":
                return ["box"];
            case "list":
                return ["_"];
            default:
                return [];
        }
    };

    const stepInto = (type: Type, step: string): Type => {
        if (isUnknown(type) && !isFold(step)) {
            return unknownType;
        }
        if (isFold(step)) {
            return typeByFold.get(step) ?? { kind: "structure", name: step.replace(/^~\*?/, "") };
        }
        if (type.kind === "function" && step === "own") {
            return unknownType;
        }
        if (type.kind === "arena" && isCellStep(step)) {
            return typeByCell.get(step) as Type;
        }
        if (isPointer(type) && step === getFollowingStep(type)) {
            return getPointedType(type);
        }
        if (type.kind === "box" && step === "box") {
            return type.target;
        }
        if (type.kind === "list" && step === "_") {
            return type.element;
        }
        const field = getFieldType(type, step, structures);
        if (!field) {
            throw new Error(`internal: a '${step}' step on the type '${formatType(type)}'`);
        }

        return field;
    };

    // The named types that a value of a named type leads to. `inner` stays inside the value.
    const reachedByName = new Map<string, Set<string>>();
    const listReachedNames = (name: string, scope: "inner" | "all"): Set<string> => {
        const key = `${scope} ${name}`;
        const known = reachedByName.get(key);
        if (known) {
            return known;
        }
        const reached = new Set<string>();
        const visit = (type: Type): void => {
            if (type.kind === "structure") {
                if (!reached.has(type.name)) {
                    reached.add(type.name);
                    visitParts(type);
                }
            } else {
                visitParts(type);
            }
        };
        const visitParts = (type: Type): void => {
            listInnerSteps(type).forEach((step) => visit(stepInto(type, step)));
            if (scope === "all" && (isOpaque(type) || type.kind === "arena")) {
                reached.add("?");
            } else if (scope === "all" && isPointer(type)) {
                visit(getPointedType(type));
            }
        };
        visitParts({ kind: "structure", name });
        reachedByName.set(key, reached);

        return reached;
    };
    const listPartTypes = (name: string): Type[] => (structures.get(name)?.fields ?? []).map((field) => field.type);
    // Whether a value of the type is of the wanted type, or leads to one, through any number of references.
    const leadsTo = (type: Type, wanted: Type): boolean => {
        if (isUnknown(type) || isSameType(type, wanted)) {
            return true;
        }
        if (type.kind === "structure") {
            const reached = listReachedNames(type.name, "all");
            if (reached.has("?") || (wanted.kind === "structure" && reached.has(wanted.name))) {
                return true;
            }
            const names = [type.name, ...reached];

            return wanted.kind !== "structure" && names.some((name) => listPartTypes(name).some((part) => part.kind !== "structure" && leadsTo(part, wanted)));
        }

        if (isOpaque(type) || type.kind === "arena") {
            return true;
        }

        return isPointer(type) ? leadsTo(getPointedType(type), wanted) : listInnerSteps(type).some((step) => leadsTo(stepInto(type, step), wanted));
    };
    // Whether a path can go from each of the two types to the other one, again and again.
    const isSameCycle = (left: Type, right: Type, scope: "inner" | "all"): boolean =>
        left.kind === "structure" && right.kind === "structure" && listReachedNames(left.name, scope).has(right.name) && listReachedNames(right.name, scope).has(left.name);

    // Folds a path that enters a recursive type again.
    // "place": each place in memory gets exactly one folded path, so that the state finds its references. For that, all types
    // of one cycle count as the same type.
    // "name": a name only has to stay finite. So it keeps more steps, such as `left` and `right`.
    const foldSteps = (root: Type, steps: Path, mode: "place" | "name"): Path => {
        let output: Path = [];
        let types: Type[] = [root];
        const foldAt = (index: number, step: string, type: Type): void => {
            output = [...output.slice(0, index), step];
            types = [...types.slice(0, index + 1), type];
        };
        for (const step of steps) {
            const previous = types.at(-1) as Type;
            if (isUnknown(previous) && !isFold(step)) {
                continue;
            }
            const type = stepInto(previous, step);
            const findEntry = (scope: "inner" | "all"): number => types.findIndex((earlier) => (mode === "name" ? isSameType(earlier, type) && isSameCycle(earlier, type, scope) : isSameCycle(earlier, type, scope)));
            const entry = findEntry("all");
            if (entry >= 0 && leavesValue([...output.slice(entry), step])) {
                foldAt(entry, `~*${(type as { name: string }).name}`, type);
                continue;
            }
            const innerEntry = findEntry("inner");
            if (innerEntry >= 0) {
                foldAt(innerEntry, `~${(type as { name: string }).name}`, type);
                continue;
            }
            output.push(step);
            types.push(type);
        }

        return output;
    };

    const splitRoot = (path: Path): { root: Path; type: Type; steps: Path } => {
        const rootLength = path[0] === callerRoot ? 2 : 1;
        const info = names.get(path[rootLength - 1] as string);
        if (!info) {
            throw new Error(`internal: the path '${formatPath(path)}' starts at an unknown name`);
        }

        return { root: path.slice(0, rootLength), type: info.type, steps: path.slice(rootLength) };
    };
    const foldCache = new Map<string, Path>();
    const fold = (path: Path, mode: "place" | "name"): Path => {
        const key = `${mode} ${formatPath(path)}`;
        const known = foldCache.get(key);
        if (known) {
            return known;
        }
        const { root, type, steps } = splitRoot(path);
        const folded = [...root, ...foldSteps(type, steps, mode)];
        foldCache.set(key, folded);

        return folded;
    };

    const getTypeAt = (type: Type, steps: Path): Type => steps.reduce(stepInto, type);

    // Whether a value of the type has such a path.
    const hasPath = (type: Type, [step, ...rest]: Path): boolean => {
        if (step === undefined || isUnknown(type)) {
            return true;
        }
        const isPossible = step.startsWith("~*")
            ? listInnerPlaces(type, isPointer).some((inner) => leadsTo(getPointedType(inner.type as PointerType), stepInto(type, step)))
            : isFold(step) || (isPointer(type) && step === getFollowingStep(type)) || (type.kind === "function" && step === "own") || (type.kind === "arena" && isCellStep(step)) || listInnerSteps(type).includes(step);

        return isPossible && hasPath(stepInto(type, step), rest);
    };

    // The places inside a value of the type that `isWanted` selects, as folded paths from the value. Does not follow references.
    const listInnerPlaces = (type: Type, isWanted: (inner: Type) => boolean): TypedPath[] => {
        const found = new Map<string, TypedPath>();
        const visited = new Set<string>();
        const visit = (path: Path, current: Type): void => {
            const key = formatPath(path);
            if (visited.has(key)) {
                return;
            }
            visited.add(key);
            if (isWanted(current)) {
                found.set(key, { path, type: current });
            }
            listInnerSteps(current).forEach((step) => visit(foldSteps(type, [...path, step], "place"), stepInto(current, step)));
        };
        visit([], type);

        return [...found.values()];
    };
    const innerReferences = new Map<Type, TypedPath[]>();

    return {
        structures,
        getTypeAt,
        hasPath,
        leadsTo,
        getPathType: (path: Path): Type => {
            const { type, steps } = splitRoot(path);

            return getTypeAt(type, steps);
        },
        captured,
        getReachStep,
        getCellStep,
        listInnerArenas: (type: Type): Path[] => listInnerPlaces(type, (inner) => inner.kind === "arena").map(({ path }) => path),
        // Every type that a value of the type leads to, itself included.
        listReachedTypes: (type: Type): Type[] => {
            const found = new Map<string, Type>();
            const visit = (current: Type): void => {
                if (found.has(formatType(current))) {
                    return;
                }
                found.set(formatType(current), current);
                listInnerSteps(current).forEach((step) => visit(stepInto(current, step)));
                if (isPointer(current)) {
                    visit(getPointedType(current));
                }
            };
            visit(type);

            return [...found.values()];
        },
        // The key of a place in the state.
        toCell: (path: Path): string => formatPath(fold(captured.has(path[0] as string) ? [callerRoot, ...path] : path, "place")),
        foldName: (path: Path): Path => fold(path, "name"),
        foldSteps,
        // The references inside a value of the type.
        listInnerReferences: (type: Type): TypedPath[] => {
            const known = innerReferences.get(type) ?? listInnerPlaces(type, isPointer);
            innerReferences.set(type, known);

            return known;
        },
        // The places of recursive types inside a value of the type.
        listInnerNodes: (type: Type): TypedPath[] => listInnerPlaces(type, (inner) => isSameCycle(inner, inner, "all")),
        // Where a reference to the wanted type may point inside a value of the type. A closure in the value may own values
        // that its type does not show. For an arena, it is a cell that a function made.
        listInnerPlacesOfType: (type: Type, wanted: Type): Path[] => [
            ...listInnerPlaces(type, (inner) => isSameType(inner, wanted)).map(({ path }) => path),
            ...listInnerPlaces(type, (inner) => inner.kind === "function" && inner.owns).map(({ path }) => [...path, "own"]),
            ...listInnerPlaces(type, (inner) => inner.kind === "arena").map(({ path }) => [...path, getCellStep("any", wanted)]),
        ],
    };
}
