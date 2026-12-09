# This repo's own Gate work

Claims registry IDs whose "build" is a real, shipped change to this repo's
own governance of itself — `specassay-check-config.yml`, the engine
(`check-traceability.sh`), or its new test suite — once that change has
actually landed (real `@covers` mark or a passing named test, not an
anointment). Anointed backlog is for work not yet started; this spec is
where that same ID lands once it has.

- FR-DOCS-50 — `docs/**`, `README.md`, and `PROMOTION-CONTRACT.md` are back
  in `src_globs` (specassay-check-config.yml itself joined the list too, so
  the config's own `@covers` marks count). Shipped 2026-08-18 in the same
  pass as FR-GATE-40, which is what made restoring them safe.
- FR-GATE-40 — `orphan-covers`/`orphan-test` domain-scoping + code-span/fence
  stripping. Shipped 2026-08-18, proven by `@covers` in
  `check-traceability.sh` and by `extensions/specassay-check/tests/test_gate_40_orphan_scoping.py`.
  - AC-GATE-40 — proven by `test_AC_GATE_40_same_domain_quote_in_inline_span_does_not_orphan`.
  - AC-GATE-41 — proven by `test_AC_GATE_41_own_source_never_self_matches`.
- FR-GATE-50 — manifest emitter dedup on `(id, normpath, line)`. Shipped
  2026-08-18, proven by `@covers` in `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_50_dedupe.py`.
  - AC-GATE-50 — proven by `test_AC_GATE_50_overlapping_src_globs_do_not_double_count`.
- FR-GATE-70 — malformed/bare list-type config keys refuse loudly before
  any scanning, no manifest written. Shipped 2026-08-19, proven by
  `@covers` in `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_70_config_validation.py`,
  including the two real incident configs verbatim.
  - AC-GATE-70a — proven by `test_AC_GATE_70a_inline_array_refuses_before_scanning`.
  - AC-GATE-70b — proven by `test_AC_GATE_70b_bare_key_refuses_before_scanning`.
  - AC-GATE-70c — proven by `test_AC_GATE_70c_absent_key_still_means_none`.
- FR-GATE-30 — `retired`: a genuine fifth status derived only from an
  explicit `**Retires**:` record, never a settable field; v4 freezes at
  four values and moves retired rows to a top-level `retired` list,
  v5beta carries `retired` as a normal fifth row status. Shipped
  2026-08-20, proven by `@covers` in `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_30_retired.py`.
  - AC-GATE-30a — proven by `test_AC_GATE_30a_retired_row_is_first_class_in_v5beta`.
  - AC-GATE-30b — proven by `test_AC_GATE_30b_retired_id_leaves_v4_rows_and_gains_top_level_entry`.
  - AC-GATE-30c — proven by `test_AC_GATE_30c_malformed_retires_no_date_refuses_before_scanning`
    and `test_AC_GATE_30c_malformed_retires_no_id_refuses_before_scanning`.
- FR-GATE-10 — `--matrix`: `coverage.md` + `coverage.svg` re-presenting
  the same run's already-computed data (boundary line written into this
  entry before build: portfolio-snapshot renderer, never a second scan,
  never a second viewer). Shipped 2026-08-22, proven by `@covers` in
  `check-traceability.sh` and `commands/speckit.specassay-check.matrix.md`,
  and by `extensions/specassay-check/tests/test_gate_10_matrix.py`.
  - AC-GATE-10a — proven by `test_AC_GATE_10a_matrix_writes_from_same_run_no_second_scan`.
  - AC-GATE-10b — proven by `test_AC_GATE_10b_family_colors_canonical_order_and_self_dated`
    and `test_AC_GATE_10b_zero_count_status_has_no_bar_sliver`.
  - AC-GATE-10c — proven by `test_AC_GATE_10c_retired_ids_absent_from_matrix_like_v4_rows`.
- FR-GATE-20 — `--portfolio`: `portfolio-snapshot.md` re-presenting the
  same run's already-computed data as `--matrix` (guardrails written into
  this entry before build: names the cold-reader audience explicitly,
  same document-not-viewer boundary as `FR-GATE-10`, "portfolio" scoped
  to this one repo). Shipped 2026-08-22, proven by `@covers` in
  `check-traceability.sh` and `commands/speckit.specassay-check.portfolio.md`,
  and by `extensions/specassay-check/tests/test_gate_20_portfolio.py`.
  - AC-GATE-20a — proven by `test_AC_GATE_20a_portfolio_writes_from_same_run_no_ci_banner`.
  - AC-GATE-20b — proven by `test_AC_GATE_20b_snapshot_names_only_this_repo`.
