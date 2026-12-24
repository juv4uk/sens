; SENS LANGUAGE CONTRACT 13 — РАТИФІКОВАНО ВЛАСНИКОМ 2026-12-12.
; Дата проєкту: 2026-12-09. Явне рішення власника: «ратифікуй контракт 13».
; Це нормативний текст Контракту 13. Ім'я файлу «proposal» лишено, щоб не ламати
; читачі й тести; перейменування — окремий крок.
; Чинний виконуваний маршрут (contracts/language-contract-12.lisp, T5M) лишається,
; доки транслятор і компілятор C13 не перейдуть на нього; сумісності зі старим
; власник вимагатиме лише з релізу 1.0.0.
;
; Мета: самодостатня SENS-readable драбина доменів + найменше bootstrap-ядро
; + цілісний Translator + компілятор, який реально компілює SENS-програми.
;
; Domain Table 2 schema design:
; docs/contract-13/DOMAIN-TABLE-2-DRAFT.uk.md
; Coordination and proof ledger:
; juv4uk/sens#6604

(
  (schema . "sens-language-contract-13/1")
  (version . "13")
  (date . "2026-12-09")
  (ratified-date . "2026-12-12")
  (status . ratified-by-owner)
  (artifact-kind . inert-contract-data)
  (executable-program . no)
  (source-role . SENS-readable-metadata)
  (owner-decision-requested . no-decided-2026-12-12)
  (owner-ratification . granted-2026-12-12)
  (production-authority-before-ratification . "contracts/language-contract-12.lisp")
  (supersedes-on-ratification . ("contracts/language-contract-12.lisp"))
  (scope . (
    self-readable-domain-ladder
    table-owned-definitions
    whole-program-trit-translation
    compiler-in-language
    language-self-sufficiency
    evidence-preserving-test-history
    portable-language-image
    embedded-runtime
    frame3-micro-program-numbering))

  ; K13.1 — одна мова, одна semantic authority.
  (semantic-authority
    . ((canonical-language-image . SENS-readable-S-expression)
       (domain-identity . (exact-domain exact-width exact-bits))
       (meaning . (exact-identity ratified-law))
       (projection . address-only-not-identity)
       (alias-inference . forbidden)
       (width-inference . forbidden)
       (unknown . NOT_VERIFIED)
       (default-admission . forbidden)
       (host-language-semantic-registry . forbidden)))

  ; K13.2 — таблиці є виконуваною основою мови.
  (domain-tables
    . ((schema . "sens.domain-table/2")
       (source-of-truth . one-canonical-SENS-language-image)
       (required-row-fields
        . (identity surfaces role kind signature definition law proof
            exact-dependencies independent-states capabilities
            resource-bounds provenance))
       (definition-kinds . (body kernel-binding constant none))
       (independent-states
        . (resident callable implemented executable admitted))
       (unknown-state . NOT_VERIFIED)
       (duplicate-coordinate . reject)
       (ambiguous-projection . reject)
       (missing-dependency . reject)
       (missing-law-or-proof . NOT_VERIFIED)
       (definition-presence-implies-callable . forbidden)
       (yaml-semantic-mirror . forbidden)
       (yaml-build-manifest . allowed)
       (bootstrap-trust-root . external-to-untrusted-image)))

  ; K13.2a — зовнішні можливості не є координатами доменної драбини.
  ; Каталог capability є частиною того самого Language Image.
  (capabilities
    . ((catalog . same-canonical-language-image)
       (identity . stable-versioned-capability-id)
       (domain-coordinate-for-capability . forbidden)
       (required-fields
        . (id surfaces arity request result effect errors permissions
            resource-bounds target-adapters independent-states provenance))
       (independent-states
        . (declared implemented available admitted authorized))
       (domain-entry-reference . exact-capability-id-only)
       (translator-role . capability-call)
       (resolution . capability-catalog-only)
       (host-language-registry-as-semantic-authority . forbidden)
       (adapter-binding . target-specific-transport-only)
       (authorization-source . trusted-runtime-environment)
       (program-self-grants-capability . forbidden)
       (unknown-id . NOT_VERIFIED)
       (missing-target-adapter . NOT_SUPPORTED)
       (denied-request . CAPABILITY_DENIED)
       (raw-file-bytes . platform-adapter-only)
       (UTF8-validation-encode-decode . SENS-owned)
       (current-bootstrap-byte-carrier . exact-integer-list-one-cons-per-byte)
       (current-bootstrap-byte-carrier-status . temporary-not-portable-ABI)
       (input-resource-bounds . (max-file-bytes max-cons-cells max-steps max-stack))
       (over-budget-read . reject-before-result-publication)
       (partial-byte-result-on-error . forbidden)
       (chunked-or-compact-ByteSequence-ABI . pending-owner-ratification)
       (filesystem-byte-transport-is-program-trit-encoding . forbidden)
       (initial-file-capabilities
        . (((id "filesystem.read-bytes/1")
            (surfaces (ук "читати-байти-файла"))
            (request (arity 1) (path utf8-path))
            (result (bytes byte-sequence) (errors (io-error permission-denied)))
            (effect filesystem-read)
            (permissions profile-defined-read-scope)
            (resource-bounds profile-defined-max-bytes)
            (adapters
             ((target host) (binding "sens-host") (state implemented-bootstrap))
             ((target esp32) (binding not-verified) (state NOT_VERIFIED)))
            (states (declared yes) (available host-bootstrap)
                    (admitted pending) (authorized runtime-grant))
            (provenance "crates/sens-host/src/lib.rs"))
           ((id "filesystem.write-bytes/1")
            (surfaces (ук "записати-байти-файла"))
            (request (arity 2) (path utf8-path) (bytes byte-sequence))
            (result (status written-or-error) (errors (io-error permission-denied)))
            (effect filesystem-write)
            (permissions profile-defined-write-scope)
            (resource-bounds profile-defined-max-bytes)
            (adapters
             ((target host) (binding "sens-host") (state implemented-bootstrap))
             ((target esp32) (binding not-verified) (state NOT_VERIFIED)))
            (states (declared yes) (available host-bootstrap)
                    (admitted pending) (authorized runtime-grant))
            (provenance "crates/sens-host/src/lib.rs"))))
       (esp32-adapters . NOT_VERIFIED)))

  ; K13.3 — SENS читає власні таблиці через публічний reader.
  (self-reader
    . ((implementation-owner . SENS)
       (public-entrypoint . required)
       (format-reader . one-canonical-reader)
       (validation-owner . SENS)
       (checks . (schema-version digest coordinate-width leading-zeroes
                   duplicates projections row-shape law proof
                   exact-dependencies admission resources))
       (table-loaded-definition-execution . required)
       (rust-parser-as-self-reader-proof . forbidden)
       (zig-embedded-index-as-self-reader-proof . forbidden)
       (bootstrap-host-bytes . temporary-capability-only)))

  ; K13.4 — Translator транслює ВСЮ програму один раз.
  (translator
    . ((role . projection-to-logical-trits)
       (input . one-complete-human-SENS-program)
       (reader . SENS-public-reader)
       (global-definition-prepass . one-bounded-pass)
       (source-role-resolution
        . (call-head capability-call global-import binder lexical-reference
            quote-data D2-structure D7-text numeric-composition))
       (domain-resolution . canonical-language-image-only)
       (capability-resolution . top-level-capability-catalog-only)
       (identity-preservation . (domain width bits law))
       (capability-identity-preservation . stable-versioned-capability-id)
       (dependency-and-admission-validation . whole-program)
       (output . one-logical-ProgramTritStream)
       (failure . one-structured-error-with-source-span)
       (partial-output-on-error . forbidden)
       (per-token-byte-carrier . forbidden)
       (per-word-byte-carrier . forbidden)
       (T5M-as-logical-input . forbidden)
       (semantic-optimization . forbidden)
       (evaluation-order-change . forbidden)
       (trit-2-meaning . word-separator-closes-every-word)
       (EOF-and-framing . stream-ends-after-last-separator)
       (physical-storage . separate-from-logical-stream)))

  ; K13.5 — компілятор мусить створити й запустити виконуваний файл.
  (compiler
    . ((source-reader . SENS)
       (domain-resolution . SENS)
       (translator . SENS)
       (verification . SENS)
       (compiler-nucleus . SENS)
       (target-backend . temporary-interop-allowed)
       (host-language-frontend . forbidden)
       (host-language-semantic-registry . forbidden)
       (CML-role . temporary-target-backend-only)
       (acceptance-sequence
        . (Ukrainian-SENS-source
           SENS-public-reader
           canonical-language-image
           whole-program-ProgramTritStream
           SENS-verification
           compiler-nucleus
           target-codegen-and-link
           standalone-executable
           actual-executable-run
           independent-SENS-result-and-error-parity))
       (IR-only-proof . insufficient)
       (unrun-binary-proof . insufficient)
       (C0-C1-C2-fixed-point . required-for-self-hosted-cutover)))

  ; K13.6 — мова не має постійно залежати від чужих мов.
  (self-sufficiency
    . ((final-owner . SENS)
       (temporary-roles
        . (BOOTSTRAP REFERENCE RESEARCH MIGRATION LEGACY TEMPORARY_INTEROP))
       (temporary-role-requires
        . (named-scope exact-dependency removal-criterion))
       (permanent-rust-runtime . forbidden-after-cutover)
       (permanent-zig-translator . forbidden-after-cutover)
       (permanent-python-source-pipeline . forbidden-after-cutover)
       (permanent-C-semantic-core . forbidden-after-cutover)
       (permanent-CML-semantic-frontend . forbidden-after-cutover)
       (default-build-without-foreign-toolchain . required-at-final-cutover)))

  ; K13.7 — старі докази зберігаються; нові тести знову доводять інваріанти.
  (test-history
    . ((contract-12-tests . historical-after-migration)
       (archive-path . "tests/history/contract-12/")
       (new-normative-suite . "tests/contract-13/")
       (migration-map . "migration-map.tsv")
       (preserve . (source-sha fixtures outputs logs environment run-url provenance))
       (inline-tests . snapshot-before-removal)
       (semantic-invariant . new-C13-witness-required)
       (old-test-archive-means-invariant-dropped . forbidden)
       (skipped-means-pass . forbidden)
       (cutover-before-replacement-witnesses . forbidden)))

  ; K13.8 — проста та зрозуміла інфраструктура.
  (ci
    . ((canonical-workflow . ".github/workflows/ci.yml")
       (workflow-role . triggers-checkout-dependencies-test-commands-artifacts)
       (yaml-semantic-authority . forbidden)
       (required-suites
        . (domain-image self-reader translator compiler safety-resource conformance))
       (heavy-platform-jobs . explicit-manual-or-scheduled)
       (skipped-status . not-pass)
       (exact-head-checkout . required)))

  ; K13.9 — той самий Language Image має працювати на малому пристрої.
  (portability
    . ((canonical-artifact . versioned-SENS-language-image)
       (same-image-on-desktop-and-ESP32 . required)
       (bootstrap-kernel . minimal-bounded)
       (flash-resident-tables . preferred)
       (dependency-closed-subset-profile . allowed)
       (subset-changes-semantics . forbidden)
       (unsupported-capability . NOT_SUPPORTED)
       (unknown-language-law-or-admission . NOT_VERIFIED)
       (physical-board-proof . required-before-support-claim)
       (desktop-device-image-digest-parity . required)
       (resource-measurements . (flash ram stack steps latency))))

  ; K13.10 — жодного передчасного відключення чинного маршруту.
  (migration-and-cutover
    . ((contract-12-production-route . keep-until-C13-translator-cutover)
       (C13-ratified . 2026-12-12)
       (compatibility-with-C12-and-T5M . owner-requires-only-from-release-1.0.0)
       (T5M . historical-only-after-complete-cutover)
       (all-active-consumers-migrated . required)
       (translator-parity . required)
       (compiler-standalone-executable-parity . required)
       (C0-C1-C2-proof . required)
       (C12-test-history-preserved . required)
       (exact-head-required-ci . pass)
       (owner-ratification . granted-2026-12-12)
       (automatic-fallback-to-T5M . forbidden-after-cutover)))

  ; K13.11 — порядок роботи та координація.
  (coordination
    . ((single-coordination-ledger . "juv4uk/sens#6604")
       (table-reader-owner . "juv4uk/sens#6602")
       (definition-owner . "juv4uk/sens#6603")
       (translator-owner . "juv4uk/sens#6605")
       (compiler-owner . "juv4uk/sens#6606")
       (test-ci-owner . "juv4uk/sens#6607")
       (portable-image-owner . "juv4uk/sens#6620")
       (one-writer-per-overlapping-write-set . required)
       (claim-requires . (real-agent-or-login write-set base-sha test-plan))
       (handoff-requires . (changed-paths candidate-sha checks unresolved-gaps))
       (fake-agent-claims . forbidden)))

  ; K13.12 — Frame3-Micro (F3M, Ф3М): програма як номер, а довжина файла
  ; задає профіль. Автор: AHAPXICT (juv4uk).
  ; Рішення власника 2026-12-24: вписати Ф3М у Контракт 13 і зарезервувати
  ; за ним довжини від 1 до 10 байтів.
  ; Числа записано рядками: голе слово з нулів та одиниць є адресою домену.
  (frame3-micro
    . ((name . "Frame3-Micro (F3M)")
       (author . "AHAPXICT (juv4uk)")
       (extension . ".f3m")
       (role . physical-carrier-not-a-language)
       (decodes-to . the-same-exact-domain-words)
       (execution . the-same-reader-and-evaluator)
       (family-selection . external-route-only)
       (profile-selection . exact-physical-byte-length-only)
       (magic-or-version-byte . forbidden)
       (content-sniffing . forbidden)
       (fallback-to-another-codec . forbidden)
       (assigned-profile-ranks . must-not-be-renumbered)
       (reservation-scope . f3m-family-only)
       (reserved-min-bytes . "1")
       (reserved-max-bytes . "10")
       (assigned-max-bytes . "5")
       (reserved-unassigned-length . reject-until-owner-admits-a-profile)
       (reserved-length-for-another-purpose . forbidden)
       (length-outside-reserve . reject)
       (assigned-profiles
        . (((bytes . "1") (profile . "F3M-1") (ranks . "256")
            (evidence . "all 256 codes executed by the real evaluator")
            (run . "38588276472"))
           ((bytes . "2") (profile . "F3M-2") (ranks . "65536")
            (evidence . "exhaustive encode-decode roundtrip")
            (run . "38194615315"))
           ((bytes . "3") (profile . "F3M-3") (ranks . "16777216")
            (evidence . "sampled roundtrip and executable witness")
            (run . "38195272188"))
           ((bytes . "4") (profile . "F3M-4") (ranks . "4294967296")
            (evidence . "65536 sampled roundtrips and executable witness")
            (run . "38197907496"))
           ((bytes . "5") (profile . "F3M-5") (ranks . "1099511627776")
            (evidence . "65536 sampled roundtrips and executable witness")
            (run . "38234038310"))))
       (research-profiles
        . ((names . ("F3M-5-lambda" "F3M-5-lambda-application"))
           (production-admission . no)
           (waits-for . lexical-reference-law-ratification)))
       (normative-detail . "docs/frame3-micro-length-profiles-2026-10-12.uk.md")))

  ; Рішення власника 2026-12-12: проста таблиця з визначеннями в рядках;
  ; трит 2 — розділювач слова, потік закінчується після останнього розділювача.
  ; Решта пунктів — не умови ратифікації, а робота реалізації; їх закривають
  ; тестами й кодом під час переходу.
  (implementation-open-items
    . (domain-table-2-schema
       canonical-serialization-and-trust-root
       law-and-proof-system
       signature-and-source-role-algebra
       capability-and-resource-schema
       capability-id-and-byte-sequence-type-algebra
       bounded-and-chunked-file-io-ABI
       logical-trit-values-framing-and-EOF
       physical-language-image-layout))

  (ratification-gate
    . ((direct-owner-decision . granted-2026-12-12)
       (replacement-witnesses . tracked-at-cutover)
       (exact-head-ci-pass . tracked-at-cutover)))
)
