; Перелік адаптерів GPU — з SENS, через DXGI.
;
; Capability «адаптери-gpu-сирі» (арність 0) викликає
; CreateDXGIFactory1 → EnumAdapters1 → GetDesc1.
;
; Очікуваний вивід (залежить від машини):
;   gpus=1 gpu0=NVIDIA_GeForce_GTX_1050_Ti vendor=0x10de device=0x1c82 vram_mb=4096

(адаптери-gpu-сирі)
