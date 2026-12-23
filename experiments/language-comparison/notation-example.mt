item Symbol[names, types] = structure {
    name: text -> names;
    type: *Type -> types;
};
item Scope[names, types] = moving structure {
    symbols: List<Symbol[names, types]>;
    depth: int;
};

item declare[names, types](scope: &Scope[names, types], name: text -> names, type: *Type -> types): unit ! OutOfMemory

item countOf(stock: &Stock): &int -> stock.*.count
