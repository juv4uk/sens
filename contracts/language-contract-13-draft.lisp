; КОНТРАКТ SENS 13.0 — ЧЕРНЕТКА. НЕ РАТИФІКОВАНО.
;
; Це ПРОЄКТ. Він не змінює Contract 12.0, чинний GC-контракт і production
; runtime. Чинним лишається contracts/language-contract-12.lisp, доки власник
; прямо не ратифікує цей файл.
;
; Джерело напрямку: пряма вказівка власника 2026-12-09:
;   «саме важливе готуєм самодостатні таблиці драбини доменів, щоб сам сенс
;    міг їх читати, визначення функцій переносим в ці таблиці, сі ямл має бути
;    простий, швидкий і зрозумілий, готуєм контракт 13, де т5м має стати
;    історією — на зміну буде простий транслятор — який перетворює людські
;    проєкції на трити — без лишнього пакування по 1 байту чи іншого, він
;    пакує всю програму зразу»
;
; ЩО ЦЕЙ ФАЙЛ НЕ РОБИТЬ
;   * не оголошує перехід завершеним;
;   * не видаляє T5M (доки заміна не доведена — правило репозиторію);
;   * не змінює жодної бітової координати доменів (це заборонено прямо);
;   * не містить вигаданих вимірювань. Кожне число має джерело.