- FR-GATE-80 — `proofs[]`-population inherits the same execution-verified
  filtering `status_for()`'s own `tested` set already has: when
  `test_results` is configured, a name matching `test_ac_regex` only
  inside a comment (never a real, currently-passing test) no longer
  appears in that ID's `proofs[]`. Shipped 2026-08-22, proven by
  `@covers` in `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_80_proof_filtering.py`.
  - AC-GATE-80 — proven by `test_AC_GATE_80_comment_only_match_excluded_when_test_results_configured`.
- FR-GATE-90 — Parentage: `parent` edges derived from the registry
  document's own heading/section nesting (per-project opt-in,
  `parent_derivation: heading-nesting`), plus a recursive all-rows
  composition rollup. Shipped 2026-08-22, proven by `@covers` in
  `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_90_parentage.py`. Dogfooded
  for real (`specassay-check-config.yml` turns this on): doing so caught
  and fixed a genuine mis-nesting in this repo's own `PRD.md` (several DIG
  ACs sat indented under the wrong FR, invisible while indentation was
  purely cosmetic).
  - AC-GATE-90a — proven by `test_AC_GATE_90a_nested_rows_get_parent_edges`
    and `test_AC_GATE_90a_absence_means_no_edges`.
  - AC-GATE-90b — proven by `test_AC_GATE_90b_rollup_includes_all_depths_not_just_direct_children`.
  - AC-GATE-90c — proven by `test_AC_GATE_90c_rollup_carries_total_alongside_per_status`.
- FR-GATE-100 — Cold-install on-ramp: an empty registry stays green but
  says what to do next (both greenfield and brownfield first mints, as
  runnable commands); the interpreter is detected (`SPECASSAY_PYTHON`,
  `python3`, `python`, each probed for 3.8+) with a one-line install hint
  when none works; the config state is reported at startup every run.
  Shipped 2026-09-03, proven by `@covers` in `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_100_cold_install.py`.
  Verified end to end in a clean `specify init` project the same day:
  empty registry, first mint via the printed command, the expected honest
  refusal, then green.
  - AC-GATE-100a — proven by `test_AC_GATE_100a_empty_registry_stays_green_and_names_the_on_ramp`,
    `test_AC_GATE_100a_populated_registry_keeps_the_plain_ok_line`, and
    `test_AC_GATE_100a_missing_registry_file_points_at_the_on_ramp`.
  - AC-GATE-100b — proven by `test_AC_GATE_100b_falls_back_to_python_when_python3_is_unusable`,
    `test_AC_GATE_100b_no_usable_python_fails_with_one_line_install_hint`, and
    `test_AC_GATE_100b_explicit_override_wins`.
  - AC-GATE-100c — proven by `test_AC_GATE_100c_config_found_is_reported_with_its_path` and
    `test_AC_GATE_100c_config_missing_names_the_file_and_the_copy_command`.
- FR-GATE-110 — A configured `test_results` report carrying no test cases,
  or one the reader cannot parse, refuses the run (exit 2, no manifest)
  instead of being believed as "nothing passed". Shipped 2026-09-16, proven
  by `@covers` in `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_110_nonstock_grammar.py`.
  - AC-GATE-110 — proven by `test_AC_GATE_110_empty_junit_report_is_refused_not_trusted`.
- FR-GATE-120 — Two registry IDs that reduce to the same key under
  separator-insensitive proof matching are reported as an `ambiguous-id-key`
  failure, never resolved by guess. Shipped 2026-09-16, proven by `@covers`
  in `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_110_nonstock_grammar.py`.
  - AC-GATE-120 — proven by `test_AC_GATE_120_ids_differing_only_in_punctuation_are_refused`.
- FR-GATE-130 — `mint-id.sh` refuses to compose an ID the configured
  `id_regex` does not admit, naming the grammar and the ID it declined,
  rather than issuing scope the Gate will reject. Shipped 2026-09-16, proven
  by `@covers` in `mint-id.sh` and by
  `extensions/specassay-check/tests/test_gate_110_nonstock_grammar.py`.
  - AC-GATE-130 — proven by `test_AC_GATE_130_mint_refuses_rather_than_emit_an_id_the_grammar_rejects`.
