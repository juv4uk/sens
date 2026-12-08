# SENS safety lab · 2026-12-09

This is a reference-and-falsifier corpus, not a new SENS language contract and not a production runtime change.

## Layers

- `rust/`: tiny positive/negative reference snippets for Rust's compiler-enforced ownership, borrowing, lifetime and thread-transfer rules.
- `crates/sens/tests/safety_cost_baseline.rs`: current SENS Rust-host representation witnesses. They test only behavior exposed by the current crate.
- `benchmarks/safety-reference/`: an isolated Swift 6 actor-isolation microbenchmark. It is not a cross-language SENS performance comparison.

## Reproduction

From the repository root:

```sh
cargo test --locked -p sens --lib --test safety_cost_baseline
python3 research/safety-lab-2026-12-09/run_reference_tests.py --out /tmp/sens-safety-reference.json
SENS_SAFETY_USE_BUILT_RLIB=1 python3 research/safety-lab-2026-12-09/run_reference_tests.py --out /tmp/sens-safety-host-types.json
python3 research/safety-lab-2026-12-09/run_miri_tests.py --out /tmp/sens-miri-reference.json
python3 benchmarks/safety-reference/run.py --iterations 50000 --runs 11 --out /tmp/sens-swift-safety.json
```

The Rust reference runner tests the language examples independently. It will test current `sens::Environment` and `sens::Value` `Send`/`Sync` only when `SENS_SAFETY_USE_BUILT_RLIB=1` is explicitly set after building the current checkout. It will not silently pick up a stale cached `libsens-*.rlib`. If the library artifact or rustc is absent, it records `NOT_RUN`; it never treats absence as a pass.

## Current expected interpretation

- Rust snippets are reference evidence about Rust, not SENS surface semantics.
- Current-host tests characterize the current Rust implementation and do not ratify new SENS semantics.
- A positive test proves only that the tested path worked. A negative compile case proves only that the selected compiler rejected that specific program.
- Current `Value::Vector` is immutable `Rc<Vec<Value>>`; the former `RefCell<Vec<Value>>` self-cycle path is no longer expressible through Vector.
- A different strong cycle remains: recursive `DEFINE` can store a closure in the same `Frame` that the closure captures (`Frame → Closure → Environment → Frame`). The unit test in `environment.rs` is a retention witness and explicitly breaks the cycle after observing it.
- `Environment::reparent` rejects parent-chain cycles. That is distinct from closure capture cycles.
- `Environment::root()` is fail-open for process and TCP allowlists (`None` means allowed); `untrusted_tcp(...)` sets explicit allowlists, with empty lists denying access. Embeddings that execute untrusted programs must choose a restricted profile explicitly.
- Host resource `Drop` is not an explicit OS-resource `close` protocol. Do not confuse last-reference destruction with timely or successful closure of an external resource.

## Non-goals

No edits to Contract 12.0, the current GC reachability contract, evaluator, production `Value`, `Environment`, or collector implementation. No new SENS ownership syntax is introduced here.

## Runtime borrow witness

`rust/refcell-runtime-borrow.rs` demonstrates that `RefCell` permits multiple shared borrows but rejects overlapping mutable borrows at runtime (panic, caught by the program). This is not a compile-time borrow checker and is not a SENS source-language guarantee. `rust/sens-vector-is-immutable.rs` is a compile-fail witness against the current `Rc<Vec<Value>>` host representation.

## Unsafe pointer negative witnesses

The Miri-only fixtures under `miri/` intentionally contain undefined behavior:
- use-after-free through a raw pointer after its Box is dropped;
- double reconstruction/drop of one Box allocation.

**Never run these fixtures as ordinary native Rust binaries.** Use only `cargo miri run`. If Miri is unavailable, the runner records `NOT_RUN`; a compile success or an ordinary process crash is not accepted as evidence.
