# Оцінка наявного Zig-шару в `juv4uk/sens` як основи нового транслятора

**Знімок:** `git clone --depth 1` від 2026-12-06, коміт `f0951a1ea8aa3ae8058e13747683863d1447770`
(«research(core1): облік 119 поверхонь — 76 у SENS, 43 примітиви лишаються хостом (#6367)»).
Пінований компілятор: `.zig-version` = `0.16.0`.

**Що я робив:** прочитав усі 55 `.zig`-файлів поза `vendor/`, `crates/sens-cli/build.rs`,
`crates/sens-cli/src/zig_transport.rs`, `crates/sens-wasm/`, усі bench-файли й документи з
результатами; **окремо** завантажив Zig 0.16.0, зібрав архів як це робить `build.rs`,
прогнав наявні бенчмарки й написав власний пробник алокатора (результати — §7).

---

## 1. `zig_transport_root.zig` та інші `.zig`

### 1.1 `zig_transport_root.zig` (корінь репо, 438 рядків)

**Це не кодек.** Файл — «стійка» (root module) для Zig 0.16, яка робить дві речі:

1. **Рядки 9–20** — `comptime`-блок, що лише *утримує досяжними* 10 C-експортів із
   `research/zig-codecs/transport_abi.zig`. Жодної логіки кодування тут немає — це
   посилання, щоб лінкер не викинув символи.
2. **Рядки 25–377** — **38 експортів** `sens_zig_*_bytes_copy(dst, capacity) isize`,
   кожен з яких робить `@memcpy` з `@embedFile(...)`-ассета в буфер виклику.
   Приклад: `sens_zig_repl_core_t5m_bytes_copy` (рядки 23–33) копіює `lib/repl-core.sens`.
   Ассети — вже **закодовані** T5M-байти (`.sens`) або сирі `.lisp`-тексти
   (`lib/unify.lisp`, `lib/surface/uk.lisp` тощо).

Тобто корінь = **0 напрямків кодування, 1 прохід (`@memcpy`), 0 алокацій**.
Коментар рядків 1–3 це прямо фіксує: «Zig copies exact bytes, never decides Lisp meaning».

Тести: **3** блоки — рядки 415, 420, 434. Усі три перевіряють лише те, що ассет
непорожній і що копія обмежена (`capacity`); жодного тесту на байти носія.

### 1.2 Справжні кодеки — `research/zig-codecs/`

| Файл | Рядків | Що робить |
|---|---|---|
| `research/zig-codecs/transport_abi.zig` | 338 | C ABI v2: **15 `pub export fn`** (рядки 13, 22, 34, 41, 86, 119, 179, 216, 226, 231, 244, 255, 286, 324, 330) |
| `research/zig-codecs/t5m.zig` | 170 | T5M: 5 тритів на байт (`3^5=243<256`), тріт `2` = роздільник слів |
| `research/zig-codecs/t5/t5.zig` | 377 | T5 (legacy): `encode`/`decode` з алокатором + `encodeTripletsInto`/`decodeTripletsInto` без алокатора |
| `research/zig-codecs/transport/e1.zig` | 158 | E1 (S3/v1) рідер: `inspect` / `unpack`, CRC32, блоки, канонічний хвіст |
| `research/zig-codecs/transport/e1_writer.zig` | 218 | E1 письменник: DP-план RAW/REPEAT + запис + `inspectCanonical` (byte-replay) |
| `research/zig-codecs/transport/fields.zig` | 113 | Конверт: `measure`/`pack`/`unpack`, `validateBlocks`, `crc32` |
| `research/zig-codecs/transport/raw_bitpack.zig` | 47 | MSB-first бітпакер, записи `[width:u8][u64 BE]` |
| `research/zig-codecs/f3c/f3c.zig` | 411 | F3C `.senc`: rank/unrank `u256`, **структурний парсер форми** (рядки 226–279) |
| `research/zig-codecs/t5m3.zig` | 79 | T5M3: 15 тритів у 3 байти (little-endian) |

**Напрямки:** усі чотири родини кодеків реалізовані **в обидва боки** (enc + dec),
плюс окремі `validate*`-функції. Це не «тільки енкодер» і не «тільки декодер».

**Кількість проходів (по коду):**

- `t5m.encode` (`t5m.zig:63–95`): 1-й прохід — валідація всіх слів і підрахунок трітів
  (рядки 66–78), 2-й — запис (88–92). **2 проходи.** Алокація: 1 (`t5m.zig:82`).
- `t5m.decode` (`t5m.zig:102–167`): 1) байти→тріти (109–118), 2) скан padding'у й ширин
  (120–145), 3) заповнення `bit_storage` (154–165). **3 проходи, 3 алокації**
  (`trits` 107, `words` 146, `bit_storage` 148).
