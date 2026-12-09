#!/usr/bin/env bash
# SpecAssay Check (Gate 2) — portable traceability check + trace-manifest.json matrix emitter.
#
# The Gate itself. Run it through check-traceability.sh, which is the entry point
# every caller and every doc names: that file parses this one first and refuses
# to let an exit 0 through unless this one wrote its manifest. Running this file
# directly works and is what the launcher does, but it gives up both guarantees.
# The check is the assay: it hallmarks the Golden Thread from intent to build to proof.
# Exact-set registry ≡ specs ≡ tasks. Silent AC gaps and untraced scope fail.
# Tracked debt is allowed. US/FR/NFR without own carrier are backlog (planning altitude) — not silent-gap candidates.
# Anointed backlog: a registry ID whose only carrier is an open Carries TODO is backlog, not drift — minting into
# backlog is deliberate (the TODO proves intent); unclaimed IDs with no TODO still fail exact-set.
# Always writes trace-manifest.json (even on failure) so the manifest reflects GAPs + gate.
set -euo pipefail

export LC_ALL=C

# @covers FR-GATE-10, FR-GATE-20, AC-GATE-10a, AC-GATE-20a -- --matrix and
# --portfolio are both re-presentations of the SAME run that already
# computed rows/status, never a second scan. --matrix: coverage.md +
# coverage.svg for CI/a PR diff. --portfolio: portfolio-snapshot.md for a
# cold reader with zero context; it embeds coverage.svg (shared asset, one
# render) rather than generating a second image, so the SVG is written
# whenever either flag is set.
MATRIX_MODE=0
PORTFOLIO_MODE=0
for arg in "$@"; do
  case "$arg" in
    --matrix) MATRIX_MODE=1 ;;
    --portfolio) PORTFOLIO_MODE=1 ;;
    *)
      echo "FAIL: unknown argument: $arg" >&2
      echo "  Recognized: --matrix, --portfolio" >&2
      exit 2
      ;;
  esac
done

EXT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT_ROOT="${SPECASSAY_PROJECT_ROOT:-}"
if [[ -z "$PROJECT_ROOT" ]]; then
  # Spec Kit install: <project>/.specify/extensions/<ext>/ → three levels up.
  # SpecAssay repo layout: <specassay>/extensions/<ext>/ → two levels up.
  parent_dir="$(basename "$(dirname "$EXT_DIR")")"
  grandparent_dir="$(basename "$(dirname "$(dirname "$EXT_DIR")")")"
  if [[ "$parent_dir" == "extensions" && "$grandparent_dir" == ".specify" ]]; then
    PROJECT_ROOT="$(cd "$EXT_DIR/../../.." && pwd)"
  else
    PROJECT_ROOT="$(cd "$EXT_DIR/../.." && pwd)"
  fi
fi
cd "$PROJECT_ROOT"

# @covers FR-GATE-100, AC-GATE-100b -- the interpreter is detected, never
# hardcoded. The first Windows tester (Git Bash, 2026-09-03) had only
# `python`, and a hardcoded `python3` died at the first record_fail with
# "command not found", which taught nothing. Order: an explicit
# SPECASSAY_PYTHON override, then python3, then python; each candidate
# must actually run and report 3.8+ (the Microsoft Store `python` stub
# and a Python 2 both fail that probe and fall through). Nothing usable
# is a one-line failure with an install hint, exit 2, before any scanning.
resolve_python() {
  local cand
  for cand in "${SPECASSAY_PYTHON:-}" python3 python; do
    [[ -n "$cand" ]] || continue
    command -v "$cand" >/dev/null 2>&1 || continue
    if "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' >/dev/null 2>&1; then
      echo "$cand"
      return 0
    fi
  done
  return 1
}
if ! PYTHON="$(resolve_python)"; then
  echo "FAIL: no usable Python 3 found (tried python3 and python; need 3.8 or newer)." >&2
  echo "  Install Python 3 from https://www.python.org/downloads/ (or your package manager), or set SPECASSAY_PYTHON=/path/to/python3, then rerun." >&2
  exit 2
fi
if [[ -n "${SPECASSAY_PYTHON:-}" && "$PYTHON" != "$SPECASSAY_PYTHON" ]]; then
  echo "WARN: SPECASSAY_PYTHON=$SPECASSAY_PYTHON is not a usable Python 3.8+; using $PYTHON instead" >&2
fi
PYTHON_VERSION="$("$PYTHON" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])')"

# @covers FR-GATE-100, AC-GATE-100c -- the script states its own config
# state at startup, every run, so nobody has to wonder whether install
# scaffolded the config. Three cases: an explicit SPECASSAY_CONFIG, the
# extension's own specassay-check-config.yml, or neither, in which case
# the run proceeds on config-template.yml's defaults and says exactly
# which file to create to stop that.
# Paths in user-facing lines are shown relative to the project root when
# the extension lives under it (the normal .specify/extensions/ install).
EXT_REL="${EXT_DIR#"$PROJECT_ROOT"/}"
CONFIG_DEFAULT="$EXT_DIR/specassay-check-config.yml"
CONFIG="${SPECASSAY_CONFIG:-$CONFIG_DEFAULT}"
CONFIG_SOURCE="specassay-check-config.yml"
[[ -n "${SPECASSAY_CONFIG:-}" ]] && CONFIG_SOURCE="SPECASSAY_CONFIG"
CONFIG_SHOWN="${CONFIG#"$PROJECT_ROOT"/}"
echo "SpecAssay Check (Gate 2) starting" >&2
echo "  python: $PYTHON ($PYTHON_VERSION)" >&2
if [[ -f "$CONFIG" ]]; then
  echo "  config: $CONFIG_SHOWN (from $CONFIG_SOURCE)" >&2
elif [[ -f "$EXT_DIR/config-template.yml" ]]; then
  echo "  config: MISSING at $CONFIG_SHOWN (looked via $CONFIG_SOURCE)" >&2
  echo "          running on config-template.yml defaults for now (registry PRD.md, specs/**, src/**, tests/**)" >&2
  echo "          scaffold it once: cp $EXT_REL/config-template.yml $EXT_REL/specassay-check-config.yml" >&2
  echo "          then edit registry, src_globs, and test_globs in that file for this repo" >&2
  CONFIG="$EXT_DIR/config-template.yml"
else
  echo "  config: MISSING at $CONFIG, and no config-template.yml in $EXT_DIR to fall back on" >&2
  echo "FAIL: no specassay-check-config.yml (looked in $EXT_DIR); reinstall the extension or restore config-template.yml" >&2
  exit 2
fi

# @covers FR-GATE-150, AC-GATE-150b -- sub(/\r$/, "") in both readers: a config checked out with CRLF (the Git
# for Windows default is core.autocrlf=true) would otherwise parse
# registry: "PRD.md" as PRD.md-with-a-carriage-return, and the Gate would
# refuse with "registry not found: PRD.md", naming a file that is right
# there. Same family as the handoff defect above, found while fixing it;
# the reported Windows run did not hit it only because the installer
# writes the config with LF.
yaml_scalar() {
  local key="$1"
  awk -v k="$key" '
    $0 ~ "^"k":[[:space:]]*" {
      sub("^[^:]+:[[:space:]]*", "")
      sub(/\r$/, "")
      gsub(/^"/, ""); gsub(/"$/, "")
      print
      exit
    }
  ' "$CONFIG"
}

yaml_list() {
  local key="$1"
  awk -v k="$key" '
    $0 ~ "^"k":[[:space:]]*$" { inlist=1; next }
    inlist && /^[^[:space:]-]/ { exit }
    inlist && /^[[:space:]]*-[[:space:]]*/ {
      sub(/^[[:space:]]*-[[:space:]]*/, "")
      sub(/\r$/, "")
      gsub(/^"/, ""); gsub(/"$/, "")
      print
    }
  ' "$CONFIG"
}

# @covers FR-GATE-70, AC-GATE-70a, AC-GATE-70b, AC-GATE-70c -- a list-type
# key present but malformed (inline array) or bare (no items) used to
# parse to an empty list with zero signal: exactly the silent-gap shape
# this tool exists to refuse in adopters' own work, never checked for in
# its own config. Fires before any scanning -- a manifest built on a
# misread config would carry confident wrong claims, worse than no
# manifest at all -- so this refuses and exits without writing one.
validate_list_key() {
  local key="$1"
  local present well_formed lineno rawline
  present="$(grep -nE "^${key}:" "$CONFIG" 2>/dev/null | head -1 || true)"
  [[ -n "$present" ]] || return 0   # absent entirely -- means "none"

  well_formed="$(grep -nE "^${key}:[[:space:]]*\$" "$CONFIG" 2>/dev/null | head -1 || true)"
  if [[ -z "$well_formed" ]]; then
    lineno="${present%%:*}"
    rawline="$(sed -n "${lineno}p" "$CONFIG")"
    {
      echo "FAIL: config key '$key' is present but didn't parse to any entries."
      echo "  Offending line ($CONFIG:$lineno):"
      echo "    $rawline"
      echo "  Only block-style lists are read here, never inline arrays:"
      echo "    $key:"
      echo "      - \"example/**\""
      echo "  See docs/troubleshooting.md -> \"The Gate finds no sources or tests at all\""
      echo "  (https://github.com/rdryfoos/specassay/blob/main/docs/troubleshooting.md)"
    } >&2
    exit 2
  fi

  if [[ -z "$(yaml_list "$key")" ]]; then
    lineno="${well_formed%%:*}"
    {
      echo "FAIL: config key '$key' is present but has no items under it."
      echo "  ($CONFIG:$lineno)"
      echo "  To mean \"none\", omit the key entirely. To list globs:"
      echo "    $key:"
      echo "      - \"example/**\""
      echo "  See docs/troubleshooting.md -> \"The Gate finds no sources or tests at all\""
      echo "  (https://github.com/rdryfoos/specassay/blob/main/docs/troubleshooting.md)"
    } >&2
    exit 2
  fi
}

# @covers FR-GATE-30, AC-GATE-30c -- there is no settable status field; "retired"
# derives entirely from this record, so a malformed one is unreadable in
# the same sense a malformed src_globs/test_globs key is (FR-GATE-70):
# refuses loudly before any scanning rather than emitting a manifest built
# on a guess. Shape: **Retires**: <id-list> (<YYYY-MM-DD>): <reason>.
# Return the part of a line after a configured mark. The mark is passed to
# awk as a *value*, never interpolated into a command's syntax: the previous
# form built a sed substitution around it, so a configured pattern containing
# a slash ("\*\*Retires/Withdraws\*\*:") closed the s/// early and broke the
# command rather than changing what it matched.
strip_through_mark() {
  # The pattern travels through the environment, not through awk's -v: a -v
  # assignment runs escape processing on its value, so gawk reads the "\*" in
  # a mark like "\*\*Retires\*\*:" as a plain "*" (and says so on stderr),
  # while mawk passes it through untouched. The same config would then parse
  # on one machine and not on another. ENVIRON is not escape-processed, so
  # the mark reaches match() as the bytes the config actually declared.
  SPECASSAY_MARK_RE="$2" awk '{ if (match($0, ENVIRON["SPECASSAY_MARK_RE"])) { rest = substr($0, RSTART + RLENGTH); sub(/^[[:space:]]+/, "", rest); print rest } }' <<<"$1"
}

