use bumpalo::Bump;

struct Expression<'r, 's> { form: Form<'r, 's>, line: usize }

enum Form<'r, 's> {
    Number(i64),
    Name(&'s str),
    Add { left: &'r Expression<'r, 's>, right: &'r Expression<'r, 's> },
    Call { callee: &'s str, argument: &'r Expression<'r, 's> },
}

#[derive(Debug)]
enum SyntaxError { Unexpected(usize) }

struct Parser<'s> { source: &'s str, position: usize, line: usize }

impl<'s> Parser<'s> {
    fn peek(&self) -> u8 {
        *self.source.as_bytes().get(self.position).unwrap_or(&0)
    }

    fn skip(&mut self) {
        self.position += 1;
    }

    fn take_while(&mut self, is_part: fn(&u8) -> bool) -> &'s str {
        let start = self.position;
        while is_part(&self.peek()) { self.skip(); }
        &self.source[start..self.position]
    }

    fn take_name(&mut self) -> Result<&'s str, SyntaxError> {
        match self.take_while(u8::is_ascii_alphabetic) {
            "" => Err(SyntaxError::Unexpected(self.position)),
            name => Ok(name),
        }
    }
}

fn parse_atom<'r, 's>(parser: &mut Parser<'s>, arena: &'r Bump) -> Result<&'r Expression<'r, 's>, SyntaxError> {
    let line = parser.line;
    if parser.peek().is_ascii_digit() {
        let number = parser.take_while(u8::is_ascii_digit).parse().unwrap();
        return Ok(arena.alloc(Expression { form: Form::Number(number), line }));
    }
    let name = parser.take_name()?;
    if parser.peek() != b'(' {
        return Ok(arena.alloc(Expression { form: Form::Name(name), line }));
    }
    parser.skip();
    let argument = parse_sum(parser, arena)?;
    parser.skip();
    Ok(arena.alloc(Expression { form: Form::Call { callee: name, argument }, line }))
}

fn parse_sum<'r, 's>(parser: &mut Parser<'s>, arena: &'r Bump) -> Result<&'r Expression<'r, 's>, SyntaxError> {
    let mut sum = parse_atom(parser, arena)?;
    while parser.peek() == b'+' {
        parser.skip();
        let right = parse_atom(parser, arena)?;
        sum = arena.alloc(Expression { form: Form::Add { left: sum, right }, line: parser.line });
    }
    Ok(sum)
}

// Adds up two numbers. All other nodes stay as they are, so the result can be an old node or a new one.
fn simplify<'r, 's>(expression: &'r Expression<'r, 's>, arena: &'r Bump) -> &'r Expression<'r, 's> {
    match &expression.form {
        Form::Add { left, right } => {
            let (left, right) = (simplify(left, arena), simplify(right, arena));
            let form = match (&left.form, &right.form) {
                (Form::Number(a), Form::Number(b)) => Form::Number(a + b),
                _ => Form::Add { left, right },
            };
            arena.alloc(Expression { form, line: expression.line })
        }
        _ => expression,
    }
}

fn count_names(expression: &Expression) -> usize {
    match &expression.form {
        Form::Number(_) => 0,
        Form::Name(_) => 1,
        Form::Add { left, right } => count_names(left) + count_names(right),
        Form::Call { argument, .. } => count_names(argument),
    }
}

fn main() {
    let source = String::from("a+f(1+2+b)+3");
    let arena = Bump::new();
    let mut parser = Parser { source: &source, position: 0, line: 1 };
    let tree = parse_sum(&mut parser, &arena).unwrap();
    let simple = simplify(tree, &arena);
    let callee = match &tree.form { Form::Add { left, .. } => match &left.form { Form::Add { right, .. } => match &right.form { Form::Call { callee, .. } => *callee, _ => "" }, _ => "" }, _ => "" };
    println!("{} {} {} {callee}", count_names(tree), count_names(simple), simple.line);
}
