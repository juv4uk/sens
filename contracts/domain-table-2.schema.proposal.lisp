; SENS domain-table-2 schema proposal.
; STATUS: PROPOSAL / NOT RATIFIED. Descriptive data only; not an active language contract.
; Authority remains Contract 12.0 until Contract 13 is separately ratified.

(domain-table-2-schema
  (schema . "sens-domain-table/2-proposal")
  (status . proposal)
  (root . domain-table-2)

  ; D1-D11 are function/value/structure domain tables.
  ; D12+ numeric ladder remains a separate numeric contract and reader path.
  (domain-range . (D1 D2 D3 D4 D5 D6 D7 D8 D9 D10 D11))
  (domain-address
    . ((domain-required . true)
       (width-required . true)
       (coordinate . exact-binary-string)
       (leading-zeroes . significant)
       (width-equals-domain-address . true)
       (cross-domain-payload-alias . forbidden)))

  (metadata-required
    . (schema domain width coverage authority manifest provenance))

  (coverage
    . ((complete . every-coordinate-present)
       (sparse . explicit-policy-for-unoccupied-coordinates)
       (implicit-sparse . forbidden)
       (row-order . source-order-preserved-not-semantic)))

  (projection-fields
    . (ук укр san en LISP sym))

  (entry-required
    . (coordinate projections kind provenance))

  (entry-kinds
    . (value structure function derived catalogue reserved))

  ; Required only for entries whose kind/admission makes them callable.
  (callable-fields
    . (signature definition law proof admission dependencies effects capabilities resource-bound))

  (signature
    . ((arity . explicit)
       (parameters . domain-qualified)
       (result . domain-qualified-or-structured)
       (implicit-coercion . forbidden)))

  (definition
    . ((language . SENS-native)
       (representation . inert-SENS-data)
       (host-language-body . forbidden)
       (hidden-native-callback . forbidden)
       (execute-during-read . forbidden)
       (activate-after-validation . true)))

  (authority-and-integrity
    . ((law . explicit-reference)
       (proof . explicit-reference)
       (admission . explicit-status)
       (dependencies . exact-domain-identities)
       (provenance . immutable-source-reference)
       (manifest-digest . sha256)
       (expected-digest-pinned-outside-table . required)
       (self-asserted-authority . insufficient)
       (digest-mismatch . fail-closed)))

  (effects-and-capabilities
    . ((effects . explicit)
       (capabilities . explicit)
       (resource-bound . explicit-for-resource-sensitive-definitions)
       (ambient-host-access . forbidden-by-default)))

  (reader-rules
    . ((root-version . exact)
       (root-form-count . one)
       (row-key-span . original-source-span)
       (projection-payload . ordinary-SENS-data)
       (duplicate-coordinate . reject)
       (wrong-width . reject)
       (mixed-domain . reject)
       (unknown-schema . reject)
       (unknown-field . reject-unless-version-allows-extension)
       (ambiguous-projection . preserve-as-ambiguous-and-reject-source-resolution)
       (row-order . preserve)
       (partial-result-publication . forbidden)))

  (activation-rules
    . ((read . data-only)
       (validate-schema . before-use)
       (verify-manifest . before-use)
       (verify-authority-law-proof . before-use)
       (resolve-dependencies . before-use)
       (verify-admission . before-call)
       (verify-capabilities-and-resource-bounds . before-call)
       (unverified-definition . not-callable)
       (fallback-to-legacy-byte-map . forbidden)))

  (compatibility
    . ((domain-table-1 . read-only-migration-input)
       (domain-table-2 . future-canonical-table-format)
       (t5m . contract-12-historical-after-cutover-only)
       (d12-plus . separate-numeric-ladder)))

  (open-decisions
    . (exact-grammar
       sparse-domain-policy-per-domain
       function-body-subset
       recursion-and-dependency-cycle-policy
       manifest-signature-mechanism
       physical-trit-container)))