validate_retires_format() {
  local f
  while IFS= read -r f; do
    [[ -f "$f" ]] || continue
    while IFS= read -r line; do
      [[ -n "$line" ]] || continue
      local lineno="${line%%:*}"
      local rest="${line#*:}"
      local after
      after="$(strip_through_mark "$rest" "$RETIRES_RE")"
      if [[ -z "$(grep -Eo "$ID_RE" <<<"${after%%(*}" || true)" ]]; then
        {
          echo "FAIL: malformed **Retires** record ($f:$lineno) -- names no registry ID before the dated reason."
          echo "  Got: $after"
          echo "  Expected shape: **Retires**: AC-EXAMPLE-01 (2026-08-18): reason."
        } >&2
        exit 2
      fi
      if ! grep -qE '\([0-9]{4}-[0-9]{2}-[0-9]{2}\):[[:space:]]*.+' <<<"$after"; then
        {
          echo "FAIL: malformed **Retires** record ($f:$lineno) -- no \"(YYYY-MM-DD): reason\" after the ID list."
          echo "  Got: $after"
          echo "  Expected shape: **Retires**: AC-EXAMPLE-01 (2026-08-18): reason."
        } >&2
        exit 2
      fi
    done < <(grep -nE "$RETIRES_RE" "$f" 2>/dev/null || true)
  done < <(expand_glob "$TASKS_GLOB")
}

REGISTRY="$(yaml_scalar registry)"
SPECS_GLOB="$(yaml_scalar specs)"
TASKS_GLOB="$(yaml_scalar tasks)"
ID_RE="$(yaml_scalar id_regex)"
COVERS_RE="$(yaml_scalar covers_regex)"
CARRIES_RE="$(yaml_scalar carries_regex)"
RETIRES_RE="$(yaml_scalar retires_regex)"
TEST_AC_RE="$(yaml_scalar test_ac_regex)"
MANIFEST_OUT="$(yaml_scalar manifest_path)"
TARGET_NAME="$(yaml_scalar target_name)"
BLOCK_UNCOVERED_PROOF="$(yaml_scalar block_uncovered_proof)"
TEST_RESULTS="$(yaml_scalar test_results)"
MATRIX_MD="$(yaml_scalar matrix_md)"
MATRIX_SVG="$(yaml_scalar matrix_svg)"
PORTFOLIO_MD="$(yaml_scalar portfolio_md)"
PARENT_DERIVATION="$(yaml_scalar parent_derivation)"
# FR-CASE-20 -- the objective tier's second registry path. The config names
# it or the tier is off: "the config has to say which is which rather than
# leaving the Gate to infer it from a filename" (FR-CASE-20), which is also
# what keeps every project that has not asked for this reading exactly as it
# did before the tier existed.
CASE_FILE="$(yaml_scalar case)"
OBJ_RE="$(yaml_scalar objective_regex)"
SERVES_RE="$(yaml_scalar serves_regex)"
BLOCK_ORPHAN_STORY="$(yaml_scalar block_orphan_story)"

[[ -n "$REGISTRY" ]] || { echo "FAIL: config missing registry" >&2; exit 2; }
[[ -n "$ID_RE" ]] || ID_RE='(FR|NFR|AC|US)-[A-Z][A-Z0-9]{1,5}-[0-9]{2,}[a-z]?'
[[ -n "$COVERS_RE" ]] || COVERS_RE='@covers[[:space:]]+.*'
# The task-side mark. Accept both **Carries**: (new) and **Traces**: (pre-rename) during transition.
[[ -n "$CARRIES_RE" ]] || CARRIES_RE='\*\*(Carries|Traces)\*\*:'
# FR-GATE-30 -- parallel to Carries: an explicit, dated, reasoned retirement
# record on an open task, naming the withdrawn ID(s). There is no settable
# status field; "retired" derives from this record alone.
[[ -n "$RETIRES_RE" ]] || RETIRES_RE='\*\*Retires\*\*:'
[[ -n "$TEST_AC_RE" ]] || TEST_AC_RE='AC_[A-Z][A-Z0-9]{1,5}_[0-9]{2,}[a-z]?'
[[ -n "$SPECS_GLOB" ]] || SPECS_GLOB='specs/**/spec.md'
[[ -n "$TASKS_GLOB" ]] || TASKS_GLOB='specs/**/tasks.md'
[[ -n "$MANIFEST_OUT" ]] || MANIFEST_OUT='trace-manifest.json'
[[ -n "$MATRIX_MD" ]] || MATRIX_MD='coverage.md'
[[ -n "$MATRIX_SVG" ]] || MATRIX_SVG='coverage.svg'
[[ -n "$PORTFOLIO_MD" ]] || PORTFOLIO_MD='portfolio-snapshot.md'
[[ -n "$TARGET_NAME" ]] || TARGET_NAME="$(basename "$PROJECT_ROOT")"
# FR-CASE-10's shape: OBJ-<DOMAIN>-NN, the same grammar the registry's own
# IDs use one tier down, so a project that has configured its own grammar
# can admit the new prefix the same way. `Serves` is read with no colon as
# well as with one: the first real cross-cutting registry writes
# "Serves OBJ-LEND-10, OBJ-TRUST-20" on the story's own line, and a mark a
# hand already writes is worth reading as written. Both patterns are read by
# the same Python regex engine that parses a Carries value, so keep them to
# syntax both grep and Python accept: no POSIX classes such as [[:space:]].
[[ -n "$OBJ_RE" ]] || OBJ_RE='OBJ-[A-Z][A-Z0-9]{1,5}-[0-9]{2,}'
[[ -n "$SERVES_RE" ]] || SERVES_RE='\*\*Serves\*\*:?|Serves:?'

# Every yaml_list() consumer, present and future: not a special case for
# the one that bit us.
validate_list_key "src_globs"
validate_list_key "test_globs"

fail=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/failures.jsonl"
: > "$tmp/diagnostics.jsonl"

# kind | id-or-empty | detail — collected for trace-manifest.json gate.failures
record_fail() {
  local kind="$1"
  local id="${2:-}"
  local detail="$3"
  echo "FAIL: $detail" >&2
  fail=1
  "$PYTHON" -c '
import json,sys
kind, id_, detail = sys.argv[1], sys.argv[2], sys.argv[3]
row = {"kind": kind, "detail": detail}
if id_:
    row["id"] = id_
print(json.dumps(row, ensure_ascii=False))
' "$kind" "$id" "$detail" >> "$tmp/failures.jsonl"
}

# kind | id-or-empty | detail — collected for trace-manifest.json gate.diagnostics.
# Report-only: unlike record_fail, never sets $fail and never affects gate.ok.
# A named, visible finding that hasn't (yet) been ruled blocking or diagnostic
# (Rule 4a, PROMOTION-CONTRACT.md): the finding is real either way, so it is
# always emitted; only the pass/fail consequence is undecided.
record_diagnostic() {
  local kind="$1"
  local id="${2:-}"
  local detail="$3"
  echo "DIAGNOSTIC: $detail" >&2
  "$PYTHON" -c '
import json,sys
kind, id_, detail = sys.argv[1], sys.argv[2], sys.argv[3]
row = {"kind": kind, "detail": detail}
if id_:
    row["id"] = id_
print(json.dumps(row, ensure_ascii=False))
' "$kind" "$id" "$detail" >> "$tmp/diagnostics.jsonl"
}

if [[ ! -f "$REGISTRY" ]]; then
  record_fail "registry-missing" "" "registry not found: $REGISTRY"
  echo "  The config's registry: key names the file that holds your durable IDs. Either create it from the seed, which carries the grammar and an example of each kind of row:" >&2
  echo "    bash $EXT_REL/scripts/mint-id.sh --init" >&2
  echo "  or point registry: at the doc that already holds your requirements. Then rerun." >&2
  # Still try to emit an empty-ish manifest below if possible; exit after emit.
fi

# @covers FR-CASE-20, AC-CASE-20d -- the second registry gets the first one's
# refusal. A `case:` key naming a file that is not there was silence until
# 0.6.0: the tier switched itself off and the run stayed green, so a project
# that moved or renamed its case file was told that every link in it was fine.
# A configured path that does not resolve is the one state where silence is
# worse than a refusal, because the config says the objectives matter and the
# Gate then checks nothing against them. Mirrors registry-missing exactly,
# including emitting the manifest anyway, so the refusal is in the record and
# not only on a terminal.
if [[ -n "$CASE_FILE" && ! -f "$CASE_FILE" ]]; then
  record_fail "case-missing" "" "case not found: $CASE_FILE"
  echo "  The config's case: key names the file that holds your objectives, and this run looked for it at:" >&2
  echo "    $PROJECT_ROOT/$CASE_FILE" >&2
  echo "  Nothing was checked against your objectives, because none were read. Either create that file and define its objectives, one to a line:" >&2
  echo "    - OBJ-EXAMPLE-10 — The outcome this project is betting on." >&2
  echo "  or point case: at the document that already holds them, or remove the case: key to turn the objective tier off. Then rerun." >&2
fi

# Registry extraction is scoped to definition-shaped lines only (shared
# with mint-id.sh's own style-detection pattern), not a blind grep over
# the whole file. A registry row's own prose can legitimately cite
# another ID (a cross-reference, a range-summary table endpoint, a
# different project's ID mentioned for context) without that citation
# being mistaken for a mint of it; the earlier blind-grep version did
# make exactly that mistake, so this scoping isn't optional.
source "$EXT_DIR/scripts/lib-def-line.sh"
DEF_LINE_RE="$(def_line_regex "$ID_RE")"
: > "$tmp/def_line_hits.txt"
# @covers FR-GATE-180, AC-GATE-180 -- a fenced registry line is a quotation, not
# a mint. strip_fenced_lines blanks fenced lines and keeps the line count, so the
# numbers grep reports below are still the real file's numbers.
if [[ -f "$REGISTRY" ]]; then
  strip_fenced_lines "$REGISTRY" | grep -nE "$DEF_LINE_RE" 2>/dev/null | while IFS= read -r line; do
    lineno="${line%%:*}"
    rest="${line#*:}"
    id="$(grep -Eo "$ID_RE" <<<"$rest" | head -1 || true)"
    [[ -n "$id" ]] && printf '%s|%s\n' "$id" "$lineno"
  done >> "$tmp/def_line_hits.txt" || true
fi

# registry.txt is the ground-truth ID set everything else (spec-orphan,
# task-orphan, silent-gap, the manifest's own row list) is compared
# against; it must come from the same definition-line scoping as
# duplicate-id detection below, or the two checks could disagree about
# what's actually minted.
cut -d'|' -f1 "$tmp/def_line_hits.txt" 2>/dev/null | sort -u > "$tmp/registry.txt" || : > "$tmp/registry.txt"

# A test name cannot carry an ID's punctuation: most languages forbid a dot
# or a hyphen in an identifier, so AC-5.6.1a is written test_AC_5_6_1_a. The
# engine therefore has to map the test-name form back to the registry form.
# It used to do that by substituting one character for another (tr '_' '-'),
# which silently assumes the stock grammar -- under any other, every test
# resolved to an ID that does not exist, no criterion was ever reachable by
# any test, and the Gate stayed green because "backlog" is a legal state.
#
# The mapping is now derived from the registry's own IDs instead of guessed:
# each minted ID is reduced to a separator-insensitive key (lowercased,
# non-alphanumerics removed), and a token found in a test name is reduced
# the same way and looked up. Any grammar the config admits round-trips,
# because both sides of the comparison come from the config's own output.
norm_key() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cd '[:alnum:]'; }
: > "$tmp/id_by_key.txt"
while IFS= read -r rid; do
  [[ -z "$rid" ]] && continue
  printf '%s\t%s\n' "$(norm_key "$rid")" "$rid" >> "$tmp/id_by_key.txt"
done < "$tmp/registry.txt"

# @covers FR-GATE-120, AC-GATE-120 -- two IDs that differ only in punctuation
# (AC-1-2 and AC-12) are one key under separator-insensitive proof matching,
# so a proof naming either could be credited to the wrong row. Say so rather
# than pick: the registry, not the engine, has to settle it.
while IFS= read -r dupe_key; do
  [[ -z "$dupe_key" ]] && continue
  clashing="$(awk -F'\t' -v k="$dupe_key" '$1 == k { printf "%s ", $2 }' "$tmp/id_by_key.txt")"
  record_fail "ambiguous-id-key" "" "ambiguous IDs under proof matching: ${clashing% } differ only in punctuation, so a test named for one cannot be told from a test named for another"
done < <(cut -d'	' -f1 "$tmp/id_by_key.txt" | sort | uniq -d)

# Resolve a token as it appears in a test name to the registry ID it names.
# Prints nothing when the registry has no such ID; callers keep the raw
# token in that case, so untraced scope is still reported rather than lost.
id_for_test_token() {
  awk -F'\t' -v k="$(norm_key "$1")" '$1 == k { print $2; exit }' "$tmp/id_by_key.txt"
}

# Duplicate-id: two independent mints of the same ID, usually two branches
# that each computed the same "next" number before either saw the other's
# commit. registry.txt's sort -u above already erases this silently for
# exact-set purposes (presence is presence, regardless of how many lines
# produced it) -- this check exists because minting a duplicate is real
# drift that deserves a refusal, not silent same-first-line-wins in the
# manifest.
cut -d'|' -f1 "$tmp/def_line_hits.txt" 2>/dev/null | sort | uniq -d > "$tmp/dup_ids.txt" || : > "$tmp/dup_ids.txt"
while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  lines="$(grep "^${id}|" "$tmp/def_line_hits.txt" | cut -d'|' -f2 | paste -sd, -)"
  record_fail "duplicate-id" "$id" "duplicate definition line(s) for $id at $REGISTRY:$lines"
done < "$tmp/dup_ids.txt"

