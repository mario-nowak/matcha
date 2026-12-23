// Accepted: `types` stands for the type of every node, also behind references.
item Type = structure { id: int; };
item Node[types, nodes] = moving structure { type: *Type -> types; form: Form[types, nodes]; };
item Form[types, nodes] = moving union { Leaf: int, Add: Pair[types, nodes] };
item Pair[types, nodes] = moving structure { left: &Node[types, nodes] -> nodes; right: &Node[types, nodes] -> nodes; };
item annotate[types, nodes](node: &Node[types, nodes], known: *Type -> types): unit = {
    node.*.type = known;
    match &node.*.form {
        Leaf(leaf) => { }
        Add(pair) => { annotate(&pair.*.left.*, known); annotate(&pair.*.right.*, known); }
    }
};
