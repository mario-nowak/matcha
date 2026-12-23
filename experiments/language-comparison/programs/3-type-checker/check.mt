explicit frees;
item Byte = structure { code: int; };
item Type = structure { size: int; };
item Symbol = structure { name: []Byte; type: *Type; };
item Scope = moving structure { symbols: List<Symbol>; depth: int; };
item MaybeType = union { NoType: int, SomeType: *Type };
item Node = moving structure { type: MaybeType; form: Form; };
item Form = moving union { Name: []Byte, Add: Pair, Let: Binding };
item Pair = moving structure { left: Box<Node>; right: Box<Node>; };
item Binding = moving structure { name: []Byte; value: Box<Node>; body: Box<Node>; };

item declare(scope1: &Scope -> name1[_], type1.*, name1: []Byte, type1: *Type): unit = { append(scope1.*.symbols, Symbol { name = name1, type = type1 }); };
item lookUp(scope2: *Scope, name2: []Byte): *Type -> scope2.*.* ! = {
    for symbol1 in items(scope2.*.symbols) { if ? { return symbol1.*.type; } }
    fail;
    val all1 = items(scope2.*.symbols);
    return all1[0].type;
};
item check(node1: &Node -> scope3.*.*, node1.*.*, scope3: &Scope -> node1.*.*, scope3.*.*): *Type -> scope3.*.*, node1.*.* ! = {
    match &node1.*.form {
        Name(name3) => { val type2 = try lookUp(*scope3.*, name3.*); node1.*.type = MaybeType.SomeType(type2); return type2; }
        Add(pair1) => {
            val left1 = try check(&pair1.*.left.*, &scope3.*);
            val right1 = try check(&pair1.*.right.*, &scope3.*);
            if ? { fail; }
            node1.*.type = MaybeType.SomeType(left1);
            return left1;
        }
        Let(let1) => {
            val value1 = try check(&let1.*.value.*, &scope3.*);
            declare(&scope3.*, let1.*.name, value1);
            scope3.*.depth = scope3.*.depth + 1;
            val body1 = try check(&let1.*.body.*, &scope3.*);
            node1.*.type = MaybeType.SomeType(body1);
            return body1;
        }
    }
    fail;
    val all2 = items(scope3.*.symbols);
    return all2[0].type;
};