expand_glob() {
  local pattern="$1"
  local dir base
  if [[ "$pattern" == *\*\*/* ]]; then
    dir="${pattern%%/\*\*/*}"
    base="${pattern##*/}"
    [[ -d "$dir" ]] || return 0
    find "$dir" -type f -name "$base" 2>/dev/null
  elif [[ "$pattern" == */* ]]; then
    dir="$(dirname "$pattern")"
    base="$(basename "$pattern")"
    if [[ "$base" == "**" ]]; then
      [[ -d "$dir" ]] || return 0
      find "$dir" -type f 2>/dev/null
      return 0
    fi
    [[ -d "$dir" ]] || return 0
    find "$dir" -type f -name "$base" 2>/dev/null
  else
    find . -type f -name "$pattern" 2>/dev/null
  fi
}

# Needs expand_glob, just defined above; also before any TASKS_GLOB scanning
# below so a malformed record refuses before anything is built from it.
validate_retires_format

# @covers FR-GATE-40, AC-GATE-40, AC-GATE-41 — a mark inside a markdown fenced code block (three
# backticks or three tildes, indented fences included) or an inline
# single-backtick code span is a quotation, not a live mark -- distinguishing
# use from mention the way is_local_domain() already does for spec/task
# orphan checks, but for the case that scoping can't reach: a project's own
# real, local ID quoted as a teaching example (docs/**'s own future use once
# FR-DOCS-50 restores it to src_globs). Blanks matched spans instead of
# deleting lines, so line numbers reported downstream still match the
# original file.
strip_code_spans() {
  awk '
    BEGIN { in_fence = 0 }
    {
      line = $0
      if (line ~ /^[[:space:]]*(```|~~~)/) { in_fence = !in_fence; print ""; next }
      if (in_fence) { print ""; next }
      out = ""; rest = line
      while (match(rest, /`[^`]*`/)) {
        out = out substr(rest, 1, RSTART - 1)
        rest = substr(rest, RSTART + RLENGTH)
      }
      print out rest
    }
  ' "$1" 2>/dev/null
}

# @covers FR-GATE-220, AC-GATE-220a, AC-GATE-220b, AC-GATE-220c, AC-GATE-220e
# Name position. A test's name is what a runner prints when the test runs.
# A string somewhere else in the file is an argument the test was handed, and
# a row is not proven by being mentioned in one. Two conventions, told apart
# by the file itself:
#
#   def test_AC_SYNC_04(...)           the ID is in the function's name
#   it("AC-SYNC-04: ...", () => {})    the ID is in the title string
#
# A function-named file is read exactly as before: a match anywhere in it is
# a name, because data cannot look like a function name. A file that declares
# even one string-titled test is read strictly: only the start of the first
# string argument to it, test or describe counts, with any delimiter after
# the ID, and an ID anywhere else in that file is data.
#
# Taught by Loupe, 2026-10-02, on 0.5.5: six fixture rows handed to a forest
# builder, written `row({ id: "AC-UI-40", type: "AC" })`, read as six passing
# tests and produced seven of that run's eight findings, because a per-line
# grep cannot tell a test's name from a test's argument. Loupe's own titles,
# `it("AC-BUILD-10: ...")` and three in the shape
# `it("AC-MAP-20 (AMENDED 2026-08-28): ...")`, were right all along; the Gate
# was reading the whole file as though every string in it were a name.
#
# This reads structure only, and never the project's own ID grammar: that
# stays with grep, which matches longest. awk does not, portably -- mawk 1.3.4
# returns AC_GATE_10 for the stock grammar against AC_GATE_100a, where gawk
# and grep both return the whole ID. Measured 2026-10-05, writing this.
#
# Emits one line naming the convention, then one record per title position:
#   MODE  strung|plain
#   T  lineno  the title's text from the ID onward
test_name_classify() {
  awk '
    # Is the character at position p inside a quoted run on this line? The
    # sniff needs it, because a file may contain test code as data: this
    # engine own suite writes `it("AC-X-10: ...")` inside a Python string to
    # hand the Gate a fixture, and that file is a function-named pytest file,
    # not a string-named one. Line-local on purpose; a sniff that needs to
    # track a multi-line string to decide is a sniff that should decline, and
    # declining means the plain reading, which is the old one.
    function quoted_at(s, p,   i, c, q, esc) {
      q = ""; esc = 0
      for (i = 1; i < p; i++) {
        c = substr(s, i, 1)
        if (esc) { esc = 0; continue }
        if (c == "\\") { esc = 1; continue }
        if (q != "") { if (c == q) q = "" }
        else if (c == "\042" || c == "\047") q = c
      }
      return (q != "")
    }
    # Where the keyword itself starts: the declaration patterns open with the
    # character before it, except at the start of a line.
    function kw_start(s,   r) {
      r = RSTART
      if (substr(s, r, 2) == "it") return r
      if (substr(s, r, 4) == "test") return r
      if (substr(s, r, 8) == "describe") return r
      return r + 1
    }
    function comment_line(s) {
      return (s ~ /^[ \t]*(#|\/\/|\*|--)/)
    }
    function declares(s) {
      return (!comment_line(s) && match(s, declre) && !quoted_at(s, kw_start(s)))
    }
    function opens(s) {
      return (!comment_line(s) && match(s, openre) && !quoted_at(s, kw_start(s)))
    }
    function emit_title(no, body,   t) {
      t = body
      sub(/^[ \t]+/, "", t)
      gsub(/\t/, " ", t)
      printf "T\t%d\t%s\n", no, t
    }
    BEGIN {
      qc = "[\042\047]"
      head = "(^|[^A-Za-z0-9_.$])(it|test|describe)([.][A-Za-z_][A-Za-z0-9_]*)*[ \t]*[(][ \t]*"
      declre = head qc
      openre = head "$"
      contopen = "^[ \t]*" qc
    }
    { lines[NR] = $0 }
    END {
      strung = 0
      for (i = 1; i <= NR; i++) {
        if (declares(lines[i])) { strung = 1; break }
        # Prettier and friends wrap a long title onto its own line, which
        # leaves it( alone on one line and the title on the next.
        if (opens(lines[i]) && i < NR && match(lines[i + 1], contopen)) { strung = 1; break }
      }
      print "MODE\t" (strung ? "strung" : "plain")
      if (!strung) exit
      for (i = 1; i <= NR; i++) {
        if (declares(lines[i])) {
          emit_title(i, substr(lines[i], RSTART + RLENGTH))
          continue
        }
        if (i > 1 && opens(lines[i - 1]) && match(lines[i], contopen)) {
          emit_title(i, substr(lines[i], RSTART + RLENGTH))
        }
      }
    }
  ' "$1" 2>/dev/null
}

# @covers FR-GATE-140, AC-GATE-140 -- a task is one logical line to every
# scan, so a soft-wrapped Carries list reads the same to both of them.
# A task is one logical line, however many physical lines it occupies.
#
# Taught by the Bang rehearsal, 2026-09-20, on v0.5.1. A tasks.md task whose
# **Carries** list ran onto a second line produced three ACs that the
# exact-set scan counted as claimed and the pending scan never saw: tasks.txt
# is built by scanning every line of the file, while the pending scan read
# `grep -nE '^- \[ \]'`, which sees the checkbox line and nothing after it.
# One file, two parsers, two answers, and the Gate reported the difference as
# a silent gap. The truth was not "gap"; it was "your parser and my parser
# differ". That is PROMOTION-CONTRACT rule 12 in the tool's own throat.
#
# Ruled: fold, do not refuse. The alternative was to reject a wrapped Carries
# list loudly, and it was rejected for three reasons. This estate has already
# answered this exact question once, in check-doc-versions.py, where a mark
# that covered only its own line was recorded as a bug because it made an
# author break their line wrapping to satisfy the checker; the fix there was
# to read the block, not to refuse the wrap. Refusing would also be an
# upgrade-blocker for every adopter whose tasks.md already wraps, on a
# formatting choice Markdown itself calls meaningless. And it would put the
# parser's limitation on the author: this tool exists to refuse dishonesty,
# not typography.
#
# A continuation is an indented, non-blank line that is not itself a list
# item. A nested bullet is a child item rather than a soft wrap, so it ends
# the fold, as do a blank line, a heading, and any new top-level bullet.
# Checked against this repository's own tasks.md before it was written: of
# 74 indented lines, the 4 that carry registry IDs all continue narrative
# `- **...**` bullets rather than checkbox tasks, so none of them is swept
# into a task by this rule.
fold_tasks() {
  awk '
    function emit() { if (start) { print start ":" buf; start = 0; buf = "" } }
    /^- \[[x ]\]/ { emit(); start = NR; buf = $0; next }
    {
      if (start) {
        if ($0 ~ /^[[:space:]]+[^[:space:]]/ && $0 !~ /^[[:space:]]*([-*+]|[0-9]+\.)[[:space:]]/) {
          cont = $0
          sub(/^[[:space:]]+/, " ", cont)
          buf = buf cont
          next
        }
        emit()
      }
    }
    END { emit() }
  ' "$1" 2>/dev/null
}

: > "$tmp/spec.txt"
while IFS= read -r f; do
  [[ -f "$f" ]] || continue
  grep -Eoh "$ID_RE" "$f" | sort -u >> "$tmp/spec.txt" || true
done < <(expand_glob "$SPECS_GLOB")
sort -u "$tmp/spec.txt" -o "$tmp/spec.txt"

: > "$tmp/tasks.txt"
: > "$tmp/pending.txt"
: > "$tmp/pending_hits.txt"
: > "$tmp/pending_mentions.txt"

# @covers FR-GATE-250, AC-GATE-250c -- the words a refusal adds when an
# unchecked task names the ID outside its Carries list. Before 0.9.0 that
# mention excused the ID, so a run that passed then and is refused now is told
# exactly which line to look at. Empty when no open task names it.
named_not_carried() {
  local hit
  hit="$(grep -m1 "^$1|" "$tmp/pending_mentions.txt" 2>/dev/null || true)"
  [[ -n "$hit" ]] || return 0
  hit="${hit#*|}"
  printf ' (the unchecked task at %s:%s names it outside its Carries list, so that task does not carry it)' "${hit%|*}" "${hit##*|}"
}
while IFS= read -r f; do
  [[ -f "$f" ]] || continue
  grep -Eoh "$ID_RE" "$f" | sort -u >> "$tmp/tasks.txt" || true
  # Open checkbox tasks that name registry IDs (usually via Carries:) — the tracked-debt tasks.
  # Excerpt is NOT truncated here: `cut -c1-N` is byte-oriented under this
  # script's own `LC_ALL=C`, so it can slice a multi-byte UTF-8 character
  # (e.g. an em dash) in half, corrupting the excerpt and crashing the
  # Python side downstream. Truncation happens in Python instead, where
  # string slicing is codepoint-safe.
  #
  # @covers FR-GATE-250, AC-GATE-250c -- an unchecked task carries the IDs in
  # its Carries list and no others. This scan took every ID anywhere on the
  # line, which did no harm while an open task could only excuse a row. Now
  # that an open task also holds a proven row back, a mention in prose ("this
  # amends FR-X-10") would hold FR-X-10 back too. The list is read as
  # FR-GATE-170 reads it: the run of ID tokens straight after the mark, stopped
  # at the first token that is not an ID. An ID in the line's Retires record
  # counts as before, so a withdrawn ID keeps the excuse it had. Every other ID
  # on the line goes to pending_mentions.txt, which nothing reads for a verdict:
  # it lets a refusal say "an open task names this, and does not carry it".
  #
  # One Python process per tasks file, fed from a file and never from inside
  # a command substitution (bash 3.2 cannot parse a heredoc there).
  fold_tasks "$f" | grep -E '^[0-9]+:- \[ \]' > "$tmp/open_tasks.txt" || true
  OPEN_TASKS="$tmp/open_tasks.txt" OPEN_TASKS_FILE="$f" \
  OPEN_MENTIONS="$tmp/pending_mentions.txt" \
  CARRIES_MARK="$CARRIES_RE" RETIRES_MARK="$RETIRES_RE" CARRIES_ID_RE="$ID_RE" \
    "$PYTHON" - >> "$tmp/pending_hits.txt" <<'OPENPY' || true
import os, re, sys

path = os.environ["OPEN_TASKS_FILE"]
carries = re.compile(os.environ["CARRIES_MARK"])
retires = re.compile(os.environ["RETIRES_MARK"])
id_any = re.compile(os.environ["CARRIES_ID_RE"])
id_whole = re.compile(r"^(?:%s)$" % os.environ["CARRIES_ID_RE"])
out = sys.stdout.buffer

with open(os.environ["OPEN_TASKS"], "rb") as fh, \
        open(os.environ["OPEN_MENTIONS"], "ab") as mentions:
    for raw in fh.read().decode("utf-8", errors="replace").split("\n"):
        if ":" not in raw:
            continue
        lineno, rest = raw.split(":", 1)
        excerpt = rest.replace("\t", " ").strip()
        held = []
        m = carries.search(rest)
        if m:
            for tok in re.split(r"[\s,;]+", rest[m.end():]):
                if not tok:
                    continue
                bare = tok.strip("`*.()[]").strip()
                if not id_whole.match(bare):
                    break
                held.append(bare)
        m = retires.search(rest)
        if m:
            held += [x.group(0) for x in id_any.finditer(rest[m.end():].split("(", 1)[0])]
        seen = set()
        for id_ in held:
            if id_ in seen:
                continue
            seen.add(id_)
            out.write(("%s|%s|%s|%s\n" % (path, lineno, id_, excerpt)).encode("utf-8"))
        for x in id_any.finditer(rest):
            if x.group(0) not in seen:
                seen.add(x.group(0))
                mentions.write(("%s|%s|%s\n" % (x.group(0), path, lineno)).encode("utf-8"))
OPENPY
done < <(expand_glob "$TASKS_GLOB")
sort -u "$tmp/tasks.txt" -o "$tmp/tasks.txt"
cut -d'|' -f3 "$tmp/pending_hits.txt" 2>/dev/null | sort -u > "$tmp/pending.txt" || : > "$tmp/pending.txt"

# retires: path|line|id|rest (rest = "<id-list> (<date>): <reason>", already
# validated well-formed above). FR-GATE-30 -- one hit per ID, same pattern
# as covers/proof hits below (a Retires line may name several IDs).
: > "$tmp/retires_hits.txt"
while IFS= read -r f; do
  [[ -f "$f" ]] || continue
  grep -nE "$RETIRES_RE" "$f" 2>/dev/null | while IFS= read -r line; do
    lineno="${line%%:*}"
    rest="${line#*:}"
    after="$(strip_through_mark "$rest" "$RETIRES_RE")"
    while IFS= read -r id; do
      [[ -n "$id" ]] || continue
      printf '%s|%s|%s|%s\n' "$f" "$lineno" "$id" "$after"
    done < <(grep -Eo "$ID_RE" <<<"${after%%(*}" || true)
  done
done < <(expand_glob "$TASKS_GLOB") >> "$tmp/retires_hits.txt" || true
cut -d'|' -f3 "$tmp/retires_hits.txt" 2>/dev/null | sort -u > "$tmp/retired.txt" || : > "$tmp/retired.txt"


# covers: path|line|id|excerpt
: > "$tmp/covers_hits.txt"
while IFS= read -r g; do
  [[ -z "$g" ]] && continue
  while IFS= read -r f; do
    [[ -f "$f" ]] || continue
    strip_code_spans "$f" | grep -nE "$COVERS_RE" 2>/dev/null | while IFS= read -r line; do
      lineno="${line%%:*}"
      rest="${line#*:}"
      # Not truncated here -- same byte-vs-codepoint reasoning as
      # pending_hits.txt above; Python truncates this excerpt instead.
      excerpt="$(printf '%s' "$rest" | tr '\t' ' ' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
      # One hit per ID — a coverage mark may list several (e.g. FR-HOME-04, AC-HOME-15).
      while IFS= read -r id; do
        [[ -n "$id" ]] || continue
        printf '%s|%s|%s|%s\n' "$f" "$lineno" "$id" "$excerpt"
      done < <(grep -Eo "$ID_RE" <<<"$rest" || true)
    done
  done < <(expand_glob "$g")
done < <(yaml_list src_globs) >> "$tmp/covers_hits.txt" || true

cut -d'|' -f3 "$tmp/covers_hits.txt" 2>/dev/null | sort -u > "$tmp/covers.txt" || true

# proofs: path|line|id|name
: > "$tmp/proof_hits.txt"
: > "$tmp/test_data_mentions.txt"
TAB="$(printf '\t')"
while IFS= read -r g; do
  [[ -z "$g" ]] && continue
  while IFS= read -r f; do
    [[ -f "$f" ]] || continue
    strip_code_spans "$f" > "$tmp/test_file.txt" 2>/dev/null || continue
    grep -nE "$TEST_AC_RE" "$tmp/test_file.txt" > "$tmp/test_cand.txt" 2>/dev/null || true
    [[ -s "$tmp/test_cand.txt" ]] || continue
    test_name_classify "$tmp/test_file.txt" > "$tmp/test_class.txt" 2>/dev/null || true
    mode="$(sed -n "1s/^MODE$TAB//p" "$tmp/test_class.txt" 2>/dev/null)"
    while IFS= read -r line; do
      lineno="${line%%:*}"
      rest="${line#*:}"
      raw=""
      if [[ "$mode" == "strung" ]]; then
        title="$(grep -m1 "^T$TAB$lineno$TAB" "$tmp/test_class.txt" 2>/dev/null | cut -d"$TAB" -f3- || true)"
        if [[ -n "$title" ]]; then
          raw="$(grep -Eo "^($TEST_AC_RE)" <<<"$title" | head -1 || true)"
          # The ID must be followed by a delimiter, not by more name: a title
          # reading AC-MAP-20X names no ID, AC-MAP-20: and AC-MAP-20 ( both do.
          if [[ -n "$raw" ]]; then
            case "${title#"$raw"}" in
              [A-Za-z0-9_]*) raw="" ;;
            esac
          fi
        fi
      else
        raw="$(grep -Eo "$TEST_AC_RE" <<<"$rest" | head -1 || true)"
      fi
      if [[ -z "$raw" ]]; then
        # A string-named file, and this line is not a name. Keep it for the
        # one diagnostic a demoted registry row deserves.
        if [[ "$mode" == "strung" ]]; then
          data_raw="$(grep -Eo "$TEST_AC_RE" <<<"$rest" | head -1 || true)"
          if [[ -n "$data_raw" ]]; then
            data_id="$(id_for_test_token "$data_raw")"
            [[ -n "$data_id" ]] || data_id="$(printf '%s' "$data_raw" | tr '_' '-')"
            printf '%s|%s|%s\n' "$f" "$lineno" "$data_id" >> "$tmp/test_data_mentions.txt"
          fi
        fi
        continue
      fi
      id="$(id_for_test_token "$raw")"
      # A token the registry cannot claim is untraced scope, and is still
      # reported as such. It falls back to the old character substitution
      # purely so that the *name* it is reported and scoped under does not
      # change for projects on the stock grammar: under that grammar the
      # substitution is correct, and this path is only ever reached for an
      # ID the registry does not have.
      [[ -n "$id" ]] || id="$(printf '%s' "$raw" | tr '_' '-')"
      name="$(grep -Eo 'test_[A-Za-z0-9_]+|func test_[A-Za-z0-9_]+' <<<"$rest" | head -1 | sed 's/^func //' || true)"
      [[ -n "$name" ]] || name="$raw"
      printf '%s|%s|%s|%s\n' "$f" "$lineno" "$id" "$name"
    done < "$tmp/test_cand.txt"
  done < <(expand_glob "$g")
done < <(yaml_list test_globs) >> "$tmp/proof_hits.txt" || true

cut -d'|' -f3 "$tmp/proof_hits.txt" 2>/dev/null | sort -u > "$tmp/test_acs.txt" || true

# Rule 6a: "proven" derives from a passing proof, not a matching name.
# A test_ac_regex match in a source file only shows a test *claims* to
# answer for an ID; it says nothing about whether that test currently
# passes, or whether it is a stub, a skip, or dead code a grep still
# sees. If test_results (a JUnit XML report the project's own test run
# already produces -- pytest --junit-xml, node:test's junit reporter,
# vitest's junit reporter, all already emit this format) is configured,
# rewrite test_acs.txt in place to keep only IDs with at least one
# *passing* testcase, so every downstream consumer (the silent-gap
# check below, uncovered-proof, and status_for()'s own "tested" set)
# inherits the execution-verified meaning for free, from one place.
: > "$tmp/execution_verified.txt"
if [[ -n "$TEST_RESULTS" && -f "$TEST_RESULTS" ]]; then
  echo "true" > "$tmp/execution_verified.txt"
  junit_rc=0
  "$PYTHON" - "$TEST_RESULTS" "$tmp/proof_hits.txt" "$tmp/test_acs.txt" <<'PY' || junit_rc=$?
import re
import sys
import xml.etree.ElementTree as ET

results_path, proof_hits_path, test_acs_path = sys.argv[1:4]

tree = ET.parse(results_path)
passing_names = []
for testcase in tree.getroot().iter("testcase"):
    failed = testcase.find("failure") is not None or testcase.find("error") is not None
    skipped = testcase.find("skipped") is not None
    if failed or skipped:
        continue
    label = f'{testcase.get("classname", "")} {testcase.get("name", "")}'
    passing_names.append(label)

# A report that contains no test cases cannot verify anything. Trusting it
# silently demoted every criterion to backlog -- a legal, passing state --
# so the run came back green with executionVerified: true while nothing had
# been verified at all. Observed where a toolchain wrote an empty report for
# a run whose tests live under a different framework. Whoever writes the
# file, believing it is ours.
if not passing_names and not any(True for _ in ET.parse(results_path).getroot().iter("testcase")):
    sys.stderr.write(
        "FAIL: test_results (%s) contains no test cases, so it can verify "
        "nothing.\n" % results_path
    )
    sys.stderr.write(
        "  A report with zero cases is not evidence that nothing passed; it is\n"
        "  the absence of evidence, and treating it as the former would mark\n"
        "  every criterion unproven on a green run.\n"
        "  Check that the run wrote the report you configured: a toolchain may\n"
        "  emit one file per test framework and leave the others empty.\n"
        "  Unset test_results to fall back to name-matching, which says so in\n"
        "  the manifest as executionVerified: false.\n"
    )
    sys.exit(3)

def bounded(needle, haystack):
    # Bounded on both sides, so AC-1 is never credited by a test named for
    # AC-12. The old test was a bare substring and could do exactly that.
    return re.search(
        r"(?<![A-Za-z0-9])%s(?![A-Za-z0-9])" % re.escape(needle), haystack
    ) is not None

verified = set()
with open(proof_hits_path, encoding="utf-8", errors="replace") as f:
    for line in f:
        parts = line.rstrip("\n").split("|", 3)
        if len(parts) < 4:
            continue
        id_, name = parts[2], parts[3]
        if id_ in verified:
            continue
        # The scan already resolved this ID *from* a test, and kept that
        # test's own name. Matching on the name needs no transform at all,
        # which is why it works for any grammar: it is the identifier the
        # report itself prints. The ID's own forms stay as alternatives for
        # suites that name their cases in prose ("AC-BIND-10 renders ...")
        # rather than in a function name.
        forms = [name, id_, re.sub(r"[^A-Za-z0-9]", "_", id_)]
        if any(bounded(form, label) for form in forms for label in passing_names):
            verified.add(id_)

# @covers FR-GATE-150, AC-GATE-150 -- newline="\n" is load-bearing, not a style choice. Text mode translates
# "\n" to the platform's line ending, which on Windows is "\r\n", and the
# Bash reads that follow compare the lines byte for byte: "AC-UI-10\r"
# does not match a registry holding "AC-UI-10". Found on the first Windows
# run of the Bang walk, 2026-09-24, Git Bash and Python 3.12.10, as eleven
# "untraced scope (test name): ... not in registry" failures on IDs that
# were registered, tested and proven in the same manifest.
with open(test_acs_path, "w", encoding="utf-8", newline="\n") as f:
    for id_ in sorted(verified):
        f.write(id_ + "\n")
PY
  # @covers FR-GATE-110, AC-GATE-110 -- exit 3 from the reader means the
  # report cannot verify anything (it carries no test cases). That is an
  # unusable input, not a verdict on the thread, so it takes the same exit 2
  # as a missing config or interpreter: nothing is claimed and no manifest is
  # written, rather than a green run asserting every criterion is unproven.
  # @covers FR-GATE-150, AC-GATE-150 -- belt as well as braces: the writer above now emits LF, and this strips
  # a carriage return back off whatever arrives, so a handoff file that
  # picks one up anywhere (an older extension left in a project, a shim, an
  # editor, a filter in between) still matches the registry. The two sides
  # are fixed separately on purpose: either alone would close the reported
  # bug, and neither alone would survive the other end being replaced.
  if [[ -f "$tmp/test_acs.txt" ]]; then
    tr -d '\r' < "$tmp/test_acs.txt" > "$tmp/test_acs.lf" && mv "$tmp/test_acs.lf" "$tmp/test_acs.txt"
  fi

  if (( junit_rc == 3 )); then
    echo "SpecAssay Check (Gate 2): could not run (test_results has no test cases)" >&2
    exit 2
  elif (( junit_rc != 0 )); then
    echo "FAIL: could not read test_results ($TEST_RESULTS); exit $junit_rc" >&2
    echo "SpecAssay Check (Gate 2): could not run (test_results unreadable)" >&2
    exit 2
  fi
elif [[ -n "$TEST_RESULTS" ]]; then
  echo "WARN: test_results configured ($TEST_RESULTS) but the file does not exist; falling back to name-matching only, executionVerified=false in the manifest" >&2
fi

# Domains actually present in this registry (the middle TYPE-DOMAIN-NN
# segment of each real local ID). Used below to tell a genuine local
# orphan/typo apart from prose citing another project's real ID by name
# (e.g. "the AC-USER-03-class bug"): spec.md and tasks.md have no single
# canonical shape the way registry rows do, so unlike registry.txt's own
# def_line_regex fix, orphan detection here can't be scoped to a line
# shape. A citation's ID still has to parse as ID_RE-shaped, but its
# domain segment won't be one this registry has ever minted into; a real
# local typo almost always keeps the real local domain and gets the
# number (or the domain itself) wrong in a way that still matches one of
# these domains, or fails the separate unclaimed check below regardless.
awk -F'-' 'NF >= 3 && $2 ~ /^[A-Za-z][A-Za-z0-9]*$/ { print $2 }' "$tmp/registry.txt" 2>/dev/null \
  | sort -u > "$tmp/local_domains.txt" || : > "$tmp/local_domains.txt"
# The domain is the middle segment of the stock TYPE-DOMAIN-NN grammar. A
# configured grammar need not have one: a dotted ID (AC-5.6.1a) has no such
# field, and cut returned either a number or the whole token, so no unknown
# ID ever looked local and orphan detection went silent -- the same class of
# silent miss as the proof direction, in the check meant to catch drift.
#
# When this registry's IDs carry no domain segment, the concept does not
# apply and there is nothing to scope by, so every unknown ID is treated as
# local and reported. That errs loud: a foreign ID quoted in prose may now
# be named, which a reader can see and dismiss, where the old behavior hid
# real drift, which a reader could not.
is_local_domain() {
  [[ -s "$tmp/local_domains.txt" ]] || return 0
  local seg
  seg="$(cut -d'-' -f2 <<<"$1")"
  [[ "$seg" == "$1" ]] && return 0
  grep -qx "$seg" "$tmp/local_domains.txt"
}

# 1) Exact-set drift: registry ≡ specs, registry ≡ tasks (HomesFlow Gate 2 parity).
#    Specs/tasks may not invent IDs; registry IDs may not sit unclaimed in either
#    artifact — except anointed backlog: a registry ID whose only carrier is an
#    open Carries TODO is backlog (deliberate, visible), not drift.
while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  is_local_domain "$id" || continue
  record_fail "spec-orphan" "$id" "spec references ID not in registry: $id"
done < <(comm -13 "$tmp/registry.txt" "$tmp/spec.txt")

while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  # Anointed backlog: an open Carries TODO carries the claim until a spec picks
  # the ID up. Unclaimed IDs with no TODO still fail (drift / fat-finger).
  if grep -qx "$id" "$tmp/pending.txt"; then
    continue
  fi
  record_fail "spec-unclaimed" "$id" "registry ID missing from specs: $id$(named_not_carried "$id")"
done < <(comm -23 "$tmp/registry.txt" "$tmp/spec.txt")

while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  is_local_domain "$id" || continue
  record_fail "task-orphan" "$id" "tasks reference ID not in registry: $id"
done < <(comm -13 "$tmp/registry.txt" "$tmp/tasks.txt")

while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  record_fail "task-unclaimed" "$id" "registry ID missing from tasks: $id"
done < <(comm -23 "$tmp/registry.txt" "$tmp/tasks.txt")

# 2) Every task with a checkbox should carry its ID(s) via a Carries mark
# -- or, FR-GATE-30, a Retires record, which is its own claim over the IDs
# it names and needs no separate Carries line alongside it.
while IFS= read -r f; do
  [[ -f "$f" ]] || continue
  # Folded, for the same reason the pending scan is: the mark can sit on the
  # continuation line. Before this, a task whose Carries list began on line
  # two was reported as having no Carries field while plainly having one.
  while IFS= read -r folded; do
    line="${folded#*:}"
    if [[ "$line" =~ ^-\ \[[x\ ]\]\ T ]]; then
      if ! grep -Eq "$CARRIES_RE" <<<"$line" && ! grep -Eq "$RETIRES_RE" <<<"$line"; then
        record_fail "missing-carries" "" "task missing Carries field: ${line:0:80}"
      elif grep -Eq "$CARRIES_RE" <<<"$line"; then
        # @covers FR-GATE-170, AC-GATE-170, AC-GATE-170b, AC-GATE-170c -- the
        # mark being PRESENT was the whole check until today, so
        # "**Carries**: TBD" satisfied it: a task could declare that it
        # carries something and name nothing, which is the shape of debt this
        # tool exists to refuse, inside the field that exists to declare it.
        #
        # The value is the run of tokens straight after the mark, read while
        # they are registry-shaped IDs and stopped at the first that is not.
        # Stopping rather than refusing is what lets a real task line carry
        # its IDs and then say why in prose on the same line, which every
        # task in this repository's own tasks.md does.
        # The heredoc is NOT inside a command substitution, and must never be:
        # bash 3.2, which is macOS's only system bash, cannot parse a
        # here-document nested in `$( )`. It scans for the closing paren without
        # honouring the heredoc, so the Python body is read as shell, the quoting
        # state goes wrong, and the file fails to parse hundreds of lines later
        # with an error that names neither this line nor the cause. Shipped that
        # way in 0.5.4 and found on a Mac Mini, 2026-10-02 (FR-GATE-200).
        # So: redirect to a file, then read the file.
        CARRIES_LINE="$line" CARRIES_MARK="$CARRIES_RE" CARRIES_ID_RE="$ID_RE" \
          "$PYTHON" - > "$tmp/carries_verdict.txt" <<'CARRIESPY'
import os, re, sys

line = os.environ["CARRIES_LINE"]
mark = re.compile(os.environ["CARRIES_MARK"])
id_re = re.compile(r"^(?:%s)$" % os.environ["CARRIES_ID_RE"])

m = mark.search(line)
rest = line[m.end():] if m else ""
tokens = [t for t in re.split(r"[\s,;]+", rest) if t]
ids, first_bad = [], None
for tok in tokens:
    bare = tok.strip("`*.()[]").strip()
    if id_re.match(bare):
        ids.append(bare)
        continue
    first_bad = bare
    break

if ids:
    print("ok")
elif first_bad is not None and first_bad.lower() == "none":
    # An explicit, hand-written "this line carries no promise". A hand says it
    # at promotion time; the Gate counts it and never writes it.
    print("none")
elif first_bad is None:
    print("bad\t(empty)")
else:
    print("bad\t%s" % first_bad)
CARRIESPY
        carries_verdict="$(cat "$tmp/carries_verdict.txt")"
        case "$carries_verdict" in
          ok) ;;
          none) echo 1 >> "$tmp/carries_none.txt" ;;
          bad*)
            bad_value="${carries_verdict#bad$(printf '\t')}"
            record_fail "carries-not-an-id" "" "Carries names no registry ID and is not \"none\": ${line:0:70} -- value: $bad_value"
            ;;
        esac
      fi
    fi
  done < <(fold_tasks "$f")
done < <(expand_glob "$TASKS_GLOB")

# 3) Untraced scope. Domain-scoped like spec-orphan/task-orphan (FR-GATE-40):
# a citation of another project's real ID (a domain this registry never
# minted into) isn't local drift, the same reasoning is_local_domain()
# already applies above; only registry absence *and* a locally-shaped
# domain together mean a real orphan.
while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  grep -qx "$id" "$tmp/registry.txt" && continue
  is_local_domain "$id" || continue
  record_fail "orphan-covers" "$id" "untraced scope (@covers): $id not in registry"
done < "$tmp/covers.txt"

while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  grep -qx "$id" "$tmp/registry.txt" && continue
  is_local_domain "$id" || continue
  record_fail "orphan-test" "$id" "untraced scope (test name): $id not in registry"
done < "$tmp/test_acs.txt"

# 4) Silent gaps — ACs only (coverage altitude: AC is the atomic proof unit)
while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  [[ "${id%%-*}" == "AC" ]] || continue
  if grep -qx "$id" "$tmp/test_acs.txt"; then
    continue
  fi
  if grep -qx "$id" "$tmp/pending.txt"; then
    continue
  fi
  # FR-GATE-30: a retired AC is withdrawn, not a silent gap -- its own
  # terminal state, checked ahead of the ordinary proof/debt logic.
  if grep -qx "$id" "$tmp/retired.txt" 2>/dev/null; then
    continue
  fi
  record_fail "silent-gap" "$id" "silent gap: $id has no test and no open tracked-debt task$(named_not_carried "$id")"
done < "$tmp/registry.txt"

# 5) Uncovered proof (Rule 4a). The mirror of orphan-covers (3, above):
# that check catches an @covers claim naming an ID that isn't real; this
# catches the reverse, an ID with a real, passing proof that no file's
# own @covers line claims at all. Both directions are Rule 4's own text
# ("source that serves an intent carries an @covers mark"); only the
# forward direction was ever gated before v0.4.7. Any type, not only AC:
# status_for() grants "proven" via tested OR covered for US/FR/NFR too, so
# the same silent asymmetry applies there as well.
#
# Report-only by default (record_diagnostic, never affects gate.ok): the
# finding needed to exist and be measured across real projects before
# anyone could responsibly decide whether it blocks (2026-08-17 survey,
# dryfoos-sites/docs/field-notes/2026-08-17-uncovered-proof.md). A project
# opts into blocking explicitly, once its own backlog is clear, via
# block_uncovered_proof: true in its own specassay-check-config.yml --
# a dated line in that project's own config (or constitution, if the
# project mirrors this into its own paste-ready article) is the record
# of *when* and *why* that project's enforcement status changed, so the
# flip itself stays traceable, not a silent behavior change on upgrade.
uncovered_kind="uncovered-proof"
uncovered_recorder="record_diagnostic"
if [[ "$BLOCK_UNCOVERED_PROOF" == "true" ]]; then
  uncovered_recorder="record_fail"
fi
while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  "$uncovered_recorder" "$uncovered_kind" "$id" "uncovered proof: $id has a passing test but no file's @covers line names it"
done < <(comm -23 "$tmp/test_acs.txt" "$tmp/covers.txt")

# @covers FR-GATE-220, AC-GATE-220d
# A registry row whose only appearance in a string-named test file is as
# data loses nothing it ever honestly had, but it may lose a status the
# previous release gave it by mistake. The run says so, once per ID, with
# the file and line to look at, rather than letting a row change status on
# upgrade without a word.
while IFS='|' read -r dfile dline did; do
  [[ -n "$did" ]] || continue
  grep -qx "$did" "$tmp/registry.txt" 2>/dev/null || continue
  grep -qx "$did" "$tmp/test_acs.txt" 2>/dev/null && continue
  record_diagnostic "test-data-not-a-name" "$did" "test data, not a test name: $did appears at $dfile:$dline inside a string-named test file, so it is not counted as proof"
done < <(sort -u "$tmp/test_data_mentions.txt" 2>/dev/null | awk -F'|' '!seen[$3]++')

# --- Emit trace-manifest.json (always; the manifest should show GAPs even when Gate fails) ---
export MANIFEST_OUT REGISTRY TARGET_NAME PROJECT_ROOT MATRIX_MODE MATRIX_MD MATRIX_SVG PORTFOLIO_MODE PORTFOLIO_MD PARENT_DERIVATION
export CASE_FILE OBJ_RE SERVES_RE BLOCK_ORPHAN_STORY
export MANIFEST_TMP="$tmp"
export MANIFEST_FAIL="$fail"
export EXT_VERSION="$(awk '/^  version:/{gsub(/"/,""); print $2; exit}' "$EXT_DIR/extension.yml" 2>/dev/null || echo 0.0.0)"
"$PYTHON" - <<'PY'
import json, os, re, sys, datetime
from pathlib import Path

tmp = Path(os.environ["MANIFEST_TMP"])
registry_path = Path(os.environ["REGISTRY"])
out_path = Path(os.environ["MANIFEST_OUT"])
target = os.environ.get("TARGET_NAME") or "project"
repo = os.environ.get("PROJECT_ROOT") or str(Path.cwd())
gate_failed = os.environ.get("MANIFEST_FAIL", "0") != "0"

ids = [ln.strip() for ln in (tmp / "registry.txt").read_text().splitlines() if ln.strip()]
pending = {ln.strip() for ln in (tmp / "pending.txt").read_text().splitlines() if ln.strip()}
tested = {ln.strip() for ln in (tmp / "test_acs.txt").read_text().splitlines() if ln.strip()}
covered = {ln.strip() for ln in (tmp / "covers.txt").read_text().splitlines() if ln.strip()}
spec_ids = {ln.strip() for ln in (tmp / "spec.txt").read_text().splitlines() if ln.strip()}

# @covers FR-GATE-30, AC-GATE-30a -- retired derives from this record alone,
# never a settable status field. Shape validated in bash before any
# scanning ran (validate_retires_format); "<id-list>(<date>): <reason>" is
# trusted here.
retired_by = {}
retires_file = tmp / "retires_hits.txt"
if retires_file.exists():
    retire_re = re.compile(r"\((\d{4}-\d{2}-\d{2})\):\s*(.+)$")
    for ln in retires_file.read_text(encoding="utf-8", errors="replace").splitlines():
        if not ln.strip():
            continue
        parts = ln.split("|", 3)
        if len(parts) < 4:
            continue
        path, line, id_, rest = parts
        if id_ in retired_by:
            continue
        m = retire_re.search(rest)
        if not m:
            continue
        try:
            line_n = int(line)
        except ValueError:
            line_n = 0
        retired_by[id_] = {
            "date": m.group(1),
            "reason": m.group(2).strip(),
            "task": {"path": path, "line": line_n},
        }

failures = []
fail_path = tmp / "failures.jsonl"
if fail_path.exists():
    for ln in fail_path.read_text().splitlines():
        if ln.strip():
            failures.append(json.loads(ln))

diagnostics = []
diagnostics_path = tmp / "diagnostics.jsonl"
if diagnostics_path.exists():
    for ln in diagnostics_path.read_text().splitlines():
        if ln.strip():
            diagnostics.append(json.loads(ln))

# @covers FR-GATE-170, AC-GATE-170d -- how many task lines said, in a hand's
# own words, that they carry no promise. A number, not a status: the Thread
# Report says it beside the authorship sentence so a reader sees both facts
# about the registry's edges in one place.
carries_none_path = tmp / "carries_none.txt"
carries_none = (
    len([ln for ln in carries_none_path.read_text().splitlines() if ln.strip()])
    if carries_none_path.exists() else 0
)

execution_verified_path = tmp / "execution_verified.txt"
execution_verified = (
    execution_verified_path.exists() and execution_verified_path.read_text().strip() == "true"
)

statements = {}
registry_refs = {}
if registry_path.is_file():
    reg_text = registry_path.read_text(encoding="utf-8", errors="replace").splitlines()
else:
    reg_text = []
try:
    registry_rel = os.path.relpath(os.path.realpath(registry_path), os.path.realpath(repo))
except ValueError:
    registry_rel = str(registry_path)

# Same definition-line scoping registry.txt itself already uses (v0.4.2):
# a blind "id_ in line" substring scan also matches inside a *longer*
# sibling ID's own prose citation, since a shorter ID can be a literal
# substring of a longer one (e.g. "FR-SPOOL-20" inside "NFR-SPOOL-20"),
# so the displayed statement/line for one ID could silently come from a
# completely different ID's bullet, or from a prose citation instead of
# a real definition. def_line_hits.txt (id|lineno, definition-shaped
# lines only) is already computed above; reuse it instead of re-deriving
# a second, disagreeing match here.
def_line_by_id = {}
def_hits_path = tmp / "def_line_hits.txt"
if def_hits_path.exists():
    for ln in def_hits_path.read_text().splitlines():
        if not ln.strip():
            continue
        parts = ln.split("|", 1)
        if len(parts) != 2:
            continue
        hid, hline = parts
        if hid not in def_line_by_id:
            try:
                def_line_by_id[hid] = int(hline)
            except ValueError:
                pass

# AUTHORSHIP (FR-GATE-160): who authored the row, declared on the registry
# line itself in the same shape every other line-level declaration in this
# tool uses -- `**Carries**:` on a task, `**Retires**:` on a task, so
# `**Authorship**:` on a registry line. One value, from the four.
#
# It is deliberately NOT the v5 `origin` field, which already ships on every
# row and already means something else: `{kind: "registry-line", path, line}`,
# where the row LIVES. Authorship is who wrote it. One word must not carry
# both, so the locator keeps `origin` and this is its own field.
#
# The value is matched case-insensitively and stored lowercase: the field is
# filled by a hand, one row at a time, and refusing `Case` would spend a
# refusal on a capital letter rather than on a wrong author. Anything that is
# not one of the four is still a refusal, which is the check that matters.
AUTHORSHIP_VALUES = ("case", "design", "retrospective", "constitution")
AUTHORSHIP_RE = re.compile(r"\*\*Authorship\*\*:\s*([A-Za-z-]+)\s*\.?\s*$")
authorship = {}
authorship_bad = {}

# @covers FR-CASE-50, AC-CASE-30a -- `Serves` on a registry line names the
# objectives that line serves, and it is read from the line itself for the
# same reason Carries is read from the task: the hand already writes it
# there. Both spellings are accepted, the housestyle `**Serves**:` and the
# bare `Serves` the first real cross-cutting registry uses.
#
# AC-CASE-30a as amended 2026-11-19 reads the declaration on the story's own
# registry line. Its first draft said "in the spec", and the amendment is
# recorded in PRD.md: the edge belongs beside the row's definition, where
# every other line-level declaration this tool reads already lives, and
# reading one edge from two sites invites a disagreement about which site
# wins. Nesting under an objective (AC-CASE-30b) stays backlog.
#
# The run after the mark is read while the tokens are objective-shaped and
# stopped at the first that is not, exactly as a Carries value is read, so a
# line can name its objectives and then say why in prose. A mark with NO
# objective-shaped token after it is not treated as a declaration at all:
# "Serves" occurs in English, and reading a sentence as a broken link would
# refuse a project for its prose. A story that declares nothing is still
# caught, by the missing-Serves refusal below, which is the check that
# matters.
OBJECTIVES_ON = bool(os.environ.get("CASE_FILE"))
OBJ_RE_RAW = os.environ.get("OBJ_RE") or "OBJ-[A-Z][A-Z0-9]{1,5}-[0-9]{2,}"
OBJ_ID_RE = re.compile(r"^(?:%s)$" % OBJ_RE_RAW)
SERVES_MARK_RE = re.compile(os.environ.get("SERVES_RE") or r"\*\*Serves\*\*:?|Serves:?")
serves_by_id = {}

def read_serves(s):
    """Return (served objective ids, the statement with the declaration cut out)."""
    m = SERVES_MARK_RE.search(s)
    if not m:
        return [], s
    rest = s[m.end():]
    served, consumed = [], 0
    for tok in re.finditer(r"[^\s,;]+", rest):
        bare = tok.group(0).strip("`*_:.()[]").strip()
        if OBJ_ID_RE.match(bare):
            if bare not in served:
                served.append(bare)
            consumed = tok.end()
            continue
        # @covers AC-CASE-30d -- a token that is nothing but marks, before the
        # first objective, is the mark's own dressing and not the end of the
        # run: `**Serves:** OBJ-X` puts the colon inside the bold, so what
        # follows the matched `Serves:` is `**` and then the objective. Read as
        # the end of the run, that spelling was not a declaration at all and
        # the story read as serving nothing, with nothing printed about why.
        if not bare and not served:
            continue
        break
    if not served:
        return [], s
    # @covers AC-CASE-30d -- cut the declaration whole. Marks that TOUCH the
    # matched word on its left opened the declaration (`**Serves OBJ-X.**`,
    # `(**Serves** OBJ-X)`), and are part of it; marks separated from it by a
    # space closed something earlier (`a **bold** word Serves OBJ-X`) and are
    # the statement's own. The closing marks ride on the last token, which is
    # consumed above.
    left = re.sub(r"[*_(\[]+$", "", s[:m.start()])
    cleaned = (left.rstrip() + " " + rest[consumed:].lstrip()).strip()
    return served, re.sub(r"\s{2,}", " ", cleaned).strip()

for id_ in ids:
    statements[id_] = id_
    n = def_line_by_id.get(id_)
    if n and 1 <= n <= len(reg_text):
        s = re.sub(r"^[\s#\-*\[\]xX]+", "", reg_text[n - 1]).strip()
        # @covers FR-GATE-230, AC-GATE-230a -- the cut above takes the list
        # mark and an ID's OPENING emphasis and stops at the ID, so a registry
        # that writes `- **US-X-10** text` had every statement begin
        # `US-X-10** text`. The marks that close the ID's own emphasis go with
        # it. A plain ID has none, and the line reads exactly as it did.
        # Asterisks only: they are the one emphasis the cut above opens, and
        # the one a definition line is recognised through.
        s = re.sub(r"^(%s)\*+" % re.escape(id_), r"\1", s)
        m = AUTHORSHIP_RE.search(s)
        if m:
            # Strip the declaration out of the statement: it is metadata about
            # the row, not part of the promise, and every consumer that prints
            # a statement (the matrix, the portfolio, the SpecAssay Report) would
            # otherwise show it as prose.
            s = AUTHORSHIP_RE.sub("", s).strip().rstrip(".").strip()
            raw = m.group(1)
            if raw.lower() in AUTHORSHIP_VALUES:
                authorship[id_] = raw.lower()
            else:
                authorship_bad[id_] = raw
        if OBJECTIVES_ON:
            # Same reasoning as authorship's strip, and after it: the edge is
            # metadata about the row, not part of the promise it states.
            served, s = read_serves(s)
            if served:
                serves_by_id[id_] = served
        statements[id_] = s or id_
        registry_refs[id_] = {"path": registry_rel, "line": n}

# AUTHORSHIP VALIDATION (FR-GATE-160). Two different findings on purpose:
#
#   missing -> a DIAGNOSTIC naming the ID. Every project's registry predates
#     this field, so refusing an unfilled row would red every adopter on the
#     upgrade for work they have not been asked to do yet. The finding is
#     real and named; it does not block.
#   outside the four -> a FAILURE naming the ID and the value. A row claiming
#     an author that does not exist is worse than one claiming none: it reads
#     as answered. There is no fifth value and no list value, so there is
#     nothing to interpret.
for id_ in sorted(ids):
    if id_ in authorship_bad:
        bad = authorship_bad[id_]
        detail = (
            f"authorship not one of the four: {id_} declares \"{bad}\"; "
            f"expected one of {', '.join(AUTHORSHIP_VALUES)}"
        )
        failures.append({"kind": "authorship-invalid", "id": id_, "detail": detail})
        sys.stderr.write(f"FAIL: {detail}\n")
    elif id_ not in authorship:
        detail = f"authorship unassigned: {id_} declares no **Authorship** on its registry line"
        diagnostics.append({"kind": "authorship-unassigned", "id": id_, "detail": detail})
        sys.stderr.write(f"DIAGNOSTIC: {detail}\n")

# The exit code lives in bash, and this block is the only parser of the field,
# so the verdict crosses back the same way execution_verified does: a marker
# file, not a second parse.
if authorship_bad:
    (tmp / "authorship_fail.txt").write_text("1\n", encoding="utf-8", newline="\n")

# @covers FR-CASE-20, AC-CASE-20a, AC-CASE-20c -- THE OBJECTIVE TIER. The
# objectives live in the case file, because the case is where the project's
# reasons live and the registry below it holds the work. An objective's
# definition line is its own line in that file, the ID first after any
# bullet, number or heading mark: the same definition-line doctrine the
# registry uses, and for the same reason. A case's prose cites its own
# objectives, and a citation is not a mint. Any numbering a hand puts on
# those lines is decoration and is read past (AC-CASE-20c), which is the
# ruling of 2026-09-22: a reader that keyed on the number would make one
# house style a requirement and silently lose every objective written in
# the other.
#
# Read anywhere in the file, not only under one question's heading. The
# amendment is recorded in PRD.md beside FR-CASE-20: keying on a heading's
# wording makes one version of the case template a requirement, which is the
# argument that row already makes about numbering, one level in.
objectives = {}
objective_order = []
objective_dupes = []
objective_bad_records = []
case_rel = None
case_found = False
if OBJECTIVES_ON:
    case_path = Path(os.environ["CASE_FILE"])
    if not case_path.is_absolute():
        case_path = Path(repo) / case_path
    case_found = case_path.is_file()
    if case_found:
        try:
            case_rel = os.path.relpath(os.path.realpath(case_path), os.path.realpath(repo))
        except ValueError:
            case_rel = str(case_path)
        # @covers AC-CASE-20e, AC-CASE-20f
        #
        # A QUOTED LINE IS HISTORY. The first build's leading class admitted
        # `>`, which is the one mark whose whole job is to say that a line is
        # quoted, so a case keeping its superseded wording in blockquotes under
        # a history heading had every quoted line read as a second definition
        # of the ID it begins with. Seven objectives defined once each, nine
        # duplicate refusals, and the file was right. A quoted line is read as
        # history, in all three shapes a hand writes it: a quoted list item, a
        # quoted sentence beginning with an ID, and a quoted line that is an ID
        # and a full stop. The explicit skip stays beside the narrowed class on
        # purpose, because it is the rule a reader of this code needs to see,
        # and it also covers a nested `>>` and an indented quote.
        #
        # A FENCED LINE IS AN EXAMPLE, by the same argument: a case that shows
        # the shape of an objective in a code block is teaching, not minting.
        # The registry side has read fences this way since 0.4.2.
        #
        # The em and en dashes in the separator class are literal UTF-8 bytes,
        # and that is safe for the reason that matters rather than the one the
        # comment here used to give. It claimed they were escapes, which they
        # never were: a comment asserting the opposite of its own line is worse
        # than no comment. Why the bytes are fine: Python 3 decodes its source
        # as UTF-8 whatever the locale says (PEP 3120), so LC_ALL=C and this
        # bash heredoc do not touch them, and this script's own header comments
        # have carried the same characters since before the tier existed.
        OBJ_DEF_RE = re.compile(
            r"^[ \t#*\-]*(?:\d+[.)][ \t]*)?(%s)\b[ \t:.—–-]*(.*)$" % OBJ_RE_RAW
        )
        QUOTED_RE = re.compile(r"^[ \t]*>")
        FENCE_RE = re.compile(r"^[ \t]*(?:```|~~~)")
        # An anchor a hand hangs on the ID for a deep link, with whatever
        # punctuation holds it, is not the first word of the objective.
        ANCHOR_RE = re.compile(r"^\{#[^}]*\}[ \t]*[,;:.—–-]*[ \t]*")
        # @covers FR-CASE-70, AC-CASE-70a, AC-CASE-70c -- a bet can be called
        # off, and saying so takes the dated and reasoned shape `**Retires**`
        # already uses one tier down: `**Superseded**: (YYYY-MM-DD): reason`.
        # The record derives the row's `retired` status; nothing sets a status
        # by hand here, exactly as FR-GATE-30 derives retirement from a task's
        # own line. A mark with no date or no reason is refused, because a mark
        # that declares a decision and records neither when nor why is the
        # shape this tool exists to refuse.
        SUPERSEDED_MARK_RE = re.compile(r"\*\*Superseded\*\*:(.*)$")
        SUPERSEDED_VALUE_RE = re.compile(r"^\s*\((\d{4}-\d{2}-\d{2})\):\s*(.+?)\s*$")
        in_fence = False
        for n, line in enumerate(
            case_path.read_text(encoding="utf-8", errors="replace").splitlines(), start=1
        ):
            if FENCE_RE.match(line):
                in_fence = not in_fence
                continue
            if in_fence or QUOTED_RE.match(line):
                continue
            dm = OBJ_DEF_RE.match(line)
            if not dm:
                continue
            oid = dm.group(1)
            if oid in objectives:
                # The same two-sided rule the ID registry gets: a second
                # definition of one ID is drift, not a second row.
                objective_dupes.append((oid, n))
                continue
            statement = ANCHOR_RE.sub("", dm.group(2).strip()).strip()
            record = None
            sm = SUPERSEDED_MARK_RE.search(statement)
            if sm:
                # Out of the statement either way: the declaration is metadata
                # about the objective, not part of what it aimed at.
                # Trailing whitespace and a dangling separator come off, and a
                # full stop does NOT: the statement is the objective's own
                # sentence, and `aim. **Superseded**: ...` must not become
                # `aim` while `aim — **Superseded**: ...` becomes `aim`.
                statement = SUPERSEDED_MARK_RE.sub("", statement).rstrip(" \t—–-")
                vm = SUPERSEDED_VALUE_RE.match(sm.group(1))
                if vm:
                    record = {"date": vm.group(1), "reason": vm.group(2).rstrip(".").strip()}
                else:
                    objective_bad_records.append((oid, n, sm.group(1).strip()))
            objectives[oid] = {
                "statement": statement or oid,
                "line": n,
                "superseded": record,
            }
            objective_order.append(oid)

# @covers FR-CASE-40, AC-CASE-20b, AC-CASE-40a, AC-CASE-40b -- the two sides
# of the tier's refusal, and they are deliberately not symmetrical:
#
#   a story that serves nothing -> DIAGNOSTIC by default, FAILURE under the
#     project's own ratchet (block_orphan_story: true). FR-CASE-40 ruled this
#     and said why: a real registry carries a backlog of orphan stories the
#     first time this runs, because the tier did not exist when those stories
#     were written, and a check that reds every adopter on first contact is a
#     check they turn off. Report-only makes the backlog countable; the
#     switch is how an estate that has burned it down keeps it down.
#   an objective nothing serves -> DIAGNOSTIC, always, and never a refusal.
#     "Nothing" is exact: a declaration from any row serves it, a requirement
#     as much as a story (decided 2026-11-28, and what this has always counted).
#     FR-CASE-20 states the asymmetry as the whole design: an unserved
#     objective is a promise nobody has started, which is honest and common,
#     while a story serving nothing is work whose reason has gone missing.
#
# A story naming an objective the case does not hold is a third thing, and it
# is a refusal on its own terms: not an unfilled field but a false one, the
# same reason an authorship value outside the four is refused rather than
# reported. Only the intent tier is held to the missing-Serves finding at
# all: a criterion reaches an objective through its requirement and its
# story, and making every row restate the link would turn one edge into four.
orphan_stories = []
if OBJECTIVES_ON:
    for oid, n in objective_dupes:
        detail = f"duplicate objective: {oid} is defined again at {case_rel}:{n}"
        failures.append({"kind": "objective-duplicate", "id": oid, "detail": detail})
        sys.stderr.write(f"FAIL: {detail}\n")
    # @covers AC-CASE-70c -- what the record is missing, named, so the fix
    # needs no second look at the shape.
    for oid, line_no, got in objective_bad_records:
        detail = (
            f"malformed Superseded record: {oid} at {case_rel}:{line_no} declares "
            f"\"{got}\"; expected the dated and reasoned shape "
            f"**Superseded**: (YYYY-MM-DD): reason"
        )
        failures.append({"kind": "objective-superseded-malformed", "id": oid, "detail": detail})
        sys.stderr.write(f"FAIL: {detail}\n")
    if case_found and not objectives and not objective_dupes:
        # Only when the file is there and holds nothing. A file that is not
        # there at all is `case-missing`, raised in bash above, and saying
        # both would offer a reader two findings for one fault.
        detail = (
            f"no objective found: the config names {case_rel} as the objective "
            f"registry and no line in it defines one"
        )
        diagnostics.append({"kind": "objectives-none-found", "id": "", "detail": detail})
        sys.stderr.write(f"DIAGNOSTIC: {detail}\n")
    if objectives:
        for id_ in sorted(serves_by_id):
            for oid in serves_by_id[id_]:
                if oid in objectives:
                    continue
                detail = (
                    f"serves an objective the case does not hold: {id_} names "
                    f"{oid}, which is not defined in {case_rel}"
                )
                failures.append({"kind": "objective-unknown", "id": id_, "detail": detail})
                sys.stderr.write(f"FAIL: {detail}\n")
        for id_ in sorted(ids):
            if id_.split("-", 1)[0] != "US" or serves_by_id.get(id_):
                continue
            orphan_stories.append(id_)
        blocking = os.environ.get("BLOCK_ORPHAN_STORY") == "true"
        for id_ in orphan_stories:
            detail = (
                f"orphan story: {id_} serves no objective, and {case_rel} defines "
                f"{len(objectives)} ({', '.join(objective_order)})"
            )
            if blocking:
                failures.append({"kind": "orphan-story", "id": id_, "detail": detail})
                sys.stderr.write(f"FAIL: {detail}\n")
            else:
                diagnostics.append({"kind": "orphan-story", "id": id_, "detail": detail})
                sys.stderr.write(f"DIAGNOSTIC: {detail}\n")
        if orphan_stories and not blocking:
            # Named in the run's own output as a count, per AC-CASE-40a: a
            # backlog nobody can count is a backlog nobody burns down.
            sys.stderr.write(
                f"DIAGNOSTIC: orphan stories: {len(orphan_stories)} of "
                f"{len([i for i in ids if i.startswith('US-')])} stories serve no objective "
                f"(set block_orphan_story: true to refuse them)\n"
            )
        served_any = {oid for served in serves_by_id.values() for oid in served}
        for oid in objective_order:
            if oid in served_any:
                continue
            # @covers AC-CASE-70b -- a superseded objective is not unserved; it
            # is finished. Reporting it for ever was one of the two bad options
            # a case without this mark had, the other being to delete the
            # objective and lose both the record and the ID.
            if objectives[oid]["superseded"]:
                continue
            detail = f"unserved objective: {oid} is defined in {case_rel} and nothing serves it"
            diagnostics.append({"kind": "objective-unserved", "id": oid, "detail": detail})
            sys.stderr.write(f"DIAGNOSTIC: {detail}\n")

# The verdict crosses back to bash the way authorship's does, a marker file
# rather than a second parse, because the exit code lives there.
if any(
    f["kind"] in (
        "objective-unknown",
        "objective-duplicate",
        "objective-superseded-malformed",
        "orphan-story",
    )
    for f in failures
):
    (tmp / "objectives_fail.txt").write_text("1\n", encoding="utf-8", newline="\n")

impl_by = {i: [] for i in ids}
seen_impl = set()
covers_file = tmp / "covers_hits.txt"
if covers_file.exists():
    for ln in covers_file.read_text(encoding="utf-8", errors="replace").splitlines():
        if not ln.strip():
            continue
        parts = ln.split("|", 3)
        if len(parts) < 3:
            continue
        path, line, id_ = parts[0], parts[1], parts[2]
        # Truncated here, not in bash: codepoint-safe, never slices a
        # multi-byte character in half the way byte-oriented `cut -c1-N`
        # could under this script's own LC_ALL=C.
        excerpt = parts[3][:160] if len(parts) > 3 else ""
        if id_ not in impl_by:
            continue
        try:
            line_n = int(line)
        except ValueError:
            line_n = 0
        # @covers FR-GATE-50, AC-GATE-50 -- dedup on (normpath, line): overlapping
        # src_globs entries (e.g. "ios/**" and a narrower
        # "ios/HomesFlow/**" both listed) or a "./x" vs "x" spelling of
        # the same glob can hand the same mark to expand_glob() twice
        # under different literal path strings. 62 of 100 rows duplicated
        # in a real emit before this fix (2026-08-18).
        key = (id_, os.path.normpath(path), line_n)
        if key in seen_impl:
            continue
        seen_impl.add(key)
        impl_by[id_].append({"path": path, "line": line_n, "excerpt": excerpt})

proof_by = {i: [] for i in ids}
seen_proof = set()
proofs_file = tmp / "proof_hits.txt"
if proofs_file.exists():
    for ln in proofs_file.read_text().splitlines():
        if not ln.strip():
            continue
        parts = ln.split("|", 3)
        if len(parts) < 3:
            continue
        path, line, id_ = parts[0], parts[1], parts[2]
        name = parts[3] if len(parts) > 3 else id_
        if id_ not in proof_by:
            continue
        try:
            line_n = int(line)
        except ValueError:
            line_n = 0
        # Same dedup, same reason -- test_globs can overlap exactly the
        # same way src_globs does (FR-GATE-50).
        key = (id_, os.path.normpath(path), line_n)
        if key in seen_proof:
            continue
        seen_proof.add(key)
        # @covers FR-GATE-80, AC-GATE-80 -- proof_by used to trust
        # proof_hits.txt's own raw text match unconditionally, the same
        # way test_acs.txt did before Rule 6a's junit-passing filter
        # existed: a name matching test_ac_regex anywhere in a test
        # file's text -- including a comment -- was good enough to appear
        # in the manifest's proofs[], even when test_results was
        # configured and would have said otherwise. Now inherits the
        # same execution-verified meaning `tested` already carries: when
        # test_results is configured, only IDs Rule 6a actually verified
        # keep any proofs[] entries at all; unconfigured, this is a no-op
        # (tested is just proof_hits.txt's own ids, so every entry already
        # qualifies -- unchanged behavior for projects with no
        # test_results).
        if execution_verified and id_ not in tested:
            continue
        proof_by[id_].append({"name": name, "path": path, "line": line_n})

debt_by = {i: [] for i in ids}
pending_hits = tmp / "pending_hits.txt"
seen_debt = set()
if pending_hits.exists():
    for ln in pending_hits.read_text(encoding="utf-8", errors="replace").splitlines():
        if not ln.strip():
            continue
        parts = ln.split("|", 3)
        if len(parts) < 3:
            continue
        path, line, id_ = parts[0], parts[1], parts[2]
        # Truncated here, not in bash: same codepoint-safety reasoning
        # as covers_hits.txt above.
        excerpt = parts[3][:200] if len(parts) > 3 else ""
        if id_ not in debt_by:
            continue
        key = (path, line, id_)
        if key in seen_debt:
            continue
        seen_debt.add(key)
        try:
            line_n = int(line)
        except ValueError:
            line_n = 0
        debt_by[id_].append({"path": path, "line": line_n, "excerpt": excerpt})

def status_for(id_: str) -> str:
    typ = id_.split("-", 1)[0]
    # FR-GATE-30: retired is a terminal state derived from an explicit
    # retirement record, checked ahead of proven/tracked-debt/backlog/GAP
    # for every type -- withdrawn is not the same claim as violated (GAP)
    # or excused (tracked-debt), regardless of what proof state a
    # retired ID happens to still show.
    if id_ in retired_by:
        return "retired"
    # Open TODO splits by whether work started: spec/impl presence means debt
    # (excused incompleteness); registry entry + TODO and nothing else means
    # anointed backlog (minted on purpose, not yet picked up).
    #
    # @covers FR-GATE-250, AC-GATE-250a, AC-GATE-250b -- the open task is asked
    # before the proof, for every type. An unchecked task that carries an ID is
    # a person saying the work is not finished, and until 0.9.0 a row that had
    # proof was never looked up among them: a story read proven from one
    # @covers mark with fourteen unchecked tasks still carrying it. A row with
    # a passing test has started, whatever else it lacks.
    started = id_ in spec_ids or id_ in covered or id_ in tested
    if id_ in pending:
        return "tracked-debt" if started else "backlog"
    if typ == "AC":
        return "proven" if id_ in tested else "GAP"
    # US/FR/NFR: planning altitude — backlog when no own carrier; not silent-gap / GAP.
    if id_ in covered or id_ in tested:
        return "proven"
    return "backlog"

status_by_id = {id_: status_for(id_) for id_ in ids}

# @covers FR-GATE-90, AC-GATE-90a -- parent edges DERIVE from the registry
# document's own heading/section nesting at emit time; never authored,
# never inferred by a viewer, never guessed from ID-prefix naming. Reuses
# def_line_by_id (the same definition-line scoping registry.txt itself
# uses) rather than re-scanning independently, so this can't silently
# disagree with what a "real definition" means elsewhere in this script.
# Per-project opt-in: parent_derivation: heading-nesting | none. Absence
# (or any other value) means none -- no edges, not a guess.
def parent_depth_key(line_no):
    line = reg_text[line_no - 1]
    m = re.match(r"^(#{1,6})\s", line)
    if m:
        return (0, len(m.group(1)))
    indent = len(line) - len(line.lstrip(" "))
    return (1, indent)

parent_by_id = {id_: None for id_ in ids}
if os.environ.get("PARENT_DERIVATION") == "heading-nesting":
    # Nearest-shallower-ancestor stack over definition lines in document
    # order -- document structure yields a tree by construction (single
    # parent per id_, since each id_ is assigned exactly once): the same
    # property that makes the rollup below cycle-safe (Q2 interlock:
    # relaxing this to a DAG later must revisit rollup safety first).
    ordered_defs = sorted(
        ((id_, ln) for id_, ln in def_line_by_id.items() if id_ in parent_by_id),
        key=lambda pair: pair[1],
    )
    stack = []  # [(depth_key, id_), ...]
    for id_, line_no in ordered_defs:
        dk = parent_depth_key(line_no)
        while stack and stack[-1][0] >= dk:
            stack.pop()
        parent_by_id[id_] = stack[-1][1] if stack else None
        stack.append((dk, id_))

# @covers FR-GATE-90, AC-GATE-90b, AC-GATE-90c -- recursive rollup over ALL
# rows in a subtree, at any depth: a non-leaf's own status counts alongside
# its descendants', so a mid-tier GAP/backlog can't vanish from an
# ancestor's rollup the way a leaves-only count would let it. Carries a
# total row count alongside per-status counts so a renderer can name its
# basis ("N rows"). Only rows with at least one child get a rollup at all.
children_by_parent = {id_: [] for id_ in ids}
for child_id, p in parent_by_id.items():
    if p is not None and p in children_by_parent:
        children_by_parent[p].append(child_id)

ROLLUP_STATUSES = ("proven", "tracked-debt", "backlog", "GAP", "retired")

def subtree_counts(id_):
    counts = {k: 0 for k in ROLLUP_STATUSES}
    counts[status_by_id[id_]] += 1
    for child_id in children_by_parent.get(id_, []):
        child_counts = subtree_counts(child_id)
        for k in ROLLUP_STATUSES:
            counts[k] += child_counts[k]
    return counts

rollup_by_id = {}
for id_ in ids:
    if children_by_parent.get(id_):
        counts = subtree_counts(id_)
        rollup_by_id[id_] = {"rows": sum(counts.values()), **counts}

rows = []
status_counts = {"proven": 0, "tracked-debt": 0, "GAP": 0, "backlog": 0, "retired": 0}
ac_count = 0
covered_count = 0
for id_ in ids:
    typ = id_.split("-", 1)[0]
    st = status_by_id[id_]
    status_counts[st] += 1
    if typ == "AC":
        ac_count += 1
        if st == "proven":
            covered_count += 1
    row = {
        "id": id_,
        "type": typ,
        "statement": statements.get(id_, id_),
        "registry": registry_refs.get(id_),
        "status": st,
        "implementations": impl_by.get(id_, []),
        "proofs": proof_by.get(id_, []),
        "carryingTasks": debt_by.get(id_, []),
        "attestedBy": None,
        "parent": parent_by_id.get(id_),
    }
    if id_ in rollup_by_id:
        row["rollup"] = rollup_by_id[id_]
    rows.append(row)

# @covers AC-GATE-30b -- v4 freezes at exactly four status values (proven/
# tracked-debt/backlog/GAP) -- a published schema with strict validators, not a place to
# grow a fifth enum member. A retired row leaves v4's rows[] table entirely
# rather than carrying a value v4 never declared; nothing disappears
# silently, because the same information moves to a new top-level `retired`
# list (id, date, reason) instead. v5beta is where `retired` is a first-class
# row status from the start (below) -- see docs/trace-manifest-schema.md.
v4_rows = [r for r in rows if r["status"] != "retired"]
v4_status_counts = {k: status_counts[k] for k in ("proven", "tracked-debt", "GAP", "backlog")}
retired_list = [
    {"id": id_, "date": retired_by[id_]["date"], "reason": retired_by[id_]["reason"]}
    for id_ in sorted(retired_by)
]

doc = {
    "schemaVersion": 4,
    "format": "trace-manifest",
    "emitter": "specassay-check",
    "targetName": target,
    "repoPath": repo,
    "generatedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z",
    "gate": {
        "ok": not gate_failed and len(failures) == 0,
        "failures": failures,
        "diagnostics": diagnostics,
        "executionVerified": execution_verified,
    },
    "totals": {
        "carriesNoneCount": carries_none,
        "registryIdCount": len(ids),
        "acCount": ac_count,
        "coveredCount": covered_count,
        "retiredCount": len(retired_list),
    },
    "statusCounts": v4_status_counts,
    "rows": v4_rows,
    "retired": retired_list,
}

# Prefer structured failures if bash recorded any; else respect MANIFEST_FAIL.
if failures:
    doc["gate"]["ok"] = False

out_path.parent.mkdir(parents=True, exist_ok=True)
out_path.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")

# @covers FR-GATE-10, AC-GATE-10a, AC-GATE-10b, AC-GATE-10c -- --matrix
# re-presents THIS run's already-computed v4_rows/v4_status_counts; it
# never re-scans the target or re-derives status of its own. Family color
# tokens and canonical ordering (INTERFACE-CANON.md Sec.2: backlog ->
# tracked-debt -> proven -> GAP), self-dated with this manifest's own
# generatedAt. Retired IDs are absent here the same way they're absent
# from v4_rows -- no separate handling needed, so no fifth segment exists
# to draw.
MATRIX_MODE_ON = os.environ.get("MATRIX_MODE") == "1"
PORTFOLIO_MODE_ON = os.environ.get("PORTFOLIO_MODE") == "1"
# @covers FR-GATE-10, FR-GATE-20, AC-GATE-10a, AC-GATE-20a -- both modes
# re-present THIS run's already-computed v4_rows/v4_status_counts; neither
# re-scans the target or re-derives status. The SVG is a shared asset
# (written whenever either flag is set) rather than generated twice --
# --portfolio embeds it rather than rendering a second image.
if MATRIX_MODE_ON or PORTFOLIO_MODE_ON:
    STATUS_COLOR = {
        "backlog": "#9ed4ff",
        "tracked-debt": "#c9903a",
        "proven": "#219653",
        "GAP": "#eb5757",
    }
    STATUS_ORDER = ["backlog", "tracked-debt", "proven", "GAP"]
    TYPE_ORDER = [
        ("AC", "Acceptance criteria"),
        ("FR", "Functional requirements"),
        ("NFR", "Non-functional requirements"),
        ("US", "User stories"),
    ]

    matrix_md_path = Path(os.environ["MATRIX_MD"])
    matrix_svg_path = Path(os.environ["MATRIX_SVG"])
    portfolio_md_path = Path(os.environ["PORTFOLIO_MD"])

    written = []

    if MATRIX_MODE_ON:
        md = []
        md.append(f"# Coverage Matrix: {target}")
        md.append("")
        md.append("**GENERATED FILE — do not edit.** Regenerate with "
                   "`bash .../check-traceability.sh --matrix` (or the "
                   "`speckit.specassay-check.matrix` command).")
        md.append("CI/PR-oriented; CI enforces the golden thread via the Gate "
                   "script itself, not this file's freshness. For a narrative "
                   "document written for a reader with zero prior context, see "
                   "portfolio-snapshot.md (speckit.specassay-check.portfolio) instead.")
        md.append(f"Source of truth: `{registry_rel}` registry × specs × tasks × "
                   "`@covers` × tests.")
        md.append("")
        md.append("## Summary")
        md.append("")
        md.append("| Status | Count |")
        md.append("|---|---|")
        for st in STATUS_ORDER:
            md.append(f"| {st} | {v4_status_counts[st]} |")
        md.append(f"| **Total** | **{len(v4_rows)}** |")
        md.append("")

        for typ, label in TYPE_ORDER:
            typed_rows = [r for r in v4_rows if r["type"] == typ]
            if not typed_rows:
                continue
            md.append(f"## {label}")
            md.append("")
            md.append("| ID | Status | Statement |")
            md.append("|---|---|---|")
            for r in sorted(typed_rows, key=lambda row: row["id"]):
                statement = r["statement"].replace("|", "\\|").replace("\n", " ")
                md.append(f"| {r['id']} | {r['status']} | {statement} |")
            md.append("")

        matrix_md_path.parent.mkdir(parents=True, exist_ok=True)
        matrix_md_path.write_text("\n".join(md) + "\n", encoding="utf-8")
        written.append(str(matrix_md_path))

    ac_rows = [r for r in v4_rows if r["type"] == "AC"]
    ac_total = len(ac_rows) or 1
    ac_proven = len([r for r in ac_rows if r["status"] == "proven"])
    pct = ac_proven * 100 // ac_total

    bar_w, bar_x = 744, 8
    total_rows = len(v4_rows) or 1
    # Integer-division rounding leaves leftover pixels; give them to whichever
    # status has the most rows, never unconditionally to the last one in
    # STATUS_ORDER (GAP) -- a GAP:0 registry must never show so much as a
    # 1px red sliver from rounding alone. Caught smoke-testing this against
    # this repo's own registry before shipping.
    widths = {st: (v4_status_counts[st] * bar_w // total_rows) for st in STATUS_ORDER}
    leftover = bar_w - sum(widths.values())
    if leftover > 0:
        biggest = max(STATUS_ORDER, key=lambda st: v4_status_counts[st])
        widths[biggest] += leftover

    segments = []
    x = bar_x
    for st in STATUS_ORDER:
        w = widths[st]
        if w > 0:
            segments.append(f'<rect x="{x}" y="62" width="{w}" height="26" fill="{STATUS_COLOR[st]}"/>')
        x += w
    segments_svg = "\n    ".join(segments)

    legend_rows = []
    for i, st in enumerate(STATUS_ORDER):
        row_y = 116 + i * 22
        legend_rows.append(
            f'<circle cx="16" cy="{row_y}" r="6" fill="{STATUS_COLOR[st]}"/>'
            f'<text x="28" y="{row_y + 5}" class="leg">{st} ({v4_status_counts[st]})</text>'
        )
    legend_svg = "\n    ".join(legend_rows)

    footer_y = 116 + len(STATUS_ORDER) * 22 + 14
    height = footer_y + 20

    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="760" height="{height}" viewBox="0 0 760 {height}" role="img" aria-label="Golden Thread coverage: {ac_proven} of {ac_total} acceptance criteria proven">
  <style>
    text {{ font-family: -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif; }}
    .title {{ font-size: 20px; font-weight: 600; fill: #1f2328; }}
    .sub   {{ font-size: 13px; fill: #57606a; }}
    .leg   {{ font-size: 13px; fill: #1f2328; }}
  </style>
  <text x="8" y="26" class="title">Golden Thread Coverage — {ac_proven}/{ac_total} acceptance criteria proven ({pct}%)</text>
  <text x="8" y="48" class="sub">{len(v4_rows)} registry IDs · generated {doc["generatedAt"]}</text>
  <rect x="{bar_x}" y="62" width="{bar_w}" height="26" rx="7" fill="#eaeef2"/>
  {segments_svg}
  {legend_svg}
  <text x="8" y="{footer_y}" class="sub">Generated by check-traceability.sh -- CI enforces the golden thread via the Gate script, not this file's freshness.</text>
</svg>
'''
    matrix_svg_path.parent.mkdir(parents=True, exist_ok=True)
    matrix_svg_path.write_text(svg, encoding="utf-8")
    written.append(str(matrix_svg_path))

    if PORTFOLIO_MODE_ON:
        # @covers FR-GATE-20, AC-GATE-20a, AC-GATE-20b -- narrative framing
        # for a cold reader (a stakeholder or new joiner with zero prior
        # context), never the CI-oriented banner --matrix carries. Names
        # only this one repo's registry -- "portfolio" is this repo's own
        # whole thread, not a cross-repo aggregate (fenced explicitly in
        # PRD.md's FR-GATE-20 entry).
        gap_count = v4_status_counts["GAP"]
        pf = []
        pf.append(f"# {target}: what's promised, built, and proven")
        pf.append("")
        pf.append(
            f"This is a snapshot of {target}'s work as of "
            f"{doc['generatedAt']}, written for a reader with no prior "
            "context -- no tooling or jargon required to follow it."
        )
        pf.append("")
        pf.append(
            f"Of {ac_total} thing{'s' if ac_total != 1 else ''} promised "
            f"and checked, **{ac_proven}** {'are' if ac_proven != 1 else 'is'} "
            f"proven with a real, named test ({pct}%); "
            f"**{v4_status_counts['tracked-debt']}** {'are' if v4_status_counts['tracked-debt'] != 1 else 'is'} "
            "being worked on with the gap honestly admitted; "
            f"**{v4_status_counts['backlog']}** {'are' if v4_status_counts['backlog'] != 1 else 'is'} "
            "queued but not started yet."
        )
        if gap_count > 0:
            pf.append(
                f"**{gap_count}** {'are' if gap_count != 1 else 'is'} "
                "silently missing a proof -- the most important number on "
                "this page, and the one to fix first."
            )
        else:
            pf.append("Nothing is silently missing a proof right now.")
        pf.append("")
        pf.append(f"![Coverage bar]({matrix_svg_path.name})")
        pf.append("")
        pf.append("## Details")
        pf.append("")
        pf.append(
            "For anyone who wants specifics: every promised item, grouped "
            "by kind, with its current state."
        )
        pf.append("")
        for typ, label in TYPE_ORDER:
            typed_rows = [r for r in v4_rows if r["type"] == typ]
            if not typed_rows:
                continue
            pf.append(f"### {label}")
            pf.append("")
            for r in sorted(typed_rows, key=lambda row: row["id"]):
                # Cold-reader guardrail: this repo's own registry lines can
                # run to paragraph length, which defeats the point of a
                # narrative snapshot -- strip a redundant leading "ID — "
                # (the bullet already names the ID) and cut to one
                # sentence's worth so the list stays scannable.
                text = r["statement"]
                prefix = f"{r['id']} — "
                if text.startswith(prefix):
                    text = text[len(prefix):]
                if len(text) > 160:
                    cut = text[:160].rsplit(" ", 1)[0]
                    text = cut + "…"
                pf.append(f"- **{r['id']}** ({r['status']}): {text}")
            pf.append("")

        portfolio_md_path.parent.mkdir(parents=True, exist_ok=True)
        portfolio_md_path.write_text("\n".join(pf) + "\n", encoding="utf-8")
        written.append(str(portfolio_md_path))

    print(f"Wrote {', '.join(written)} ({len(v4_rows)} IDs; {ac_proven}/{ac_total} ACs proven)")

# trace-manifest v5 (beta, docs/trace-manifest-v5.md): emitted alongside v4,
# never in place of it -- the doc's own stated bar for the real Gate to
# switch its primary emit is "once the beta settles" (the first external
# emitter, clew, having pushed on the field shapes), which hasn't happened.
# This is v4's own already-known data reshaped, not new computation: tier
# from the type prefix SpecAssay already parses, origin as registry's own
# {path,line} under its new spelling, and parents under the spelling the v5
# doc declares.
#
# THE SPELLING (2026-09-22). v5 declares `parents: [id]`, a list; v4 declares
# `parent`, a scalar. The v5 rows are built from the v4 rows, so the v4
# spelling rode through into the v5 file and no reader keyed on the spec's
# own field ever saw an edge. Loupe reads only the plural, so every edge this
# Gate derived was invisible to the one viewer built to draw them. The v4
# row keeps `parent`: v4 is a frozen contract with strict validators, and
# renaming a field there is not a spelling fix.
#
# The comment this replaces said parents and rollup were left absent on
# purpose, because SpecAssay had no per-ID parent edge. That was true when it
# was written and stopped being true when FR-GATE-90 shipped heading-nesting
# derivation: the rows have carried real edges since, under a name the spec
# does not use. A comment that outlives its own subject is how a reader
# concludes a field is missing when it is merely misspelled.
#
# THE OBJECTIVE TIER (2026-11-19, FR-CASE-50). v5's three tiers stopped one
# short of the question every reader of a thread eventually asks, which is
# why this work exists at all: a walk up from a test reached the story and
# stopped, because the row above the story had nowhere to live. It lives here
# now, as a row like any other with `tier: "objective"`, defined in the case
# file rather than the registry.
tier_by_type = {
    "US": "intent",
    "FR": "requirement",
    "NFR": "requirement",
    "AC": "criterion",
    "OBJ": "objective",
}
v5_rows = []
for row in rows:
    v5_row = dict(row)
    v5_row["tier"] = tier_by_type.get(row["type"], row["type"])
    if row.get("registry"):
        v5_row["origin"] = {"kind": "registry-line", **row["registry"]}
    # Beside origin, never inside it: origin says where the row lives, this
    # says who authored it. Absent when undeclared, so "unassigned" is a fact
    # a reader can count rather than a value that has to be invented.
    if row["id"] in authorship:
        v5_row["authorship"] = authorship[row["id"]]
    # v4's scalar `parent` becomes v5's `parents` list. No edge is invented:
    # a row with no parent gets [], which the v5 doc reads as "fall back to
    # the domain-grouping convention", the same absence the scalar's null
    # meant. The singular does not travel into the v5 file at all, so no
    # reader has two spellings to choose between.
    #
    # @covers AC-CASE-30a, AC-CASE-30c
    # MORE THAN ONE PARENT, AND THE ORDER MATTERS (FR-CASE-50). A story can
    # serve several objectives: that is what a cross-cutting case means, and
    # the list spelling has been waiting for it since v5 was drafted.
    #
    # The order is not cosmetic. The viewer built to walk these edges walks
    # the FIRST parent at each hop, so the first parent has to be the next
    # tier up. For a story that is the objective it serves. For anything
    # below the story it is the row above it in the registry document, and
    # the objectives that row also serves ride after: put an objective first
    # on a requirement and the walk jumps the story tier, which is how a
    # descent that names four levels ends up showing three.
    parent = v5_row.pop("parent", None)
    derived = [parent] if parent else []
    served = serves_by_id.get(row["id"], [])
    ordered = (served + derived) if v5_row["tier"] == "intent" else (derived + served)
    seen_parent = set()
    v5_row["parents"] = [
        p for p in ordered if p and not (p in seen_parent or seen_parent.add(p))
    ]
    v5_rows.append(v5_row)

# @covers FR-CASE-50, AC-CASE-50a, AC-CASE-50b -- the objective rows
# themselves, and the colour they roll up to.
#
# THE COLOUR RULE, ratified 2026-09-22 and written here once: an objective's
# status is the WEAKEST STARTED status beneath it, in the order GAP,
# tracked-debt, proven; `backlog` and `retired` are counted but never
# coloured; an objective with nothing started is `backlog`. It is stated in
# full in docs/trace-manifest-v5.md's rollup section as well, which is where
# a viewer looks, so that two renderings of one manifest cannot disagree
# about a colour each had to invent.
#
# The basis is the subtree, not the children alone, which is the basis the
# rollup already published: a mid-tier GAP must not vanish from an
# ancestor's count. The children themselves are exactly the stories that
# cite the objective (AC-CASE-50a), by the citation and never by a shared
# domain; a requirement that also declares `Serves` keeps that edge as a
# parent without becoming a child of the objective, so the tier's children
# stay one level.
#
# CYCLE SAFETY, because docs/trace-manifest-schema.md cites single-parent as
# the reason the recursive rollup is safe: these edges never make a cycle,
# since they only ever point from a registry row up into the case and no
# objective has a parent. What they do break is partition. A story cited by
# two objectives sits in both subtrees, so an objective's rollup is a count
# over its own subtree and must never be summed with another objective's.
# The registry tree's own rollup is untouched and still single-parent.
OBJECTIVE_WEAKNESS = ("GAP", "tracked-debt", "proven")
stories_by_objective = {}
for row_id, served_ids in serves_by_id.items():
    if row_id.split("-", 1)[0] != "US":
        continue
    for oid in served_ids:
        stories_by_objective.setdefault(oid, []).append(row_id)

objective_rows = []
for oid in objective_order:
    kids = sorted(stories_by_objective.get(oid, []))
    counts = {k: 0 for k in ROLLUP_STATUSES}
    for kid in kids:
        kid_counts = subtree_counts(kid)
        for k in ROLLUP_STATUSES:
            counts[k] += kid_counts[k]
    # @covers FR-CASE-70, AC-CASE-70a -- a superseded objective reads `retired`,
    # which is the word v5 already carries for a row whose life is over, and it
    # carries the record that derived it. The colour rule does not apply: a
    # called-off bet takes no colour from the work beneath it, and the rollup
    # stays because it is a count and a reader may still want it.
    record = objectives[oid]["superseded"]
    obj_row = {
        "id": oid,
        "type": "OBJ",
        "tier": "objective",
        "statement": objectives[oid]["statement"],
        "origin": {"kind": "case-line", "path": case_rel, "line": objectives[oid]["line"]},
        "parents": [],
        "status": (
            "retired" if record
            else next((s for s in OBJECTIVE_WEAKNESS if counts[s]), "backlog")
        ),
    }
    if record:
        obj_row["superseded"] = record
    if kids:
        obj_row["rollup"] = {"rows": sum(counts.values()), **counts}
    objective_rows.append(obj_row)
v5_rows = objective_rows + v5_rows

ext_version = os.environ.get("EXT_VERSION", "0.0.0")
v5_doc = {
    "schemaVersion": 5,
    "format": "trace-manifest",
    "emitter": {"name": "specassay-check", "version": ext_version},
    "targetName": target,
    "repoPath": repo,
    "generatedAt": doc["generatedAt"],
    "gate": doc["gate"],
    # A copy, with the objective count beside the registry count: `rows` now
    # holds both kinds, and statusCounts still counts the registry's rows
    # only, so a reader comparing the two can see where the difference comes
    # from instead of inferring it. An objective's status is a rollup of rows
    # already counted there; adding it would count the same work twice.
    "totals": {**doc["totals"], "objectiveCount": len(objective_rows)},
    # Full 5-value counts (retired included) -- v4's doc carries the
    # 4-value-only view (v4_status_counts) instead; the two documents
    # disagree on this by design, per the version-boundary ruling.
    "statusCounts": status_counts,
    "rows": v5_rows,
}
v5_path = out_path.with_name(out_path.name.replace(".json", ".v5beta.json"))
v5_path.write_text(json.dumps(v5_doc, indent=2) + "\n", encoding="utf-8")
print(f"Wrote {v5_path.name} ({len(v5_rows)} rows, schemaVersion 5, beta)")
print(f"Wrote {out_path} ({len(v4_rows)} rows) gate.ok={doc['gate']['ok']}", flush=True)
# FR-GATE-30: T900's actual unblock check is a human (or CI) reading this
# console output, not just the JSON -- the record lives in the manifest's
# top-level `retired` list either way, but the signal that matters for a
# real "can this task close" judgment call needs to be visible here too.
if retired_list:
    names = ", ".join(r["id"] for r in retired_list)
    print(f"Retired: {len(retired_list)} ({names})", flush=True)
PY

# @covers FR-GATE-190, AC-GATE-190b -- the manifest is written, so this run
# exists and may be trusted. check-traceability.sh refuses to pass any exit 0
# that has not reached this line, because a checker that produced nothing is not
# a checker that found nothing. Nothing below here may move above it.
if [[ -n "${SPECASSAY_RUN_SENTINEL:-}" ]]; then
  printf 'ran\n' > "$SPECASSAY_RUN_SENTINEL" 2>/dev/null || true
fi

# @covers FR-GATE-160, AC-GATE-160b -- an authorship value outside the four is
# a refusal, and the refusal is raised by the one block that parses the field.
if [[ -f "$tmp/authorship_fail.txt" ]]; then
  fail=1
fi

# @covers FR-CASE-40, AC-CASE-40b -- a false link, and an orphan story under
# a project's own ratchet, are refusals raised by the one block that parses
# `Serves` and the case file.
if [[ -f "$tmp/objectives_fail.txt" ]]; then
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "SpecAssay Check (Gate 2): FAILED" >&2
  exit 1
fi

registry_count="$(wc -l < "$tmp/registry.txt" | tr -d ' ')"
if [[ "$registry_count" -eq 0 ]]; then
  # @covers FR-GATE-100, AC-GATE-100a -- green on an empty registry is
  # correct and teaches nothing: the first Windows tester's run ended
  # exactly here ("OK (0 registry IDs)") with no idea what was supposed to
  # happen next. Exit code stays 0; the words change. Two on-ramps are
  # named because both audiences are real: greenfield (Spec Kit flow, the
  # preset makes specs inherit IDs from the registry) and brownfield
  # (existing docs, no IDs yet, mint one against a doc you already have).
  cat <<EOF
SpecAssay Check (Gate 2): OK, registry empty (0 IDs in $REGISTRY)
  Nothing is promised yet, so there is nothing to check. The Gate stays green until a first ID exists; this green proves nothing.
  Mint a first ID, either way:
    greenfield (new work): mint the IDs for a story before writing its spec; the SpecAssay preset makes each Spec Kit spec inherit IDs from $REGISTRY rather than invent them.
      bash $EXT_REL/scripts/mint-id.sh AC LOGIN --authorship case --append "Given a wrong password, when the user signs in, then the form shows an error and no session starts."
    brownfield (existing docs, no IDs yet): pick one requirement from a doc you already have and mint it with the same command, naming the doc in the statement. One is enough to start; do not backfill.
      bash $EXT_REL/scripts/mint-id.sh AC LOGIN --authorship case --append "Given a wrong password (docs/auth.md, Sign-in), when the user signs in, then the form shows an error."
  --authorship names who authored the row, one of case, design, retrospective or constitution, and it is the one field the tool will not fill for you. Leave it off and the row reads as unassigned, which is reported and not refused.
  Then rerun this check. Expect a refusal: the new ID has no spec, task, or test yet, so the Gate reports it as drift and a silent gap. That first honest red is the tool working.
  Clear it either way. An open task line carrying "**Carries**: AC-LOGIN-10", and nothing else yet, is anointed backlog: green and honest.
  Or name the ID in a specs/*/spec.md and on a task line with **Carries**, then write a test named test_AC_LOGIN_10_... and tick the task: proven. While the task is unchecked, or without the test, it is tracked-debt, also green.
EOF
  exit 0
fi
echo "SpecAssay Check (Gate 2): OK ($registry_count registry IDs)"
