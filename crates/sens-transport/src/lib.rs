//! Shared, host-neutral access to the canonical Zig physical transport ABI.
//!
//! SENS owns all semantics and execution admission. This crate only exposes
//! the existing Zig transport functions and exact-width physical word records.
//! It deliberately has no dependency on sens-cli, sens-host, the LSP, or UI
//! crates so embedders can depend on the physical transport without importing
//! the CLI's host stack.

#[cfg(feature = "zig-transport")]
pub mod zig_transport;
