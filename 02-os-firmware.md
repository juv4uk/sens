# ОС та Firmware

**Дата:** 10 грудня 2026  
**Хост:** WSM — фізична Windows машина  
**SENS клон:** `f8a2f87074d1681aae01ed7abdb80c0050da51ec` (main)

## Windows OS

- **Назва:** Windows 11 Pro
- **Буілд:** `10.0.26300` (build 26300)
- **Архітектура:** x64 (64‑bit)
- **Локаль:** `0422` (Україна)
- **Реєстр `ProductName`:** говорить "Windows 10 Pro", але OS self‑presents як Windows 11 build 26300 — сусідження версійної позначки.

## Elevation‑requiring utilities (unverified)

- **TPM:** `Get‑Tpm` / `Win32_Tpm` → порожньо / Access denied — **NOT_VERIFIED**.
- **Secure Boot:** `Confirm‑SecureBootUEFI` — requires elevation, unverified.
- **WSL / Hyper‑V / Sandbox:** `Get‑WindowsOptionalFeature` — requires elevation, unverified.
- **bcdedit:** потребує elevation, unverified.

## dxdiag

- **dxdiag /t:** вихід 127 / файл не створено — DirectX report недоступно, некритично для W0.

## Мовна полічка

- Locale `0422` (Україна) встановлено.
- Registry та OS presentiria конфліктують щодо версії (10 vs 11), але це є сусідженням, не критичним для інструментового чейна.

---

>*Примітка: всі elevated команди вимагають admin-rights і повертали `NOT_VERIFIED`, доки не будуть запущено з підігн imenником.*