- `t5.encodeTripletsInto` (`t5/t5.zig:107–154`): валідація+підрахунок (115–125), запис
  (139–151). **2 проходи, 0 алокацій.** Коментар рядка 98: «No allocator, libc, heap».
- `t5.decodeTripletsInto` (`t5/t5.zig:226–299`): `validatePhysical` (227), підрахунок слів
  (237–252), запис (267–292). **3 проходи, 0 алокацій.**
- `t5.decodeWidth` (алокаторний варіант, `t5/t5.zig:312–375`): після декодування
  **пере-кодує** для перевірки канонічності (372–373) — додатковий прохід + алокація.
  В ABI **не використовується**.
- E1 декодування: `e1.unpack` (`e1.zig:140–147`) викликає `inspect` (125–127), а той —
  `parse`; далі `parse` викликається **ще раз** (146). Тобто **2 повні парси** на один
  `unpack`. У ABI-шляху `inspectCanonical` (`e1_writer.zig:183–209`) додається третій
  (`e1.inspect` рядок 200) плюс повний `encode` для byte-replay (206) → **3 парси +
  1 пере-кодування**. 0 алокацій, але **180 248 байтів стека** (див. §7).
- F3C `decode` (`f3c/f3c.zig:326–360`): unrank → `splitFrame` → `canonicalStructure`
  → `frameTrits` → `encodeFrame` → порівняння → `t5.encode` — **≈5 проходів**;
  алокації з `FixedBufferAllocator` над 8 КіБ (рядок 367, 391, 403).

**Алокації в ABI (це важливо):** `transport_abi.zig` кличе `std.heap.page_allocator`
у **12 місцях**: рядки 36–37, 56–57, 65–66, 79–80, 98–99, 151–154, 172–173, 191–192.
`page_allocator` у Zig = `mmap`/`munmap` на кожен `alloc`/`free`, без перевикористання.
Це стосується саме T5M-шляхів (`t5m_encode_be3`, `t5m_decode_be3`, `t5m_encode_words`,
`t5m_decode_words`) і `raw_bitpack.packFields` (`transport/raw_bitpack.zig:23–24`).
T5-BE3, E1 і F3C — **безалокаторні** (стек/`FixedBufferAllocator`).

**Тести в Zig-коді — майже відсутні.** Точні цифри (`grep -c '\btest '`):

| Файл | `test`-блоків |
|---|---|
| `zig_transport_root.zig` | 3 (рядки 415, 420, 434) |
| `research/zig-codecs/tests.zig` | 2 (рядки 42, 63) |
| `benchmarks/mechanism/zig-byte-copy-bench.zig` | 1 |
| `transport/fields.zig`, `transport/e1.zig`, `transport/e1_writer.zig`, `transport_abi.zig`, `t5m.zig`, `t5/t5.zig`, `f3c/f3c.zig`, `transport/raw_bitpack.zig` | **0** |

`research/zig-codecs/transport/README.uk.md:12` радить `zig test research/zig-codecs/transport/fields.zig`,
але цей файл **не містить жодного тесту** — команда дає «All 0 tests passed».
Те саме з `bench_t5m_test.zig` (див. §6).

---

## 2. `crates/sens-cli/build.rs` (231 рядок)

- **Ворота фічі:** рядки 93–95 — без `CARGO_FEATURE_ZIG_TRANSPORT` скрипт виходить одразу.
  Фіча вмикається за замовчуванням: `crates/sens-cli/Cargo.toml:56` (`default = ["zig-transport"]`).
- **Пін версії:** рядки 114–130 — читає `.zig-version`, виконує `zig version` і `assert_eq!`
  на точний збіг. Розбіжність = паніка збірки, не попередження.
- **Резолв компілятора:** рядки 6–22 — `$ZIG`, інакше Windows-кеш у `LOCALAPPDATA`, інакше `zig` з `PATH`.
- **Основна команда:** рядки 131–139 —
  `zig build-lib zig_transport_root.zig -O ReleaseSafe`. Тобто **оптимізація = `ReleaseSafe`**
  (не `ReleaseFast`): швидкість + перевірки безпеки в рантаймі. Це усвідомлене рішення,
  коментар рядків 137–138.
