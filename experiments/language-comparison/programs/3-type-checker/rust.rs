struct Type { name: String, size: usize }

struct Symbol<'s, 't> { name: &'s str, ty: &'t Type }

struct Scope<'s, 't> { symbols: Vec<Symbol<'s, 't>>, depth: usize }

struct Node<'s, 't> { ty: Option<&'t Type>, form: Form<'s, 't> }

enum Form<'s, 't> {
    Name(&'s str),
    Add(Box<Node<'s, 't>>, Box<Node<'s, 't>>),
    Let { name: &'s str, value: Box<Node<'s, 't>>, body: Box<Node<'s, 't>> },
}

#[derive(Debug)]
enum TypeError<'s> { UnknownName(&'s str), Mismatch }

impl<'s, 't> Scope<'s, 't> {
    fn declare(&mut self, name: &'s str, ty: &'t Type) {
        self.symbols.push(Symbol { name, ty });
    }

    fn look_up(&self, name: &'s str) -> Result<&'t Type, TypeError<'s>> {
        let symbol = self.symbols.iter().rev().find(|symbol| symbol.name == name);
        symbol.map(|symbol| symbol.ty).ok_or(TypeError::UnknownName(name))
    }
}

fn check<'s, 't>(node: &mut Node<'s, 't>, scope: &mut Scope<'s, 't>) -> Result<&'t Type, TypeError<'s>> {
    let ty = match &mut node.form {
        Form::Name(name) => scope.look_up(name)?,
        Form::Add(left, right) => {
            let left = check(left, scope)?;
            let right = check(right, scope)?;
            if left.name != right.name { return Err(TypeError::Mismatch); }
            left
        }
        Form::Let { name, value, body } => {
            let value = check(value, scope)?;
            scope.declare(name, value);
            scope.depth += 1;
            let body = check(body, scope)?;
            scope.symbols.pop();
            body
        }
    };
    node.ty = Some(ty);
    Ok(ty)
}

fn main() {
    let int = Type { name: "int".into(), size: 8 };
    let source = String::from("a b");
    let name = |text| Box::new(Node { ty: None, form: Form::Name(text) });
    let mut scope = Scope { symbols: Vec::new(), depth: 0 };
    scope.declare(&source[0..1], &int);
    let body = Box::new(Node { ty: None, form: Form::Add(name(&source[0..1]), name(&source[2..3])) });
    let mut tree = Node { ty: None, form: Form::Let { name: &source[2..3], value: name(&source[0..1]), body } };
    let ty = check(&mut tree, &mut scope).unwrap();
    let inner = match &tree.form { Form::Let { body, .. } => body.ty.unwrap().size, _ => 0 };
    println!("{} {inner} {} {}", ty.name, scope.depth, tree.ty.unwrap().size);
}