- FR-GATE-140 — A task is one logical line to every scan, however many
  physical lines it occupies: a soft-wrapped `**Carries**:` list carries what
  it would carry unwrapped, and the mark counts wherever in the task it sits.
  Ruled fold rather than refuse, because refusing would make an author break
  their wrapping to satisfy the parser, the same defect already recorded in
  `scripts/check-doc-versions.py`. Shipped 2026-09-20, proven by `@covers` in
  `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_140_wrapped_carries.py`.
  - AC-GATE-140 — proven by `test_AC_GATE_140_wrapped_carries_reads_the_same_to_both_scans`,
    `test_AC_GATE_140_wrapping_a_carries_list_changes_no_verdict`,
    `test_AC_GATE_140_a_wrapped_task_is_not_a_silent_gap`, and
    `test_AC_GATE_140_a_carries_mark_on_a_continuation_line_is_found`.
- FR-GATE-150 — A line ending is not a verdict. Files the Gate writes and reads
  again are written with `\n` and read with `\r` stripped, at both ends, so a
  project reaches the same verdict on Windows as on Linux. Shipped 2026-09-24,
  proven by `@covers` in `check-traceability.sh` and by
  `extensions/specassay-check/tests/test_gate_150_crlf_handoff.py`.
  - AC-GATE-150 — proven by `test_AC_GATE_150_crlf_handoff_does_not_invent_untraced_scope`,
    `test_AC_GATE_150_crlf_handoff_keeps_the_row_proven`, and
    `test_AC_GATE_150_crlf_does_not_fabricate_uncovered_proof`.
  - AC-GATE-150b — proven by `test_AC_GATE_150b_a_config_checked_out_with_crlf_reads_the_same`.
- FR-GATE-160 — A registry row can name who authored it: `authorship`, one of
  `case`, `design`, `retrospective`, `constitution`, declared on the registry
  line as `**Authorship**: <value>` and carried on the v5 row beside `origin`,
  which keeps its own meaning (where the row lives). Shipped 2026-09-30, proven
  by `@covers` in `check-traceability.sh` and `thread-report.py` and by
  `extensions/specassay-check/tests/test_gate_160_authorship.py`.
  - AC-GATE-160 — proven by `test_AC_GATE_160_declared_authorship_reaches_the_v5_row`
    and `test_AC_GATE_160_origin_is_unchanged_on_every_row`.
  - AC-GATE-160b — proven by `test_AC_GATE_160b_a_value_outside_the_four_fails_naming_it`.
  - AC-GATE-160c — proven by `test_AC_GATE_160c_an_unassigned_row_warns_and_does_not_fail`.
  - AC-GATE-160d — proven by `test_AC_GATE_160d_the_report_sentence_counts_by_authorship`
    and `test_AC_GATE_160d_the_report_sentence_says_how_many_are_unassigned`.
- FR-GATE-170 — A Carries mark must name what it carries: one or more registry
  IDs, or exactly `none` for a line that carries no promise. Any other non-ID
  value fails, naming the task and the value. `none` lines are counted and
  reported. Shipped 2026-10-01, proven by `@covers` in `check-traceability.sh`
  and `thread-report.py` and by
  `extensions/specassay-check/tests/test_gate_170_carries_value.py`.
  - AC-GATE-170 — proven by `test_AC_GATE_170_an_id_list_passes_even_with_prose_after_it`.
  - AC-GATE-170b — proven by `test_AC_GATE_170b_the_word_none_passes_and_is_counted`.
  - AC-GATE-170c — proven by `test_AC_GATE_170c_tbd_fails_naming_the_task_and_the_value`
    and `test_AC_GATE_170c_an_empty_carries_value_fails`.
  - AC-GATE-170d — proven by `test_AC_GATE_170d_the_report_says_how_many_carry_no_promise`
    and `test_AC_GATE_170d_the_report_says_nothing_when_none_carry_nothing`.