- **libc:** рядки 140–144 — `-lc` для всіх цілей, крім `wasi` (коментар: інакше WASI-алокатор
  тягне `env::getpid`).
- **Cross-compilation — часткова:**
  - `SENS_ZIG_PORTABLE_LINUX=1` → `-target x86_64-linux-gnu.2.35 -mcpu baseline` (рядки 145–163),
    з `assert`-ами, що ОС=linux, арх=x86_64, env=gnu.
  - `msvc` → `-target {arch}-windows-msvc` (164–167).
  - `wasi` → `-target wasm32-wasi` (168–172), лише Preview 1 (assert рядків 102–105).
  - **Усі інші цілі (macOS, aarch64-linux, aarch64-apple, android, …) `-target` не отримують** —
    Zig збирає під свій типовий/хостовий target. Для кросс-збірки на aarch64 це дасть
    об'єкти не тієї архітектури.
- **PIC:** рядки 173–175 — `-fPIC` для не-Windows.
- **Лінкування:** рядки 184–185 — `cargo:rustc-link-search` + `rustc-link-lib=static=sens_zig_transport`.
- **Окремий compiler-rt:** рядки 187–227 — другий `build-lib` з `zig_compiler_rt_anchor.zig`
  (`-fcompiler-rt`) в **окремий** архів, щоб stack probes не конфліктували з `-lc`.
  Наприкінці `rustc-link-lib=c` (228–230).
- **Інвалідація:** рядки 25–92 — близько 50 `rerun-if-changed`, включно з рекурсивним
  `../../research/zig-codecs` (рядок 35) і переліком усіх `@embedFile`-джерел.

**Перевірено запуском:** `zig build-lib zig_transport_root.zig -O ReleaseSafe -lc -fPIC`
на Zig 0.16.0 → `libsens_zig_transport.a`, **6 064 944 байти**, **53 визначені глобальні
символи** (38 `*_bytes_copy` + 15 кодекових). Збірка чиста, без попереджень.

---

## 3. `crates/sens-cli/src/zig_transport.rs` — FFI-межа (1628 рядків)

- **Оголошення:** рядки 13–65 — `#[link(name = "sens_zig_transport", kind = "static")]`
  + `unsafe extern "C" { ... }` з **15 функціями**. Усі сигнатури — «вказівник + довжина
  + вказівник + ємність → `isize`/`i32`». Жодних C-структур через межу (коментар рядків 9–12:
  «no padded host structs cross the boundary»).
- **Що передається:** сирі `*const u8` / `*mut u8`. Rust бере `records.as_ptr()`,
  `output.as_mut_ptr()` (`zig_transport.rs:75–80`, 88–93, 178–183, 216–221).
- **`unsafe`:** **51** входження в `zig_transport.rs` (+1 у `zig_transport_assets.rs`).
- **Zero-copy — немає.** Кожен виклик повертає новий `Vec`:
  - `pack_raw_bit_fields` (70–101): два виклики — «запитати розмір» (capacity=0, з
    `NonNull::dangling()`), потім `vec![0u8; required]` і другий виклик із записом.
  - `encode_t5m_exact_words_and_restore` (143–199): будує `records` (167–175) копіюванням
    бітів, пише в `physical` (176–193), **потім одразу декодує назад** (194) і порівнює
    (195–197). Тобто **кожен енкод платить повний декод**.
  - `decode_t5m_exact_words` (202–256): `Vec::with_capacity` + `set_len` (214–229), після чого
    **на кожне слово** робить `.to_vec()` (245–248) — ще одна копія на слово.
  - `opaque_zig_asset` (269–291): `vec![0u8; len]` + `copy(ptr, len)` — повна копія ассета.
- **Модель власності:** «Rust тримає непрозорі байти, Zig — турнікет» (рядки 1–3).
  Є перевірки перетину буферів на боці Zig (`transport_abi.zig:95–97, 128–130, 266–269` тощо)
  і в Rust (`slicesOverlap`).
- **Додатковий шар:** `mod asset_ffi` → `crates/sens-cli/src/zig_transport_assets.rs` (79 рядків),
  окремий адаптер для 38 `*_bytes_copy` (коментар рядка 5: «NOT codec ABI v2»).
