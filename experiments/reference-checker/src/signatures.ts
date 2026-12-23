import { isSameType, type FunctionDeclaration, type NamedPlace, type Type } from "./ast.ts";
import { getAccess, getFollowingStep, getPointedType, isOpaque, isPointer, leavesValue, formatPath, parsePath, type Path, type PathTools, type PointerType, type TypedPath } from "./paths.ts";

// What a signature says about references. Section 6 of docs/feature-designs/value-semantics/path-model.md.
// A name such as `source` stands for every place that a reference with this name in the parameters points at.

// A place that a signature names, as a path that starts at a parameter. `holder`: the type that the last step follows.
// `reference`: the reference in a parameter that points at the place. A path such as `stock.*.count` has none.
export type NamedTarget = TypedPath & { holder: Type; reference: SignatureReference | null };

// A reference that a parameter or the result leads to. `path` starts at the parameter, or with the first step into the result.
export type SignatureReference = {
    parameter: string | null;
    path: Path;
    type: PointerType;
    // The names that the reference has. A reference without a name in a parameter gets one that no other reference has.
    names: Set<string>;
    // The function can give it another target, and the caller sees that.
    isChangeable: boolean;
    // It is changeable, or behind a changeable one. So it may also be a reference in a new place that the function made.
    isReachedFromChange: boolean;
    // The caller can write the target through it.
    canWriteTarget: boolean;
};

export type Signature = {
    results: SignatureReference[];
    parameters: SignatureReference[];
    listTargets: (reference: SignatureReference) => NamedTarget[];
    // The references in the value that `reference` points at, with their paths in that value.
    listParts: (reference: SignatureReference) => { path: Path; reference: SignatureReference }[];
    // The hidden places in which the reference may point at a new value, as paths to their owners.
    listOwners: (reference: SignatureReference) => Path[];
};

const formatNamedPlace = ({ path, fresh }: NamedPlace): string => (fresh ? `new ${path}` : path);

export function mentionsTypeParameter(type: Type, name: string): boolean {
    switch (type.kind) {
        case "parameter":
            return type.name === name;
        case "reference":
        case "box":
            return mentionsTypeParameter(type.target, name);
        case "list":
        case "slice":
            return mentionsTypeParameter(type.element, name);
        case "function":
            return mentionsTypeParameter(type.result, name);
        default:
            return false;
    }
}

