# SENS safety test corpus

This directory records positive and negative safety scenarios without creating new SENS syntax or modifying language authority.

- `corpus.json` is the machine-readable scenario inventory.
- `benchmark-matrix.json` specifies comparable workloads, profiles, metrics and the evidence protocol.

## Status discipline

`NOT_RUN` means no executable test was run. `NOT_VERIFIED` means the claim is not established by the available evidence. `FUTURE_REQUIREMENT` marks a desired ownership, borrowing, lifetime, concurrency or proof feature for which no SENS source syntax/compiler guarantee is claimed here. A scenario description is not a test result.

## Current implementation versus future language rules

Current Rust API tests must be written against the exact baseline and reported as substrate evidence. A failed Rust `Send` bound, for example, describes the Rust reference API and does not establish a SENS language rule. Likewise, a future borrow-checker rejection must not be represented as an existing compiler diagnostic.

The current arena experiment documents a cycle-to-`Nil` conversion limitation and is not connected to the evaluator. It is listed as a source-observed limitation, not treated as a production GC result.

## Running policy

The audit did not execute tests or benchmarks. It did not trigger GitHub Actions. Use only a local checkout at the recorded baseline or a dedicated reviewed test branch. Do not run the repository's heavy/manual runtime shards without the owner's direct authorization. Preserve raw output, exact commit SHA, compiler/tool versions, host and OS information.

## Required case report

Every execution report must include:

- case ID and exact source/harness revision;
- positive or negative classification;
- exact expected result and observed result;
- phase: compile time, runtime, static proof or instrumentation;
- command, exit code and complete relevant log;
- whether the case tests SENS semantics or only the Rust/host substrate;
- `PASS`, `FAIL`, `BLOCKED`, `NOT_RUN` or `NOT_VERIFIED`, never a guessed result.

No new safety syntax, semantic law, production profile or runtime behavior is ratified by these files.