- FR-THREAD-10 — The Thread Report's display contract: one verdict line with
  the non-zero counts, every moved row stated once in a family table carrying
  both the move and the state, unmoved rows footnoted by status rather than
  listed, everything else inside a `<details>` — and two things that never
  fold, *Intent Changed* and a required human tick. Shipped 2026-09-17, proven
  by `@covers` in `thread-report.py` and by
  `extensions/specassay-check/tests/test_thread_report_display.py`.
  - AC-THREAD-10 — proven by `test_AC_THREAD_10_verdict_line_carries_the_counts_a_reader_came_for`,
    `test_AC_THREAD_10_a_moved_row_is_reported_once_not_twice`,
    `test_AC_THREAD_10_unchanged_rows_are_footnoted_with_their_states_not_listed`,
    `test_AC_THREAD_10_receipts_render_folded_and_verbatim`,
    `test_AC_THREAD_10_intent_changed_is_never_folded`, and
    `test_AC_THREAD_10_a_required_human_tick_stays_outside_the_fold` — one per
    clause of the criterion, so a break names the clause it broke.
- FR-DOCS-70 — A version number in a governed document declares which kind of
  claim it is making, and the check refuses one that does not: unclassified
  tokens, current claims that do not equal the version being cut, dated
  observations past their age threshold, and quoted ranges that disagree with
  the bundle manifest. Shipped 2026-09-18, proven by `@covers` in
  `scripts/check-doc-versions.py` and by `tests/test_doc_versions.py`.
  - AC-DOCS-20 — proven by `test_AC_DOCS_20_a_bare_version_number_in_prose_is_refused`,
    `test_AC_DOCS_20_every_classification_is_accepted`,
    `test_AC_DOCS_20_a_current_claim_naming_the_wrong_version_is_refused`,
    `test_AC_DOCS_20_a_dated_observation_too_far_behind_is_refused`,
    `test_AC_DOCS_20_a_recent_dated_observation_warns_without_refusing`,
    `test_AC_DOCS_20_a_stated_reason_keeps_an_old_observation`, and
    `test_AC_DOCS_20_a_quoted_range_must_match_the_bundle` — one per clause, so
    a break names the clause it broke.
- FR-GATE-180 — A fenced registry line is a quotation, not a mint, in every
  reader of the registry. Shipped 2026-10-02, proven by `@covers` in
  `lib-def-line.sh`, `check-traceability.sh` and `mint-id.sh`, and by
  `extensions/specassay-check/tests/test_gate_180_fenced_registry_line.py`.
  - AC-GATE-180 — proven by `test_AC_GATE_180_a_fenced_row_is_not_a_promise`.
  - AC-GATE-180b — proven by `test_AC_GATE_180b_a_fenced_row_does_not_move_the_next_mint`.
- FR-THREAD-20 — The comment speaks in requirements, tests and pull requests, and
  the verdict line says the next action in three states. Shipped 2026-10-02,
  proven by `@covers` in `thread-report.py` and by
  `extensions/specassay-check/tests/test_thread_report_display.py`.
  - AC-THREAD-20a — proven by `test_AC_THREAD_20a_a_clean_pass_reads_ready_to_review`,
    `test_AC_THREAD_20a_a_reworded_requirement_needs_a_person`,
    `test_AC_THREAD_20a_a_required_tick_needs_a_person`, and
    `test_AC_THREAD_20a_a_refusing_gate_says_do_not_merge_yet` — one per state,
    plus the one that proves a refusal outranks the amber state. Amended
    2026-11-28 and proven for the two new cases by
    `test_AC_THREAD_20a_an_added_or_a_retired_requirement_needs_a_person`.
  - AC-THREAD-20b: amended 2026-11-28, proven by
    `test_AC_THREAD_20b_no_house_word_appears_anywhere_in_the_comment`
    and `test_AC_THREAD_20b_the_footer_carries_no_glossary`.
  - AC-THREAD-20c — proven by `test_AC_THREAD_20c_every_count_of_one_agrees_in_number`.
  - AC-THREAD-20d — proven by `test_AC_THREAD_20d_a_required_tick_keeps_the_shape_the_workflows_match`.
  - AC-THREAD-20e: proven by `test_AC_THREAD_20e_the_title_line_is_the_name_and_the_plain_line`,
    which reads the title in three shapes of report and looks for the old name in all of each.
  - AC-THREAD-20f: proven by `test_AC_THREAD_20f_the_footer_says_what_blocks_and_what_never_does`.
  - AC-THREAD-20g: proven by `test_AC_THREAD_20g_the_footer_hint_prints_no_configuration_key`,
    whose negative control is the tick line that still ends in its key.
  - AC-THREAD-20h: proven by
    `test_AC_THREAD_20h_a_change_to_the_requirements_is_marked_under_the_verdict`,
    `test_AC_THREAD_20h_a_change_to_code_alone_is_not_marked`, which is the
    negative control, and
    `test_AC_THREAD_20h_on_a_refused_run_the_refusal_is_still_named_first`.
  - AC-THREAD-20i: proven by six tests named `test_AC_THREAD_20i_…`: the owner
    named, the verb agreeing with two owners and with three, the last matching
    pattern, the first of the three places, a registry in a subdirectory, and
    `test_AC_THREAD_20i_with_no_owner_to_name_the_line_is_whole`, which holds
    the four ways to have no owner.
  - AC-THREAD-20j: proven by
    `test_AC_THREAD_20j_a_row_with_nothing_to_point_at_says_none` and
    `test_AC_THREAD_20j_the_comments_own_words_carry_no_em_dash`.
  - AC-THREAD-20k: proven by
    `test_AC_THREAD_20k_the_job_that_posts_the_comment_is_named_for_it`, in
    `test_cold_30_ci_workflow.py`, which reads both workflows.
