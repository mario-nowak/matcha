item Type = structure { name: text; size: int; };
item Symbol = structure { name: text; type: *Type; };
item Scope = moving structure { symbols: List<Symbol>; depth: int; };

item Node = moving structure { type: ?*Type; form: Form; };
item Form = moving union {
    Name: text,
    Add: Pair,
    Let: Let,
};
item Pair = moving structure { left: Box<Node>; right: Box<Node>; };
item Let = moving structure { name: text; value: Box<Node>; body: Box<Node>; };
item TypeError = error { UnknownName: text, Mismatch, OutOfMemory };

item declare(self: &Scope { Symbol.name -> name[_], Symbol.type -> type.* }, name: text, type: *Type): unit ! OutOfMemory = {
    try self.*.symbols.append(Symbol { name = name, type = type });
};

// The arrow means: wherever the symbols of the scope point.
item lookUp(self: *Scope, name: text): *Type -> self.*.* ! TypeError = {
    for symbol in self.*.symbols.items() {
        if symbol.*.name == name { return symbol.*.type; }
    }
    return .UnknownName(name);
};

// Afterwards, each node of the tree may point to a type that the scope knows, and the scope keeps names from the tree.
item check(node: &Node { Node.type -> scope.*.* }, scope: &Scope { Symbol.name -> node.*.*, Symbol.type -> scope.*.* }): *Type -> scope.*.* ! TypeError = {
    val type = match &node.*.form {
        Name(name) => try scope.*.lookUp(name.*),
        Add(pair) => {
            val left = try check(pair.*.left.getMutable(), &scope.*);
            val right = try check(pair.*.right.getMutable(), &scope.*);
            if left.*.name != right.*.name { return .Mismatch; }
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
