# SENS Windows Host Audit 2026-12-10

**Звіт про аудіт Windows-хосту для розробки/запуску SENS.**
Клон: `C:\Users\juv4u\Documents\GitHub\sens` — HEAD `f8a2f87074d1681aae01ed7abdb80c0050da51ec`, гілка `main`, чисте робоче дерево.
Мілісник: 10 грудня 2026 року.

---

## Зміст
1. [Апаратна інвентарія](#апаратна-інвентарія)
2. [ОС та Firmware](#ос-та-firmware)
3. [Інструментовій чейн](#інструментівій-чейн)
4. [Білд та тести](#бірд-та-тести)
5. [Мапа можливостей](#мапа-можливостей)
6. [GPU / Compute](#gpu-compute)
7. [Виявлені дефекти](#виявлені-дефекти)
8. [Наступні кроки для #6709](#наступні-кроки-для-6709)

---

## Апаратна інвентарія

- **CPU**: Intel i5-6400, 4C/4T @ 2701 MHz, Skylake (family 6 model 94 stepping 3).
  - AVX2=1, AES/PCLMUL/FMA/F16C/RDRAND/BMI1/BMI2/SMEP/INVPCID=1; AVX512F/BW=0.
  - NX=1, LM=1.
- **RAM**: 16 724 400 KiB (~16 GiB total), вільно 6 643 248 KiB (~6.1 GiB).
  - 2×8 GB DDR4‑2133 (ChannelA‑DIMM0 CT8G4DFS8213.C8FBD1 / ChannelA‑DIMM1 TEAMGROUP‑UD4‑2133).
- **Плата**: Gigabyte H170‑Gaming 3; BIOS AMI `F22e` 09.03.2018; прошивка UEFI; `UEFISecureBootEnabled=0`.
- **GPU**: NVIDIA GeForce GTX 1050 Ti, драйвер `582.78` (дата 25.06.2026), AdapterRAM 4 293 918 720 B (≈4 GiB), Vulkan `1.4.312`, cc 6.1, 6 SM.
  - `d3d12.dll`/`dxgi.dll`/`d3d11.dll` присутні (10.0.26100.x).
  - OpenCL.dll 3.0.6.0 є, але Khronos ICD‑реєстр відсутній у обих hive.
  - CUDA 12.6, nvcc V12.6.20.
- **Диски**:
  - Disk2: KINGSTON SNV2S1000G 1 TB NVMe, GPT‑3, HealthStatus Healthy.
  - Disk1: SAMSUNG HD321KJ 320 GB SATA, Healthy.
  - Disk0: Samsung 850 EVO 120 GB SATA, Healthy.
  - Об'єм C: NTFS, ~998 952 136 704 B (~930.3 GiB), вільно ~913 652 678 656 B (~850.9 GiB).
- **Сетеві адаптери**: Ethernet (Killer E2200, 1 Gbps, Up) і CloudflareWARP (Tunnel, Up, 100 Gbps, IP). MAC/IP не записано.
- **Звучні пристрои**: High Definition Audio Device, NVIDIA High Definition Audio, NVIDIA Virtual Audio Device (Wave Extensible) (WDM).
- **Інші**: VT‑firmware True, HypervisorPresent=False, DEP увімкнено (policy 2), pagefile `C:\pagefile.sys` 2944 MB.

---

## ОС та Firmware

- **Windows 11 Pro** `10.0.26300` build 26300, 64‑bit.
  -locale `0422` (Україна).
  - Registry `ProductName` говорить "Windows 10 Pro", ale OS self‑presents як Windows 11 build 26300.
- **TPM**: `Get‑Tpm`/`Win32_Tpm` → порожньо / Access denied — **NOT_VERIFIED**.
- **Secure Boot**: `Confirm‑SecureBootUEFI` — requires elevation, unverified.
- **WSL / Hyper‑V / Sandbox**: `Get‑WindowsOptionalFeature` — requires elevation, unverified.
- **bcdedit**: потребує elevation, unverified.
- **dxdiag /t**: вихід 127 / файл не створено — DirectX report недоступно, некритично.

---

## Інструментовій чейн

- **Rust**: `rustc 1.99.0 (b940084d7 2026‑09‑28)`, host `x86_64‑pc‑windows‑msvc`, LLVM 23.1.1.
  - `cargo 1.99.0 (5f94df478 2026‑08‑27)`, `clippy 0.1.99`, `rustfmt 1.10.0‑stable`.
  - `.cargo\bin` має бути предвариним для `cargo`/`rustc`; PATH не містить Zig.
- **Zig**: `0.16.0` у `%LOCALAPPDATA%\SENS\zig\zig-x86_64-windows-0.16.0\zig.exe`.
  - Архів `zig-0.16.0.zip` (97 217 739 B) SHA‑256 `68659eb5f1e4eb1437a722f1dd889c5a322c9954607f5edcf337bc3684a75a7e` = пін.
  - `zig.exe` (177 108 480 B) SHA‑256 `086ce9d47ba42f33a514e1a6e04eb1d4a8fa1d75e0868e0213caad447c91e864` = хеш інстальованого exe.
  - Zig **не на PATH**, але `crates\sens-cli\build.rs` розрішує напряму з `%LOCALAPPDATA%`.
- **Git**: `version 2.56.1.windows.2`.
- **Версійник toolchain**: `.zig-version`=0.16.0; `rust-toolchain.toml` channel 1.99.0, profile minimal, components clippy+rustfmt.

---

## Білд та тести (HEAD `f8a2f870`)

Усі команди виконано з `cargo ... --locked` та оточенням `.cargo\bin` у PATH.

1. `cargo check --locked --workspace` → **CHECK_EXIT=0** (`Finished dev … in 2m 26s`).
2. `cargo build --locked -p sens-cli --bin sens` → **BUILD_EXIT=0** (`Finished … in 2m 15s`);
   `target\debug\sens.exe`: 16 583 168 B, SHA‑256 `049a1edecb8277b20ab59569f076f8661a4b63358b8d984cfcdaedab855d9fb6`; CLI друкує `sens 0.42.3`.
3. `cargo test --locked -p sens-host --lib` → **TEST_EXIT=0**, `5 passed; 0 failed` (всі `process_raw::bounded_output_tests::*`).
4. Фізичний `.sens` тест: `sens --t5m-mint examples\ukrainian-greeting.lisp` → 667 B; виконання друкує `Привіт, друже!` / `Перший гість:` / `Олена` / `так` / `()`.
5. Safety test локальна репродукція: `cargo test --locked -p sens --test safety_cost_baseline sens_file_reader_loads_domain_table_and_executes_its_definition` → **exit 101**, panic у `crates/sens/tests/safety_cost_baseline.rs:610:18`: `SENS читати-файл повернув не текст: Pair(...)`.

---

## Мапа можливості (capability map)

Зареєстровано **30 імен можливості** (16 унікальних механізмів з EN/UK‑аліасами). Через REPL реально працюють:
- Файловеведення, читання каталогу, процес, TCP, монотонний годинник.
- UK‑алиаси: `годинник-моно-сирий`, `читати-каталог`, `читати-байти-файла`, `читати-сирий-текст-файла`, тощо.

Список (EN + UK):
- `clock-mono-raw` / `годинник-моно-сирий` — Monotonic nanoseconds.
- `read-dir` / `читати-каталог` — Read directory entries.
- `read-file-bytes` / `читати-байти-файла` — Read raw bytes (дефект: stack overflow ≥97 B, ≥96 entr.).
- `process-run-raw` — Run process.
- `load` — Load average.
- `tcp-connect` / `tcp‑connect` — TCP connect.
- `tcp-listen-raw` / `tcp-listen-raw` — TCP listen.
- `tcp-accept` / `tcp-accept` — TCP accept.
- `tcp-read-raw` / `tcp-read-raw` — TCP read.
- `tcp-write-raw` / `tcp-write-raw` — TCP write.
- `tcp-close` / `tcp-close` — TCP close.
- `native-call-u64-raw` — Native u64 call.
- `read-energy-microjoules` — **енергію не виміряно** (Windows, RAPL unavailable, os error 123).

Корегування: capability probes через `sens.exe --surface=uk` з BOM‑free UTF‑8 stdin; Windows‑шляхи у пробах мають подвоєні зворотні слеші (`"C:\\tmp\\..."`), одній білшиску падає `os error 123`.

---

## GPU / Compute

- **Driver**: `582.78` (25.06.2026).
- **GPU**: GTX 1050 Ti, 4 GiB (3086 MiB вільно), cc 6.1, 31 °C, 29 % util, power limit 90.00 W.
- **Vulkan**: `1.4.312`, driver 582.78, `VK_KHR_swapchain` присутній.
- **CUDA**: 12.6, cc 6.1, 6 SM, `CUDA_OK c[3]=106 c[15]=130`, `globalMemMiB=4095`.
- **D3D12/DXGI/D3D11**: присутні (10.0.26100.x).
- **OpenCL.dll**: 3.0.6.0 є, але Khronos ICD registry MISSING у обих hive.
- **Висновок**: SENS host capabilities REPL‑only; `--t5m-file`/фізичний `.sens` deliberately capability‑free (`unknown Text7 binding … bound: false`).

---

## Виявлені дефекти (для #6594)

1. `read-file-bytes`: 95 B → OK, 97 B → **stack overflow** (`0xC0000FD`, exit `-1073741571`).
   - Причина: рекурсія матеріалізації/drop, не heap/cons‑бюджет.
   - Потрібен **bound до** побудови списку (streaming without list).
2. `read-dir`: 95 записів → OK, 96 записів → **stack overflow** (exit `-1073741571`).
   - Дефект такий самий ~96‑елементний стек‑к León, як і `read-file-bytes`.

**Локальне відтворення:** `safety_cost_baseline.rs:610` panic `SENS читати-файл повернув не текст: Pair(...)`.

---

## Наступні кроки для #6709 (W0)

1. Зафіксировані 8 Ukrainian звітів у repo.
2. Звернення до веб-агентів — коментар у issue #6709 (опубліковано ✅).
3. Зрештою — розглянути `read-file-bytes` / `read-dir` bounds fixing (stack ceiling ~96).
4. CI RED на точному SHA: «Rust/Zig механізми та SENS REPL» (Safety baseline) і «Contract 13» (witness slice) — локальне відтворення підтверджене, але корінне питання не вирішено без зміни архітектури сесії поліси.
5. TPM / Secure Boot / WSL elevated — `NOT_VERIFIED` (потрібен elevation).
6. Energy: `read_energy_microjoules` Linux‑rAPL‑only → `енергію не виміряно` на Windows.
7. USB Ventoy stick (Disk3/D:/E:) — тепер відсутнє; раніше показував `CM_PROB_PHANTOM`.
8. GitHub‑звіт: `sens.exe` версія `0.42.3`, фізичний `.sens` живий, Zig pin і corshain доказовані.

*Цей звіт створено відповідно до W0 scope issue #6709, bez зовнішніх змін у джерелах, лише чити аудит та фіктивні результати.*