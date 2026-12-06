# Інвентар кодеків, конвертерів, пакувальників і трансляторів — `juv4uk/sens`

**Зріз:** `main`, commit `f0951a1ea8aa3ae8058e137a47683863d1447770` (2026-12-06), клон `--depth 1`.
**Зібрано:** лише з фактичного вмісту файлів; жодних припущень. Де чогось немає — написано «немає».
**Підрахунок проходів і копій** — це читання коду, а не інструментальний профіль. Позначено як «за кодом».

---

## 0. Загальна карта

Фізичне кодування в репозиторії існує у **п'яти незалежних мовах/шарах**, і це важливо для відповіді про «два маршрути»:

| шар | мова | роль |
|---|---|---|
| `research/zig-codecs/**` | Zig 0.16.0 | єдиний **production** фізичний кодець (лінкується в `sens-cli` як статичний архів `sens_zig_transport`) |
| `crates/sens-cli/src/zig_transport.rs` | Rust | тонкий ABI-адаптер до Zig; сам не пакує байти |
| `crates/sens/src/**` | Rust | шари Envelope E1/E2/E3, F3M, D2 grammar-rank, value framing, D7 wire — **не** production `.sens` |
| `scripts/*.py` | Python | референсні кодеки + мігратори поверхонь програми |
| `lib/*.lisp` | SENS/українська поверхня | лише один структурний кодець D2 (`codec-d2.lisp`) |

Ланцюг збірки (факт, не припущення): `crates/sens-cli/build.rs:150-186` викликає
`zig build-lib zig_transport_root.zig -O ReleaseSafe`, і `zig_transport_root.zig:6`
робить `@import("research/zig-codecs/transport_abi.zig")`. Отже саме
`transport_abi.zig` → `t5/t5.zig`, `t5m.zig`, `f3c/f3c.zig`, `transport/e1.zig`,
`transport/e1_writer.zig`, `transport/raw_bitpack.zig`, `transport/fields.zig`
є чинним фізичним конвеєром.

---

## 1. Група A — Zig-кодеки (production, лінкуються)

### A1. `research/zig-codecs/transport_abi.zig` — 338 рядків
- **Мова:** Zig.
- **Призначення:** єдина C ABI v2 поверхня між Rust і Zig-кодеками; 15 `pub export fn`, кожна — делегування у відповідний кодець.
- **Проходи:** 0 власних — усі проходи всередині делегованих модулів (кожен export робить 1 виклик, окрім `sens_zig_bitpack_fields:22`, що кличе `raw_bitpack.packFields`).
- **Копії:** 0 власних.
- **Залежності (рядки 2-8):** `std`, `t5/t5.zig`, `t5m.zig`, `f3c/f3c.zig`, `transport/e1.zig`, `transport/e1_writer.zig`, `transport/raw_bitpack.zig`.
- **Експорти:** `sens_zig_codec_abi_version:13`, `sens_zig_bitpack_fields:22`, `sens_zig_t5m_validate:34`, `sens_zig_t5m_encode_be3:41`, `sens_zig_t5m_decode_be3:86`, `sens_zig_t5m_encode_words:119`, `sens_zig_t5m_decode_words:179`, `sens_zig_t5_validate:216`, `sens_zig_t5_validate_coordinates:226`, `sens_zig_t5_encode_be3:231`, `sens_zig_t5_decode_be3:244`, `sens_zig_e1_encode_be3:255`, `sens_zig_e1_decode_be3:286`, `sens_zig_f3c_pack:324`, `sens_zig_f3c_unpack:330`.
- **Тести:** немає (0 `test`-блоків у файлі). У CI: `zig test research/zig-codecs/transport_abi.zig -O ReleaseSafe -lc` — `.github/workflows/zig-transport-gate.yml:41` і `sens-rust-zig-corridor-guard.yml:36` (запуск проходить із 0 тестів).
- **У конвеєрі:** **так** — компілюється в статичний архів (`build.rs:150-186`), викликається з `zig_transport.rs`.

### A2. `research/zig-codecs/t5/t5.zig` — 377 рядків
- **Мова:** Zig.
- **Призначення:** legacy-профіль T5 — точні слова D1–D9 (або D1–D10 «координатним» шляхом) як трити, 5 тритів на байт, трит `2` — роздільник.
- **Проходи (за кодом):**
  - `encodeWidth:62` — 2 проходи (валідація+підрахунок тритів, потім емісія).
  - `encodeTripletsInto:107` — 2 проходи (preflight, запис), 0 алокацій.
  - `validatePhysicalWidth:173` — 2 проходи (сканування байтів на `<243`, потім прохід по тритах).
  - `decodeTripletsInto:226` — 4 проходи: `validatePhysical` (2) + підрахунок слів (1) + запис трійок (1).
  - `decodeWidth:312` — ≥4 проходи + **повторне канонічне перекодування** (`encodeWidth` на рядку 371) для перевірки `NoncanonicalEncoding`.
- **Копії (за кодом):** `decodeWidth` — `ArrayList.append` (амортизовані реалокації, рядок 349), `encodeWidth` всередині перевірки (рядок 371), `toOwnedSlice` (рядок 373) → **3 копії** повного масиву слів. `decodeTripletsInto`/`encodeTripletsInto` — **0 копій** (пишуть у буфер виклику).
- **Залежності:** лише `std` (рядок 7).
- **Тести:** немає (0 `test`-блоків у файлі). У CI запускається `zig test research/zig-codecs/t5/t5.zig` — `.github/workflows/zig-ladder-tools.yml:32`, `zig-t5-parity.yml:30`; прогін проходить із 0 тестів. README `research/zig-codecs/t5/README.uk.md` заявляє «exhaustive перевірку однословних D1–D9 (1022 значення)» — у коді цього немає.
- **У конвеєрі:** **так** — через `transport_abi.zig:231/244` (`sens_zig_t5_encode_be3` / `decode_be3`), далі `zig_transport.rs:892` (`encode_legacy_t5`) і `:942` (`decode_legacy_t5_words`). Використовується як **внутрішній носій F3C**.

### A3. `research/zig-codecs/t5m.zig` — 170 рядків
- **Мова:** Zig.
- **Призначення:** чинний **дефолтний** фізичний `.sens`-носій (T5M): 5 тритів на байт, трит `2` — роздільник, EOF задає довжина файла, довільна точна ширина слова.
- **Проходи (за кодом):** `encode:63` — 2 (валідація/підрахунок, емісія); `decode:102` — 3 прямих + 1 зворотний скан хвоста: (1) байти→масив тритів, (2) скан padding, (3) підрахунок слів/бітів, (4) заповнення `words`+`bit_storage`.
- **Копії (за кодом):** 2 — розширення `data`→`trits` (рядок 109, `allocator.alloc`), та копія бітів у `bit_storage` (рядок 152). `encode` — 0 копій.
- **Залежності:** лише `std`.
- **Тести:** немає в самому файлі. Реально виконувані тести — у `research/zig-codecs/tests.zig:42` (`"T5M preserves exact mixed widths and leading zeros"`) і `:63` (`"T5M rejects physical bytes outside the base-three alphabet"`); запускаються з `.github/workflows/ci.yml:149`, `release-preflight.yml:92`, `zig-ladder-tools.yml:35`, `program-bit-measure.yml:32`.
- **У конвеєрі:** **так, це головний шлях** — `transport_abi.zig:119/179` (`sens_zig_t5m_encode_words` / `decode_words`), званий із `zig_transport.rs:143` (`encode_t5m_exact_words_and_restore`) і `:202` (`decode_t5m_exact_words`), а ті — з `sens-trit.rs`, `main.rs`, `repl.rs`, `xtask/compiler_compile.rs`.

### A4. `research/zig-codecs/t5m3.zig` — 79 рядків
- **Мова:** Zig.
- **Призначення:** альтернативний варіант T5M — 15 тритів у 3 байти (3^15 = 14 348 907 < 2^24).
- **Проходи:** `encode:17` — 2 (побудова `ArrayList` тритів, потім групування).
- **Копії:** 1 — `ArrayList` тритів будується окремо від виходу.
- **Залежності:** `std`.
- **Тести:** немає (0 `test`). У CI: `zig test research/zig-codecs/t5m3.zig` — `zig-ladder-tools.yml:34`, `zig-t5-parity.yml:32`.
- **У конвеєрі:** **ні**. Не імпортується ні з `transport_abi.zig`, ні з `zig_transport_root.zig`; згаданий лише в `build.rs:29` як `rerun-if-changed` і в `tests.zig:7`. Коментар у самому файлі (рядок 4): «never selected by the default REPL bridge».

### A5. `research/zig-codecs/f3c/f3c.zig` — 411 рядків
- **Мова:** Zig.
- **Призначення:** Frame3 Carrier (F3C) — явно маркований `.senc`-носій (перший байт `0xf3`) з rank/unrank над обмеженою трійковою рамкою D2, лише для T5 ≤16 фізичних байтів.
- **Проходи (за кодом):**
  - `encode:299` — `t5.decode` (3-4 проходи) → `canonicalStructure:274` (1 парс-прохід) → `encodeFrame:282` = `frameTrits:153` (1 прохід з `ArrayList.append`) + `rank:105` (1 прохід, внутрішній цикл ≤3) → **повний `decode(candidate)`** (рядок 313) для верифікації → `mem.eql` → `encodeFrame` ще раз усередині `decode` (рядок 342). Разом ≈ **3 повні encode-проходи + 1 decode-прохід на кожен виклик encode**.
  - `decode:326` — `unrank:127` (1) → `splitFrame:184` (1 + 2 `ArrayList`) → `canonicalStructure` (1) → `frameTrits` (1) → `encodeFrame` (1) → `t5.encode` (2). Разом **5 проходів**.
