; КОНТРАКТ SENS 13.0 — ПРОПОЗИЦІЯ-ПІДГОТОВКА, НЕ РАТИФІКОВАНО.
; Пряме доручення власника у розмові 2026-12-09: готувати контракт 13,
; самодостатні таблиці драбини доменів, простий транслятор цілої програми,
; T5M — в історію, компілятор готувати до майбутнього контракту.
; Цей файл не змінює чинний контракт 12.0, не вмикає production default
; і не ратифікує жодної нової семантики. Семантичні тотожності D1-D11
; і числова драбина D12+ лишаються такими, як у контракті 12.0.

(
  (schema . sens-language-contract-13-proposal/1)
  ; Version is textual contract metadata, never a numeric SENS operand.
  (version . "13.0-proposal-preparation")
  (date . "2026-12-09")
  (status . proposal-preparation-not-ratified)
  (owner-preparation-mandate . "Пряме доручення власника у розмові 2026-12-09: готувати контракт 13")
  (owner-ratification . pending-explicit-owner-decision)
  (authority-path . "contracts/language-contract-13-proposal.lisp")
  (base-contract . ("contracts/language-contract-12.lisp" "12.0"))
  (implementation-completeness . not-asserted)
  (production-default . contract-12-unchanged)
  (would-supersede-if-ratified . ("language-contract.lisp:12.0"))
  (preserves . ("D1-D11 ratified resident identities" "D3:000 empty list" "D1 exact predicate answers" "D12 numeric-first ladder" "exact-width domain identity"))
  (scope . (domain-table-v2 whole-program-translator t5m-legacy compiler-preparation ci-simplicity tests-history))

  ; K13.1. Самодостатня таблиця домену: координати, усі поверхні та закон/тіло в одному файлі.
  (domain-table-v2
    . ((root-form . domain-table-2)
       (law-form . mandatory-second-element-naming-the-derivation-law)
       (row . (exact-bits-string (uk ...) (ukr ...) (san ...) (en ...) (LISP ...) (sym ...) derivation))
       (exact-bits . quoted-string-preserving-width-and-leading-zeros)
       (surface-order . (uk ukr san en LISP sym))
       (surface-count . exactly-6)
       (derivation-variants . ((selector-derived . "(похідна parent-bits-string suffix-bit) with parent||suffix == row-bits")
                                (explicit-body . "(тіло <SENS-форма>) for derived functions defined in the table")
                                (kernel-primitive . "(примітив) binding by coordinate only, no invented body")))
       (self-sufficient . "SENS reader parses the table file directly, coordinates and derivation law are data in the same file, no host generator is semantic authority")
       (new-registry . forbidden)
       (same-domain-tables . "v2 is a successor format of the same lib/domains/dN tables, not a parallel registry")
       (production-use . "v1 tables remain production default until parity gates in K13.7 pass and owner ratifies")
       (d11-pilot . "lib/domains/d11-v2.lisp derived from lib/domains/d11.lisp by selector-suffix-extension")))

  ; K13.2. Простий транслятор цілої програми: людська проєкція одразу в трити одним потоком.
  (whole-program-translator
    . ((input . whole-program-human-projection-lisp)
       (output . trit-stream-of-the-entire-program-then-packed-bytes)
       (passes . one-whole-program-parse)
       (word-separator . single-trit-2-between-domain-words)
       (final-separator . forbidden)
       (packing . "streaming grouping of the whole trit stream, five trits per physical byte during transition")
       (per-unit-padding . forbidden)
       (byte-per-bit-intermediate-expansion . forbidden-in-new-path)
       (host-semantics . forbidden-translator-resolves-only-ratified-domain-words)
       (unknown-head-or-glyph . fail-closed-named-error)
       (physical-format-transition . "packed bytes stay compatible with the existing .sens trit stream until a separate codec change is ratified with corpus remint")))

  ; K13.3. T5M стає історією як окремий інструментарій, не як миттєве видалення кодека.
  (t5m-legacy-transition
    . ((legacy-toolchain . (bootstrap-t5m-mint-routes python-three-pass-migration mint-pair-modes))
       (legacy-status . "history and provenance after parity, no new production dependence")
       (codec-removal . forbidden-until-build-repl-corpus-migrated-and-dual-decode-parity-proven)
       (existing-sens-corpus . preserved-byte-identical-during-preparation)
       (historical-files . archive-only)
       (new-physical-packing-density . "separate ratified codec decision with full corpus remint, not part of preparation")))

  ; K13.4. Компілятор готується до майбутнього контракту без зміни production default.
  (compiler-preparation
    . ((domain-table-loader . "additive v2 loader using the SENS reader, not wired into the production catalog by default")
       (translator-entry . "whole-program packed translator CLI/API next to existing sens-trit verbs")
       (feature-gating . "new paths default-off or additive until K13.7 parity gates pass")
       (production-catalog . "build.rs D1-D10 v1 consumption unchanged in preparation")
       (reader-eval-ownership . "SENS reader and evaluator remain semantic owners, hosts remain mechanism and transport")))

  ; K13.5. CI: один центральний, швидкий автоматичний гейт, важке — лише вручну.
  (ci-simplicity
    . ((central-workflow . ".github/workflows/ci.yml")
       (automatic-surface . "one fast default-members gate on push and pull_request to main")
       (heavy-suites . manual-only-workflow-dispatch-suites-in-the-same-file)
       (benchmarks-in-automatic-gate . forbidden)
       (runners . (ubuntu-24.04 ubuntu-24.04-arm windows-2025))
       (macos . "macos-15 standard image only when separately needed, never macos-14")
       (new-workflow-files . forbidden-for-this-preparation)
       (release-gates . not-weakened)))

  ; K13.6. Старі тести — в історію з provenance, корисні свідки не ховаються.
  (tests-history
    . ((archive-not-deletion . mandatory)
       (archive-form . "dated history directory with manifest: origin path, base SHA, reason")
       (active-semantic-witnesses . preserved-actually-executed)
       (pending-migration-lisp-only . "not stale, never archived as old tests")
       (library-codec-files . "not tests, never moved for lacking test declarations")
       (referenced-benches . "stay until every workflow and script reference is migrated")))

  ; K13.7. Активація — лише після паритету та окремого рішення власника.
  (ratification-and-implementation
    . ((contract-activation . owner-ratification-required)
       (packed-output-parity . "byte-identical packed output against the current route on the admitted corpus")
       (positive-negative-witnesses . "real SENS reader to translator to SENS execution, both polarities")
       (source-sha-and-physical-sha . required)
       (build-repl-corpus-migration . required-before-codec-removal)
       (partial-implementation-is-ratification . no)
       (release-GO . forbidden-until-owner-decision)
       (CI-green-on-old-SHA-is-current-proof . no)))
)