- FR-THREAD-30 — A red report says what refused, by kind and count, in the
  first line under the verdict, and a report on a project with objectives says
  what the case defines. Shipped 2026-11-25 in 0.6.1, proven by <!-- specassay:provenance -->
  `extensions/specassay-check/tests/test_thread_30_red_says_why.py`.
  - AC-THREAD-30a — proven by
    `test_AC_THREAD_30a_a_red_report_names_the_refusal_and_counts_it`, which
    reproduces the nine-duplicate shape that minted the row,
    `test_AC_THREAD_30a_several_kinds_lead_with_the_biggest`,
    `test_AC_THREAD_30a_one_refusal_reads_as_one` and
    `test_AC_THREAD_30a_a_green_report_says_nothing_of_refusals`.
  - AC-THREAD-30b — proven by
    `test_AC_THREAD_30b_the_comment_says_what_the_case_defines`,
    `test_AC_THREAD_30b_a_superseded_objective_is_counted_as_superseded`,
    `test_AC_THREAD_30b_no_objectives_means_no_sentence` and
    `test_AC_THREAD_30b_no_v5_file_means_no_sentence`.
- FR-THREAD-40 — The comment describes the pull request's own change: the
  comparison is against the base the pull request was merged with, and a
  rewording is a change to the promise's own words. Minted 2026-11-28, built in
  `scripts/ci-thread-report.sh` and `scripts/thread-report.py`, proven by
  `extensions/specassay-check/tests/test_thread_40_own_change.py`.
  - AC-THREAD-40a — proven by
    `test_AC_THREAD_40a_the_base_branchs_changes_are_not_the_pull_requests`,
    which drives the shipped CI script on a real repository whose base branch
    moved after the branch point,
    `test_AC_THREAD_40a_a_merge_that_is_the_head_itself_is_not_mistaken` and
    `test_AC_THREAD_40a_this_repositorys_own_workflow_uses_the_same_rule`.
  - AC-THREAD-40b — proven by
    `test_AC_THREAD_40b_what_is_not_a_word_of_the_promise_is_not_a_rewording`,
    in three shapes, and by its control
    `test_AC_THREAD_40b_one_changed_word_is_still_a_rewording`.
  - AC-THREAD-40c — proven by
    `test_AC_THREAD_40c_turning_the_objective_tier_on_rewords_nothing` and
    `test_AC_THREAD_40c_a_projects_own_objective_shape_and_a_bold_declaration`.
- FR-THREAD-50 — A file in a spec's folder is claimed. Minted 2026-12-08 on the
  owner's word, built in `scripts/thread-report.py`, proven by
  `extensions/specassay-check/tests/test_thread_50_spec_folder_claims.py`.
  - AC-THREAD-50a — proven by
    `test_AC_THREAD_50a_a_file_in_a_specs_folder_is_claimed`,
    `test_AC_THREAD_50a_a_folder_deleted_whole_is_not_listed_paper_by_paper`,
    `test_AC_THREAD_50a_a_project_in_a_subfolder_is_looked_for_where_it_is`
    and the controls
    `test_AC_THREAD_50a_a_folder_with_no_spec_claims_nothing` and
    `test_AC_THREAD_50a_the_projects_root_never_counts`.
  - AC-THREAD-50b — proven by
    `test_AC_THREAD_50b_the_intro_says_what_was_tested`.