- **Копії (за кодом):** `encode` — ≥4 алокації/копії (`t5.decode` words, `frameTrits` ArrayList, `encodeFrame` result, `decode` всередині). `decode` — ≥5 (`unrank` out, `pieces`, `words`, `recomposed`, `canonical_f3`, `physical`).
- **Залежності:** `std`, `../t5/t5.zig` (рядок 9). Таблиця `SUFFIX_COUNTS:36` — 125 × `u256` (~4 КБ ROM).
- **Тести:** немає (0 `test`-блоків). У CI `zig test` для цього файлу **не викликається** — ні в `zig-transport-gate.yml`, ні в `zig-t5-parity.yml`.
- **У конвеєрі:** **так** — `transport_abi.zig:324/330` (`sens_zig_f3c_pack` / `unpack`), звані з `zig_transport.rs:1077` (`encode_f3`) і `:1112` (`decode_f3`), далі з `sens-trit.rs:41` / `:22` (команди `encode-f3`, `open-f3`, `decode-f3`, `eval-f3`).

### A6. `research/zig-codecs/transport/e1.zig` — 158 рядків
- **Мова:** Zig.
- **Призначення:** читач Envelope E1 (історично S3/v1) — `magic "S3\x01" | ULEB count | блоки RAW/REPEAT | CRC32`.
- **Проходи:** `parse:38` — 1 прохід (з внутрішнім CRC32 по `input[0..end]`). `inspect:125` — 1. `unpack:140` — **2** (inspect + parse), тобто **CRC32 рахується двічі**.
- **Копії:** **0** — пише в буфер виклику (`output`).
- **Залежності:** `std`, `fields.zig` (рядок 9).
- **Тести:** немає (0 `test`).
- **У конвеєрі:** **так** — `transport_abi.zig:286` (`sens_zig_e1_decode_be3`), званий із `zig_transport.rs:1026` (`decode_e1_words`) ← `sens-trit.rs:295` (`eval-e1`) і `xtask`-незалежний `encode-e1` шлях.

### A7. `research/zig-codecs/transport/e1_writer.zig` — 218 рядків
- **Мова:** Zig.
- **Призначення:** точний фізичний енкодер E1 з DP-вибором RAW/REPEAT.
- **Проходи:** `plan:45` — 1 зворотний прохід (DP по словах); `encode:110` — 1 прямий прохід запису. Разом **2**.
- **Копії:** **0** (caller-owned `output` + `scratch`).
- **Залежності:** `std`, `e1.zig`, `fields.zig` (рядки 7-8).
- **Тести:** немає (0 `test`; згадка «test» на рядку 44 — це коментар).
- **У конвеєрі:** **так** — `transport_abi.zig:255` (`sens_zig_e1_encode_be3`) ← `zig_transport.rs:993` (`encode_e1_direct`) ← `sens-trit.rs:268` (`encode_e1_from_t5m`, команда `encode-e1`).

### A8. `research/zig-codecs/transport/fields.zig` — 113 рядків
- **Мова:** Zig.
- **Призначення:** механіка пакування полів змінної ширини MSB-first + CRC32 (спільна для `e1.zig`, `e1_writer.zig`, `raw_bitpack.zig`).
- **Проходи:** `measure:25` — 1; `pack:35` — `@memset` + 1 прохід запису = 2.
- **Копії:** 0 (пише в `out`); `overlaps:17` — перевірка аліасингу без копіювання.
- **Залежності:** `std`.
- **Тести:** немає (0 `test`).
- **У конвеєрі:** **так** — через `transport_abi.zig:22` (`sens_zig_bitpack_fields` → `raw_bitpack.packFields` → `fields.measure`/`fields.pack`), і через E1-кодеки.

### A9. `research/zig-codecs/transport/raw_bitpack.zig` — 47 рядків
- **Мова:** Zig.
- **Призначення:** канонічний raw MSB-first бітпакер для записів `[width:u8][value:u64 BE]`.
- **Проходи:** `packFields:11` — 1 прохід декодування записів у `Field[]` + `fields.measure` (1) + `fields.pack` (1) = **3**.
- **Копії:** **1** — `std.heap.page_allocator.alloc(fields.Field, count)` (рядок 26) копіює всі записи в новий масив; це єдина алокація купи в усьому Zig-коридорі (усі інші модулі caller-owned).
- **Залежності:** `std`, `fields.zig`.
- **Тести:** немає (0 `test`).
- **У конвеєрі:** **так** — `transport_abi.zig:22` ← `zig_transport.rs:70` (`pack_raw_bit_fields`).

### A10. `research/zig-codecs/transport.zig` — 455 рядків
- **Мова:** Zig.
- **Призначення:** окремий Zig CLI (`t5-check`, `t5-roundtrip`, `t5-coordinates-*`) поверх `t5.zig`/`t5m.zig`/`f3c.zig`, з libc-файловим адаптером.
- **Проходи/копії:** делегує; власних проходів по даних немає, лише I/O-буфери.
- **Залежності:** `std`, `t5/t5.zig`, `t5m.zig`, `f3c/f3c.zig`, libc (`fopen`, `fread`, `linkat`, …).
- **Тести:** немає (0 `test`). У CI не збирається.
- **У конвеєрі:** **ні** (окремий дослідний інструмент).

### A11. `zig_transport_root.zig` (корінь репо) — 438 рядків
- **Мова:** Zig.
- **Призначення:** корінь `zig build-lib`; імпортує ABI v2 (рядок 6) і додає ~40 `pub export fn ..._bytes_copy`, які віддають **opaque-байти** вбудованих через `@embedFile` ресурсів (`lib/*.sens`, `lib/surface/*.lisp`, `packaging/islands-manifest-v1.json`, `contracts/*`).
- **Проходи:** 0 по програмах; кожен `_bytes_copy` — 1 `@memcpy`.
- **Копії:** 1 на кожен виклик (копія ресурсу в буфер Rust) — рядки 25, 36, 54, 62-90, 97, 107, 116, 125, 134, 143, 153, 163, 173, 183, 194, 205, 214, 224, 234, 244, 252, 261, 269, 281, 304-331, 377.
- **Залежності:** `std`, `builtin`, `research/zig-codecs/transport_abi.zig` (рядок 6), `domain_projection_assets.zig` (рядок 278).
- **Тести:** 2 тести вбудовані (`expectOpaqueAssetCopy:381`, `expectDomainProjectionCopy:395`); запускаються через `zig test -lc zig_transport_root.zig` — `.github/workflows/program-bit-measure.yml:33`.
- **У конвеєрі:** **так** — це ціль `build-lib` у `build.rs:154`.

---

## 2. Група B — Rust ABI-адаптер

### B1. `crates/sens-cli/src/zig_transport.rs` — 1628 рядків
- **Мова:** Rust.
- **Призначення:** єдиний Rust-бік стерильного Zig-коридору: конвертує `sens::BinarySourceWord` ↔ ABI-v2-записи `[u32 width][bit×width]` або BE3-трійки `[width,MSB,LSB]`, викликає Zig, перевіряє round-trip. Заголовок (рядки 1-4) прямо: «No local T5/E1 algorithm lives in this module».
- **Проходи/копії по функціях (за кодом):**

