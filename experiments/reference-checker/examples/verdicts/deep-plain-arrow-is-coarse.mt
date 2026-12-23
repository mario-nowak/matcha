// Strict: without a field, the arrow covers each text of a node. So `comment` may point into `fresh` too.
item Byte = structure { code: int; };
item Node = moving structure { name: []Byte; comment: []Byte; path: []Byte; next: Next; };
item Next = moving union { End: int, More: &Node };
item rename(node: &Node -> text[_], text: []Byte): unit = {
    node.*.name = text;
    match &node.*.next { End(e) => { } More(m) => { rename(&m.*.*, text); } }
};
var source = List(Byte { code = 1 });
var fresh = List(Byte { code = 2 });
var second = Node { name = items(source), comment = items(source), path = items(source), next = Next.End(0) };
var first = Node { name = items(source), comment = items(source), path = items(source), next = Next.More(&second) };
rename(&first, items(fresh));
val c = first.comment;
append(fresh, Byte { code = 3 });
val v = c[0].code;
