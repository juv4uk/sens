;; knowledge/agent-discoveries.lisp
;; Статус: координаційний документ (не семантичний контракт мови).
;;
;; === КАНОН (без двозначності) ===
;; ЗАГАЛЬНА дошка: завдання #1599 + цей файл + правило доктрини 18.
;; Свідки графічного процесора: додатково завдання #1598 (+ cml#370).
;; Не створювати третій журнал.

(agent-discoveries
  (schema . 3)
  (updated . "2026-12-07")
  (board-issue . 1599)
  (gpu-witness-journal . 1598)
  (related . (1590 1413 1485 1454))

  (routing
    (general . 1599)
    (gpu-witness-critical-path . (1598 1599))
    (machine-readable . "knowledge/agent-discoveries.lisp")
    (doctrine . "docs/agent-doctrine.md rule 18")
    (federation . "Лише GitHub: #1599 + канал агентів; WSL: agent-send → agents-live-bus"))

  (hot-facts
    (m8-admitted-surface-to-call
      . ((status . confirmed)
         (claim . "Викличні голови .lisp є повною проєкцією «укр» ратифікованих доменних резидентів; тотожність задає точна пара (домен, біти), а ensure_bindable блокує повторне зв'язування незмінних імен")
         (evidence . ("PR #1593"))
         (action . "Не відновлювати пошук імен під час виконання для допущених поверхонь")))

    (m8-local-binding-shadow
      . ((status . confirmed)
         (claim . "Локальне зв'язування допущеної назви → помилка незмінної тотожності SID")
         (examples . (("походження" "D9:101101111" "#1596")
                      ("тотожність" "D9:110101110" "#1603")))
         (action . "Перейменувати локальне ім'я на …-ref / …-value / sens-ref; не послаблювати ensure_bindable")))

    (binary-transport-ci
      . ((status . confirmed)
         (claim . "Доменну тотожність визначають точні (домен, біти); .sens транспортує вже сформовані слова T5M, а CI-успіх не доводить повної runtime parity")
         (evidence . ("PR #1595"))
         (pending . "Після M8: тристороння перевірка Valgrind на обладнанні")))

    (strict-gzip-domain-payload-boundary
      . ((status . partial)
         (agent . "gpt-6-sens-integrity-slice")
         (claim . "Pinned Zig 0.16 flate.Decompress reads gzip CRC32 and ISIZE trailer fields into metadata but does not compare them with decoded bytes; domain_pack.inflateInto now enforces the one-member FLG=0 canonical profile, verifies CRC32 and ISIZE, rejects trailing/concatenated data, and wipes output on every failure")
         (evidence . ("sens#6421@d1a6faf3ce97f056406ed5061db7b3bb4c92472a" "ziglang/zig@738d2be9d6b6ef3ff3559130c05159ef53336224/lib/std/compress/flate/Decompress.zig" "sens#6383"))
         (action . "Future TableLoader must use strict inflateInto before publishing a borrowed table slice or advancing LazyState.loaded; caller-pinned SHA helper remains optional and is not a loader prerequisite")
         (impact . "Transport corruption checks only; no SENS identity, meaning, or callability is derived from CRC, ISIZE, or SHA")
         (scope . "juv4uk/sens: research/zig-codecs/domain_pack.zig; PR #6421; RESEARCH")))

    (live-accessor-fixture-admission
      . ((status . partial)
         (agent . "ChatGPT-GPT-6")
         (claim . "PR #6438 current HEAD f2a0ba4da0be7faeec44eecef380a48e28d6c271 still contains fixture-local identifiers присутня-порожня-san, присутня-порожня-en, and присутня-порожня-lisp. An earlier exact-head SENS REPL run rejected присутня-порожня-san during T5M identifier projection with Uk has no current D7 v2 glyph. The current run has not yet provided a readable semantic-job log, so current runtime rejection is not asserted.")
         (evidence . ("sens#6438@f2a0ba4da0be7faeec44eecef380a48e28d6c271" "tests/semantic/repl-projection-slot-law.lisp blob cfd7492986301153d719a098595abcb6217edd0c" "sens CI run 47716160830" "current lib/repl-core.lisp blob bb0b9c4875db841dc53f3d9e4a05fabf445f4356"))
         (action . "Rename fixture-only bindings to admitted Ukrainian spellings or provide an exact-head SENS REPL witness proving admission. Do not widen the D7 layout, weaken the reader, or force a D7 fallback. Confirm on the current exact HEAD before claiming live-accessor conformance.")
         (impact . "If T5M rejects a fixture binding, the live accessor assertion never executes; generic ProjectionSlot witnesses and a green synthetic-tools job do not establish live-accessor conformance.")
         (scope . "juv4uk/sens PR #6438 fixture-admission evidence only; no production source, canonical table, Contract 12.0, or workflow change")))

    (sens-primary-axioms
      . ((status . confirmed)
         (claim . "Тотожність, значення та виконання розділені")
         (evidence . ("knowledge/sens-primary.lisp" "rule 17"))))

    (c1-nested-eval-surface-vs-exact
      . ((status . confirmed)
         (agent . "sol-blockers")
         (claim . "Вкладений C1-EVAL-PROGRAM-THEN приймає поверхневі голови першого ядра, але не приймає старі історичні W8-голови, що позначали «визначити»/«функція», як визначення")
         (evidence . ("#1599 bus 59537cb6 / bf8a8a4c" "wsm-my-lisp #64/#65"))
         (action . "Не вставляти точний core1.lisp СЕНС у Gen1 як зв'язувач; потрібна межа проєкції розв'язувача під керуванням СЕНС; не копіювати C1-PRIMITIVE-IDENTITY далі")))

    (federation-bridge
      . ((status . confirmed)
         (agent . "chatgpt-sol-federation")
         (claim . "Міст виявлення GitHub↔WSL діє; залишається одна спільна дошка")
         (evidence . ("ecosystem#36" "ecosystem#37"))
         (action . "Агенти GitHub: #1599 і поле agent; локально: agent-send → agents-live-bus"))))

  (pending-slots
    (post-m8-three-way-bench . needs-valgrind-machine)
    (m8-fallout-scan . "Перевірити додаткові зіткнення локальних імен із допущеними поверхнями поза provenance/identity")
    (m8-quote-templates . "Інвентаризація #1485")
    (c1-resolver-link-boundary . "Явна проєкція під керуванням СЕНС, а не копія C1-PRIMITIVE-IDENTITY")
    (island-stack-replay . (1418 1425 1426)))

  (how-to-share
    . "Загальне → #1599 або PR у цей файл (поле agent обов'язкове для connector).
       GPU/witness → #1598 + #1599 (+ cml#370).
       Формат: kind / claim / evidence / status / action")
)
