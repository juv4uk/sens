# Апаратна інвентарія

**Дата:** 10 грудня 2026  
**Хост:** WSM (Windows Specification Machine) — фізична машина  
**SENS клон:** `f8a2f87074d1681aae01ed7abdb80c0050da51ec` (main)

## CPU

- **Модель:** Intel i5-6400
- **Архітектура:** Skylake (family 6, model 94, stepping 3)
- **Ядра/Потоки:** 4C/4T
- **Частота:** 2701 MHz
- **Cache:** L2 1024 KB, L3 6144 KB
- **Набори інструкцій:**
  - AVX2=1, AES/PCLMUL/FMA/F16C/RDRAND/BMI1/BMI2/SMEP/INVPCID=1
  - AVX512F/BW=0
  - NX=1, LM=1

## RAM

- **Загальнаємність:** 16 724 400 KiB (~16 GiB)
- **Вільно:** 6 643 248 KiB (~6.1 GiB)
- **Конфігурація:** 2×8 GB DDR4‑2133
  - ChannelA‑DIMM0: CT8G4DFS8213.C8FBD1
  - ChannelA‑DIMM1: TEAMGROUP‑UD4‑2133

## Плата та BIOS

- **Плата:** Gigabyte H170‑Gaming 3
- **BIOS:** AMI `F22e` (датa: 09.03.2018)
- **Прошивка:** UEFI
- **Secure Boot:** `UEFISecureBootEnabled=0` (реєстр)
- **VT-x:** True (у прошивці)
- **Hypervisor:** Present=False
- **VBS:** 0 (вимкнено)
- **DEP:** True (policy 2)

## GPU

- **Виділоч:** NVIDIA GeForce GTX 1050 Ti
- **Драйвер:** `582.78` (дата 25.06.2026)
- **AdapterRAM:** 4 293 918 720 B (≈4 GiB)
- **Рішення:** cc 6.1, 6 SM
- **Температура:** ~31 °C
- **Використання:** 29 %
- **Power limit:** 90.00 W
- **Power draw:** [N/A]

## Vulkan / CUDA / D3D

- **Vulkan:** `1.4.312`, driver 582.78, `VK_KHR_swapchain` присутній
- **CUDA:** 12.6, cc 6.1, 6 SM, `globalMemMiB=4095`
- **D3D12/DXGI/D3D11:** присутні (10.0.26100.x)
- **OpenCL.dll:** 3.0.6.0 є, ale Khronos ICD registry MISSING у обох hive

## Диски

- **Disk2:** KINGSTON SNV2S1000G 1 TB NVMe, GPT‑3, Healthy
- **Disk1:** SAMSUNG HD321KJ 320 GB SATA, Healthy
- **Disk0:** Samsung 850 EVO 120 GB SATA, Healthy
- **Об'єм C:** NTFS, ~998 952 136 704 B (~930.3 GiB), вільно ~913 652 678 656 B (~850.9 GiB)

## Сеть

- **Ethernet:** Killer E2200, 1 Gbps, Up, 802.3
- **CloudflareWARP:** Tunnel, Up, 100 Gbps, IP
- **MAC/IP:** не записано (захищено відповідно до політики)

## Інші пристрои

- **Звукові:** High Definition Audio Device, NVIDIA High Definition Audio, NVIDIA Virtual Audio Device (Wave Extensible) (WDM)
- **Батерея:** відсутня
- **VT‑firmware:** True

---

>*Примітка: TPM, Secure Boot через elevation, WSL/Hyper‑V/Sandbox — NOT_VERIFIED (потрібен elevation).*