- FR-GATE-190 — A check that cannot run is red: the entry point refuses an
  unparseable implementation, an exit 0 with no manifest, and silence on either
  stream. Shipped 2026-10-02, proven by `@covers` in
  `scripts/check-traceability.sh` and `scripts/check-traceability.impl.sh` and by
  `extensions/specassay-check/tests/test_gate_190_fail_closed.py`.
  - AC-GATE-190a — proven by `test_AC_GATE_190a_an_unparseable_check_is_refused_not_passed`.
  - AC-GATE-190b — proven by `test_AC_GATE_190b_an_exit_zero_without_a_manifest_is_refused`.
  - AC-GATE-190c — proven by `test_AC_GATE_190c_the_refusal_reaches_both_streams_and_is_one_line`.
- FR-GATE-200 — The bash floor is 3.2, declared in the manifest and run in CI on a
  macOS runner. Shipped 2026-10-02, proven by
  `extensions/specassay-check/tests/test_gate_200_bash_floor.py` and by the macOS
  job in `.github/workflows/self-gate.yml`.
  - AC-GATE-200a — proven by
    `test_AC_GATE_200a_no_shipped_script_hides_a_heredoc_in_a_command_substitution`
    and `test_AC_GATE_200a_every_shipped_script_parses`.
  - AC-GATE-200b — proven by `test_AC_GATE_200b_the_manifest_names_the_bash_floor`.
  - AC-GATE-200c — proven by `test_AC_GATE_200c_ci_runs_the_suite_on_a_mac_with_its_system_bash`.
- FR-GATE-210 — The hosted catalogs are checked against the release they claim.
  Shipped 2026-10-02, proven by `tests/test_catalogs.py`.
  - AC-GATE-210a — proven by `test_AC_GATE_210a_the_catalogs_name_the_release_they_claim`.
  - AC-GATE-210b — proven by `test_AC_GATE_210b_the_catalog_repeats_the_bash_floor`.
- FR-GATE-220 — An AC ID counts as a test's name only in name position, which in a
  string-named suite is the start of the first string argument to `it`, `test` or
  `describe`. Shipped 2026-10-05, proven by
  `extensions/specassay-check/tests/test_gate_220_name_position.py`.
  - AC-GATE-220a — proven by `test_AC_GATE_220a_fixture_data_is_not_a_test_name`.
  - AC-GATE-220b — proven by `test_AC_GATE_220b_a_title_is_a_name_wrapped_or_not`.
  - AC-GATE-220c — proven by `test_AC_GATE_220c_any_delimiter_after_the_id`.
  - AC-GATE-220d — proven by `test_AC_GATE_220d_a_row_proven_only_by_data_is_named`.
  - AC-GATE-220e — proven by `test_AC_GATE_220e_a_function_named_suite_is_unchanged`.
- FR-GATE-230 — A row's statement carries none of the line's own marks. Minted
  2026-11-28 from issue 97, proven by
  `extensions/specassay-check/tests/test_gate_230_statement_marks.py`.
  - AC-GATE-230a — proven by
    `test_AC_GATE_230a_a_bold_id_leaves_nothing_behind`, tier off and on, and
    its control `test_AC_GATE_230a_a_plain_id_reads_exactly_as_it_did`.
- FR-GATE-240 — A pass is read only from a verdict this run wrote. Minted
  2026-12-01 from issue 103, proven by
  `extensions/specassay-check/tests/test_gate_240_verdict_from_this_run.py`.
  - AC-GATE-240a — proven by
    `test_AC_GATE_240a_a_gate_that_cannot_run_is_not_read_from_the_committed_manifest`,
    `test_AC_GATE_240a_a_base_that_cannot_run_is_not_read_from_its_committed_manifest`
    and the control `test_AC_GATE_240a_a_gate_that_runs_and_refuses_still_gets_its_report`.
  - AC-GATE-240b — proven by
    `test_AC_GATE_240b_a_result_with_no_verdict_is_not_a_pass` and the control
    `test_AC_GATE_240b_a_true_verdict_and_a_false_one_read_as_they_did`.
  - AC-GATE-240c — proven by
    `test_AC_GATE_240c_a_missing_head_is_refused_and_a_missing_base_is_not`.
  - AC-GATE-240d — proven by
    `test_AC_GATE_240d_the_verdict_step_passes_only_on_a_true_verdict`, run on
    the shipped workflow's step and on this repository's own.
