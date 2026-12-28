// Strict: the signature uses one name for each text of a node. So `comment` may point into `fresh` too.
item Byte = structure { code: int; };
item Node[name, comment, path, more] = moving structure { name: []Byte -> name; comment: []Byte -> comment; path: []Byte -> path; next: Next[name, comment, path, more]; };
item Next[name, comment, path, more] = moving union { End: int, More: &Node[name, comment, path, more] -> more };
item rename[name, more](node: &Node[name, name, name, more], text: []Byte -> name): unit = {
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
