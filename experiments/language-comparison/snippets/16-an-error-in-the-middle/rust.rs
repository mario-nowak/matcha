struct LoadError;

fn load() -> Result<i32, LoadError> {
    Ok(7)
}

fn make() -> Result<Box<i32>, LoadError> {
    let mut boxed = Box::new(1);
    *boxed = load()?;
    Ok(boxed)
}

fn main() {
    println!("{}", make().unwrap_or(Box::new(0)));
}
