item Type = moving structure { name: String; size: int; };
item Symbol[names, types] = structure { name: text -> names; type: *Type -> types; };
item Scope[names, types] = moving structure { symbols: List<Symbol[names, types]>; depth: int; };

item Node[names, types] = moving structure { type: ?*Type -> types; form: Form[names, types]; };
item Form[names, types] = moving union {
    Name: text -> names,
    Add: Pair[names, types],
    Let: Let[names, types],
};
item Pair[names, types] = moving structure { left: Box<Node[names, types]>; right: Box<Node[names, types]>; };
item Let[names, types] = moving structure {
    name: text -> names;
    value: Box<Node[names, types]>;
    body: Box<Node[names, types]>;
};
item TypeError[names] = error { UnknownName: text -> names, Mismatch, OutOfMemory };

item declare[names, types](self: &Scope[names, types], name: text -> names, type: *Type -> types): unit ! OutOfMemory = {
    try self.*.symbols.append(Symbol { name = name, type = type });
};

item lookUp[names, types](self: *Scope[names, types], name: text -> names): *Type -> types ! TypeError[names] = {
    val symbols = self.*.symbols.items();
    var index = symbols.length;
    // From the back, because an inner name hides an outer one.
    while index > 0 {
        index -= 1;
        if symbols[index].name == name { return symbols[index].type; }
    }
    return .UnknownName(name);
};

item check[names, types](node: &Node[names, types], scope: &Scope[names, types]): *Type -> types ! TypeError[names] = {
    val type = match &node.*.form {
        Name(name) => try scope.*.lookUp(name.*),
        Add(pair) => {
            val left = try check(pair.*.left.getMutable(), &scope.*);
            val right = try check(pair.*.right.getMutable(), &scope.*);
            if left.*.name.asText() != right.*.name.asText() { return .Mismatch; }
            left
        }
        Let(let) => {
            val value = try check(let.*.value.getMutable(), &scope.*);
            try scope.*.declare(let.*.name, value);
            scope.*.depth += 1;
            val body = try check(let.*.body.getMutable(), &scope.*);
            scope.*.symbols.removeLast();
            body
        }
    };
    node.*.type = type;
    return type;
};
