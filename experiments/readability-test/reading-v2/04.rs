struct Point { x: i32, y: i32 }
struct Cursor<'a> { focus: &'a mut Point, hint: &'a Point }

fn main() {
    let first = Point { x: 1, y: 2 };
    let second = Point { x: 4, y: 1 };
    let mut third = Point { x: 0, y: 7 };
    let mut note = Point { x: 2, y: 2 };
    let mut guide = &first;
    let mut steps = 0;
    while steps < 4 {
        if steps % 2 == 0 {
            guide = &second;
        } else {
            guide = &note;
        }
        steps += 1;
    }
    let cursor = Cursor { focus: &mut third, hint: guide }; // MARK: cursor.hint
    while cursor.focus.x < 10 {
        cursor.focus.x += cursor.hint.x;
        cursor.focus.y += steps;
    }
    let ahead = cursor.hint.y + cursor.focus.y;
    third.x = ahead;
    note.y = third.x;
    println!("{}", note.y + second.x);
}