(
  (schema . sens-language-contract-13/1)
  (version . "13.0")
  (date . "2026-12-09")
  (status . draft-awaiting-owner-ratification)
  (owner-decision-requested . pending)
  (owner-ratification . ())
  (authority-path . "contracts/language-contract-13-draft.lisp")
  (implementation-completeness . not-asserted)
  (supersedes . ())
  (superseded-by . ())
  (preserves . ("Contract 12.0 semantic identities"
                "D1-D11 ratified resident identities"
                "exact width as part of identity: D1 1 /= D2 01 /= D3 001 /= D4 0001"
                "T5M as historical transport, not deleted before replacement is proven"))

  ; ---------------------------------------------------------------------
  ; K13.1. Таблиці драбини стають самодостатніми.
  ; ---------------------------------------------------------------------
  ; Нинішній стан: lib/domains/d1..d11.lisp, 11 файлів, 2697 рядків,
  ; 2558 рядків таблиць. Колонки: ук, укр, san, en, LISP, sym.
  ; Семантика драбини не змінюється — змінюється лише НОСІЙ.
  (K13.1
    . ((rule . domain-ladder-tables-become-self-sufficient)
       (carrier . yaml)
       (source-of-truth . "lib/domains/yaml/dN.yaml")
       (historical-carrier . "lib/domains/dN.lisp (не видаляти, доки заміна не доведена)")
       (measured-ladder-size . ((files . 11) (table-rows . 2558) (cells . 15348)))
       (measured-conversion . ((domains-converted . 11) (round-trip . byte-identical)))
       (semantic-change . none)))

  ; ---------------------------------------------------------------------
  ; K13.2. Визначення функцій переїжджають у таблиці.
  ; ---------------------------------------------------------------------
  ; ВАЖЛИВО: це рішення ще не ухвалене остаточно. Два варіанти мають різну
  ; ціну, і жоден не є очевидно правильним:
  ;
  ;   A — тіло визначення лежить у таблиці (справжня самодостатність,
  ;       але таблиці ростуть: виміряно +54 % Д5, +81 % Д10, +149 % Д9,
  ;       разом ≈0.60 -> 0.99 МБ);
  ;   B — посилання на тіло (таблиці лишаються 601 КБ, але самодостатності
  ;       немає, і лишається непрямість за іменами).
  ;
  ; Аргумент за явну прив'язку до координати, а не за пошук за іменем:
  ; виміряно, що 21 ім'я трапляється у двох доменах (T — Д1 і Д7,
  ; close — Д2 і Д9, № — Д4, Д6, Д7). Пошук за назвою неоднозначний.
  (K13.2
    . ((rule . function-definitions-move-into-tables)
       (binding-key . exact-coordinate-not-name)
       (name-lookup . forbidden-as-authority)
       (variant . undecided)          ; A (тіло в таблиці) | B (посилання)
       (variant-a-cost . "≈0.60 -> 0.99 МБ на всій драбині")
       (variant-b-cost . "самодостатність неповна")
       (open-defect . "частка Д5:10111 є в проєкції, тіла з таким іменем у джерелах немає")))

  ; ---------------------------------------------------------------------
  ; K13.3. Формат YAML: простий, швидкий, зрозумілий.
  ; ---------------------------------------------------------------------
  ; ГОЛОВНА ПАСТКА, ДОВЕДЕНА ВИМІРЮВАННЯМ.
  ; YAML 1.1 читає числа з провідними нулями як ВІСІМКОВІ:
  ;   00101 -> 65 (а це двійкове 5)
  ;   01010 -> 520 (а це двійкове 10)
  ;   00000 і 0 зливаються в один ключ — рядок таблиці ТИХО ЗНИКАЄ
  ; Гірше: у YAML 1.2 вісімкового синтаксису немає, тож той самий файл
  ; читається по-різному різними парсерами.
  ;
  ; Тому лапки на ключах — не стиль, а семантика.
  (K13.3
    . ((rule . yaml-carrier-must-preserve-exact-keys)
       (key-form . quoted-string)     ; "00101", не 00101
       (unquoted-numeric-key . forbidden)
       (key-alphabet . ("0" "1"))
       (key-width . equals-domain-number)
       (duplicate-key . forbidden)
       (empty-cell . empty-string)
       (validator . "scripts/validate_domain_yaml.py")
       (validator-must-fail-on-unquoted-key . mandatory)
       (cross-parser-consistency . mandatory)
       (measured . ((domains . 11) (validator . PASS) (round-trip . byte-identical)))))

  ; ---------------------------------------------------------------------
  ; K13.4. T5M стає історією.
  ; ---------------------------------------------------------------------
  ; НЕ видаляється, доки заміна не доведена. Це чинне правило репозиторію
  ; («не видаляйте старі кодеки до завершення перевірки їхньої заміни»).
  (K13.4
    . ((rule . t5m-becomes-historical-transport)
       (status . historical-not-deleted)
       (deletion-condition . "replacement proven on the whole corpus")
       (t5m-geometry . "1 byte = 5 trits (base 3, 0..242); trit 2 separates words")
       (single-packing-site . "research/zig-codecs/t5m.zig::appendDigit")
       (known-violation . "Rust duplicates packing geometry: (trits+4)/5 at zig_transport.rs:160-162 and :901")
       (violation-rule . "corridor_axioms.json G6/G7/S2 — Rust holds only opaque bytes")))

  ; ---------------------------------------------------------------------
  ; K13.5. Новий транслятор: людська проєкція -> трити, вся програма зразу.
  ; ---------------------------------------------------------------------
  ; Власник сказав «перетворює людські проєкції на ТРИТИ». Тому носій
  ; лишається тернарним: варіант SNP1-T, а не SNP1-B (двійковий payload).
  ;
  ; КОНТРІНТУЇТИВНИЙ ВИМІР, який варто зафіксувати: прибрати саме
  ; побайтове пакування НЕДОСТАТНЬО. Контрольний варіант «трити лишити
  ; тритами, прибрати розділювачі, додати коди ширин» дав 152 Б проти
  ; 145 Б у T5M на benchmarks/arithmetic.sens — тобто ГІРШЕ.
  ; Справжнє джерело виграшу: T5M витрачає 1 трит на біт (1.585 біта носія).
  (K13.5
    . ((rule . whole-program-ternary-translator)
       (carrier . ternary)            ; вибір власника: «на трити»
       (payload . SNP1-T)
       (binary-payload . not-adopted)
       (unit . whole-program-not-per-byte)
       (word-boundary . width-plane-prefix-code)
       (word-separator-trit . forbidden)
       (header-bytes . 14)            ; magic + version + flags + word_count + width_plane_len
       (measured-width-plane . "1.07 trits per word")
       (measured-size . ((arithmetic.sens . ((t5m . 145) (snp1-t . 131)))
                         (parser.sens . ((t5m . 622) (snp1-t . 466)))
                         (closures.sens . ((t5m . 158) (snp1-t . 131)))
                         (lib/core4.sens . ((t5m . 217779) (snp1-t . 158621)))
                         (whole-corpus . ((t5m . 4027731) (snp1-t . 2958175) (saving-percent . 26.6)))))
       (measured-round-trip . ((files . 1615) (words . 3987875) (mismatches . 0)))
       (non-canonical-encoding . fail-closed)
       (size-ceiling . must-be-restated-in-words-or-bits)))

  ; ---------------------------------------------------------------------
  ; K13.8. Арифметика належить SENS; компілятор її компілює, не переписує.
  ; ---------------------------------------------------------------------
  ; РІШЕННЯ ПРИЙНЯТЕ З ІСТОРІЇ ЛІСПІВ, а не винайдене.
  ;
  ; Кожна реалізація Ліспу, яка переходила на новий носій, мала вибір:
  ; переписати рантайм під носій або КОМПІЛЮВАТИ свій рантайм у носій.
  ; Перший шлях давав дві реалізації тієї самої семантики — і вони завжди
  ; розходилися. Другий лишав семантику в мові.
  ;
  ; Сьогодні CML мусить мати власну арифметику довільної точності в C.
  ; Її немає (c_backend.rs: `struct { int64_t num; int64_t den; } rat;`,
  ; стеля i64 не обходиться, `_Static_assert(sizeof(Value) == 24)`).
  ; Написати другу — означало б отримати ДВІ арифметики SENS.
  ;
  ; Але SENS уже має свою: `crates/sens/src/bignum.rs`, 896 рядків,
  ; НУЛЬ залежностей, шкільні алгоритми (add/sub/mul/div_rem/cmp),
  ; написана вручну саме тому, щоб не тягнути третій бік.
  ;
  ; Тому: компілятор компілює ЦЮ арифметику в цільовий носій. Не пише свою.
  (K13.8
    . ((rule . arithmetic-belongs-to-sens)
       (carrier . "crates/sens/src/bignum.rs")
       (measured . ((lines . 896) (dependencies . 0)
                    (operations . (add sub mul div_rem cmp bit_length to_f64 to_i64))))
       (compiler-must-not-reimplement . mandatory)
       (compiler-must-compile-sens-arithmetic . mandatory)
       (current-violation . "cml/src/c_backend.rs — власна i64-арифметика з названою відмовою на переповненні")
       (historical-precedent . "реалізації Ліспу компілювали свій рантайм у новий носій, а не переписували його")
       (open-question . "чи вистачить шкільних алгоритмів для цільових програм, чи потрібні швидші")))

  ; ---------------------------------------------------------------------
  ; K13.9. Таблиці як основа мови: переносність на пристрій.
  ; ---------------------------------------------------------------------
  ; Власник: «самі таблиці драбини функцій мають стати основою мови;
  ; перекидаєм такі таблиці на ESP32 + маленьке ядро — і вона починає
  ; розуміти все про нашу мову».
  ;
  ; Це вимога до ФОРМАТУ, а не до бажання. Виміряно:
  ;
  ;   YAML як є            1 104 482 Б
  ;   YAML + gzip            133 772 Б  — але потрібен inflate на пристрої
  ;   SDB1 (лексика+семантика) 161 852 Б — нуль розбору, O(1)
  ;   SDB1 + тіла            413 883 Б
  ;
  ; gzip менший, але вимагає розпакувальника й буфера в RAM. ESP32 має
  ; 4 МБ flash і 320 КБ SRAM — RAM дорожча. Тому SDB1: вектор у flash,
  ; індексований кодом (підхід з історії Ліспів на малих машинах).
  (K13.9
    . ((rule . tables-are-portable-language-core)
       (device-format . SDB1)
       (measured . ((yaml . 1104482) (yaml-gzip . 133772)
                    (sdb1-lexicon-and-semantics . 161852) (sdb1-with-bodies . 413883)))
       (no-malloc-on-device . mandatory)
       (no-decompressor-on-device . mandatory)
       (lookup-complexity . O(1))
       (name-storage . flat-pool-with-offset-table)
       (prefix-compression . rejected)  ; дає −59 %, але робить пошук O(n)
       (bodies . optional-layer)        ; 247 КБ, лише для того, хто виконує
       (full-layer-fits-sram . no)      ; 413 КБ > 320 КБ SRAM — читати з flash
       (reader-lines-c . 200)
       (core-lines-c . 251)
       (reader-and-core-compiled . no))) ; NOT_VERIFIED

  ; ---------------------------------------------------------------------
  ; K13.10. Межа: таблиця описує НЕ ВСЮ мову, і це нормально.
  ; ---------------------------------------------------------------------
  ; `crates/sens/src/eval/canon.rs:185` прямо каже:
  ;
  ;     0b100 | 0b011 => None,
  ;
  ; `перше` (car, 100) і `решта` (cdr, 011) мають маршрут ValueCall, але
  ; НЕ мають механізму: вони живуть в оцінювачі, а не в таблиці.
  ;
  ; Це не дефект, а будова: таблиця описує доменні ТОТОЖНОСТІ й механізми,
  ; а car/cdr працюють зі структурою значення, а не з адресою.
  ;
  ; Тому «таблиці як основа мови» має межу, і вона збігається з межею
  ; будь-якого Ліспу: сім примітивів Маккарті живуть у ядрі.
  (K13.10
    . ((rule . tables-describe-identities-not-every-primitive)
       (mccarthy-primitives . ((quote . D3:001) (cond . D3:110)
                               (atom . D3:010) (eq . D3:101) (cons . D3:111)
                               (car . D3:100) (cdr . D3:011)))
       (from-tables . (atom eq cons))
       (from-core . (car cdr))
       (from-evaluator . (quote cond))
       (measured-mechanisms-in-tables . 20)
       (measured-core-implements . 5)
       (unimplemented-refuses-named . mandatory)
       (note . "ядро без car/cdr не здатне ні на що; вони в ядрі назавжди")))

  ; ---------------------------------------------------------------------
  ; K13.11. Компілятор: SENS → C → бінарник.
  ; ---------------------------------------------------------------------
  ; Власник: «компілятор нарешті має компілювати сенс програму» й «сенс не
  ; має залежати від жодних мов».
  ;
  ; Наявний тракт — Rust (`cargo build`). Це залежність. Другий тракт:
  ; SENS → C → машинний код, де кодогенерацію робить системний C-компілятор.
  ;
  ; ЦЕ НЕ НОВА ІДЕЯ — ЦЕ ІСТОРІЯ. Саме так робили Ліспи на малих машинах:
  ; Chicken Scheme, Gambit, ECL, GCL — усі Scheme/Lisp → C. Виграш той
  ; самий, що й тоді: не треба писати бекенд під кожну архітектуру.
  ;
  ; ВИМІРЯНО:
  ;   SENS-вираз → C (дерево статичне) → бінарник x86-64 — виконується
  ;   той самий C → riscv32-freestanding — 8 168 Б, без libc
  ;
  ; ЩО КОМПІЛЮЄТЬСЯ: як-є, за-умовою, функція, визначити, рекурсія,
  ; 5 примітивів.
  ; ЩО НІ: точна арифметика, рядки D9.
  ;
  ; РЕКУРСІЯ: замикання робиться самопосилальним — після зв'язування його
  ; середовище переписується на те, в якому вже є його ім'я. Перевірено:
  ; копія списку з 20 елементів, порядок збережено.
  ;
  ; МЕЖІ, ЯКІ ВІДМОВЛЯЮТЬ НАЗВАНО:
  ;   арена 8 654 комірки — вичерпується на ~900 елементах -> «відмова: ARENA»
  ;   парсер компілятора рекурсивний — глибина вкладеності обмежена Python
  (K13.11
    . ((rule . sens-compiles-through-c)
       (tract . ((source . sens) (intermediate . c) (output . native)))
       (precedent . (chicken-scheme gambit ecl gcl))
       (rust-dependency . optional)   ; не обов'язкова для компіляції
       (measured-host . works)        ; x86-64, виконано
       (measured-device-bytes . 7496) ; riscv32-freestanding
       (measured-device-libc . none)
       (output-hook . sens_out_char)  ; підставний: хост/пристрій
       (compiled . yes)
       (recursion . works)            ; самопосильне замикання
       (arena-cells . 8654)
       (arena-exhaustion . named-refusal)
       (open-question . "точна арифметика; парсер компілятора рекурсивний")))

  ; ---------------------------------------------------------------------
  ; K13.12. SNP1 замінює T5M.
  ; ---------------------------------------------------------------------
  ; Власник: «т5м має стати історією — на зміну буде простий транслятор,
  ; який перетворює людські проєкції на трити, без лишнього пакування по
  ; 1 байту, він пакує всю програму зразу».
  ;
  ; T5M пакує КОЖНЕ СЛОВО ОКРЕМО: 1 трит на біт плюс розділювачі.
  ; SNP1 пакує ВСЮ ПРОГРАМУ одним потоком: площина ширин + площина бітів.
  ;
  ; ВИМІРЯНО на реальних даних:
  ;   координати драбини (2 558 слів): T5M 5 325 Б → SNP1-T 5 066 Б
  ;   атоми 725 тіл (12 436 слів):    T5M 308 913 Б → SNP1-T 213 730 Б
  ;   економія на тілах: 31 %
  ;
  ; ПЕРЕВІРЕНО: Python-пакувальник і C-читач сходяться на всіх 2 558
  ; словах, обидва варіанти (SNP1-B і SNP1-T). Це дві незалежні
  ; реалізації, а не round-trip у собі.
  (K13.12
    . ((rule . snp1-replaces-t5m)
       (format . SNP1)
       (packs . whole-program)        ; не по слову
       (variants . ((snp1-b . binary-payload) (snp1-t . ternary-payload)))
       (measured . ((drabyna-t5m . 5325) (drabyna-snp1t . 5066)
                    (bodies-t5m . 308913) (bodies-snp1t . 213730)))
       (saving-on-bodies . 31-percent)
       (cross-verified . python-and-c-agree)
       (rejects . (bad-magic bad-version unknown-flags bad-crc truncated))
       (t5m-status . history)
       (open-question . "SNP1-T чи SNP1-B як типовий")))

  ; ---------------------------------------------------------------------
  ; K13.6. Що НЕ входить у контракт 13 (межі, щоб не було самовільства).
  ; ---------------------------------------------------------------------
  (K13.6
    . ((does-not-change . ("D1-D11 bit coordinates"
                           "Contract 12.0 semantic identities"
                           "GC contract"
                           "production runtime default"))
       (not-yet-decided . ("function definition carrier: A or B (K13.2)"
                           "whether 'no intermediate frames' also means grammar encoding of D2"
                           "fate of the 1905 old test files"))
       (evidence-rule . "без прогону — planned, не supported")
       (report-rule . "звіт без SHA і команди відтворення — не звіт")))

  ; ---------------------------------------------------------------------
  ; K13.7. Доля старих тестів.
  ; ---------------------------------------------------------------------
  ; Власник сказав «всі старі тести на смітник історії». Виміряно: 1340
  ; Lisp-фікстур + 565 Rust-тестових файлів. Видалення незворотне, тому
  ; усталене рішення — АРХІВУВАТИ, а не видаляти. Зміна — одним словом
  ; власника.
  (K13.7
    . ((rule . old-tests-retire-to-history)
       (measured . ((lisp-fixtures . 1340) (rust-test-files . 565) (total . 1905)))
       (default-action . archive)     ; research/archive/contract-12/
       (deletion . requires-explicit-owner-decision)
       (reason . "видалення незворотне; архів коштує нічого й зберігає можливість відповісти «а як було»")))
)
