enum Json<'t> {
    Number(i64),
    Text(&'t str),
    List(Vec<Json<'t>>),
    Object(Vec<Member<'t>>),
}

struct Member<'t> { key: &'t str, value: Json<'t> }

#[derive(Debug)]
enum JsonError { Unexpected(usize) }

struct Parser<'t> { input: &'t str, position: usize }

impl<'t> Parser<'t> {
    fn peek(&self) -> u8 {
        *self.input.as_bytes().get(self.position).unwrap_or(&0)
    }

    fn skip(&mut self) {
        self.position += 1;
    }

    fn skip_whitespace(&mut self) {
        while self.peek() == b' ' { self.skip(); }
    }

    fn expect(&mut self, character: u8) -> Result<(), JsonError> {
        if self.peek() != character { return Err(JsonError::Unexpected(self.position)); }
        self.skip();
        Ok(())
    }

    fn parse_text(&mut self) -> Result<&'t str, JsonError> {
        self.expect(b'"')?;
        let start = self.position;
        while self.peek() != b'"' {
            if self.peek() == 0 { return Err(JsonError::Unexpected(start)); }
            self.skip();
        }
        let end = self.position;
        self.skip();
        Ok(&self.input[start..end])
    }

    fn parse_number(&mut self) -> Result<Json<'t>, JsonError> {
        let start = self.position;
        let mut number = 0;
        while self.peek().is_ascii_digit() {
            number = number * 10 + (self.peek() - b'0') as i64;
            self.skip();
        }
        if self.position == start { return Err(JsonError::Unexpected(start)); }
        Ok(Json::Number(number))
    }

    fn parse_list(&mut self) -> Result<Json<'t>, JsonError> {
        self.expect(b'[')?;
        let mut values = Vec::new();
        while self.peek() != b']' {
            values.push(self.parse_value()?);
            self.skip_whitespace();
            if self.peek() == b',' { self.skip(); }
        }
        self.skip();
        Ok(Json::List(values))
    }

    fn parse_object(&mut self) -> Result<Json<'t>, JsonError> {
        self.expect(b'{')?;
        let mut members = Vec::new();
        self.skip_whitespace();
        while self.peek() != b'}' {
            let key = self.parse_text()?;
            self.skip_whitespace();
            self.expect(b':')?;
            let value = self.parse_value()?;
            members.push(Member { key, value });
            self.skip_whitespace();
            if self.peek() == b',' { self.skip(); self.skip_whitespace(); }
        }
        self.skip();
        Ok(Json::Object(members))
    }

    fn parse_value(&mut self) -> Result<Json<'t>, JsonError> {
        self.skip_whitespace();
        match self.peek() {
            b'{' => self.parse_object(),
            b'[' => self.parse_list(),
            b'"' => Ok(Json::Text(self.parse_text()?)),
            _ => self.parse_number(),
        }
    }
}

fn find<'j, 't>(json: &'j Json<'t>, name: &str) -> Option<&'j Json<'t>> {
    match json {
        Json::Object(members) => members.iter().find(|member| member.key == name).map(|member| &member.value),
        _ => None,
    }
}

// The text lives as long as the input, not as long as the tree.
fn get_text<'t>(json: &Json<'t>) -> Option<&'t str> {
    match json {
        Json::Text(content) => Some(content),
        _ => None,
    }
}

fn read_title(input: &str) -> Result<Option<&str>, JsonError> {
    let mut parser = Parser { input, position: 0 };
    let json = parser.parse_value()?;
    Ok(find(&json, "title").and_then(get_text))
}

fn main() {
    let input = String::from(r#"{"id": 7, "tags": ["a", "b"], "title": "Milk"}"#);
    println!("{:?} {:?}", read_title(&input), read_title("[1, ").is_err());
}
