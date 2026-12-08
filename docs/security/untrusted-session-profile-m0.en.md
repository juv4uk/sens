# Minimal untrusted-session profile · M0

**Status:** Implemented on a review branch; pending CI and review.

Use `Environment::untrusted()` for untrusted source. By default it denies registered and exact host capabilities, process execution, filesystem reads and writes, TCP connections, and TCP listening.

This is a per-session policy, not an OS sandbox: the embedding process retains its user permissions. Hostile code also needs OS isolation and CPU/RAM limits.

`Environment::untrusted_tcp(allowed_processes)` remains as a compatibility profile with an exact process allowlist. Resource budgets are activated separately, only after trusted bootstrap has completed:

    environment.activate_untrusted_runtime_limits();

Implementation budgets are +100,000 cons allocations, 500,000 evaluator dispatches, 4,096 bits for exact numbers, 256 transcript lines, and 4 MiB of transcript data. These are not measured upper bounds for RSS, wall time, or energy; they do not replace OS-level quotas.

`process-run-raw` charges stdout, stderr, and the outer process-result list through `Environment::cons_list`. This closes SENS cons-cell accounting during conversion. `std::process::Output` still buffers raw child output in host memory before conversion; this patch does not impose an OS-level RSS or process wall-time quota.

Both `crates/sens` and `crates/sens-host` enable `deny(unsafe_op_in_unsafe_fn)`: unsafe operations inside an `unsafe fn` must be enclosed in an explicit `unsafe { ... }` block. This is a compile-time lint with no runtime overhead; it does not prove existing unsafe blocks are correct.

`Environment::root()` remains unchanged. Contract 12.0, the GC contract, and production Value representation are unchanged.
