explicit frees;
item Node = structure { left: *int; right: *int; };
item Tree = structure { value: int; left: *Node; right: *Node; };
item buildTree(arena: *Arena): &Tree -> new arena.* = {
    val one = create(arena.*, 1);
    val two = create(arena.*, 2);
    val three = create(arena.*, 3);
    val four = create(arena.*, 4);
    val lower = create(arena.*, Node { left = one, right = two });
    val upper = create(arena.*, Node { left = three, right = four });
    return createMutable(arena.*, Tree { value = 0, left = lower, right = upper });
};
item sumTree(tree: *Tree): int = {
    val leaves = tree.*.left.*.left.* + tree.*.left.*.right.* + tree.*.right.*.left.* + tree.*.right.*.right.*;
    return tree.*.value + leaves;
};
val pool = Arena();
val handle = *pool;
val first = buildTree(handle);
val second = buildTree(handle);
first.*.value = 5;
val sum = sumTree(*first.*) + sumTree(*second.*);
free(pool);
