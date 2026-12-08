# SENS safety lab · 2026-12-09

This is a reference-and-falsifier corpus, not a new SENS language contract and not a production runtime change.

## Layers

- `rust/`: tiny positive/negative reference snippets for Rust's compiler-enforced ownership, borrowing, lifetime and thread-transfer rules.
- `crates/sens/tests/safety_cost_baseline.rs`: current SENS Rust-host representation witnesses. They test only behavior exposed by the current crate.
- `benchmarks/safety-reference/`: an isolated Swift 6 actor-isolation microbenchmark. It is not a cross-language SENS performance comparison.

## Reproduction

From the repository root:

```sh
cargo test --locked -p sens --test safety_cost_baseline
python3 research/safety-lab-2026-12-09/run_reference_tests.py --out /tmp/sens-safety-reference.json
python3 benchmarks/safety-reference/run.py --iterations 50000 --runs 11 --out /tmp/sens-swift-safety.json
```

The Rust reference runner also tests whether the current `sens::Environment` and `sens::Value` types satisfy `Send`/ `Sync` when it can find the built `libsens-*.rlib` in `target/debug/deps`. If the library artifact or rustc is absent, it records `NOT_RUN`; it never treats absence as a pass.

## Current expected interpretation

- Rust snippets are reference evidence about Rust, not SENS surface semantics.
- Current-host tests characterize the current Rust implementation and do not ratify new SENS semantics.
- A positive test proves only that the tested path worked. A negative compile case proves only that the selected compiler rejected that specific program.
- Cyclic `Value::Vector` test demonstrates reference-count retention of a strong cycle; it explicitly breaks the cycle after observing it, so the test itself does not leak.
- `Environment::reparent` rejects a parent chain that would create a cycle. That is a separate guarantee from general graph reclamation.
- Host resource `Drop` is not an explicit OS-resource `close` protocol. Do not confuse last-reference destruction with timely or successful closure of an external resource.

## Non-goals

No edits to Contract 12.0, the current GC reachability contract, evaluator, production `Value`, `Environment`, or collector implementation. No new SENS ownership syntax is introduced here.

## Unsafe pointer negative witnesses

The Miri-only fixtures under `miri/` intentionally contain undefined behavior:
- use-after-free through a raw pointer after its Box is dropped;
- double reconstruction/drop of one Box allocation.

**Never run these fixtures as ordinary native Rust binaries.** Use only `cargo miri run`. If Miri is unavailable, the runner records `NOT_RUN`; a compile success or an ordinary process crash is not accepted as evidence.
