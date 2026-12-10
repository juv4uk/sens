# GPU / Compute

**Дата:** 10 грудня 2026  
**Хост:** WSM — фізична Windows машина  
**SENS клон:** `f8a2f87074d1681aae01ed7abdb80c0050da51ec` (main)

## Драйвер

- **Версія:** `582.78`
- **Дата:** 25.06.2026

## GPU

- **Модель:** NVIDIA GeForce GTX 1050 Ti
- **Обсяг памяті:** 4 GiB (3086 MiB вільно)
- **Compute capability:** cc 6.1
- **SM count:** 6
- **Температура:** 31 °C
- **Використання:** 29 %
- **Power limit:** 90.00 W
- **Power draw:** [N/A]
- **VBIOS:** `86.07.59.00.4c`

## Vulkan

- **Версія:** `1.4.312`
- **Driver:** 582.78
- **Розширення:** `VK_KHR_swapchain` присутній

## CUDA

- **Версія:** 12.6
- **nvcc:** V12.6.20
- **Перевірка:** `CUDA_OK c[3]=106 c[15]=130`, `cc=6.1 smCount=6 globalMemMiB=4095`

## D3D12 / DXGI / D3D11

- **Наявність:** `d3d12.dll`/`dxgi.dll`/`d3d11.dll` присутні (10.0.26100.x)

## OpenCL

- **OpenCL.dll:** 3.0.6.0 є
- **Khronos ICD registry:** MISSING у обих hive (HKLM та HKCU)
- **Висновок:** OpenCL доступний у sensoї, але без міжнародного ICD‑реєстру — `CL_PLATFORMS` порожньо.

## Wrap-up SENS host capabilities

- **Режим:** REPL‑only
- **`--t5m-file` / фізичний `.sens`:** deliberately capability‑free (`unknown Text7 binding … bound: false`)
- **Висновок:** GPU/compute можливості не використовуються у сенс‑REPL на Windows у поточному стані.

---

>*Примітка:* CUDA probe arithmetic expected `c[i]=100+2i` (`c[3]=106`, `c[15]=130`); попередні "помилки" були прямим аріфметичним помилкою у самому профібі.