| функція | рядок | проходів | копій |
|---|---:|---:|---:|
| `pack_raw_bit_fields` | 70 | 2 (query + write) | 1 |
| `encode_t5m_exact_words_and_restore` | 143 | 1 валідація + Zig(2) + Zig-decode(3) = **6** | **2** (біти → `records:170-176`; `to_vec()` у `decode_t5m_exact_words:249`) |
| `decode_t5m_exact_words` | 202 | Zig-validate(2) + Zig-decode(3) + розбір записів(1) = **6** | 1 (`to_vec:249`) |
| `encode_t5m_direct` | 884 | ≈6 (через `encode_t5m_exact_words_and_restore`) | **4** (source→ExactT5MWord, ExactT5MWord→records, records→restored, restored→source) |
| `decode_t5m_words` | 923 | Zig-validate(2) + Zig-decode(3) + збір `unsupported_widths`(1) + конверсія(1) = **7** | 3 |
| `exact_words_to_be3` | 809 | 1 | 1 (`Vec::with_capacity`+`extend_from_slice:822`) |
| `encode_legacy_t5` | 892 | 1 (BE3) + Zig(2) = 3 | 2 |
| `decode_legacy_t5_words` | 942 | Zig-validate(2) + Zig-decode(1) + розбір(1) = 4 | 1 (`vec![0u8; capacity]:949`) |
| `encode_e1_direct` | 993 | BE3(1) + Zig-encode(2) + **повний `decode_e1_words` для верифікації** (4) = **7** | 3 |
| `decode_e1_words` | 1026 | Zig-decode(1) + розбір(1) = 2 | 1 (`vec![0u8; 4096*3]:1040`) |
| `encode_f3` | 1077 | `decode_t5m_words`(7) + `encode_legacy_t5`(3) + Zig-pack(1) = **11** | ≥6 |
| `decode_f3` | 1112 | Zig-unpack(1) + `decode_legacy_t5_words`(4) + `encode_t5m_direct`(6) = **11** | ≥6 |
- **Залежності:** `sens` (крейт), `#[link(name="sens_zig_transport", kind="static")]` (рядок 16), `zig_transport_assets.rs` (рядок 7). Жодних зовнішніх крейтів.
- **Тести:** **так**, вбудовані: `mod zig_exact_egress_tests` (`:1253`) — 3 тести (`t5_egress_uses_zig_for_exact_roundtrip:1269`, `e1_egress_reenters_only_zig_and_preserves_exact_domain_words:1280`, `t5_egress_blocks_width_bit_and_count_drift:1331`); `mod core1_t5m_d7_inventory_tests` (`:1355`).
- **У конвеєрі:** **так, центральний вузол.** Виклики: `crates/sens-cli/src/bin/sens-trit.rs` (22, 41, 97, 114, 139, 161, 205, 268, 281, 295, 437, 469, 545, 570, 588, 665), `crates/sens-cli/src/repl.rs` (25, 67-93, 1109, 1527), `crates/sens-cli/src/main.rs` (14, 425), `crates/xtask/src/compiler_compile.rs:18` і `crates/xtask/src/compiler_export.rs` (через `compiler_*_source_bytes`).

---

## 3. Група C — Rust-кодеки в `crates/sens/src/`

**Спільне для всієї групи:** 0 тестів `#[test]` у жодному з перелічених файлів (перевірено `grep -c '#\[test\]'`). Єдиний виняток — `research/framed3/rust_codec/senc.rs` (11 тестів).

### C1. `crates/sens/src/universal_frame3.rs` — 364 рядки
- **Мова:** Rust.
- **Призначення:** Envelope E1 (історично S3/v1) — `magic S,3,1 | ULEB count | блоки RAW/REPEAT | CRC32`.
- **Проходи:** `encode:214` — 1 прохід (DP-вибір блоків) + 1 запис = 2. `decode:256` — 1.
- **Копії:** 1 (`Vec<u8>` результату); `Frame3Decoder:344` — потоковий, 1 буфер.
- **Залежності:** `crate::domain_numeric`, `BinaryNumber`, `DomainIdentity`, `Value`, `Text7`, `Rational`, `crate::frame3_v2` (рядок 24).
- **Тести:** немає. CI: `cargo test -p sens universal_frame3` — `universal-frame3-rust.yml:19,97` (0 тестів, exit 0).
- **У конвеєрі:** **ні** для `.sens`. Лише `examples/frame3_f3_bench.rs:8`, `frame3_frame_demo.rs:4`, `frame3_v2_bench.rs:8`, `frame3_v2_paired_bench.rs:16`, `frame3_v3_bench.rs:9`. Публічний псевдонім `sens::envelope_e1` (`lib.rs:44-51`).

### C2. `crates/sens/src/frame3_v2.rs` — 378 рядків
- **Мова:** Rust.
- **Призначення:** Envelope E2 (S3/v2) — E1 + тег GRAMMAR=2 з grammar-rank тілом.
- **Проходи:** `encode_v2:168` — 2; `decode_v2:238` — 1; `Frame3V2Decoder:350` — потоковий.
- **Копії:** 1 (результат).
- **Залежності:** `crate::frame3_grammar` (рядок 20), `universal_frame3`.
- **Тести:** немає. CI: `rustfmt` у `universal-frame3-rust.yml:17`.
- **У конвеєрі:** **ні** (лише examples).

### C3. `crates/sens/src/frame3_domain.rs` — 579 рядків
- **Мова:** Rust.
- **Призначення:** Envelope E3 (S3/v3) — domain-aware носій для Core D1–D10 і явних D24+ (`S3 03 | ULEB count | блоки RAW/REPEAT/NUMERIC_RUN | CRC32`).
- **Проходи:** `encode:377` — 2; `decode:451` — 1.
- **Копії:** 1.
- **Залежності:** `crate::frame3_grammar` (рядок 22), `BinaryNumber`, `DomainIdentity`.
- **Тести:** немає.
- **У конвеєрі:** **ні** (лише `examples/frame3_f3_bench.rs:7`, `frame3_frame_demo.rs:3`, `frame3_v3_bench.rs:8`; публічний псевдонім `sens::envelope_e3`, `lib.rs:60-62`).

### C4. `crates/sens/src/frame3_grammar.rs` — 422 рядки
- **Мова:** Rust.
- **Призначення:** точний rank/unrank D2-граматики (фіксовані `W2:10 … W2:01`, ≤20 внутрішніх бітів).
- **Проходи:** `rank_single_root:224` — 1; `unrank_single_root:309` — 1; `count_inner:215` — 1.
- **Копії:** 1 (`GrammarRank` результат).
- **Залежності:** `BinarySourceWord`.
- **Тести:** немає. CI згадує `cargo test -p sens --test frame3_grammar_rank` (`universal-frame3-rust.yml:20`) — **такої тестової цілі немає** (див. §7).
- **У конвеєрі:** **ні**.

### C5. `crates/sens/src/frame3_micro.rs` — 68 рядків
- **Мова:** Rust.
- **Призначення:** селектор профілю Frame3-Micro виключно за довжиною payload (1→F3M-1 … 5→F3M-5).
- **Проходи:** `frame3_micro_profile:64` — 0 (лише `len()`).
- **Копії:** 0.
- **Залежності:** немає зовнішніх.
- **Тести:** немає.
- **У конвеєрі:** **ні** (лише через `frame3_micro_enumerator`).

### C6. `crates/sens/src/frame3_micro_enumerator.rs` — 849 рядків
- **Мова:** Rust.
- **Призначення:** dense-енумератор F3M-1..4 + префіксно-стабільний F3M-5 (rank ↔ програма).
- **Проходи:** `rank_global:744` — 1; `unrank_global:729` — 1; `encode_expr:797` / `decode_payload:781` — по 1 + перевірка профілю.
- **Копії:** 1 (`Vec<u8>` payload).
- **Залежності:** `crate::frame3_micro`, `crate::frame3_micro_v5` (рядки 19, 26).
- **Тести:** немає. CI кличе `cargo test -p sens frame3_micro_enumerator::tests` (`frame3-one-byte-real-file.yml:29`) — модуля `tests` немає.
- **У конвеєрі:** **ні** (лише `examples/frame3_one_byte_research.rs:13`).

### C7-C9. `frame3_micro_v5.rs` (663), `frame3_micro_v5_lambda.rs` (879), `frame3_micro_v5_lambda_app.rs` (960)
- **Мова:** Rust.
- **Призначення:** розширення 40-бітного простору F3M-5 (v5 — EQ+LAMBDA0; v5λ — de Bruijn лямбди; v5λA — плюс APPLY).
- **Проходи:** по 1 на rank/unrank (`frame3_micro_v5.rs:157/224/319/447`, `..._lambda.rs:639/656`, `..._lambda_app.rs:709/726`).
- **Копії:** 1 (`[u8;5]` — стекова, не купа).
- **Залежності:** `frame3_micro_enumerator`.
- **Тести:** немає. CI кличе `cargo test -p sens frame3_micro_v5::tests` та `..._lambda::tests` (`frame3-one-byte-real-file.yml:24-28`) — таких модулів немає.
- **У конвеєрі:** **ні** (дослідні кандидати; коментарі «Research-only»).

### C10. `crates/sens/src/frame3_small.rs` — 92 рядки
- **Мова:** Rust.
- **Призначення:** обгортка навколо **оригінального Rust F3** (`research/framed3/rust_codec/senc.rs`) з приведенням до канонічного T5-читача.
- **Проходи:** `encode_explicit_small_f3:28` — encode+decode+re-encode = 3; `decode_explicit_small_f3:64` — 2.
- **Копії:** ≥3.
- **Залежності:** `#[path="../../../research/framed3/rust_codec/senc.rs"] mod original_f3` (рядок 10), `crate::{decode_ternary_words, encode_ternary_words, parse_binary_source_words, PhysicalT5Program}` (рядки 11-13).
- **Тести:** немає в модулі. CI кличе `cargo test -p sens frame3_small::tests` (`two-codec-explicit-cli.yml:20`) — модуля немає.
- **У конвеєрі:** **ні.** Модуль під `#[cfg(feature = "rust-f3-reference")]` (`lib.rs:33-35`); коментар `lib.rs:32-33`: «Rust F3 лишається лише test/reference реалізацією … Production-коридор F3C — Zig». Єдиний споживач — `crates/sens/examples/zig_f3c_matched_bench.rs:3`.