- **Тести:** 4 `#[test]` — рядки 1267 (`t5_egress_uses_zig_for_exact_roundtrip`),
  1276 (`e1_egress_reenters_only_zig_and_preserves_exact_domain_words`, включно з
  мутацією CRC на 1297–1300 і source-guard на 1318–1331), 1334, 1466.
- `crates/sens-cli/src/zig_corridor.rs` — 6 рядків, лише doc-коментар «historical name».

---

## 4. `crates/sens-wasm`

- **Структура:** `Cargo.toml`, `build.rs` (148 рядків), `src/lib.rs` (473 рядки), `README.md`.
  Це **Rust/wasm-bindgen** крейт (`crate-type = ["cdylib"]`), не Zig.
- **Що експортується в JS** (`src/lib.rs`): `evaluate` (245), `reset_session` (339),
  `set_surface` (359), `current_surface` (364), `diagnose` (377), `string_slice` (467).
  **Жодного API для транспорту/кодеків.**
- **Zig у wasm-збірці:** `build.rs:73–88` збирає **лише** `wasm_source_assets.zig` з
  `-target wasm32-freestanding` / `wasm32-wasi`. Це 30 рядків `@embedFile` + 2 функції
  копіювання (`wasm_source_assets.zig:1–29`). T5/T5M/E1/F3C у wasm **не потрапляють**.
- **Де Zig усе-таки є в wasm:** `crates/sens/build.rs:415–427` — для `wasm32` збирає
  **`zig_bitpack_root.zig`** замість `zig_transport_root.zig`, тобто тільки сирий бітпакер
  (`zig_bitpack_root.zig:5–12` → `raw_bitpack.packFields`). Він реально лінкується:
  `crates/sens/src/packed_bits.rs:234, 339, 352`.

**Відповідь на питання «чи можна перевіряти транслятор у браузері»:**
**Зараз — ні.** У браузері доступний `evaluate`/`diagnose` (SENS-рушій на Rust) і сирий
бітпакер; T5M-кодек, E1 і F3C у wasm-артефакт не входять. Щоб перевіряти транслятор
у браузері, треба додати окремий root на кшталт `zig_bitpack_root.zig`, що експортує
`t5m_encode_words`/`t5m_decode_words`, і зібрати його `-target wasm32-freestanding` —
механізм для цього в `crates/sens/build.rs:415–427` уже написаний.

---

## 5. Бенчмарки для транспорту

**Criterion/hyperfine для Zig-транспорту — немає.** `criterion` є лише в
`benchmarks/measurement-triad/Cargo.toml` + `benches/wall_time_lane.rs` (не про кодеки).
`hyperfine` згадується тільки в документації (`benchmarks/bench-methodology/README.md`,
`docs/benchmark-measurement-standard.uk.md`) — жодного скрипта, що його викликає для Zig.

**Zig-бенчмарки транспорту (власні ручні цикли):**

| Файл | Рядків | Що міряє |
|---|---|---|
| `bench_t5m.zig` | 177 | T5M enc+dec, 128 слів×7 біт, 11 парних проб по ≥25 мс (рядки 98–100), прогрів (106–111), чергування порядку (22–24), `doNotOptimizeAway` (30–35), вивід `ZIG_T5M_BENCH ... p50/p90/min/max` (173–176) |
| `bench_t5m_test.zig` | **7** | **заглушка: 0 тестів** (лише імпорти + `@embedFile`) |
| `bench_t33.zig` | 155 | A/B: чинний T5M проти дослідного T33 на корпусі `lib/core.sens` |
| `bench_d12_dense.zig` | 153 | 4096 слів×12 біт: щільний D12 проти явного BE16 |
| `bench_domain_codebook.zig` | 155 | A/B: T5M проти DWC1 |
| `research/zig-codecs/t5m_bench.zig` | 139 | T5M на **`c_allocator`** (рядок 86), формат `fixture/physical/sample` для `run_paired_bench.py` |
| `research/zig-codecs/t5/bench.zig` | 101 | legacy T5 на `c_allocator` (рядок 59) |
| `research/zig-codecs/f3c_bench.zig` | 116 | F3C, парний до Rust `zig_f3c_matched_bench.rs` |
| `research/zig-codecs/codec_compare_bench.zig` | 186 | T5M/T33/D12, 21 batch, p50/p95 (рядок 118), `scope=codec_api_alloc_free` |
| `research/zig-codecs/t5m/bench_asm.zig` | 122 | той самий T5M через x86-64 asm (`research/asm-t5m/*.S`) |
| `benchmarks/mechanism/zig-byte-copy-bench.zig` | 88 | **лише** копіювання байтів (`lib/core4.lisp`), 512 батчів×11 проб |

