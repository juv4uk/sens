# Інструментовій чейн

**Дата:** 10 грудня 2026  
**Хост:** WSM — фізична Windows машина  
**SENS клон:** `f8a2f87074d1681aae01ed7abdb80c0050da51ec` (main)

## Rust

- **Rustup:** `1.99.0-x86_64-pc-windows-msvc` (активний, default)
- **rustc:** `1.99.0 (b940084d7 2026‑09‑28)`, host `x86_64‑pc‑windows‑msvc`, LLVM 23.1.1
- **cargo:** `1.99.0 (5f94df478 2026‑08‑27)`
- **clippy:** `0.1.99 (b940084d7e 2026‑09‑28)`
- **rustfmt:** `1.10.0‑stable (b940084d7e 2026‑09‑28)`

## PATH та resolutions

- **`.cargo\bin`** має бути предвариним для `cargo`/`rustc` у PowerShell.
- **Zig** не на PATH, але `crates\sens-cli\build.rs` розрішує напряму з `%LOCALAPPDATA%\SENS\zig\zig-x86_64-windows-0.16.0\zig.exe` (або з `ZIG` env‑перемінної).

## Zig

- **Версія:** `0.16.0`
- **Архів:** `zig-0.16.0.zip` (97 217 739 B)
  - SHA‑256: `68659eb5f1e4eb1437a722f1dd889c5a322c9954607f5edcf337bc3684a75a7e` — збігається з піном `.github/actions/install-zig/action.yml`.
- **Installed exe:** `zig.exe` (177 108 480 B)
  - SHA‑256: `086ce9d47ba42f33a514e1a6e04eb1d4a8fa1d75e0868e0213caad447c91e864` — дорівнює хешу члена архіву `zig-x86_64-windows-0.16.0/zig.exe`.
- **Шлях:** `%LOCALAPPDATA%\SENS\zig\zig-x86_64-windows-0.16.0\zig.exe`
  - (наприклад, `C:\Users\juv4u\AppData\Local\SENS\zig\zig-x86_64-windows-0.16.0\zig.exe`)

## Git

- **Версія:** `2.56.1.windows.2`

## Версійник toolchain

- **`.zig-version`:** `0.16.0`
- **`rust-toolchain.toml`:** channel `1.99.0`, profile `minimal`, components `clippy+rustfmt`

---

>*Примітка: Zig archive SHA‑256 та installed‑exe provenance повністю дотримуються піна. Zig не на PATH, але build.rs розрішує його з локального AppData.*