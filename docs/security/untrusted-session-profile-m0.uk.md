# Мінімальний профіль недовіреної сесії · M0

**Статус:** additive implementation proposal, pending CI and review.
**Scope:** host capability policy only. Contract 12.0, the GC contract, and production
value/storage representations are unchanged.

## API

Use `Environment::untrusted()` when an embedder creates a session that will execute
untrusted source:

- all registered host capabilities are deny-by-default;
- exact host capabilities are denied;
- process execution is denied;
- filesystem read and write roots are empty;
- TCP connect and listen allowlists are empty.

This is a **per-session policy**, not an operating-system sandbox. It does not reduce
the OS permissions of the embedding process. A hostile workload should additionally
run behind OS-level isolation and limits.

`Environment::untrusted_tcp(allowed_processes)` remains available. It now builds on
the deny-all profile and grants only the exact process names passed by the embedder;
its existing behavior is preserved.

## Resource budgets

Capability denial and resource budgeting are separate steps. Load the trusted Core
bootstrap first, then call:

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

The limits are current implementation constants, not a measured guarantee of maximum
RSS, wall time, or energy. They do not replace OS-level CPU/memory quotas.

## Cost and guarantees

The constructor composes existing allowlist fields. It adds no per-value metadata,
collector work, or checks to ordinary trusted sessions. The configured policy is
consulted at existing host capability boundaries. Empty allowlists mean deny-all;
an explicitly configured nonempty process allowlist grants only matching names.

The trusted `Environment::root()` behavior is unchanged. No language syntax, semantic
identity, primitive, Contract 12.0 clause, GC rule, or production value representation
is introduced or modified.

## Tests

- negative: process, filesystem, TCP and generic/exact host access are denied by default;
- positive: a single explicitly allowed process name is accepted and other names remain denied;
- regression: the existing `untrusted_tcp` tests remain in place.

The tests establish the configured policy predicates. End-to-end host operation tests
and platform OS sandbox tests remain separate work and are not claimed here.