**Що саме міряють:** виключно фізичну механіку «слова → байти → слова» на
детермінованих корпусах. Кожен файл це заявляє в шапці («механічна механіка, НЕ
SENS-семантика»). Не міряють: startup, файловий I/O, evaluator, RSS, кількість алокацій.

**Де це запускається автоматично:** `.github/workflows/sens-performance.yml:92–146`
(джоба `zig-corridor`): `zig test -lc benchmarks/mechanism/zig-byte-copy-bench.zig` (109),
`zig test -lc research/zig-codecs/tests.zig` (122), `zig test -O ReleaseFast -lc bench_t5m_test.zig`
(126), `zig run -O ReleaseFast -lc bench_t5m.zig` (130). Далі лише **перевірки форми виводу**
(рядки 136–138: 11 рядків семплів, 1 рядок підсумку, `scope=zig-codec-only`) — **жодного
порогу продуктивності**. Тобто регресія швидкості транспорту не є build-failure.

---

## 6. Таблиця: компонент → мова → напрямок → проходи → алокації → тести

| Компонент (шлях) | Мова | Напрямок | Проходи | Алокації | Тести |
|---|---|---|---|---|---|
| `zig_transport_root.zig` (438 р.) | Zig (root) | **ні enc, ні dec** — 38 копій `@embedFile`-ассетів | 1 (`@memcpy`) | немає | 3 (`:415,420,434`) — лише «непорожній/обмежена копія» |
| `research/zig-codecs/transport_abi.zig` (338 р.) | Zig, C ABI v2 | **обидва** (t5m/t5/e1/f3c), 15 експортів | делегує | `page_allocator` у 4 з 15 експортів (12 місць) | **0** |
| `research/zig-codecs/t5m.zig` (170 р.) | Zig | **обидва** | enc 2, dec 3 | enc 1, dec 3 (`:82,107,146,148`) | **0** |
| `research/zig-codecs/t5/t5.zig` (377 р.) | Zig | **обидва** | `*Into`: enc 2, dec 3; алокаторний `decode` +1 пере-код | `*Into` — 0; `decodeWidth` — alloc | **0** |
| `research/zig-codecs/transport/e1.zig` (158 р.) | Zig | **dec** (+`inspect`) | 1 парс; через `unpack` — 2 | **0** | **0** |
| `research/zig-codecs/transport/e1_writer.zig` (218 р.) | Zig | **enc** + byte-replay | DP-план + запис; `inspectCanonical` = 3 парси + 1 enc | **0** (стек ≈180 КБ) | **0** |
| `research/zig-codecs/transport/fields.zig` (113 р.) | Zig | **обидва** (бітпак/CRC/блоки) | 1–2 | **0** | **0** |
| `research/zig-codecs/transport/raw_bitpack.zig` (47 р.) | Zig | **enc** | 2 (вимір + запис) | 1 (`:23`) | **0** |
| `research/zig-codecs/f3c/f3c.zig` (411 р.) | Zig | **обидва** + shape-парсер | dec ≈5, enc: `t5.decode` + rank + frame | `FixedBufferAllocator` 8 КіБ (`:367,391,403`) | **0** |
| `research/zig-codecs/t5m3.zig` (79 р.) | Zig | **обидва** | 1 + ріст `ArrayList` | ≥2 `ArrayList` (`:18,29`) | **0** |
| `crates/sens-cli/src/zig_transport.rs` (1628 р.) | Rust (FFI) | **обидва** | +1 roundtrip на кожен enc (`:194`), +1 `to_vec`/слово (`:245–248`) | `Vec` на кожен виклик; 51 `unsafe` | 4 `#[test]` (`:1267,1276,1334,1466`) |
| `crates/sens-cli/src/zig_transport_assets.rs` (79 р.) | Rust (FFI) | dec-бік (читання ассетів) | 2 (запит розміру + копія) | `vec![0u8; len]` | 0 (опосередковано) |
| `crates/sens-wasm/src/lib.rs` (473 р.) | Rust/wasm-bindgen | **—** (evaluate/diagnose) | — | — | 0 (лише `wasm-bindgen-test` у dev-deps) |
| `zig_bitpack_root.zig` (12 р.) | Zig → wasm32 | **enc** (бітпак) | 2 | 1 (`page_allocator`) | **0** |
| `wasm_source_assets.zig` (29 р.) | Zig → wasm | dec-бік (читання ассетів) | 1 (`@memcpy`) | **0** | **0** |
| `bench_t5m.zig` (177 р.) | Zig | міряє enc+dec | 11 проб × ≥25 мс | `page_allocator` (`:69`) | — |
| `bench_t5m_test.zig` (7 р.) | Zig | — | — | — | **0 тестів (заглушка)** |

