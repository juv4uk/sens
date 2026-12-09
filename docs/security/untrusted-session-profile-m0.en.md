# Minimal untrusted-session profile · M0

**Status:** additive implementation on a review branch.
**Scope:** Does not change Contract 12.0, language semantics, the GC contract, or production value layout.

## Closed profile

Use `Environment::untrusted()` for untrusted source. By default it denies process execution, filesystem reads and writes, TCP connect/listen, registered host capabilities, and exact host capabilities.

Permissions are granted only through explicit allowlist builders. An empty allowlist means deny all. `Environment::root()` retains its existing trusted behavior.

`Environment::untrusted_tcp(allowed_processes)` remains as a compatibility profile: it allows only the exact process names supplied by the host and grants no filesystem or TCP rights or inherited monotonic clock.

This is a per-session policy, not an OS sandbox: the embedding process retains its user's permissions. Hostile code also needs OS isolation and system CPU/RAM limits.

## Resource budgets

The `untrusted()` constructor intentionally does not activate budgets automatically. After trusted Core libraries have loaded, the host separately calls:

    environment.activate_untrusted_runtime_limits();

Current implementation constants are +100,000 cons cells, 500,000 evaluator dispatches, 4,096 bits for exact numbers, 256 transcript lines, and 4 MiB of transcript data. These are not measured RSS, wall-time, or energy bounds and do not replace OS quotas.

## Verification

Unit tests ensure denied raw/evaluated handlers are not invoked before arity validation or argument evaluation. Integration tests cover host deny-by-default, explicit process allowlists, the `untrusted_tcp` compatibility profile, and unchanged trusted `root()` behavior.
