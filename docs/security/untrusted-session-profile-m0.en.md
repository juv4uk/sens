# Minimal untrusted-session profile · M0

**Status:** Additive API and regression tests; CI/review pending.
**Scope:** Contract 12.0, language semantics, the GC contract, and Value representation remain unchanged.

## Closed profile

Use `Environment::untrusted()` for untrusted input. By default it denies:

- external process execution;
- filesystem reads and writes;
- TCP connect and listen;\n- the monotonic clock;
- registered host capabilities;
- exact host capabilities.

An empty allowlist means deny all. Access is opened only through explicit allowlist builders. A clock can be granted separately through `with_monotonic_clock()`. `Environment::root()` keeps its existing trusted behavior. `Environment::untrusted_tcp(allowed_processes)` remains a separate compatibility profile with an exact process allowlist, but without filesystem/network rights or an inherited monotonic clock.

This is a **per-session capability policy, not an OS sandbox**. The embedding process retains its user's permissions; hostile code also requires OS isolation.

## Resource budgets

The profile constructor does not activate budgets automatically. The host first loads trusted Core libraries, then calls `environment.activate_untrusted_runtime_limits()`. Client budgets therefore do not charge trusted bootstrap work.

Current runtime limits: 100,000 additional cons cells, 500,000 evaluator dispatches, 4,096 bits for exact numbers, 256 transcript lines, and 4 MiB of transcript data. These are implementation limits, not guarantees for RSS, wall time, or energy; they do not replace OS quotas.

## Verification

Unit tests prove denied raw/evaluated handlers are not invoked before arity checks or argument evaluation. Additional tests prove that an explicit process allowlist does not implicitly grant filesystem or network access.
