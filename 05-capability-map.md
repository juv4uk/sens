# Мапа можливості (capability map)

**Дата:** 10 грудня 2026  
**Хост:** WSM — фізична Windows машина  
**SENS клон:** `f8a2f87074d1681aae01ed7abdb80c0050da51ec` (main)

## Зареєстровано 30 імен можливості

Серце schmal — 16 унікальних механізмів з EN/UK‑аліасами. Через REPL (`sens.exe --surface=uk`) реально працюють:
- Файловеведення, читання каталогу, процес, TCP, монотонний годинник.
- UK‑алиаси: `годинник-моно-сирий`, `читати-каталог`, `читати-байти-файла`, `читати-сирий-текст-файла`, тощо.

### Повний список (EN + UK)

| EN | UK | Опис |
|----|-----|------|
| `clock-mono-raw` | `годинник-моно-сирий` | Monotonic nanoseconds |
| `read-dir` | `читати-каталог` | Read directory entries |
| `read-file-bytes` | `читати-байти-файла` | Read raw bytes *(дефект: stack overflow ≥97 B, ≥96 entr.)* |
| `process-run-raw` | — | Run process |
| `load` | — | Load average |
| `tcp-connect` | `tcp-connect` | TCP connect |
| `tcp-listen-raw` | `tcp-listen-raw` | TCP listen |
| `tcp-accept` | `tcp-accept` | TCP accept |
| `tcp-read-raw` | `tcp-read-raw` | TCP read |
| `tcp-write-raw` | `tcp-write-raw` | TCP write |
| `tcp-close` | `tcp-close` | TCP close |
| `native-call-u64-raw` | — | Native u64 call |
| `read-energy-microjoules` | — | **енергію не виміряно** (Windows, RAPL unavailable, os error 123) |

### Коругування (probing)

- **Синтаксис:** BOM‑free UTF‑8 `.lisp` файл.
- **Windows‑шляхи:** у probes мають бути подвоєні зворотніслеші: `"C:\\tmp\\..."`. Одній білшиску падає `os error 123`.
- **Приклад:** `(читати-сирий-текст-файла "C:\\tmp\\p-clock.lisp")` → `("decoded" "(годинник-моно-сирий)\n")`.
- **Приклад байтів:** `(читати-байти-файла "C:\\tmp\\b4.bin")` → `(0 1 2 255)`.

---

>*Важливо:* `read-energy-microjoules` — Linux‑rAPL‑only. На Windows: `енергію не виміряно` (не 0 J, не TDP).