- FR-GATE-250 — An ID that an unchecked task carries is not proven. Minted
  2026-12-08 on the owner's word, proven by
  `extensions/specassay-check/tests/test_gate_250_open_task_holds_debt.py`.
  - AC-GATE-250a — proven by
    `test_AC_GATE_250a_a_proven_criterion_with_an_unchecked_task_is_debt` and
    the control `test_AC_GATE_250a_ticking_the_task_lets_the_proof_decide`.
  - AC-GATE-250b — proven by
    `test_AC_GATE_250b_a_story_with_a_mark_and_an_unchecked_task_is_debt` and
    the control `test_AC_GATE_250b_ticking_the_task_lets_the_mark_decide`.
  - AC-GATE-250c — proven by
    `test_AC_GATE_250c_a_mention_outside_the_carries_list_holds_nothing_back`,
    `test_AC_GATE_250c_a_criterion_excused_only_by_a_mention_is_refused_and_told_where`
    and `test_AC_GATE_250c_an_id_in_a_retires_record_is_excused_as_it_was`.
- FR-DOCS-80 — A mark classifies one claim, and a table row is one claim. Shipped
  2026-10-05, proven by `tests/test_doc_versions.py`.
  - AC-DOCS-30 — proven by `test_AC_DOCS_30_a_table_row_is_its_own_claim`,
    `test_AC_DOCS_30_a_row_with_its_own_mark_is_still_accepted`,
    `test_AC_DOCS_30_a_list_item_is_its_own_claim` and
    `test_AC_DOCS_30_a_wrapped_list_item_keeps_its_own_mark`.
- FR-DOCS-90 — A reason that no longer describes its claim is not a
  classification: `stale-ok` on the version being cut is a current claim
  wearing the wrong mark. Shipped 2026-10-06, proven by
  `tests/test_doc_versions.py`.
  - AC-DOCS-40 — proven by
    `test_AC_DOCS_40_stale_ok_on_the_version_being_cut_is_refused` and
    `test_AC_DOCS_40_stale_ok_on_an_older_version_is_untouched`.
