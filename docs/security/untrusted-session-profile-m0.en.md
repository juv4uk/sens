# Minimal untrusted-session profile · M0

**Status:** Additive implementation proposal; pending CI and review.
**Scope:** Host capability policy. Contract 12.0, the GC contract, and production value representation remain unchanged.

## API

Use `Environment::untrusted()` for untrusted source. By default it denies registered and exact host capabilities, process execution, filesystem reads and writes, TCP connections, and TCP listening.

This is a per-session policy, not an OS sandbox: the embedding process retains its user permissions. Hostile code also needs OS isolation and CPU/RAM limits.

`Environment::untrusted_tcp(allowed_processes)` remains available. It allows only the exact process names supplied in the allowlist; filesystem and TCP capabilities remain closed.

## Resource limits

After loading trusted Core libraries, separately call:

    environment.activate_untrusted_runtime_limits();

Existing implementation bounds are +100,000 cons allocations, 500,000 evaluator dispatches, 4,096 bits for exact numbers, and 256 retained transcript lines. These are implementation constants, not measured upper bounds for RSS, wall time, or energy; they do not replace OS-level quotas.

## Cost

The constructor composes existing allowlist fields. It adds no per-Value metadata, GC work, or checks to trusted sessions. The policy check runs at the existing host-capability dispatch boundary.

Both `crates/sens` and `crates/sens-host` enable `deny(unsafe_op_in_unsafe_fn)`: unsafe operations inside an `unsafe fn` must be enclosed in an explicit `unsafe { ... }` block. This is a compile-time lint with no runtime overhead; it does not prove that existing unsafe blocks are correct.

`Environment::root()` remains unchanged. No new language constructs, semantic identities, or changes to Contract 12.0/GC are introduced.
