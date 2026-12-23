struct Parser<'t> { tokens: &'t [i32], position: usize }

impl<'t> Parser<'t> {
    fn next(&mut self) -> &'t i32 {
        self.position += 1;
        &self.tokens[self.position]
    }
}

fn main() {
    let source = [1, 2, 3];
    let mut parser = Parser { tokens: &source, position: 0 };
    let first = parser.next();
    let second = parser.next();
    let sum = first + second;
    println!("{sum}");
}