### C11. `research/framed3/rust_codec/senc.rs` — 1133 рядки
- **Мова:** Rust.
- **Призначення:** оригінальна незалежна Rust-реалізація F3 rank/unrank (математичний референс для Zig-версії).
- **Проходи:** rank/unrank по 1 + канонічна перевірка.
- **Копії:** 1-2.
- **Залежності:** `std` only (не входить до жодного крейта; підключається через `#[path]`).
- **Тести:** **так** — 11 `#[test]` у самому файлі; плюс `research/framed3/rust_codec/parity.rs` (0 тестів, standalone-бінар) і `run_parity.sh` — запускається `.github/workflows/frame3-two-codec-parity.yml:24`.
- **У конвеєрі:** **ні** для production; **так** у `frame3-two-codec-parity.yml` (ручний `workflow_dispatch`).

### C12. `crates/sens/src/frame3_semantic.rs` — 75 рядків
- **Мова:** Rust.
- **Призначення:** консервативний свідок допустимості виконуваного коду для Frame3-кандидатів (`check_executable_code:24`).
- **Проходи:** 1 (рекурсія по AST). **Копії:** 0.
- **Залежності:** `crate::syntax`, `crate::DomainIdentity`.
- **Тести:** немає. **У конвеєрі:** **ні** (не викликається з CLI; не є кодеком — внесено для повноти, бо належить до F3-родини).

### C13. `crates/sens/src/binary_framing.rs` — 814 рядків
- **Мова:** Rust.
- **Призначення:** self-describing кадр значення (тег/тип/ширина + payload) для хостового ABI; НЕ канонічний `.sens`-payload (заголовок рядки 9-14).
- **Проходи:** `encode_binary_frame:132` — 1; `decode_binary_frame:401` — 1; `encode_binary_program:365` / `decode_binary_program:407` — по 1 на кадр.
- **Копії:** 1 на кадр.
- **Залежності:** `domain_numeric`, `BinaryNumber`, `DomainIdentity`, `Value`, `CoreDomainIdentity`, `Rational`, `Text7`.
- **Тести:** немає.
- **У конвеєрі:** **так** — `crates/sens-embed/src/lib.rs:396` (`encode_binary_frame` для C-ABI каналу значень). Це єдиний Rust-«пакувальник», що реально працює в production-межі.

### C14. `crates/sens/src/outer_envelope.rs` — 364 рядки
- **Мова:** Rust.
- **Призначення:** чернетка зовнішньої оболонки записів #2189.
- **Проходи:** `encode_outer_records:91` — 1. **Копії:** 1.
- **Залежності:** `Value`, `DomainIdentity`.
- **Тести:** немає.
- **У конвеєрі:** **ні.** Модуль під `#[cfg(test)]` (`lib.rs:87-90`), тобто **взагалі не компілюється в реліз**.

