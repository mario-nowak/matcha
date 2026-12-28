// Accepted. Each node owns its children, so the whole tree is one value and one name covers all types in it.
item Type = structure { id: int; };
item Node[types] = moving structure { type: *Type -> types; form: Form[types]; };
item Form[types] = moving union { Leaf: int, Add: Box<Pair[types]> };
item Pair[types] = moving structure { left: Node[types]; right: Node[types]; };
item annotate[types](node: &Node[types], known: *Type -> types): unit = {
    node.*.type = known;
    match &node.*.form {
        Leaf(leaf) => { }
        Add(pair) => { annotate(&pair.*.*.left, known); annotate(&pair.*.*.right, known); }
    }
};