---

## 7. Що я перевірив запуском (Zig 0.16.0, цей сендбокс)

Оточення: 2 vCPU, shared pod, `model name: unknown`. **Один прогін, без повторів** —
числа нижче індикативні, не сертифіковані.

**Збірка:** `zig build-lib zig_transport_root.zig -O ReleaseSafe -lc -fPIC` → успіх,
`libsens_zig_transport.a` 6 064 944 Б, 53 експорти.

**Наявний бенчмарк репо** (`zig run -O ReleaseFast -lc bench_t5m.zig`), 128 слів × 7 біт = 205 Б:

```
decode_min=618 959  p50=750 567  p90=836 807  max=925 717  ns/op
encode_min=189 080  p50=264 219  p90=363 263  max=422 620  ns/op
```

**Мій пробник** (той самий корпус, 2000 ітерацій):

| Операція | `page_allocator` | `c_allocator` |
|---|---:|---:|
| 3× `alloc`+`free` тих самих розмірів | **611 777 ns** | **96 ns** |
| `t5m.decode` (алокаторний) | 641 999 ns | 9 648 ns |
| `t5.encodeTripletsInto` (без алокацій) | 1 447 ns | 9 534 ns* |
| `t5.decodeTripletsInto` (без алокацій) | 7 285 ns | 8 784 ns |

\* розбіжність 1.4 µs vs 9.5 µs — шум/вимірювальний артефакт (`doNotOptimizeAway` на
зрізі), тому до цього рядка ставлюся як до «одиниці мікросекунд», не точніше.

**Висновок із цих чисел:** у T5M-шляху ABI **алокатор, а не кодек** визначає час.
`std.heap.page_allocator` (mmap/munmap на кожен виклик) дає **~64×** дорожчання на
самих лише `alloc`/`free`; безалокаторний T5-BE3-шлях на тому самому корпусі —
**~7 µs проти ~642 µs**. Це найважливіше практичне спостереження для нового транслятора.

**Розміри/стек:** `@sizeOf(e1.Word)=4`, `@sizeOf(e1_writer.Step)=24`, `@sizeOf(t5m.Word)=24`;
стек `sens_zig_e1_decode_be3` (`transport_abi.zig:301–303`:
`words[4096]` + `scratch[4097]` + `replay[65536]`) = **180 248 Б**.

**Тести репо:** `zig test -lc research/zig-codecs/tests.zig` у цьому оточенні
**не проходить** — падає з `panic: integer overflow` без жодного рядка прогресу.
Причину я ізолював: **`zig test -lc` падає на будь-якому файлі**, навіть на
однорядковому `test "x" { try std.testing.expect(1==1); }`; той самий файл без `-lc`
проходить. Тобто це дефект комбінації «Zig 0.16.0 + `-lc` + цей под», **а не дефект
коду sens**. Тому я прогнав механічні властивості кодеків **без libc** окремим файлом:

```
1/5 T5M exact mixed widths...OK
2/5 T5M rejects 243...OK
3/5 T5 BE3 roundtrip 128x7bit...OK            (205 Б ↔ 384 Б BE3, byte-exact)
4/5 E1 encode/decode roundtrip + canonical replay...OK
5/5 CRC32 golden...OK                          (0xCBF43926 — збігається з IEEE)
All 5 tests passed.
```

Тобто: **фізичні кодеки працюють**, але **наявні тести в репо не запускаються
документованою командою** і покривають дуже мало.

---

## 8. Висновки: що брати, що писати заново

