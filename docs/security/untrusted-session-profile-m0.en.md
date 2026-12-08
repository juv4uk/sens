# Minimal untrusted-session profile · M0

**Status:** Additive implementation; full CI and review pending.
**Scope:** Per-session host capability policy and compile-time control of unsafe
operations. Contract 12.0, language semantics, the GC contract, and Value
representation remain unchanged.

## Closed profile

Use Environment::untrusted() for untrusted source. By default it denies all
registered and exact host capabilities, process execution, filesystem reads and
writes, and TCP connect/listen. Grant access only through explicit allowlist
builders; an empty allowlist means deny all.

Environment::root() retains its existing trusted behavior.
Environment::untrusted_tcp(allowed_processes) remains as a compatibility
profile with an exact process allowlist, but grants no filesystem or network rights.

This is a per-session capability policy, NOT an OS sandbox: the embedding
process retains its user's permissions. Hostile code also needs OS isolation.

## Resource budgets

After trusted Core bootstrap completes, the host separately calls
environment.activate_untrusted_runtime_limits(). The profile constructor does
not activate budgets prematurely.

Current implementation constants: +100,000 cons allocations, 500,000 evaluator
dispatches, 4,096 bits for exact numbers, 256 transcript lines, and 4 MiB of
transcript data. These are not measured bounds for RSS, wall time, or energy,
and do not replace OS-level quotas.

## Rust compile-time protection

crates/sens and crates/sens-host enable
deny(unsafe_op_in_unsafe_fn): every unsafe operation inside an unsafe
function must appear in an explicit unsafe block. This compile-time lint has no
runtime overhead. It does not prove existing unsafe blocks sound and does not
replace Miri.

## Verification

Unit tests prove denied raw/evaluated host handlers are not called before arity
validation or argument evaluation. Integration tests cover deny-by-default host
boundaries, exact process allowlists, untrusted_tcp, and session resource limits.
