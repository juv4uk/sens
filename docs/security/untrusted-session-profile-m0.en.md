# Minimal untrusted-session profile · M0

**Status:** Additive proposal, pending CI and review.
**Scope:** Host capability policy only. Contract 12.0, the GC contract, and
production value/storage representations remain unchanged.

## API

Use `Environment::untrusted()` for a session that will execute untrusted source.
It denies the following by default:

- all registered host capabilities;
- exact host capabilities;
- process execution;
- filesystem reads and writes;
- TCP connect and listen.

This is a **per-session policy**, not an operating-system sandbox. The embedding
process retains the permissions of its user. Hostile workloads also need OS-level
process isolation and CPU/memory limits.

`Environment::untrusted_tcp(allowed_processes)` remains available. It now builds
on the deny-all profile and grants only the exact process names supplied by the
embedder.

## Resource budgets

Capability denial and resource budgeting are separate steps. Load trusted Core
libraries first, then call:

```rust
environment.activate_untrusted_runtime_limits();
```

The existing limits are:

| Dimension | Limit |
|---|---:|
| Additional `cons` allocations | 100,000 |
| Evaluator dispatches | 500,000 |
| Exact numeric result width | 4,096 bits |
| Retained transcript lines | 256 |

These are implementation constants, not measured upper bounds for RSS, wall time,
or energy. They do not replace OS-level quotas.

## Cost and guarantees

The constructor composes existing allowlist fields. It adds no per-value metadata,
collector work, or checks to trusted sessions. The policy is checked at existing
host-capability boundaries. An empty allowlist means deny-all.

Trusted `Environment::root()` behavior is unchanged. No language syntax, semantic
identity, primitive, Contract 12.0 clause, GC rule, or production value
representation is introduced or modified.

## Tests

- Negative: process, filesystem, TCP, generic and exact host access are denied by default.
- Positive: one explicitly allowed process name is accepted while others remain denied.
- Regression: existing `untrusted_tcp` tests remain in place.

These tests establish configured policy predicates. End-to-end host-operation and
platform OS-sandbox tests remain separate work.

## Unsafe-code boundary

`crates/sens` enables `deny(unsafe_op_in_unsafe_fn)`: unsafe operations inside `unsafe fn` must be wrapped in explicit `unsafe` blocks. This is compile-time only and has no runtime overhead. It neither bans the existing FFI/packed-bit/iterative-Drop blocks nor proves those blocks correct.
