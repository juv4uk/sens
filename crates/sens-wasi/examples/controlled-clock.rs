use sens::MonotonicClock;
use sens_wasi::WasiSession;
use std::{error::Error, rc::Rc};

#[derive(Debug)]
struct FixedClock(u128);

impl MonotonicClock for FixedClock {
    fn monotonic_nanoseconds(&self) -> u128 {
        self.0
    }
}

fn main() -> Result<(), Box<dyn Error>> {
    let mut session = WasiSession::new()?;
    session.install_clock(Rc::new(FixedClock(1_000_000)));
    let evaluation = session.evaluate("(монотонний-мс)")?;
    println!("{}", evaluation.value);
    Ok(())
}
