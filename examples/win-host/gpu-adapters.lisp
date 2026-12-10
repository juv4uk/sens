; Перелік адаптерів GPU — з SENS, через DXGI.
;
; Capability «відеоадаптери-сирі» (арність 0) викликає
; CreateDXGIFactory1 → EnumAdapters1 → GetDesc1.
;
; ВАЖЛИВО: ім'я мусить бути ПОВНІСТЮ кириличним. «адаптери-gpu-сирі»
; не працює — проєкція D7 «Uk» не має латинських гліфів (перевірено
; прогоном 48669046344: «Uk has no current D7 v2 glyph at byte 17»).
;
; Очікуваний вивід (залежить від машини):
;   gpus=1 gpu0=Microsoft_Basic_Render_Driver vendor=0x1414 device=0x008c vram_mb=0

(відеоадаптери-сирі)
