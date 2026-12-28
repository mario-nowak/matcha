pub struct Pair {
    pub first: Box<Tracked>,
    pub second: Box<Tracked>,
}

#[derive(Debug)]
pub struct StepFailed;

fn check(step: u32, fail_at: u32) -> Result<(), StepFailed> {
    if step == fail_at { Err(StepFailed) } else { Ok(()) }
}

pub fn make_pair(fail_at: u32) -> Result<Pair, StepFailed> {
    let first = Box::new(Tracked::new(1));
    check(1, fail_at)?;
    let second = Box::new(Tracked::new(2));
    check(2, fail_at)?;
    Ok(Pair { first, second })
}

fn main() {
    match make_pair(0) {
        Ok(pair) => {
            let sum = pair.first.value() + pair.second.value();
            println!("{sum}");
        }
        Err(StepFailed) => println!("failed"),
    }
}