### C15. `crates/sens/src/source_packing.rs` — 224 рядки
- **Мова:** Rust.
- **Призначення:** механічний міст «точні слова → `PackedBitstream`» для Zig-коридору.
- **Проходи:** `pack_binary_source_words:155` — 1; `unpack_binary_source_words:199` — 1; `pack_domain_coordinates:71` — 1.
- **Копії:** 1 (бітстрім).
- **Залежності:** `BitPacker`, `PackedBitstream`, `BinarySourceWord`, `DomainCoordinate`.
- **Тести:** немає.
- **У конвеєрі:** **ні** (не викликається з CLI/xtask). Заголовок файлу (рядки 1-4): «ZIG-OWNED … retained only for the staged removal (#5617/#5609). Do not extend it.»

### C16. `crates/sens/src/packed_bits.rs` — 371 рядок
- **Мова:** Rust.
- **Призначення:** контейнер `PackedBitstream` + `BitPacker`, що делегує фізичну емісію в `sens_zig_bitpack_fields`.
- **Проходи:** `BitPacker` — 1 (накопичення) + Zig (3).
- **Копії:** 1 (бітстрім).
- **Залежності:** `crate::zig_transport` (через `sens-cli`? — ні: тут лише FFI-декларація; див. заголовок рядки 1-5).
- **Тести:** немає. **У конвеєрі:** **так** — через `sens-embed` (`lib.rs:396-401`).

### C17. `crates/sens/src/text7.rs` — 332 рядки
- **Мова:** Rust.
- **Призначення:** D7-текстовий wire-кодек (`#t7:`-токен, packed W7, ASCII-проєкція).
- **Проходи:** `to_canonical_wire_token:79` — 1; `from_canonical_wire_token:95` — 1; `to_packed_w7:151` / `from_packed_w7:163` — по 1; `to_source_words:186` / `from_source_words:200` — по 1.
- **Копії:** 1 (`Vec<BinarySourceWord>` або `PackedBitstream`).
- **Залежності:** `BinarySourceWord`, `Bit7`, `BitPacker`, `PackedBitstream`.
- **Тести:** немає в `text7.rs` (2 тести в `text7_projection.rs:148`).
- **У конвеєрі:** **так** — через `sens::Text7` у `mixed_source`/`parser` (D7-літерали в джерелі) і `sens-embed:388`.

### C18. Читачі (не кодеки, але в межах «wire/parse»): 
- `crates/sens/src/source_words.rs` (387) — `parse_binary_source_words:254` (1 прохід, 1 копія `Vec<BinarySourceToken>`).
- `crates/sens/src/canonical_reader.rs` (331) — `parse_canonical_binary:26`, `parse_canonical_packed_words:41`, `parse_canonical_word_sequence:67` (по 1 проходу).
- `crates/sens/src/parser.rs` (813) — `parse:70`, `parse_exact_domain_source:82` (1 прохід, будує `Vec<Expr>`).
- `crates/sens/src/binary_execution.rs` (407) — `PhysicalT5Program:66` (`from_exact_words:78`), `eval_e1_program:399`. Це точка, де фізичні слова стають виконуваною програмою; **не** кодець.
- Тести: немає в жодному з них.

---

## 4. Група D — `crates/xtask/src/`

### D1. `crates/xtask/src/compiler_compile.rs` — 414 рядків
- **Мова:** Rust.
- **Призначення:** транспортний адаптер, що виконує SENS-компілятор (з `lib/compiler-nucleus.lisp`) над SW1-джерелом або фізичним T5M і видає канонічні evidence-байти.
- **Проходи:** `compile_t5m_triplet_bytes:140` — 1 декодування T5M + 1 порівняння + 1 кодування = **3**; `compile_program_data:99` — 1 lowering + 1 wire-encode.
- **Копії:** ≥3 (`decode_t5m_exact_words` → `Vec<ExactT5MWord>`, `wire_encode_program` → `Vec<u8>`, evidence bytes).
- **Залежності (рядки 12-22):** `sens::{compiler_evidence_canonical_bytes, compiler_evidence_from_canonical_bytes, compiler_program_artifact_from_sens, lower_program, lowered_program_to_exact_data, parse_canonical_binary, parse_mixed_exact_domain, sha256_source, verify_compiler_program_artifact_from_sens, wire_decode_program, wire_encode_program, Value}`, `sens_cli::zig_transport::{decode_t5m_exact_words, encode_t5m_exact_words}`, `std::{fs, io, path, process}`.
- **Тести:** немає (0 `#[test]`). Є CLI-рівнева перевірка: `.github/workflows/compiler-nucleus-t5-triplet.yml:151-155` (`cargo xtask compiler-compile --triplet … --out …`).
- **У конвеєрі:** **так** — `crates/xtask/src/main.rs:20` (`Some("compiler-compile")`), CI `compiler-nucleus-t5-triplet.yml:151`.

### D2. `crates/xtask/src/compiler_export.rs` — 263 рядки
- **Мова:** Rust.
- **Призначення:** машинний експорт SENS-owned семантичного запиту компілятора (роль, докази, provenance) у JSON/Markdown.
- **Проходи:** 1 (читання 7 ресурсів через Zig) + 1 (рендер). **Копії:** 7 (`String::from_utf8` на кожен ресурс, рядки 38-70).
- **Залежності (рядки 7-12):** `sens::{compiler_semantic_input_from_sens_with_sources, parse_binary_source_words, sha256_source, Bija3, BinarySourceWord, CompilerLanguageSources, CompilerLoweringRole, CompilerSemanticInput, CoreD4, CoreDomainIdentity}`, `std::path`.
- **Тести:** немає. **У конвеєрі:** **так** — `xtask/src/main.rs:19`, CI `compiler-nucleus-d3-eq-gate.yml:37,40`.

### D3. `crates/xtask/src/encoder_coverage.rs` — 365 рядків
- **Мова:** Rust.
- **Призначення:** генерація маніфесту покриття **x86-64 інструкцій** (`partial` / `not-yet-implemented`) з XED-evidence; **не** SENS-кодець і не транслятор SENS-програм.
- **Проходи:** `admitted_iclasses:197` — 1; `build_coverage:226` — 1; `render:274` — 1. **Копії:** 1 (`String` результату).
- **Залежності:** `std::{collections, fs, path, process::ExitCode}` — жодних крейтів `sens`.
- **Тести:** немає у файлі. **У конвеєрі:** **так** — `xtask/src/main.rs:23` (`generate-encoder-coverage`); у `.github/workflows/*.yml` прямих викликів `cargo xtask generate-encoder-coverage` **немає** (перевірено grep).

---

## 5. Група E — `scripts/` (Python / JS)

У `scripts/` 516 файлів `.py` і **1** `.mjs`. Нижче — ті, що дійсно перетворюють/пакують програми. Решта — аудити, `apply-*-batch.py`, звіти (не є механізмами кодування).

### E1. `scripts/sens_t5_t5m_codec.py` — 266 рядків
- **Мова:** Python 3.
- **Призначення:** незалежний референсний кодек і T5 (legacy), і T5M, плюс D7-UK текстовий шлях.
- **Проходи:** `encode_words:80` — 1 (валідація+емісія); `decode_bytes:93` — 1; `encode_projection:136` — encode(1)+decode(1)+порівняння = 2; `encode_t5m_projection:157` — 2 (з round-trip перевіркою); `decode_t5m_bytes:173` — 1; `encode_typed_domain_words:43` — 2.
- **Копії:** 2-3 (`"2".join(words)` — рядок 86; `list` тритів — рядок 160; `bytes(...)`).
- **Залежності:** `hashlib`, `re` (рядки 11-12) — жодних сторонніх пакетів.
- **Тести:** **немає** (жодного `test_*.py` у репозиторії, що імпортує цей модуль).
- **У конвеєрі:** **так** — `.github/workflows/physical-binary-performance.yml` (єдиний).

### E2. `scripts/migrate-three-pass.py` — 2006 рядків
- **Мова:** Python 3.
- **Призначення:** «трипрохідна» міграція людської `.lisp`-поверхні у фізичний `.sens`: розпізнавання історичних написань → поточні точні домени → D7-текст/числа.
- **Проходи:** задекларовано 3 (`build_three_pass_maps:402`, docstring рядки 1-12 «Passes 2–3 preserve…»); фактично: `strip_comments:153` (1), `tokenize:195` (1), `Parser:256` (1), `build_three_pass_maps:402` (3 таблиці), `encode:1288` (1 рекурсивний), потім **зовнішній** Zig-пакет.
- **Копії:** ≥4 (`list[Tok]`, AST, `text7` cells, вихідні байти; плюс `tempfile` для атомарної публікації).
- **Залежності (рядки 47-59):** `argparse, ast, functools.lru_cache, dataclasses, json, hashlib, math.gcd, os, pathlib, re, signal, tempfile, sys`; модулі репо: `domain_tables` (через `sys.path`), `lib/domains/dN.lisp`, `lib/domain_surface_generated`…, `lib/semantic_registry_generated…`.
- **Тести:** **немає** файлу `tests/test_migrate_t5m_batch.py`, який цитує CI (`compiler-nucleus-t5-triplet.yml:24-26`) — див. §7.
- **У конвеєрі:** **так** — `ci-heavy.yml`, `compiler-nucleus-t5-triplet.yml:35`, `probe-current-block-t5.yml`, `publish-binary-master.yml`.

### E3. `scripts/migrate-t5m-batch.py` — 355 рядків
- **Мова:** Python 3.
- **Призначення:** пакетна міграція `.lisp`→`.sens` через той самий трипрохідний конвертер із fail-closed на нер ratified символьних даних.
- **Проходи:** 2 (читання/валідація, потім делегування `migrate-three-pass`).
- **Копії:** 1 (байти виходу).
- **Залежності:** `migrate_three_pass`, `pathlib`, `json`, `subprocess`.
- **Тести:** немає (див. §7).
- **У конвеєрі:** **так** — `migrate-t5-batch.yml`, `probe-real-block-migration.yml`.

### E4. `scripts/prepare-two-codec-migration.py` — 248 рядків
- **Мова:** Python 3.
- **Призначення:** готує/перевіряє staged-каталог фізичних `.senc`/`.sens` для двокодекової міграції.
- **Проходи:** 1 (обхід `git ls-files`) + 1 (хешування) + 1 (запис).
- **Копії:** 1 на файл.
- **Залежності:** `pathlib`, `json`, `subprocess` (`git`), `hashlib`.
- **Тести:** немає.
- **У конвеєрі:** **так** — `two-codec-explicit-cli.yml:63-68`, `two-codec-migration-rehearsal.yml`.

### E5. `scripts/translate-program.py` — 242 рядки
- **Мова:** Python 3.
- **Призначення:** переклад **назв** program symbols між людськими поверхнями (en/uk/ukr/san) з чинних `lib/domains/dN.lisp`.
- **Проходи:** `registry_rows:36` (1), `translation_map:63` (1), `translate_program:89` (1 по AST).
- **Копії:** 1 (`str` результату).
- **Залежності:** `argparse`, `sys`, `pathlib`, локальний `domain_tables`.
- **Тести:** немає (є `--self-test`? — ні, у цьому файлі немає; є лише в `translate-domain-program.py`).
- **У конвеєрі:** **ні** (0 згадок у `.github/workflows`).

### E6. `scripts/translate-domain-program.py` — 145 рядків
- **Мова:** Python 3.
- **Призначення:** те саме для D1–D5 source-routable поверхонь; саме його описує `docs/program-surface-translator.md`.
- **Проходи:** `rows:18` (1), `translation_map:37` (1), `translate_program:62` (1).
- **Копії:** 1.
- **Залежності:** `argparse`, `sys`, `pathlib`, `domain_tables`.
- **Тести:** немає файлу тестів; `--self-test` — вбудований режим (`main:116`).
- **У конвеєрі:** **ні** (0 згадок у workflows).

### E7. `scripts/d7_symbol_codec.py` — 99 рядків
- **Мова:** Python 3.
- **Призначення:** кодек D7-символів (людська поверхня ↔ 7-бітні клітинки) для генераторів.
- **Проходи:** 1. **Копії:** 1.
- **Залежності:** `pathlib`, `re`, `domain_tables`.
- **Тести:** немає.
- **У конвеєрі:** **так** — `d7-ratified-authority.yml`, `text7-projection.yml`.

### E8. `scripts/sens_t5_spaced_view.py` — 222 рядки
- **Мова:** Python 3.
- **Призначення:** канонічний «розріджений» текстовий вигляд `.sens` (слова через пробіл) з атомарним записом без перезапису.
- **Проходи:** `canonical_view:27` (1), `parse_view:33` (1), `inspect:89` (1 + хеш).
- **Копії:** 1 (`bytes`).
- **Залежності:** `argparse`, `pathlib`, `hashlib`, `os`.
- **Тести:** немає.
- **У конвеєрі:** **так** — `sens-t5-spaced-view.yml`.

### E9. `scripts/zig_codec_bridge.py` — 315 рядків
- **Мова:** Python 3.
- **Призначення:** міст Python→пінned Zig-кодець (`--zig-codec` у міграторах); збирає Zig і виконує `t5-coordinates-*`.
- **Проходи:** 1 (build) + 1 (encode) + 1 (decode) + 1 (порівняння) = 4.
- **Копії:** 2 (вихід у `tempfile`, потім читання).
- **Залежності:** `subprocess`, `hashlib`, `pathlib`, `os`, `shutil`.
- **Тести:** **немає** — README `research/zig-codecs/t5/README.uk.md` посилається на `scripts/test_zig_codec_bridge.py`, якого в дереві немає.
- **У конвеєрі:** **ні** (0 згадок у workflows).

### E10. `scripts/make-portable-web.mjs` — 132 рядки
- **Мова:** JavaScript (Node ESM) — **єдиний** `.mjs` у репозиторії.
- **Призначення:** інлайнить CSS/JS/WASM у один автономний HTML. **Не** кодець і не транслятор SENS-програм.
- **Проходи:** 3 (CSS-посилання, wasm-bindgen JS, WASM-base64) + 1 запис.
- **Копії:** 3 (`html` переписується тричі).
- **Залежності:** `node:fs/promises`, `node:path`, `node:process`.
- **Тести:** немає.
- **У конвеєрі:** **так** — `release.yml`.

### E11. Інші трансформатори в `scripts/` (коротко, бо вони масові)
`admit-t5-migration.py` (420), `migrate-approved-t5m.py` (460), `generate-encoder-coverage-input.py` (158), `check_f3m5_lambda_lexical_reference.py` (150), `guard_t5m_triplet_delta.py`, `refresh-verified-t5m-pair.sh`, `verify-d11-staged-t5m.sh` — усі Python/shell, без тестів, використовуються переважно ручними `workflow_dispatch`.

---

## 6. Група F — `lib/*.lisp`

### F1. `lib/codec-d2.lisp` — 129 рядків
- **Мова:** SENS (українська поверхня).
- **Призначення:** **структурний** кодець D2 — перетворює D2-список у потік маркерів `d2-open/d2-close/d2-sep/d2-dot` і назад; фізичне пакування байтів не робить (рядок 7: «Фізичне пакування байтів належить зовнішньому транспортові»).
- **Проходи:** кодування — 1 рекурсивний прохід по вузлах (`кодек-д2-кодувати-вузол`, рядок 16) через CPS-продовження; декодування — 2 (прохід `кодек-д2-декодувати-вузол:60` + `кодек-д2-розвернути-до:58` для реверсу накопиченого).
- **Копії:** **кожен** `сполучити` будує новий список. `кодек-д2-кодувати-вузол` — 1 `сполучити` на вузол; `кодек-д2-розвернути-до` — 1 на елемент; `кодек-д2-додати-префікс:96` — 1 на елемент. Отже **≥2 нових списки на кожен вузол** (лінійно-квадратична поведінка).
- **Залежності:** лише мовні форми SENS: `як-є`, `за-умовою`, `атом?`, `тотожне?`, `сполучити`, `перше`, `решта`, `функція`, `визначити`. Жодних зовнішніх бібліотек.
- **Тести:** **немає.** У `lib/` файлу `codec-d2.lisp` відповідає `codec-d2.sens` (похідний бітовий перегляд) і тека `lib/codec-d2/`; тесту, що викликає `перевірити-обертання-д2:118`, у дереві не знайдено (grep по `перевірити-обертання-д2` / `кодувати-структуру-д2` поза `lib/codec-d2.*` — 0 збігів).
- **У конвеєрі:** **ні** — не викликається з Rust/CI; це мовна бібліотека, яку треба явно завантажити.

### F2. `lib/compiler-nucleus.lisp` — 788 рядків
- **Мова:** SENS (українська поверхня).
- **Призначення:** **не кодець** — мовне ядро компілятора (57 визначень `визначити`, пошук авторитету за точним доменом, роль/доказ/provenance). Внесено в інвентар, бо файл був у списку завдання.
- **Проходи:** `знайти-авторитет-компілятора:29` — 1 лінійний пошук; `ядро-компілятора:37` — 1.
- **Копії:** 0 у самому пошуку; виклики `сполучити` будують нові списки у гілках побудови артефакту.
- **Залежності:** SENS-форми + `contracts/compiler-nucleus-identity-corpus-v1.tsv`, `contracts/bija3-l1-l5-ratification.lisp`, `contracts/d4-bootstrap-ratification.lisp` (вбудовуються в Zig через `@embedFile`, `zig_transport_root.zig:285-294`).
- **Тести:** опосередковано — `compiler-nucleus-t5-triplet.yml` (самокомпіляція) і `compiler-nucleus-d3-eq-gate.yml`. Прямого тесту файлу немає.
- **У конвеєрі:** **так** — через `xtask/src/compiler_export.rs:38` (`compiler_nucleus_source_bytes()`) і `compiler_compile.rs`.

---

## 7. Група G — поза запитаними місцями, але знайдено (для повноти)

| файл | рядків | мова | роль | у конвеєрі |
|---|---:|---|---|---|
| `research/framed3/rust_codec/senc.rs` | 1133 | Rust | оригінальний Rust F3 rank/unrank (11 тестів) | ні (production), так у `frame3-two-codec-parity.yml` |
| `research/framed3/rust_codec/parity.rs` | 182 | Rust | standalone диференційний двійник (0 тестів, драйвер `run_parity.sh`) | так, `frame3-two-codec-parity.yml:24` |
| `research/framed3/research_codec.py` | 211 | Python | дослідний кодек F3 | ні |
| `research/framed3/adaptive_encoder.py` | 184 | Python | адаптивний байтовий енкодер | ні |
| `research/framed3/grammar_rank_research.py` | 195 | Python | D2 grammar-rank прототип | ні |
| `research/framed3/canonical_d2_rank_research.py` | 176 | Python | канонічний D2 rank | ні |
| `research/framed3/tb33_tail_research.py` | 132 | Python | хвіст T33 | ні |
| `research/framed3/virtual_frame_research.py` | 204 | Python | віртуальна рамка | ні |
| `research/asm-t5m/t5m_pack.S`, `t5m_words.S` | — | асемблер | ручний asm-варіант T5M (для парного бенчу) | ні (лише `run_paired_bench.py`) |
| `research/zig-codecs/tools/t5_corpus_snapshot.py`, `parity_corpus.py`, `ladder_program.py` | 137/89/81 | Python | генерація корпусів для Zig-паритету | так (`zig-t5-parity.yml`) |

---

## 8. Чи є два паралельні маршрути кодування? (T5 vs F3)

**У документах — так, два:** `docs/codec-two-routes-t5-f3-2026-10-11.uk.md` прямо фіксує рішення власника від 11.10.2026 про «два практичні production-маршрути, не три/чотири конкуруючі формати»: **T5** (`.sens`) і **Frame3 Carrier / F3C** (`.senc`, перший байт `0xf3`).

**У коді — теж рівно два *production* маршрути, але з важливим уточненням:** обидва живуть у Zig, і обидва проходять через `zig_transport.rs`. Решта п'ять механізмів (E1, E2, E3, F3M, Rust-F3) — не production.

### Маршрут 1 — T5M, файл `.sens` (дефолт)
- **Реалізація:** `research/zig-codecs/t5m.zig` (`encode:63`, `decode:102`), ABI `transport_abi.zig:119` / `:179`, Rust-обгортка `zig_transport.rs:143` / `:202`, вибір/виклик у `sens-trit.rs:545,570,588` і `repl.rs:1527`.
- **Формат:** 5 тритів (значення 0..242) на байт; трит `2` — роздільник між словами й padding (0..4 у кінці); **немає маркера**, немає довжини в заголовку — EOF визначає довжина файла.
- **Ширина:** довільна точна ширина (W1..W11+), `supportsWidth:45` лише перевіряє `width != 0`.
- **Канонічність:** `t5m.decode` **не** робить повторного перекодування; заборонено лише `byte >= 243` і `padding >= 5` (`:107`, `:117`).
- **Обмеження:** `MAX_PHYSICAL_BYTES = 4 MiB` (`:6`).

### Маршрут 2 — F3C, файл `.senc` (явний, малий)
- **Реалізація:** `research/zig-codecs/f3c/f3c.zig` (`encode:299`, `decode:326`), ABI `transport_abi.zig:324` / `:330`, Rust-обгортка `zig_transport.rs:1077` / `:1112`, CLI `sens-trit.rs:41` / `:22` (команди `encode-f3`, `open-f3`, `decode-f3`, `eval-f3`, `verify-f3-sha256`, `eval-f3-sha256`).
- **Формат:** `[0xf3][rank у base-256, 1..N байт]` (`FRAME_LABEL:19`). Носій **явно маркований**.
- **Що саме ранжується:** не слова, а **трійкова рамка** D2: перші два трити фіксовані `1,0`, останні два `0,1` (`splitFrame:186-188`, `frameTrits:154-156`), всередині — `0/1/2`, без сусідніх `2` (`allowed:27`). Тобто простір звужено структурно, і саме це дає стиск.
- **Ширина:** **лише W1..W9** — `frameTrits:160` відкидає `width == 0 or width > 9`.
- **Обмеження:** `MAX_TINY_T5_BYTES = 16` (`:18`), `FRAME_MAX_TRITS = 128` (`:20`), ранг — `u256` (`:21`).
- **Канонічність:** жорстка, потрійна — після `unrank` перевіряється `canonicalStructure:274` (D2-парсер з балансом дужок і крапки, `Parser:230`), потім `frameTrits` мусить дати ті самі трити, потім `encodeFrame` мусить дати ті самі байти (`decode:333-344`).

### Ключові відмінності в коді (стисло)

| ознака | T5M (`.sens`) | F3C (`.senc`) |
|---|---|---|
| маркер | немає | `0xf3` (`f3c.zig:19`) |
| одиниця кодування | 5 тритів → 1 байт, трит `2` — роздільник | ціла трійкова рамка → один rank у `bucket.width` байтів |
| використання байта | усі 243 значення | повний байт як цифра rank |
| максимальна ширина слова | будь-яка | W1..W9 |
| граничний розмір входу | 4 MiB | 16 байт T5 (`MAX_TINY_T5_BYTES`) |
| канонічність | перевірка байта й хвоста | rank→unrank→re-rank→re-encode (3 перевірки) |
| вибір | завжди | лише якщо `len([0xf3]+body) < len(T5)` (`f3c.zig:311`, `zig_transport.rs:1090`) |
| вкладеність | — | **внутрішній носій — legacy T5**, не T5M (`zig_transport.rs:1084-1085`: `decode_t5m_words` → `encode_legacy_t5`) |
| fail-closed при декодуванні | немає маркера → немає що перевіряти | неправильний маркер/розмір → `Error.WrongCarrier` (`:327`) |

### Третій, «напів-маршрут», який варто назвати окремо
`E1` (`research/zig-codecs/transport/e1.zig` + `e1_writer.zig`) — це **не** третій production-маршрут для `.sens`/`.senc`: він має власне розширення `.e1`, власні CLI-команди `encode-e1` / `eval-e1` (`sens-trit.rs:268`, `:287`) і magic `S3\x01`. Документ `codec-naming-2026-10-12.uk.md` явно відділяє його як «Envelope E1», не F3.

### Розбіжність документів і коду, яку варто зафіксувати
`docs/codec-two-routes-t5-f3-2026-10-11.uk.md` описує F3 як «реалізований у bounded F3 decoder `crates/sens/src/frame3_small.rs`». **У чинному коді production F3C — це Zig** (`f3c/f3c.zig`), а `frame3_small.rs` вимкнено за замовчуванням (`lib.rs:33-35`, `#[cfg(feature="rust-f3-reference")]`). Тобто документ описує попередній стан; актуальний коментар — `lib.rs:32-33`.

---

## 9. Таблиця «механізм → рядків → тести → у конвеєрі»

«Тести: так» = існує виконуваний тест (вбудований або окремий файл), який **реально** містить твердження про цей механізм. «Ні» = 0 тверджень (навіть якщо CI-крок формально існує).

| # | механізм | шлях | мова | рядків | тести | у конвеєрі |
|---|---|---|---:|---|---|---|
| 1 | ABI v2 поверхня | `research/zig-codecs/transport_abi.zig` | Zig | 338 | ні | так |
| 2 | T5M (дефолт) | `research/zig-codecs/t5m.zig` | Zig | 170 | так (`tests.zig:42,63`) | так |
| 3 | legacy T5 | `research/zig-codecs/t5/t5.zig` | Zig | 377 | ні | так (як носій F3C) |
| 4 | T5M3 (15/3) | `research/zig-codecs/t5m3.zig` | Zig | 79 | ні | ні |
| 5 | F3C carrier | `research/zig-codecs/f3c/f3c.zig` | Zig | 411 | ні | так |
| 6 | E1 reader | `research/zig-codecs/transport/e1.zig` | Zig | 158 | ні | так |
| 7 | E1 writer | `research/zig-codecs/transport/e1_writer.zig` | Zig | 218 | ні | так |
| 8 | fields/CRC32 | `research/zig-codecs/transport/fields.zig` | Zig | 113 | ні | так |
| 9 | raw bitpacker | `research/zig-codecs/transport/raw_bitpack.zig` | Zig | 47 | ні | так |
| 10 | Zig CLI t5/t5m/f3c | `research/zig-codecs/transport.zig` | Zig | 455 | ні | ні |
| 11 | Zig-корінь + assets | `zig_transport_root.zig` | Zig | 438 | так (2 тести, `:381,395`) | так |
| 12 | Rust ABI-адаптер | `crates/sens-cli/src/zig_transport.rs` | Rust | 1628 | так (3+ у `:1253`) | так |
| 13 | Envelope E1 (Rust) | `crates/sens/src/universal_frame3.rs` | Rust | 364 | ні | ні |
| 14 | Envelope E2 (Rust) | `crates/sens/src/frame3_v2.rs` | Rust | 378 | ні | ні |
| 15 | Envelope E3 (Rust) | `crates/sens/src/frame3_domain.rs` | Rust | 579 | ні | ні |
| 16 | D2 grammar-rank | `crates/sens/src/frame3_grammar.rs` | Rust | 422 | ні | ні |
| 17 | F3M селектор профілю | `crates/sens/src/frame3_micro.rs` | Rust | 68 | ні | ні |
| 18 | F3M 1–5 енумератор | `crates/sens/src/frame3_micro_enumerator.rs` | Rust | 849 | ні | ні |
| 19 | F3M-5 розширення | `crates/sens/src/frame3_micro_v5.rs` | Rust | 663 | ні | ні |
| 20 | F3M-5λ | `crates/sens/src/frame3_micro_v5_lambda.rs` | Rust | 879 | ні | ні |
| 21 | F3M-5λA | `crates/sens/src/frame3_micro_v5_lambda_app.rs` | Rust | 960 | ні | ні |
| 22 | Rust F3 reference | `crates/sens/src/frame3_small.rs` | Rust | 92 | ні | ні |
| 23 | Оригінальний Rust F3 | `research/framed3/rust_codec/senc.rs` | Rust | 1133 | **так** (11 `#[test]`) | лише ручний CI |
| 24 | F3 admissibility witness | `crates/sens/src/frame3_semantic.rs` | Rust | 75 | ні | ні |
| 25 | value framing (C-ABI) | `crates/sens/src/binary_framing.rs` | Rust | 814 | ні | так (`sens-embed:396`) |
| 26 | outer envelope #2189 | `crates/sens/src/outer_envelope.rs` | Rust | 364 | ні | ні (`#[cfg(test)]`) |
| 27 | packed bitstream міст | `crates/sens/src/source_packing.rs` | Rust | 224 | ні | ні |
| 28 | BitPacker/PackedBitstream | `crates/sens/src/packed_bits.rs` | Rust | 371 | ні | так (`sens-embed`) |
| 29 | D7 wire-кодек | `crates/sens/src/text7.rs` | Rust | 332 | ні | так |
| 30 | physical T5 admission | `crates/sens/src/binary_execution.rs` | Rust | 407 | ні | так |
| 31 | xtask compiler-compile | `crates/xtask/src/compiler_compile.rs` | Rust | 414 | ні | так |
| 32 | xtask compiler-export | `crates/xtask/src/compiler_export.rs` | Rust | 263 | ні | так |
| 33 | xtask encoder-coverage | `crates/xtask/src/encoder_coverage.rs` | Rust | 365 | ні | так (xtask), ні (CI) |
| 34 | Python T5/T5M кодек | `scripts/sens_t5_t5m_codec.py` | Python | 266 | ні | так |
| 35 | трипрохідний мігратор | `scripts/migrate-three-pass.py` | Python | 2006 | ні | так |
| 36 | пакетний мігратор | `scripts/migrate-t5m-batch.py` | Python | 355 | ні | так |
| 37 | staged-готувач | `scripts/prepare-two-codec-migration.py` | Python | 248 | ні | так |
| 38 | перекладач поверхонь (усі) | `scripts/translate-program.py` | Python | 242 | ні | ні |
| 39 | перекладач поверхонь D1–D5 | `scripts/translate-domain-program.py` | Python | 145 | ні | ні |
| 40 | D7-символьний кодек | `scripts/d7_symbol_codec.py` | Python | 99 | ні | так |
| 41 | розріджений вигляд | `scripts/sens_t5_spaced_view.py` | Python | 222 | ні | так |
| 42 | Zig-міст | `scripts/zig_codec_bridge.py` | Python | 315 | ні | ні |
| 43 | HTML/WASM bundler | `scripts/make-portable-web.mjs` | JS | 132 | ні | так |
| 44 | структурний D2-кодек | `lib/codec-d2.lisp` | SENS | 129 | ні | ні |
| 45 | ядро компілятора | `lib/compiler-nucleus.lisp` | SENS | 788 | ні (лише опосередковано) | так |

**Разом:** 45 механізмів; **тести є у 4** (#2, #11, #12, #23); **у чинному конвеєрі — 22**.

---

## 10. Що виглядає застарілим

Усе нижче — перевірені факти, не враження.

### 10.1. CI-кроки, що посилаються на неіснуючі тести

| посилання | де | що насправді |
|---|---|---|
| `cargo test -p sens-cli --test binary_t5m_zig_roundtrip` | `zig-transport-gate.yml:37`, `sens-rust-zig-corridor-guard.yml:29` | **теки `crates/sens-cli/tests/` не існує**; файлу `binary_t5m_zig_roundtrip.rs` немає ніде. Крок падає з «no test target named» |
| `cargo test … sens-trit explicit_f3_codec_roundtrip_is_zig_owned` | `zig-transport-gate.yml:31`, `sens-rust-zig-corridor-guard.yml:27` | такої функції в `sens-trit.rs` немає (є лише `keyboard_w7_…`, `d7_default_cli_…`, `mccarthy_lisp15_…`, `lisp15_pair_name_…`, `t5m_view_inverse_…`, `exact_bit_view_…`) → 0 тестів, exit 0 |
| `cargo test … f3c_physical_ingress_and_egress_require_zig_even_for_valid_bytes` | `zig-transport-gate.yml:34`, `sens-rust-zig-corridor-guard.yml:28` | те саме — функції немає |
| `cargo test … sens-trit original_tiny_f3` | `two-codec-explicit-cli.yml:20` | функції немає |
| `cargo test -p sens frame3_small::tests` | `two-codec-explicit-cli.yml:19` | у `frame3_small.rs` немає `mod tests` |
| `cargo test -p sens frame3_micro_v5::tests` (і `_lambda`, `_lambda_app`, `_enumerator`) | `frame3-one-byte-real-file.yml:24-28` | жоден із цих модулів не має `mod tests` |
| `cargo test -p sens --test frame3_grammar_rank` | `universal-frame3-rust.yml:20` | тека `crates/sens/tests/` існує, але містить лише підтеки `data/` і `fixtures/` — **жодного `.rs`**; цілі `frame3_grammar_rank` немає → «no test target named» |
| `cargo test --locked -p sens --lib exact_d3_frame3_admission_tests` | `universal-frame3-rust.yml:21` | фільтр не збігається ні з чим |
| `python3 tests/test_migrate_t5m_batch.py …` | `compiler-nucleus-t5-triplet.yml:24-26` | **файлу немає**; у `tests/` лише `_guard_probe_fixtures.py` |
| `python3 -m unittest discover -s research/framed3 -p 'test_semantic_redundancy_research.py'` | `universal-frame3-rust.yml:78-80` | **файлу немає** (є `semantic_redundancy_research.py` без префікса `test_`) |
| `zig test research/zig-codecs/t5/t5.zig` / `t5m3.zig` / `f3c` | `zig-ladder-tools.yml:32-34`, `zig-t5-parity.yml:30-32` | 0 `test`-блоків → прогін тривіальний |

### 10.2. Документація, що описує вже неіснуючий код
- `research/zig-codecs/t5/README.uk.md` називає чинною Rust-реалізацією `crates/sens/src/ternary_transport.rs` — **файлу немає**.
- Той самий README посилається на `scripts/test_zig_codec_bridge.py` — **файлу немає**.
- Той самий README заявляє «exhaustive перевірку однословних D1–D9 (1022 значення)» у `t5.zig` — у файлі **0 тестів**.
- `research/zig-codecs/t5m/README.uk.md` посилається на `python3 -m unittest discover -s research/zig-codecs/t5m -p 'test_*.py'` — **файлів немає**.
- `docs/codec-two-routes-t5-f3-2026-10-11.uk.md` називає F3-реалізацією `crates/sens/src/frame3_small.rs` — у коді production F3C у Zig, а `frame3_small` вимкнено feature-флагом.
- `crates/sens/Cargo.toml:26` оголошує feature `rust-t5-reference`, який **не використовується в жодному `.rs`** (`grep 'feature = "rust-t5-reference"'` → 0 збігів), але від нього залежать 9 `[[example]]`-цілей.

### 10.3. Код, вимкнений або недосяжний
- `crates/sens/src/outer_envelope.rs` (364 рядки) — під `#[cfg(test)]` (`lib.rs:87-90`), тобто **не компілюється в реліз** і не має жодного тесту.
- `crates/sens/src/source_packing.rs` (224) — заголовок «retained only for the staged removal (#5617/#5609). Do not extend it»; у CLI не викликається.
- `crates/sens/src/frame3_small.rs` + `research/framed3/rust_codec/senc.rs` (1133) — Rust F3, `#[cfg(feature="rust-f3-reference")]`, єдиний споживач — один bench-example.
- `research/zig-codecs/t5m3.zig` — не імпортується ні з `transport_abi.zig`, ні з `zig_transport_root.zig`; лише `rerun-if-changed` у `build.rs:29`.
- `research/zig-codecs/transport.zig` (455) — окремий Zig CLI, не збирається ні Cargo, ні CI.
- П'ять Rust-модулів F3M (`frame3_micro.rs` 68, `frame3_micro_enumerator.rs` 849, `frame3_micro_v5.rs` 663, `frame3_micro_v5_lambda.rs` 879, `frame3_micro_v5_lambda_app.rs` 960 — разом 3419 рядків) — лише дослідні `examples`, коментарі «Research-only».

### 10.4. Дублювання одного й того самого формату
- **T5M реалізовано тричі:** `research/zig-codecs/t5m.zig` (production), `scripts/sens_t5_t5m_codec.py:157-216` (Python-референс), і `research/asm-t5m/t5m_pack.S` (asm, для бенчу). Усі три мають збігатися побайтово, але жоден тест цього не перевіряє в CI.
- **E1 реалізовано двічі:** Zig (`transport/e1.zig` + `e1_writer.zig`) і Rust (`crates/sens/src/universal_frame3.rs`). Rust-версія не викликається з CLI; Zig-версія — викликається. Ризик розходження форматів реальний і нічим не закритий.
- **F3 реалізовано тричі:** Zig (`f3c/f3c.zig`, production), Rust (`research/framed3/rust_codec/senc.rs` + `frame3_small.rs`, reference), Python (`research/framed3/research_codec.py` + `adaptive_encoder.py`, research).
- **D2 grammar-rank — двічі:** Rust `frame3_grammar.rs` і Python `research/framed3/grammar_rank_research.py` / `canonical_d2_rank_research.py`.

### 10.5. Асиметрія «проходів» у production-шляху
`zig_transport.rs` робить **повний round-trip на кожному енкоді**: `encode_t5m_exact_words_and_restore:143` після Zig-енкоду одразу викликає `decode_t5m_exact_words:202` і порівнює; `encode_e1_direct:993` після Zig-енкоду викликає `decode_e1_words:1026` і порівнює; `encode_f3:1077` — через `decode_t5m_words` + `encode_legacy_t5` + Zig-pack, а Zig-бік `f3c.zig:299` **додатково** робить свій `decode(candidate)` + re-encode. Сумарно `encode_f3` = ~11 проходів по даних на один виклик. Це свідомий fail-closed дизайн (коментарі `zig_transport.rs:1013-1016`), але це саме та ціна, яку варто знати.

---

## 11. Чого в репозиторії немає (прямі відповіді «немає»)

- **Немає** `crates/sens-cli/tests/` — теки не існує.
- **Немає** жодного `.rs` у `crates/sens/tests/` — тека існує, але містить лише `data/` і `fixtures/`. Єдина оголошена Rust-тестова ціль крейта — `build_projection_transfer` (`crates/sens/Cargo.toml:12-14` → `crates/sens/build_support/projection_transfer.rs`).
- **Немає** будь-яких `test_*.py` / `*_test.py` для `scripts/` (є лише в `benchmarks/`, `artifact/`, `benchmarks/language-energy-study/`).
- **Немає** `tests/test_migrate_t5m_batch.py`.
- **Немає** `research/framed3/test_semantic_redundancy_research.py`.
- **Немає** `crates/sens/src/ternary_transport.rs`.
- **Немає** `scripts/test_zig_codec_bridge.py`.
- **Немає** жодного `#[test]` у: `universal_frame3.rs`, `frame3_v2.rs`, `frame3_domain.rs`, `frame3_grammar.rs`, `frame3_micro*.rs`, `frame3_small.rs`, `binary_framing.rs`, `outer_envelope.rs`, `source_packing.rs`, `packed_bits.rs`, `text7.rs`, `canonical_reader.rs`, `source_words.rs`, `parser.rs`, `binary_execution.rs`, `compiler_compile.rs`, `compiler_export.rs`, `encoder_coverage.rs`.
- **Немає** жодного `test`-блоку в Zig-файлах: `t5/t5.zig`, `t5m.zig`, `t5m3.zig`, `f3c/f3c.zig`, `transport/e1.zig`, `transport/e1_writer.zig`, `transport/fields.zig`, `transport/raw_bitpack.zig`, `transport_abi.zig`, `transport.zig`. Єдиний Zig-тест T5M — `research/zig-codecs/tests.zig` (2 тести).
- **Немає** прямого виклику `cargo xtask generate-encoder-coverage` у жодному `.github/workflows/*.yml`.
- **Немає** згадок `translate-program.py` / `translate-domain-program.py` / `zig_codec_bridge.py` у CI.

---

## 12. Обмеження цього інвентарю

1. **Підрахунок проходів і копій — статичний, за кодом.** Інструментального профілю (callgrind, allocator counters) я не запускав: у пісочниці немає ні Zig 0.16.0, ні зібраного `sens-cli`, тож `cargo test`/`zig test` не виконувались. Числа в колонках «проходів»/«копій» — це кількість циклів по даних і алокацій, видимих у тексті функції, з точністю ±1 на межі допоміжних викликів.
2. **«Тести: ні» означає «у файлі немає тверджень»**, а не «механізм ніколи не перевірявся»: він може покриватися наскрізним `.lisp`/`.sens`-тестом у `tests/` (3202 файли), який я не зіставляв із кожним модулем поіменно.
3. **`scripts/` містить 516 `.py`.** Я інвентаризував лише ті, що перетворюють/пакують програми (12 файлів + короткий перелік у §5.11). Решта — аудити, звіти й `apply-*-batch.py`-скрипти редагування джерела.
4. **`vendor/` (5512 файли) і `benchmarks/` (1598) не інвентаризовано** — це сторонній код і вимірювальні стенди, не кодеки репозиторію.
5. **`docs/research/archive-domains-20261011/`** містить архівні копії `crates/sens/src/*` з іншими кодеками (напр. `binary_delimited_transport.rs`, `sens_container_experiment.rs`, `hdlc_transport_experiment.rs`). Я їх **не** включив до інвентарю як «наявні механізми»: це архів, не чинний код. Якщо вони вам потрібні як окремий список — скажіть, зроблю.

---

## Open questions:

1. **Чи вважати «механізмом» архівні кодеки в `docs/research/archive-domains-20261011/`?** Там лежать `binary_delimited_transport.rs`, `sens_container_experiment.rs`, `hdlc_transport_experiment.rs`, `bracket_eof_t5_experiment.rs` — повноцінні кодеки, але в архівному шляху. Я їх виключив як не-чинні.
2. **Чи потрібен інструментальний підрахунок проходів/алокацій** (callgrind / Zig `std.testing.allocator` / Rust `dhat`)? Для цього треба зібрати проєкт: потрібен Zig 0.16.0 і ~35 хв на `cargo build --release`. У цій сесії я їх не запускав.
3. **Чи є CI-кроки з §10.1 навмисно «м'якими»** (тобто фільтр `cargo test <name>` свідомо допускає 0 тестів як «нічого не зламалося»)? З коду це не видно; три з них (`--test binary_t5m_zig_roundtrip`, `--test frame3_grammar_rank`, `python3 tests/test_migrate_t5m_batch.py`) падають жорстко, а не м'яко.
4. **Чи `rust-t5-reference` має бути видалений** чи це запланований залишок під майбутній Rust-референс? У коді немає жодного `#[cfg]` на нього — тільки в `Cargo.toml`.