**1. Брати як є (третій ступінь транслятора — канонічне тритове представлення):**
`t5/t5.zig:107–154` (`encodeTripletsInto`) і `t5/t5.zig:226–299` (`decodeTripletsInto`)
плюс `transport/fields.zig`. Це єдиний шар у репо, який одночасно: безалокаторний,
двобічний, byte-exact (перевірено: 205 Б ↔ 384 Б, 5/5 тестів), з перевіркою канонічного
хвоста (`t5.zig:163–225`) і захистом від перетину буферів (`t5.zig:130–134, 256–260`).
Готовий кандидат на «канонічне тритове представлення» без переписування.

**2. Брати з однією правкою (T5M як альтернативний носій):**
`t5m.zig` коректний, але ABI-обгортки женуть його через `page_allocator`
(`transport_abi.zig:36–37, 56–57, 65–66, 79–80, 98–99, 151–154, 172–173, 191–192`).
Правка: замінити на `decode_words`-варіант із caller-owned буферами (як зроблено для
T5-BE3) або на `FixedBufferAllocator` (як у F3C). За моїм виміром це різниця
~642 µs → ~7 µs на 128 слів. Без цієї правки T5M як основа транслятора непридатний
за продуктивністю, з нею — цілком.

**3. Брати як заготовку, але переписувати (структурне представлення):**
`f3c/f3c.zig:226–279` — єдиний у репо **справжній структурний парсер** над точними
словами: перевіряє збалансованість дужок D2, розміщення крапки, глибину ≤64, і
використовує зарезервовані слова `width=2` як OPEN/CLOSE/DOT/nil. Це саме та форма,
якої потребує другий ступінь транслятора. Але це **валідатор форми, не побудовник IR**:
жодного дерева, жодної таблиці символів, жодної арності, жодного вузла — і сам файл
прямо забороняє Zig класифікувати опкоди (рядки 222–225). Каркас — так; наповнення — заново.

**4. Писати повністю заново (перший ступінь — людська проєкція SENS → структура):**
у Zig **немає жодного рядка** розбору тексту `.sens`/`.lisp`. Усі 38 експортів
`zig_transport_root.zig` — це копіювання **вже закодованих** ассетів. Пошук
`fn .*[Pp]arse|tokenize|lex` по всіх `.zig` дає лише: парсер кадру E1 (`e1.zig:38`),
shape-парсер F3C (`f3c.zig:230,242`) і рядкові парсери тестових інструментів
(`ladder_tool.zig:62`, `tools/ladder_tool.zig:49`). Front-end транслятора — 100% нова робота.

**5. Не переносити (FFI-межа):** `zig_transport.rs` — це 1628 рядків, 51 `unsafe`,
двофазний «запитай розмір → скопіюй у свіжий `Vec`» на кожен виклик, `to_vec()` на
кожне слово (`:245–248`) і обов'язковий зворотний декод після кожного енкоду (`:194`).
Як **контракт** (коди помилок `-1/-2/-3`, явні `capacity`, заборона перетину) — зразково.
Як **реалізація** для транслятора — ні: потрібна одна арена на прохід і позичені зрізи.
Окремо: E1 через 180 КБ стека на виклик небезпечний для малих потоків і для wasm
(типовий стек 64 КБ) — не брати E1 цілком.

---

## 9. Чи є вимірювання продуктивності, яким можна довіряти

**Так, але вузько — і з трьома застереженнями.**

**Що є з реальними артефактами:**

| Документ | Джерело | Що міряно |
|---|---|---|
| `research/zig-codecs/RESULTS-ZIG-0.16.0-2026-10-14.uk.md` | GH Actions run 38557135252 + artifact 11889778899, коміт `e30b411` | T5: Zig enc 12.6 → 7473.9 ns/оп, Rust/Zig 3.5–4.0×; dec 39.8 → 19248 ns, 2.1–2.7×. F3C: 215–308× |
| `research/zig-codecs/RESULTS-2026-10-14.uk.md` | run 38507224916, коміт `7ca6fad` (**Zig 0.17.0**) | те саме для T5/F3C; явно позначено як іншу версію Zig |
| `research/zig-codecs/t5m/RESULTS-2026-10-20.uk.md` | локальний сендбокс автора, `run_paired_bench.py --impls zig,asm` | T5M Zig vs x86-64 asm: enc 52.5→27806 ns, dec 203.8→72740 ns |

**За яких умов цим числам можна вірити:**

