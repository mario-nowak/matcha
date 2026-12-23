// Accepted. Each node owns its children, so the whole tree is one value and one arrow covers it.
item Type = structure { id: int; };
item Node = moving structure { type: *Type; form: Form; };
item Form = moving union { Leaf: int, Add: Box<Pair> };
item Pair = moving structure { left: Node; right: Node; };
item annotate(node: &Node -> known.*, known: *Type): unit = {
    node.*.type = known;
    match &node.*.form {
        Leaf(leaf) => { }
        Add(pair) => { annotate(&pair.*.*.left, known); annotate(&pair.*.*.right, known); }
    }
};
