// Rejected, and no signature helps. The nodes refer to each other, so the types of the deeper nodes are behind references.
item Type = structure { id: int; };
item Node = moving structure { type: *Type; form: Form; };
item Form = moving union { Leaf: int, Add: Pair };
item Pair = moving structure { left: &Node; right: &Node; };
item annotate(node: &Node { type -> known.* }, known: *Type): unit = {
    node.*.type = known;
    match &node.*.form {
        Leaf(leaf) => { }
        Add(pair) => { annotate(&pair.*.left.*, known); annotate(&pair.*.right.*, known); }
    }
};