// `isClosure`: the type of a closure names no places, so nothing says where its result points.
export function createSignature(declaration: FunctionDeclaration, paths: PathTools, isClosure = false): Signature {
    // A value of `T` brings its references along. So `T` works like a name for the places that they point at.
    const nameTypeParameter = (name: string): string => `<${name}>`;

    const listReferences = (parameter: string | null, root: Type): Map<string, SignatureReference> => {
        const found = new Map<string, SignatureReference>();
        const visited = new Set<string>();
        const start = parameter === null ? [] : [parameter];
        const extend = (path: Path, step: string): Path => [...start, ...paths.foldSteps(root, [...path.slice(start.length), step])];
        // `declared`: what the names that a structure declares stand for in this value.
        const visit = (path: Path, type: Type, declared: Map<string, Set<string>>, canWrite: boolean, isReached: boolean): void => {
            const key = [formatPath(path), canWrite, isReached, ...[...declared].map(([name, names]) => `${name}=${[...names].sort().join("|")}`)].join(" ");
            if (visited.has(key)) {
                return;
            }
            visited.add(key);
            const resolveNames = (places: NamedPlace[] | undefined, index: number): Set<string> => {
                if (!places) {
                    return new Set(parameter === null ? [] : [`${formatPath(path)}#${index}`]);
                }

                return new Set(places.flatMap((place) => [...(declared.get(place.path) ?? [formatNamedPlace(place)])]));
            };
            if (type.kind === "structure") {
                const { places = [], fields = [] } = paths.structures.get(type.name) ?? {};
                const inner = new Map(places.map((name, index) => [name, resolveNames(type.places && [type.places[index] as NamedPlace], index)]));
                fields.forEach((field) => visit(extend(path, field.name), field.type, inner, canWrite, isReached));
            } else if (type.kind === "box" || type.kind === "list") {
                visit(extend(path, type.kind === "box" ? "box" : "_"), type.kind === "box" ? type.target : type.element, declared, canWrite, isReached);
            } else if (isPointer(type)) {
                const names = type.kind === "parameter" ? new Set([nameTypeParameter(type.name)]) : resolveNames(type.places, 0);
                const isChangeable = parameter !== null && canWrite && leavesValue(path);
                const isReachedHere = isReached || isChangeable;
                const known = found.get(formatPath(path));
                found.set(formatPath(path), {
                    parameter,
                    path,
                    type,
                    names: new Set([...(known?.names ?? []), ...names]),
                    isChangeable: isChangeable || known?.isChangeable === true,
                    isReachedFromChange: isReachedHere || known?.isReachedFromChange === true,
                    canWriteTarget: (canWrite && getAccess(type) === "write") || known?.canWriteTarget === true,
                });
                if (!isOpaque(type)) {
                    visit(extend(path, getFollowingStep(type)), getPointedType(type), declared, canWrite && getAccess(type) === "write", isReachedHere);
                }
            }
        };
        visit(start, root, new Map(), true, parameter === null);

        return found;
    };

    const referencesByParameter = new Map(declaration.parameters.map(({ name, type }) => [name, listReferences(name, type)]));
    const parameters = [...referencesByParameter.values()].flatMap((references) => [...references.values()]);
    const resultReferences = listReferences(null, declaration.resultType);
    if (isClosure) {
        resultReferences.forEach((reference) => reference.names.clear());
    }

    const follow = (reference: SignatureReference): NamedTarget => {
        const { parameter, path, type } = reference;
        const root = declaration.parameters.find(({ name }) => name === parameter)?.type as Type;

        return { path: [path[0] as string, ...paths.foldSteps(root, [...path.slice(1), getFollowingStep(type)])], type: getPointedType(type), holder: type, reference };
    };
    const targetsByName = new Map<string, NamedTarget[]>();
    const addTarget = (name: string, target: NamedTarget): void => {
        targetsByName.set(name, [...(targetsByName.get(name) ?? []), target]);
    };
    for (const reference of parameters) {
        reference.names.forEach((name) => addTarget(name, follow(reference)));
        // A closure that gives a `T` may take it from what it captured, or from the values that were moved into it.
        for (const { name } of declaration.typeParameters.filter((parameter) => reference.type.kind === "function" && mentionsTypeParameter(reference.type.result, parameter.name))) {
            addTarget(nameTypeParameter(name), follow(reference));
            addTarget(nameTypeParameter(name), { path: reference.path, type: reference.type, holder: reference.type, reference: null });
        }
    }

    // A path such as `stock.*.count`. `.*` follows a reference, a slice or a closure, and enters a box.
    // It is folded, because the body knows the places behind a parameter only in folded form. So the caller must count every
    // place that the fold stands for.
    const resolvePlace = (name: string): NamedTarget[] => {
        const isFresh = name.startsWith("new ");
        const [root, ...steps] = parsePath(name.replace(/^new /, "")) as [string, ...string[]];
        const parameter = declaration.parameters.find((candidate) => candidate.name === root) as FunctionDeclaration["parameters"][number];
        let current: NamedTarget = { path: [], type: parameter.type, holder: parameter.type, reference: null };
        for (const step of steps) {
            const { path, type } = current;
            const actualStep = step !== "*" ? step : isPointer(type) ? getFollowingStep(type) : "box";
            current = { path: paths.foldSteps(parameter.type, [...path, actualStep]), type: paths.getTypeAt(type, [actualStep]), holder: type, reference: null };
        }
        // A new place is always a hidden one. The fields of the owner are old places.
        const ends = isFresh ? paths.listHiddenPlaces(current.type) : [[]];

        return ends.map((end) => ({ path: [root, ...current.path, ...end], type: paths.getTypeAt(current.type, end), holder: current.holder, reference: null }));
    };
    const listTargets = ({ names }: SignatureReference): NamedTarget[] => {
        const targets = [...names].flatMap((name) => targetsByName.get(name) ?? (declaration.parameters.some((parameter) => parsePath(name.replace(/^new /, ""))[0] === parameter.name) ? resolvePlace(name) : []));

        return [...new Map(targets.map((target) => [`${formatPath(target.path)} ${target.holder.kind}`, target])).values()];
    };

    return {
        results: [...resultReferences.values()],
        parameters,
        listTargets,
        listParts: (reference) => {
            const root = reference.parameter === null ? declaration.resultType : (declaration.parameters.find(({ name }) => name === reference.parameter)?.type as Type);
            const start = reference.parameter === null ? [] : [reference.parameter];
            const references = reference.parameter === null ? resultReferences : (referencesByParameter.get(reference.parameter) as Map<string, SignatureReference>);
            if (isOpaque(reference.type)) {
                return [];
            }

            return paths.listInnerReferences(getPointedType(reference.type)).map((inner) => ({
                path: inner.path,
                reference: references.get(formatPath([...start, ...paths.foldSteps(root, [...reference.path.slice(start.length), getFollowingStep(reference.type), ...inner.path])])) as SignatureReference,
            }));
        },
        listOwners: (reference) =>
            isOpaque(reference.type) ? [] : listTargets(reference).flatMap(({ path, type }) => (type.kind === "hidden" ? [path] : isOpaque(type) || type.kind === "unit" ? [] : paths.listHiddenPlaces(type).map((hidden) => [...path, ...hidden]))),
    };
}

// The targets at a call that hand on a whole value of `T`, and the others.
export function splitTargets(targets: NamedTarget[], type: Type): { handedOn: NamedTarget[]; others: NamedTarget[] } {
    const isHandedOn = ({ holder }: NamedTarget): boolean => holder.kind === "parameter" && isSameType(holder, type);

    return { handedOn: targets.filter(isHandedOn), others: targets.filter((target) => !isHandedOn(target)) };
}
