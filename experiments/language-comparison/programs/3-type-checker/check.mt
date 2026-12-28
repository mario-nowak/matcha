explicit frees;
item Byte = structure { code: int; };
item Type = structure { size: int; };
item Symbol[names, types] = structure { name: []Byte -> names; type: *Type -> types; };
item Scope[names, types] = moving structure { symbols: List<Symbol[names, types]>; depth: int; };
item MaybeType[types] = union { NoType: int, SomeType: *Type -> types };
item Node[names, types] = moving structure { type: MaybeType[types]; form: Form[names, types]; };
item Form[names, types] = moving union { Name: []Byte -> names, Add: Pair[names, types], Let: Binding[names, types] };
item Pair[names, types] = moving structure { left: Box<Node[names, types]>; right: Box<Node[names, types]>; };
item Binding[names, types] = moving structure { name: []Byte -> names; value: Box<Node[names, types]>; body: Box<Node[names, types]>; };

item declare[names, types](scope1: &Scope[names, types], name1: []Byte -> names, type1: *Type -> types): unit = { append(scope1.*.symbols, Symbol { name = name1, type = type1 }); };
item lookUp[names, types](scope2: *Scope[names, types], name2: []Byte -> names): *Type -> types ! = {
    for symbol1 in items(scope2.*.symbols) { if ? { return symbol1.*.type; } }
    fail;
    val all1 = items(scope2.*.symbols);
    return all1[0].type;
};
item check[names, types](node1: &Node[names, types], scope3: &Scope[names, types]): *Type -> types ! = {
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
