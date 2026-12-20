struct Point { x: i32, y: i32 }
struct Segment { from: Point, to: Point }

fn clip<'a>(segment: &'a Segment, window: &Segment) -> &'a Point {
    if segment.to.x <= window.to.x {
        return &segment.to;
    }
    &segment.from
}

fn widen(area: &mut Segment, step: &Point) {
    area.to.x += step.x;
    area.to.y += step.y;
}

fn main() {
    let mut road = Segment { from: Point { x: 0, y: 0 }, to: Point { x: 4, y: 4 } };
    let mut rail = Segment { from: Point { x: 1, y: 5 }, to: Point { x: 8, y: 5 } };
    let mut frame = Segment { from: Point { x: 0, y: 0 }, to: Point { x: 2, y: 2 } };
    let mut focus = clip(&road, &frame);
    let mut rounds = 0;
    while rounds < 3 {
        widen(&mut frame, focus);
        if rounds % 2 == 0 {
            focus = clip(&rail, &frame);
        } else {
            focus = clip(&road, &frame);
        }
        rounds += 1;
    }
    let seen = focus.x + focus.y; // MARK: focus
    road.to.x = seen;
    focus = clip(&rail, &road);
    widen(&mut frame, focus);
    road.from.y = focus.y + rounds;
    widen(&mut road, &frame.to);
    rail.from.x = road.to.x;
}