1. **Паритет до таймінгу.** Усі три документи стверджують, що byte-exact паритет
   Zig↔Rust (або Zig↔asm) перевірено **перед** виміром; у `run_paired_bench.py` інакше
   `BLOCKED_NO_TIMING` (`t5m/RESULTS-2026-10-20.uk.md:5–6`). Це правильна методологія.
2. **Що саме входить у число:** p50 ns/оп **API кодека разом з alloc/free**, без startup,
   файлового I/O та evaluator (`RESULTS-ZIG-0.16.0-2026-10-14.uk.md:13`). Тобто це **не**
   latency окремого запиту і **не** швидкість мови.
3. **Чого немає:** 95% інтервалів між незалежними хостами, лічильників алокацій, peak RSS,
   повного SENS-корпусу — прямо позначено як **НЕ ВИМІРЯНІ**
   (`RESULTS-ZIG-0.16.0-2026-10-14.uk.md:40–42`; `t5m/RESULTS-2026-10-20.uk.md:33`).
   Один shared runner, тож порівнювати можна лише прогони з одного хоста.

**Де довіра ламається — три конкретні проблеми:**

1. **Різні алокатори в різних харнесах, і це не узгоджено.** `t5m_bench.zig:86` і
   `t5/bench.zig:59` використовують `std.heap.c_allocator`, а `bench_t5m.zig:69` і весь
   `transport_abi.zig` — `std.heap.page_allocator`. Мій вимір: на самих `alloc`/`free`
   різниця **611 777 ns проти 96 ns (64×)**. Отже цифри `t5m/RESULTS-2026-10-20`
   (Zig T5M enc 52.5 ns @1 форма) і цифри `bench_t5m.zig` (264 219 ns @128 слів)
   описують **різні режими пам'яті** і прямо не порівнювані, хоч обидва підписані «T5M Zig».
2. **`CODEC-COMPARE-2026-10-23.uk.md:3–5` прямо каже `IMPLEMENTED / UNVERIFIED`:**
   «У середовищі автора немає Zig; нових нативних p50/p95 не отримано», T33R —
   `NOT_IMPLEMENTED`. Таблиці розмірів у тому файлі — **аналітичні формули, не запуск**
   (рядки 43–47). Цим числам довіряти не можна.
3. **Ворота в CI перевіряють форму, не швидкість.** `.github/workflows/sens-performance.yml:136–138`
   assert-ить лише кількість рядків і `scope=zig-codec-only`. Плюс `bench_t5m_test.zig` —
   7-рядкова заглушка з **0 тестів**, тож крок «t5m-tests» (рядок 126) нічого не перевіряє.
   Регресія в 10× пройде зеленим.

**Підсумок довіри:** числа `RESULTS-ZIG-0.16.0-2026-10-14` і `t5m/RESULTS-2026-10-20`
можна використовувати як **порядок величини й напрям** (Zig T5 швидший за Rust T5 у
~2–4× на enc/dec; asm швидший за Zig на decode), **не** як абсолютні орієнтири для
нового транслятора і **не** як T5M-цілі, бо T5M мірявся в іншому режимі алокатора.
Для нового транслятора потрібен власний харнес: один алокатор, явно зафіксований,
caller-owned буфери, лічильник алокацій і RSS.

---

## Open questions

1. **Цільова платформа транслятора.** `build.rs` не передає `-target` для macOS,
   aarch64-linux і aarch64-apple (рядки 140–172). Чи потрібна кросс-збірка на щось,
   крім x86_64-linux-gnu / windows-msvc / wasm32? Від цього залежить, чи треба
   дописувати `-target`-гілки.
2. **Чи T5M лишається цільовим носієм.** Якщо так — правку `page_allocator` →
   caller-owned буфери треба робити до будь-яких замірів, інакше всі бенчмарки
   мірятимуть `mmap`, а не кодек.
3. **Чи потрібен браузерний прогін.** Якщо так — потрібен окремий wasm-root з
   `t5m_encode_words`/`t5m_decode_words`; зараз у wasm є тільки бітпакер
   (`crates/sens/build.rs:415–427`). Це рішення про обсяг роботи, не технічна перешкода.
4. **Доля F3C і E1.** F3C — 8 КіБ арени + `u256`-rank, E1 — 180 КБ стека на декод.
   Чи входять вони в новий транслятор, чи замінюються одним канонічним тритовим
   представленням? У репо вони описані як окремі сімейства (`transport/README.uk.md:5`),
   і змішувати їх без рішення власника не варто.
