# Reconciliation of the 221-row retired semantic coverage ledger

Date: 2026-12-12  
Ledger: \`docs/archaeology/semantic-coverage-ledger-2026-10-14.tsv\`  
This file is evidence accounting only. It is not a SENS semantic authority or an executable oracle.

## Reconciled census

| Scope | Rows | Provenance |
|---|---:|---|
| \`BULK_20261009\` | 190 | Removal commit \`a6f611ca9d58246d48d7aaad32f353778af2daf8\`; \`docs/archaeology/retired-rust-semantic-checks-2026-10-09.md\`; ten archived source files |
| \`TARGETED_20261009\` | 14 | \`docs/research/archaeology/retired-rust-semantic-tests-20261009.uk.md\`; individual targeted retirements |
| \`EVAL_20261009\` | 17 | Retirement commit \`89f429cbea60b27bea847f0ff45b8fc3f293ebf5\`; original evaluator module blob \`7fd13bab1810ee3589e261213e74c3e65a939add\` |
| **Total** | **221** | Three distinct provenance scopes; no duplicate IDs |

The 190 bulk IDs reconcile exactly against ten archived suites: advice 2, forward 41, knowledge 42, mccarthy 34, meta_eval 13, narrate 6, reason 11, understand 9, unify 11, world 21. Every archived test ID is present once. The difference of 31 is exactly 14 targeted rows plus 17 evaluator rows; they are not missing bulk IDs.

All 221 rows remain \`PENDING\`: \`COVERED=0\`, \`EXCLUDED=0\`, \`PENDING=221\`. No status was promoted by this reconciliation.

## The 14 targeted rows

The source blob SHA-1 identifies historical Rust source bytes only. It does not establish a language law.

| Retired ID | Retired source blob SHA-1 | Individual reconciliation |
|---|---|---|
| \`crates/sens/tests/forward.rs::run_multi_supports_test_conditions\` | \`10ca0a6650ffaf4f29878f1930f6722d16d9cd0e\` | Split obsolete donor behavior from current admitted rule semantics; native SENS witness and negative control are absent. |
| \`crates/sens/tests/forward.rs::match_test_condition_succeeds_when_the_expression_is_truthy\` | \`10ca0a6650ffaf4f29878f1930f6722d16d9cd0e\` | Old implicit truthiness is obsolete; surviving claim is exact D1:YES admission to a rule match. Native proof is absent. |
| \`crates/sens/tests/forward.rs::match_test_condition_fails_when_the_expression_is_falsy\` | \`10ca0a6650ffaf4f29878f1930f6722d16d9cd0e\` | Old implicit truthiness is obsolete; surviving claim is that D1:NO suppresses a rule match. Native proof is absent. |
| \`crates/sens/tests/ukrainian_api_docs.rs::istina_i_khyba_ie_imenamy_tyh_samykh_kanonichnykh_znachen\` | \`8f0c0df09f9fcc413cdf1c59aaa7a99e64e07a93\` | Historical t/NIL alias identity is obsolete; any present Ukrainian D1 projection must be proved under the admitted owner mapping. |
| \`crates/sens/tests/ukrainian_api_docs.rs::novi_predykatni_nazvy_i_stari_aliasy_vykonuiutsia_odnakovo\` | \`8f0c0df09f9fcc413cdf1c59aaa7a99e64e07a93\` | Historical aliases do not authorize semantics; current Ukrainian surface routing needs exact-domain SENS evidence and a negative witness. |
| \`crates/sens/tests/mccarthy.rs::property_tests_from_my\` | \`12282c8b2b0825ccc064c1ef2a855b3a9929353b\` | Retired property cohort accepted generic host \`Value::is_truthy()\`; any surviving proposition must be defined and proved in exact D1. |
| \`crates/sens/tests/d3_empty_control.rs::historical_truthiness_rows_cannot_reenter_current_tier1_authority\` | \`e95a6011d0a7c331e0276cf2b22077cf60817527\` | Live anti-regression assertion against reintroducing retired truthiness authority. Keep PENDING pending a claim/negative-witness adjudication; do not mechanically exclude. |
| \`crates/sens/tests/content_store_authority.rs::content_store_semantic_relations_are_owned_by_lisp_witness\` | \`0955eb39dbdc54743155f310ae99aa8da5724512\` | Host content-store relations cannot own language semantics; requires Lisp-owned SENS witness and negative control. |
| \`crates/sens/tests/canon_adversarial.rs::cond_surface_stops_at_the_first_true_clause\` | \`6b8ab8f372a5e8c38d32c49d0c1d9f56cb998025\` | Surviving claim is exact D1-conditioned D3 COND selection/termination; no historical truthiness is admitted. |
| \`crates/sens/tests/world.rs::defmodule_after_world_load_keeps_legacy_reason_in_behavior\` | \`e60b04f091950f278a580ed7df69796b06af5d73\` | Split obsolete reason-in call shape from potentially live world snapshot continuity; native witness/mutant absent. |
| \`crates/sens/tests/mccarthy.rs::native_binary_value_round_trips_through_eval_and_print\` | \`30669582aa5d9e17203d33df14ec8ffecc500c0d\` | Historical host assertion combines binary transport and eval/print behavior; surviving exact-domain claim needs native SENS proof. |
| \`crates/sens/tests/mccarthy.rs::string_less_than_orders_strings_lexicographically\` | \`30669582aa5d9e17203d33df14ec8ffecc500c0d\` | Historical host comparison is not a current string-domain law; admitted domain and result must be proved by SENS. |
| \`crates/sens/tests/compiler_l1_l5_role.rs::sens_l1_l5_derivation_matches_rust_oracle_for_all_d3_identities\` | \`c2489467ed7ad77fcf3ee01c5ed9693bdf1f768b\` | Blob recovered from parent tree of retirement commit \`1c4e3e8a638f3d25ee1a8a0a6f4d415b768cb649\`. Removing the Rust differential oracle does not remove the need for SENS-owned L1-L5/D3 role evidence. |
| \`crates/sens/tests/machine_exact_d5_zerop.rs::exact_d5_zerop_language_law_crosses_only_as_d1\` | \`fbd37e3aaf031516ae05c531a23a3efb21a6fa27\` | Blob recovered from parent tree of retirement commit \`c230eba750b4b6376905cf4f44c0917d290a07f1\`. Historical unqualified numeric operands cannot decide ZEROP; admitted D5 mechanism and exact D1 result need current-domain proof. |

The last two SHA values were recovered from the exact parent trees of the deletion commits and added to the TSV. Both corresponding deleted source blobs have direct Git tree evidence.

## The 17 evaluator rows

These assertions were in the deleted \`single_pass_eval_tests\` module at \`crates/sens/src/eval/mod.rs\`. Source blob: \`7fd13bab1810ee3589e261213e74c3e65a939add\`. Retirement commit: \`89f429cbea60b27bea847f0ff45b8fc3f293ebf5\`. This cohort is not part of the ten archived integration-test files.

| Retired evaluator test ID | Current evidence / exact gap |
|---|---|
| \`single_pass_eval_parsed_expressions_evaluates_preparsed_ast\` | No candidate; prove exact-domain parsed-AST evaluation and one-reader boundary in SENS with a negative control. |
| \`canonical_define_introduces_a_binding\` | No candidate; prove exact-domain DEFINE and subsequent lookup natively. |
| \`binary_sids_dispatch_canon_and_necessary_forms_in_list_head\` | No candidate; historical flat-width dispatch remains retired; prove only domain-qualified admitted call-head routing. |
| \`binary_sids_keep_quote_and_cond_as_syntax\` | Candidate law/mutant bits cover only a narrower D3 QUOTE/CAR/EQ/COND slice; they do not prove the retired meta-eval/radio surface and no native receipt exists. |
| \`canonical_define_and_lambda_support_recursion\` | No candidate; prove admitted recursive closure/definition behavior and a negative case. |
| \`make_macro_is_the_minimal_closure_to_macro_substrate\` | No candidate; prove actual macro substrate through SENS, without host-authored language meaning. |
| \`macros_expand_and_evaluate_correctly\` | No candidate; prove admitted expansion rather than raw-form evaluation. |
| \`macro_expansion_preserves_exact_rationals\` | No candidate; prove exact mathematical-domain preservation during expansion. |
| \`canon_zero_empty_list_evaluates_directly\` | Related \`core-sentinel-null-law.sens\` exists, but no exact negative witness or same-SHA native receipt ties it to this assertion. |
| \`ukrainian_canonical_surface_executes_the_core\` | No candidate; prove current Ukrainian projection to admitted canonical exact-domain identity. |
| \`ukrainian_rest_obeys_proper_list_semantics\` | Same core sentinel candidate is related only; it does not prove Ukrainian CDR surface semantics and has no negative witness/receipt. |
| \`ukrainian_double_projection_reads_the_tree\` | Physical D4 selector witness is domain-level only; it does not execute the Ukrainian nested surface-name projection. |
| \`sanskrit_canonical_surface_executes_the_same_core\` | No candidate; prove Sanskrit projection to the admitted exact-domain core law. |
| \`surfaces_routing_to_function_sids_cannot_be_redefined\` | No candidate; prove canonical surface immutability under a user DEFINE attempt. |
| \`surfaces_routing_to_function_sids_cannot_be_lambda_parameters\` | No candidate; prove canonical function names cannot be shadowed as lambda parameters. |
| \`ordinary_nonregistry_bindings_remain_lexical\` | D4 LAMBDA evidence is narrower than retired DEF-local-add plus call-head routing; requires separate SENS witness, mutant and receipt. |
| \`canonical_resolution_ignores_even_preexisting_environment_shadow\` | No candidate; prove exact-domain canonical resolution against hostile pre-existing environment shadowing. |

## Candidate evidence is not coverage

Four rows have any candidate path, and all four remain PENDING:

| Ledger row | Candidate | Negative | Remaining gap |
|---|---|---|---|
| \`crates/sens/tests/meta_eval.rs::quote_returns_data_unevaluated\` | \`tests/semantic/retired-quote-inert-d3-law.bits\` | \`tests/semantic/retired-quote-inert-d3-mutant.bits\` | Narrow physical D3 quote-data slice only; not the full retired meta-eval assertion; no native execution receipt. |
| \`crates/sens/src/eval/mod.rs::binary_sids_keep_quote_and_cond_as_syntax\` | same law bits | same mutant bits | Same narrow physical slice; no proof of retired meta-eval/radio surface or exact routing; no receipt. |
| \`crates/sens/src/eval/mod.rs::canon_zero_empty_list_evaluates_directly\` | \`tests/semantic/core-sentinel-null-law.sens\` | none | No exact negative witness and no same-SHA native receipt. |
| \`crates/sens/src/eval/mod.rs::ukrainian_rest_obeys_proper_list_semantics\` | \`tests/semantic/core-sentinel-null-law.sens\` | none | Candidate is not an exact Ukrainian CDR surface witness; no negative or receipt. |

The other 217 rows have no candidate witness. A path, bit pattern, Git SHA, Rust test, Python script or TSV row is not a SENS semantic pass.

## COVERED admission rule

A row may be considered for \`COVERED\` only after it has all of the following: an exact claim slice, physical SENS witness, negative SENS witness, candidate Git blob SHA, native run receipt SHA-256, exact native run URL and native run commit SHA. The linked native log must then be inspected. The mechanical checker must continue to print \`semantic_pass=NOT_INFERRED\`; the checker is evidence-accounting glue, not the semantic oracle.

No row is marked COVERED or EXCLUDED by this reconciliation. No Rust behavior is restored. Every unproved semantic claim remains PENDING.