- FR-CASE-20 — The objective tier's second registry: the case document, named
  by the config's own `case:` key, read for objective definition lines. The
  tier is off until a project names the file. Shipped 2026-11-19, proven by
  `extensions/specassay-check/tests/test_case_objective_tier.py`.
  - AC-CASE-20a — proven by
    `test_AC_CASE_20a_the_true_fixture_stays_green`,
    `test_AC_CASE_20a_a_second_definition_of_one_objective_is_refused`,
    `test_AC_CASE_20a_the_tier_is_off_until_the_config_names_the_case`,
    `test_AC_CASE_20a_a_case_with_no_objectives_says_so_and_refuses_nothing`
    and `test_AC_CASE_20a_a_missing_case_file_refuses_nothing`.
  - AC-CASE-20b — proven by
    `test_AC_CASE_20b_an_objective_no_story_serves_is_backlog_and_named`
    and, for the reading ruled 2026-11-28 that any row serves,
    `test_AC_CASE_20b_an_objective_only_a_requirement_serves_is_served`.
  - AC-CASE-20c — proven by
    `test_AC_CASE_20c_numbering_on_the_case_headings_is_decoration`.
  - AC-CASE-20d — proven by
    `test_AC_CASE_20d_a_configured_case_file_that_is_not_there_is_refused`
    and `test_AC_CASE_20d_the_same_fixture_with_the_file_back_is_green`.
    Shipped 2026-11-23 in 0.6.0, and it replaces this room's own first call
    that the state should refuse nothing. <!-- specassay:provenance -->
  - AC-CASE-20e — proven by
    `test_AC_CASE_20e_a_quoted_line_in_the_case_is_history`,
    `test_AC_CASE_20e_a_quoted_line_is_not_a_first_definition_either` and
    `test_AC_CASE_20e_a_real_second_definition_is_still_refused` — the last of
    the three is the control, because a reader of the other two would be right
    to ask whether the duplicate refusal had simply been turned off.
    Shipped 2026-11-25 in 0.6.1, and it amends this criterion's parent: a line <!-- specassay:provenance -->
    a case quotes is not a definition at all, so neither the first nor the
    second reading of one mints anything.
  - AC-CASE-20f — proven by
    `test_AC_CASE_20f_an_anchor_after_the_id_is_read_past`. Shipped
    2026-11-25 in 0.6.1. <!-- specassay:provenance -->
  - AC-CASE-30a — proven by
    `test_AC_CASE_30a_a_story_carries_its_objective_as_its_first_parent`,
    `test_AC_CASE_30a_a_walk_from_a_test_reaches_an_objective`,
    `test_AC_CASE_30a_the_declaration_does_not_survive_into_the_statement`
    and `test_AC_CASE_30a_an_objective_the_case_does_not_hold_turns_the_check_red`.
    Read on the story's own registry line, per that criterion's amendment of
    the same date.
  - AC-CASE-30c — proven by `test_AC_CASE_30c_a_shared_domain_is_not_an_edge`.
  - AC-CASE-30d — proven in `test_gate_230_statement_marks.py` by
    `test_AC_CASE_30d_every_spelling_is_read_and_cut_whole`, in seven spellings,
    `test_AC_CASE_30d_the_word_in_a_sentence_is_still_prose`,
    `test_AC_CASE_30d_bold_that_closed_earlier_is_the_statements_own` and
    `test_AC_CASE_30d_a_newly_read_declaration_can_be_refused`.
- FR-CASE-40 — A story that serves nothing is report-only by default and a
  refusal under the project's own `block_orphan_story` ratchet. Shipped
  2026-11-19, proven by
  `extensions/specassay-check/tests/test_case_objective_tier.py`.
  - AC-CASE-40a — proven by
    `test_AC_CASE_40a_a_story_that_serves_nothing_is_reported_not_refused`
    and `test_AC_CASE_40a_the_word_serves_in_prose_is_not_a_declaration`.
  - AC-CASE-40b — proven by
    `test_AC_CASE_40b_the_ratchet_turns_an_orphan_story_red`.
- FR-CASE-50 — The manifest carries objective rows: `tier: "objective"`,
  parents from the citation and ordered so the first parent is the next tier
  up, and a status rolled up by the ratified colour rule. Shipped 2026-11-19,
  proven by `extensions/specassay-check/tests/test_case_objective_tier.py`
  and `tests/test_case_colour_rule_doc.py`.
  - AC-CASE-50a — proven by
    `test_AC_CASE_50a_the_case_defines_the_objective_rows`.
  - AC-CASE-50b — proven by
    `test_AC_CASE_50b_the_colour_rule_is_the_weakest_started_status` and
    `test_AC_CASE_50b_a_gap_beneath_a_story_colours_its_objective`.
  - AC-CASE-50c — proven by
    `test_AC_CASE_50c_the_colour_rule_is_stated_in_the_v5_schema_page` and
    `test_AC_CASE_50c_the_rule_is_dated_so_a_reader_can_place_it`.
- FR-CASE-70 — An objective can be called off: `**Superseded**: (YYYY-MM-DD):
  reason` on its own definition line makes its row read `retired`, keeps the ID
  and the record, and takes it out of the unserved count. Shipped 2026-11-25 in
  0.6.1, proven by `extensions/specassay-check/tests/test_case_objective_tier.py` <!-- specassay:provenance -->
  and `tests/test_objective_tier_sample.py`.
  - AC-CASE-70a — proven by
    `test_AC_CASE_70a_a_superseded_objective_is_a_retired_row` and, on a
    committed artifact, `test_the_sample_shows_an_objective_that_was_called_off`.
  - AC-CASE-70b — proven by
    `test_AC_CASE_70b_a_superseded_objective_is_not_unserved`, which carries its
    own one-line control: the same fixture without the mark is still named.
  - AC-CASE-70c — proven by
    `test_AC_CASE_70c_a_record_with_no_date_or_no_reason_is_refused`, over the
    three malformed shapes a hand writes.
