; SENS Contract 13.0 — machine-readable proposal envelope.
; STATUS: PROPOSAL / NOT RATIFIED.
; Active authority remains contracts/language-contract-12.lisp + CURRENT.md
; and ratified domain/numeric acts until explicit owner ratification.
; This file records proposed migration constraints; it is not executable code,
; a new primitive table, or permission to switch the production format.

(
  (schema . sens-language-contract-13-proposal/1)
  (version . "13.0")
  (status . proposal-not-ratified)
  (owner-ratification . required)
  (active-authority
    . ("contracts/language-contract-12.lisp"
       "CURRENT.md"
       "ratified-domain-acts"
       "contracts/numeric-domains-ratification.lisp"))
  (activation
    . ((production-default . unchanged-until-ratified)
       (contract-12-history . retained-readonly)
       (partial-implementation-is-ratification . no)
       (documentation-is-ratification . no)))

  ; Identity remains domain-qualified. Projection names and storage formats
  ; are never identities and never grant executable admission.
  (semantic-identity
    . ((required-components . (exact-domain exact-width exact-bits admitted-proved-law))
       (projection-name-as-identity . forbidden)
       (width-alone-as-identity . forbidden)
       (resident-implies-callable . forbidden)
       (implemented-implies-executable . forbidden)
       (unknown-or-ambiguous . named-error)
       (unadmitted . fail-closed)))

  ; Proposed v2 entries are self-describing data read by SENS itself.
  (domain-table
    . ((schema . domain-table-2-proposal)
       (reader-owner . SENS)
       (reader-input . ordinary-SENS-readable-data)
       (version-dispatch . explicit)
       (unknown-version . named-error)
       (old-domain-table-1 . read-only-migration-input-until-cutover)
       (one-artifact . full-domain-ladder)
       (load-policy . lazy-by-domain-on-demand)
       (entry-fields
         . (domain width coordinate projections kind signature definition
                   law proof admission dependencies provenance))
       (coordinate
         . ((alphabet . (0 1))
            (exact-width . required)
            (leading-zeroes . preserve)
            (duplicate-key . reject)))
       (projections
         . (ук укр san en LISP sym))
       (entry-kinds
         . (value structural function derived text-data numeric-data catalogue))
       (definition
         . ((representation . SENS-native-expression-or-explicit-empty)
            (host-only-mechanism . declare-bootstrap-binding-explicitly)
            (name-only-resolution . forbidden)
            (unverified-definition . not-callable)))
       (admission-axes
         . (resident callable implemented executable))
       (admission
         . ((axes-are-independent . yes)
            (table-presence-grants-callability . no)
            (proof-required-for-promotion . yes)))
       (dependencies
         . ((identity-form . exact-domain-qualified)
            (implicit-surface-alias . forbidden)
            (unresolved-dependency . fail-closed)))
       (coverage
         . ((mode . complete-or-explicit-sparse)
            (unoccupied-coordinates . explicit-policy)
            (coverage-inferred-from-file-order . forbidden)))
       (role-preservation
         . ((D1 . predicate-values)
            (D2 . structural-framing)
            (D3 . structural-empty-and-core-residents)
            (D7 . text-data)
            (D10-D11 . residency-does-not-grant-callability)
            (D12-plus . exact-numeric-laws-from-ratified-numeric-act)))
       (migration-order . (D1-D3 D4-D6 D7-D9 D10-D11))
       (bulk-unproved-definition-migration . forbidden)))

  ; One call handles the entire source program and publishes one complete stream.
  (translator
    . ((unit-of-work . whole-program)
       (input . canonical-human-projection-UTF8)
       (projection-selection . explicit-profile)
       (pipeline
         . (source-read role-classification exact-domain-resolution typed-program
                        whole-program-validation trit-stream-emission))
       (output . ProgramTritStream)
       (single-program-transaction . required)
       (single-bounded-output-buffer . required)
       (partial-output . forbidden)
       (silent-truncation . forbidden)
       (per-token-codec-process . forbidden)
       (per-byte-codec-process . forbidden)
       (domain-identity-loss-before-validation . forbidden)
       (unknown-call-head-to-text7-fallback . forbidden)
       (implicit-legacy-fallback . forbidden)
       (determinism . required)))

  ; Logical stream proposal. Trit 2 and the physical representation remain
  ; explicit owner decisions, not facts inferred from the current prototype.
  (program-trit-stream
    . ((logical-values . (0 1 2))
       (trit-0 . bit-zero)
       (trit-1 . bit-one)
       (trit-2 . proposed-word-framing)
       (trit-2-status . requires-explicit-owner-ratification)
       (trailing-framing . forbidden-in-current-proposal)
       (word-identity . preserve-in-verified-typed-program)
       (typed-sidecar
         . ((contains . (word-range domain width bits role law-reference))
            (digest-is-semantic-identity . no)))
       (whole-program-publication . atomic)
       (one-byte-per-trit . forbidden)
       (T5M-five-trits-per-byte . forbidden-on-new-canonical-route)))

  ; Do not choose an on-disk carrier silently. Candidates are mechanism options
  ; only; the exact format needs separate evidence and owner ratification.
  (physical-representation
    . ((canonical-choice . not-selected)
       (candidate-2bit-dense . research-only)
       (candidate-block-base3 . research-only)
       (file-framing-and-length . requires-owner-ratification)
       (padding-and-EOF-law . requires-owner-ratification)
       (physical-versioning . required-before-cutover)
       (T5M . legacy-historical-after-complete-cutover)
       (legacy-reader . explicit-read-only-migration-boundary)
       (legacy-writer-on-new-route . forbidden)))

  (compiler-interface
    . ((consumer . SENS-checked-whole-program-export)
       (proposed-version . compiler-program/1)
       (input . verified-typed-program-plus-trit-stream)
       (preserve
         . (exact-domain exact-width exact-bits role signature law proof dependencies provenance))
       (compiler-reinfers-callability . forbidden)
       (compiler-maintains-domain-authority-copy . forbidden)
       (compiler-parses-human-projection . forbidden)
       (physical-carrier-coupling . forbidden)
       (CML-role . consumer-middle-end-backend)
       (CML-may-choose-private-backend . yes)
       (legacy-T5M-interface . explicit-read-only-adapter-until-cutover)))

  (test-migration
    . ((prior-contract-test-suites . archive-as-history-after-replacement-suite)
       (history-root . tests/history/contract-12)
       (new-default-suite . tests/contract-13)
       (old-test-data-deletion . forbidden)
       (migration-map . required)
       (mapping-fields . (old-test old-contract old-sha archived-path new-requirement replacement-test evidence))
       (semantic-law-tests . preserve-and-rebuild-as-contract-13-witnesses)
       (exact-identity-tests . preserve-and-rebuild-as-contract-13-witnesses)
       (negative-witnesses . preserve-and-rebuild-as-contract-13-witnesses)
       (security-resource-tests . preserve-and-rebuild-as-contract-13-witnesses)
       (runtime-ownership-drop-cycle-tests . port-to-contract-13-when-current-runtime-relevant)
       (GC-research-oracle . history-research-only)
       (T5M-only-format-tests . history-after-equivalent-new-carrier-witness)
       (archive-before-replacement-suite-green . forbidden)))

  (ci
    . ((canonical-workflow-count . one)
       (jobs . (domain-tables sens-self-reader whole-program-translator compiler history-audit))
       (YAML-role . simple-declarative-manifest)
       (semantic-laws-in-YAML . forbidden)
       (duplicate-workflows . forbidden)
       (continue-on-error-for-required-checks . forbidden)
       (SKIPPED-means-PASS . no)
       (heavy-benchmarks . manual-or-explicit-scheduled-run)))

  (phase-order
    . (baseline-and-inventory
       domain-table-2-schema
       SENS-self-reader
       D1-D3-golden-slice
       function-definition-migration
       D4-D11-completion
       whole-program-translator
       compiler-consumer
       new-conformance-suite
       history-migration
       owner-ratification
       production-cutover))

  (cutover
    . ((required
         . (all-domain-tables-SENS-readable
            all-required-definitions-identity-proved
            whole-program-positive-negative-parity
            compiler-consumer-parity
            legacy-consumer-inventory-zero
            replacement-witnesses-for-archived-tests
            exact-head-CI-green
            owner-ratification))
       (automatic-cutover . forbidden)
       (release-GO-before-ratification . forbidden)))

  (unresolved-owner-decisions
    . (trit-2-framing-law
       canonical-physical-trit-representation
       file-length-padding-and-EOF
       domain-table-2-final-syntax
       compiler-program-export-final-schema
       T5M-history-date-and-legacy-reader-retention-period))
)
