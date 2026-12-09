#!/usr/bin/env python3
"""thread-report — the SpecAssay *illuminate* rung.

Diffs a base trace-manifest against a PR-head trace-manifest and buckets the
PR's changed files, then emits a Markdown **SpecAssay Report** for a PR comment
(named the Thread Report until 2026-11; this file keeps its name):

  0. The verdict line — the thread's state and the counts that answer "what did
     this card do": rows proved, rows moved to admitted debt, files off thread.
     Everything else is one click down, in a <details>.
  1. Intent Changed — statements of intent whose wording was restated, with the
     blast-radius re-confirm list (the build and proof written against the old
     wording). Never folded: it asks the reader to do something.
  2. What moved — the family tables, carrying both the move and the state, with
     unchanged rows footnoted rather than listed. One section, not two: the
     tables hold the state, so a bullet list saying the same thing twice is
     display, not truth.
  3. Off thread — changed files that carry no mark tying them to any intent this
     PR moved. Not a defect; a visibility call. Any human tick stays outside the
     fold, because a checkbox nobody can see is not a ceremony.
  4. Receipts — whatever the caller passes with --receipts (a gate log, a
     toolchain line). A receipt, not a headline, so it renders folded.

Doctrine: this **illuminates, never refuses**. It always exits 0 and never
blocks a merge — even when the head Gate is broken, it posts a briefing that
*explains* the break (the blocking ✗ is a separate CI step, not this tool).
"Off thread" is not machine-decidable as a defect (a refactor and a rogue
feature look identical), so it earns a briefing, not a gate. A team can
escalate the off-thread signal to a human tick via `offthread_ack` in the
SpecAssay config.

When given `--pr-url` (and ideally `--head-sha`), files and IDs render as links:
changed files point at their diff hunk in the PR; IDs point at their registry
line. Without PR context the report degrades gracefully to plain code spans.

Zero dependencies. Reads schema v3 / v4 trace-manifests.

Usage:
  thread-report.py --base base.json --head head.json \
      --changed-files changed.txt [--config specassay-check-config.yml]
      [--pr-url https://github.com/o/r/pull/1] [--head-sha SHA]
      [--offthread-ack off|record|required] [--receipts run-log.md]

  --changed-files accepts a file (one path per line) or `-` for stdin.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
import posixpath
import re
import sys
from pathlib import Path

# @covers FR-THREAD-10, AC-THREAD-10 -- the display contract this file is held
# to: one verdict line with the counts, every moved row stated once, unmoved
# rows footnoted rather than listed, everything else inside a <details>, and two
# things that never fold -- Intent Changed, and a required human tick.

BADGE = {"proven": "🟢", "tracked-debt": "🟠", "backlog": "🔵", "GAP": "🔴"}
ACK_CHOICES = ("off", "record", "required")

# The comment's name, and the one plain line that says what it is for. The file
# is still called thread-report.py, and the hidden marker the workflows find the
# comment by is unchanged: neither is something a reader sees.
REPORT_NAME = "SpecAssay Report"
REPORT_PLAIN_LINE = (
    "What this change was asked to do, and what it changed that no requirement "
    "asked for."
)


def load_manifest(path: str, required: bool = False) -> dict:
    """@covers FR-GATE-240, AC-GATE-240c

    A missing base is not a fault: every row then reads as new. A missing head
    is one, because the report's verdict is read from it and no file is not a
    pass.
    """
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except FileNotFoundError:
        if required:
            raise SystemExit(
                f"FAIL: no result at {path}. The report is built from the result "
                "the Gate wrote for the head, and without one there is nothing "
                "to report. This is not a pass."
            )
        return {"rows": [], "gate": {"ok": True}}


NO_VERDICT_LINE = (
    "⚠️ The result carries no verdict. The check did not say this passed, so "
    "it is not read as a pass. Look at the run before anything else."
)


def gate_verdict(head: dict):
    """@covers FR-GATE-240, AC-GATE-240b

    True for a pass, False for a refusal, None when the result does not say.
    Only a literal true is a pass; a missing `gate`, a missing `ok` and any
    other value are all "does not say".
    """
    gate = head.get("gate")
    ok = gate.get("ok") if isinstance(gate, dict) else None
    return ok if isinstance(ok, bool) else None


AUTHORSHIP_VALUES = ("case", "design", "retrospective", "constitution")


def authorship_sentence(rows: list) -> str:
    """@covers FR-GATE-160, AC-GATE-160d, FR-THREAD-20, AC-THREAD-20c

    Who wrote the requirements this change runs through: how many the project's
    CASE asked for, and how many the project decided for itself. The shape is
    fixed because the sentence is read at a glance across reports, and a
    sentence whose wording moves cannot be compared. Ruled 2026-10-02 in plain
    words with number agreement; `case` stays, because it names the project's
    CASE document rather than a metaphor.

    A row with no `authorship` is not silently dropped into "the project". While
    any row is unassigned the sentence says how many, because a breakdown of 5
    requirements presented as the whole of 104 is a lie of omission dressed as a
    count. When *every* row is unassigned there is no breakdown to give, and the
    fifth form says only that: ruled 2026-10-09, after the partial form counted
    four zeros for a remainder that did not exist.
    """
    if not rows:
        # No rows to count is not "none from the case": it is not knowing.
        # Printing zeros here would read as a measured answer.
        return "No author counts: the v5 manifest was not found beside the head manifest."
    counts = {v: 0 for v in AUTHORSHIP_VALUES}
    unassigned = 0
    for r in rows:
        a = r.get("authorship")
        if a in counts:
            counts[a] += 1
        else:
            unassigned += 1
    case = counts["case"]
    project = counts["design"] + counts["retrospective"] + counts["constitution"]
    tail = (f"from the project (design {counts['design']}, "
            f"retrospective {counts['retrospective']}, "
            f"constitution {counts['constitution']})")
    total = len(rows)
    if unassigned == total:
        # The fifth form, ruled 2026-10-09. The partial form below would count
        # zeros for a rest that does not exist: "No author named on 10 of 10
        # requirements; of the rest, 0 came from the case, 0 from the project
        # (design 0, retrospective 0, constitution 0)" is four numbers
        # measuring an empty remainder. Seen on the live comment on #74.
        #
        # One registry row is reachable and common: it is what a cold project
        # has after its first mint, which is why the singular is written out
        # rather than left to read "any of the 1 requirements".
        if total == 1:
            return "No author named on the one requirement."
        return f"No author named on any of the {total} requirements."
    if unassigned:
        return (f"No author named on {unassigned} of {total} requirements; of the rest, "
                f"{case} came from the case, {project} {tail}.")
    if case == 0:
        return f"No requirements came from the case; {project} came {tail}."
    noun = "requirement" if case == 1 else "requirements"
    return f"{case} {noun} came from the case, {project} {tail}."


NUMBER_WORDS = ("no", "one", "two", "three", "four", "five", "six", "seven",
                "eight", "nine", "ten", "eleven", "twelve")


def carries_none_sentence(head: dict) -> str | None:
    """@covers FR-GATE-170, AC-GATE-170d -- how many task lines carry no promise.

    In words, not digits, and only when there are any: a count of zero said
    out loud every time would be noise, and the number is small by nature --
    a registry where many task lines carry nothing is a finding a reader
    should meet as a sentence, not as a metric to watch.
    """
    n = (head.get("totals") or {}).get("carriesNoneCount")
    if not n:
        return None
    word = NUMBER_WORDS[n] if n < len(NUMBER_WORDS) else str(n)
    lines = "line" if n == 1 else "lines"
    names = "names" if n == 1 else "name"
    return f"{word.capitalize()} task {lines} {names} no requirement, declared as `none`."


def refusal_line(head: dict) -> str | None:
    """@covers FR-THREAD-30, AC-THREAD-30a -- a red report says what refused.

    Until 2026-11-25 the verdict said `Do not merge yet` and then counted what
    the change did to the thread, which on a refused run is often nothing: a
    reader was told the state and never the cause, and had to open the job log
    to find that nine findings of one kind had come from a file the comment
    never mentioned.

    By kind and count, in the Gate's own words for the kind, because those are
    the words the log and the manifest use and a reader who goes looking should
    be looking for the same string. The sentence reports and never prescribes:
    this comment has never told anyone what to do about a refusal, and a line
    that started would be the blocking rung wearing the illuminate rung's
    clothes.
    """
    gate = head.get("gate")
    failures = (gate.get("failures") if isinstance(gate, dict) else None) or []
    if not failures:
        return None
    counted: dict[str, int] = {}
    for f in failures:
        kind = str(f.get("kind") or "unnamed")
        counted[kind] = counted.get(kind, 0) + 1
    # Most-numerous first, then alphabetically, so the biggest cause leads and
    # two runs with the same findings read the same way.
    parts = [
        f"**{n}** `{kind}`" for kind, n in
        sorted(counted.items(), key=lambda kv: (-kv[1], kv[0]))
    ]
    total = sum(counted.values())
    noun = "refusal" if total == 1 else "refusals"
    return f"The Gate refused: {total} {noun}, " + ", ".join(parts) + "."


def objectives_line(rows: list, head: dict) -> str | None:
    """@covers FR-THREAD-30, AC-THREAD-30b -- what the comment says of the tier.

    Absent entirely when a project has no objectives, which is most of them:
    a sentence about a tier nobody has turned on is noise, and the authorship
    sentence beside it already taught this room that a count of nothing reads
    as a measurement.

    "Served" counts a declaration from ANY row, which is what the Gate's own
    unserved finding has counted since the tier shipped. Two numbers in one
    comment must not be measured differently. The registry's words once said
    *story* here; that was settled for *any row* on 2026-11-28, and the
    sentence says "nothing serves" to match what it counts.
    """
    objectives = [r for r in rows if r.get("tier") == "objective"]
    if not objectives:
        return None
    superseded = [r for r in objectives if r.get("status") == "retired"]
    live = [r for r in objectives if r.get("status") != "retired"]
    served = {
        p for r in rows if r.get("tier") != "objective"
        for p in (r.get("parents") or [])
    }
    unserved = [r for r in live if r["id"] not in served]
    orphans = sum(
        1 for d in ((head.get("gate") or {}).get("diagnostics") or [])
        if d.get("kind") == "orphan-story"
    )

    # The subject is every objective the case DEFINES, because that is what the
    # sentence says it is counting. The superseded ones are then named as a
    # subtraction from it, and the unserved count is measured over what is
    # left. An earlier draft led with the live count and put the superseded
    # number in brackets after it: rendered on the sample that reads "3
    # objectives (1 superseded)" over a case that defines four, which is a
    # number a reader would have had to check against the manifest.
    total = len(objectives)
    bits = [f"{total} {'objective' if total == 1 else 'objectives'}"]
    if superseded:
        bits.append(f"{len(superseded)} of them superseded")
    if unserved:
        word = "live " if superseded else ""
        bits.append(f"{len(unserved)} {word}that nothing serves")
    elif superseded:
        bits.append("every live one served")
    else:
        bits.append("every one of them served")
    if orphans:
        bits.append(f"{orphans} {'story' if orphans == 1 else 'stories'} serving none")
    return "The case defines " + ", ".join(bits) + "."


def authorship_rows(head_path: str, override: str | None) -> list:
    """The rows to count authorship from.

    `authorship` lives on the v5 row, beside `origin`; this report is handed
    the v4 manifest. Rather than make every caller pass a second path, the
    v5 sibling of --head is read when it is there, which is where the Gate
    writes it. An explicit --head-v5 wins, and a missing file is not an
    error: the sentence then reports every row as unassigned, which is true.

    Every row, objective rows included: two sentences read this list now, and
    each filters for itself. The authorship sentence drops the objective rows
    at its call site, because it counts who authored the project's
    REQUIREMENTS and an objective is not one (it is defined in the case and
    carries no `**Authorship**` field); the objectives sentence wants exactly
    the rows the other one drops. Filtering here, as this function did between
    2026-11-19 and 2026-11-25, left the objectives sentence reading a list its
    own subject had been removed from.
    """
    if override:
        candidate = Path(override)
    else:
        p = Path(head_path)
        candidate = p.with_name(p.name.replace(".json", ".v5beta.json"))
    if not candidate.is_file():
        return []
    try:
        return load_manifest(str(candidate)).get("rows", []) or []
    except (OSError, json.JSONDecodeError):
        # Illuminate, never refuse: a bad v5 file loses the sentence's numbers,
        # not the report.
        print(f"warning: could not read {candidate} for authorship", file=sys.stderr)
        return []


def rows_by_id(manifest: dict) -> dict:
    return {r["id"]: r for r in manifest.get("rows", [])}


def domain_of(id_: str) -> str:
    """US-SYNC-01 -> SYNC. The middle token groups a 'story' thread."""
    parts = id_.split("-")
    return parts[1] if len(parts) >= 3 else parts[0]


# ---- config (minimal, zero-dep reader for the few keys we need) ----

def read_config(path: str | None) -> dict:
    """Pull registry / specs / tasks globs and offthread_ack from the SpecAssay
    config. Only simple `key: "value"` lines matter here; unknown lines ignored."""
    cfg = {
        "registry": "PRD.md",
        "specs": "specs/**/spec.md",
        "tasks": "specs/**/tasks.md",
        "offthread_ack": "off",
        "intent_ack": "off",
    }
    if not path or not Path(path).is_file():
        return cfg
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        m = re.match(
            r'^\s*(registry|specs|tasks|offthread_ack|intent_ack)\s*:\s*["\']?([^"\'#]+?)["\']?\s*(#.*)?$',
            line,
        )
        if m:
            cfg[m.group(1)] = m.group(2).strip()
    for key in ("offthread_ack", "intent_ack"):
        if cfg[key] not in ACK_CHOICES:
            cfg[key] = "off"
    return cfg


def glob_to_regex(glob: str) -> re.Pattern:
    """Path-aware glob: ** matches across /, * within a segment, ? one char."""
    out, i, n = [], 0, len(glob)
    while i < n:
        c = glob[i]
        if glob.startswith("**", i):
            out.append(".*"); i += 2
            if i < n and glob[i] == "/":
                out.append("/?"); i += 1
        elif c == "*":
            out.append("[^/]*"); i += 1
        elif c == "?":
            out.append("[^/]"); i += 1
        else:
            out.append(re.escape(c)); i += 1
    return re.compile("^" + "".join(out) + "$")


def norm(p: str) -> str:
    """Separators forward, and a leading `./` dropped. Nothing else.

    This was `p.lstrip("./")`, and `lstrip` takes a set of characters rather
    than a prefix: it ate every leading dot and slash, so `.github/workflows/x`
    normalized to `github/workflows/x`. The report printed that, and the blob
    and hunk links were built from the same string, so they pointed at a path
    the repository does not have. Both sides of the path matching run through
    here, so the mangling cancelled out when two normalized paths were compared;
    what it did not do is survive being read or clicked.
    """
    p = p.replace("\\", "/")
    return p[2:] if p.startswith("./") else p


def norm_root(p: str) -> str:
    """The project root as a path prefix: ``""``, ``"."`` and ``"./"`` all mean
    the repository root, and all three normalize to the empty prefix.

    The prefix matching below leaned on the old `norm()` eating a bare dot:
    `--config specassay-check-config.yml` with no `--project-root` makes the
    project root exactly ".", and "" is what the matching needs. With `norm()`
    no longer eating dots, the root says it here instead of relying on a bug.
    """
    p = norm(p).rstrip("/")
    return "" if p == "." else p


def norm_ws(s: str) -> str:
    """Collapse whitespace so only substantive wording changes count as a
    restatement (a typo/reflow in whitespace alone is not a restatement)."""
    return re.sub(r"\s+", " ", s or "").strip()


# @covers FR-THREAD-40, AC-THREAD-40b, AC-THREAD-40c -- a rewording is a change
# to the promise's own words. The Gate cuts a row's line-level declarations out
# of its statement, but not the same way on both sides of a comparison: the
# authorship cut takes a closing full stop with it and only runs when the field
# is there, and the serves cut only runs when the config names a case. So a row
# that gained a field, and every serving row of a project that turned the
# objective tier on, compared as different text and read as reworded, on pull
# requests that changed no word of any promise.
#
# The report therefore compares what is left when the declarations, a closing
# full stop and the bold marks are set aside on BOTH sides, whatever each side's
# Gate did. The manifests are not touched and the Gate's reading is as it was:
# `was` and `now` still print the statements exactly as the manifests carry them.
#
# The two patterns are the Gate's own defaults, and a project that sets
# `objective_regex` or `serves_regex` is read from the same config keys, with
# the same quote handling the Gate's reader uses. A pattern that will not
# compile falls back to the default: this comparison must never be the reason a
# report fails to render.
DEFAULT_OBJECTIVE_RE = "OBJ-[A-Z][A-Z0-9]{1,5}-[0-9]{2,}"
DEFAULT_SERVES_RE = r"\*\*Serves\*\*:?|Serves:?"
AUTHORSHIP_FIELD_RE = re.compile(r"\*\*Authorship\*\*:\s*[A-Za-z-]+\s*\.?\s*$")
_DECLARATIONS = {
    "objective": re.compile(r"^(?:%s)$" % DEFAULT_OBJECTIVE_RE),
    "serves": re.compile(DEFAULT_SERVES_RE),
}


def read_declaration_patterns(path: str | None) -> None:
    """Take `objective_regex` and `serves_regex` from the config, if it sets them."""
    if not path or not Path(path).is_file():
        return
    found = {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        m = re.match(r"^(objective_regex|serves_regex):\s*(.*?)\s*$", line)
        if m and m.group(1) not in found:
            value = m.group(2)
            value = value[1:] if value.startswith('"') else value
            value = value[:-1] if value.endswith('"') else value
            found[m.group(1)] = value
    try:
        if found.get("objective_regex"):
            _DECLARATIONS["objective"] = re.compile(r"^(?:%s)$" % found["objective_regex"])
    except re.error:
        pass
    try:
        if found.get("serves_regex"):
            _DECLARATIONS["serves"] = re.compile(found["serves_regex"])
    except re.error:
        pass


def promise_words(statement: str) -> str:
    """The statement with everything that is not the promise set aside."""
    s = AUTHORSHIP_FIELD_RE.sub("", statement or "")
    m = _DECLARATIONS["serves"].search(s)
    if m:
        # Read as the Gate reads it: the run after the mark, while the tokens
        # are objective-shaped, and nothing at all if the first one is not.
        rest, consumed = s[m.end():], 0
        seen = False
        for tok in re.finditer(r"[^\s,;]+", rest):
            bare = tok.group(0).strip("`*_:.()[]").strip()
            if _DECLARATIONS["objective"].match(bare):
                seen, consumed = True, tok.end()
            elif bare or seen:
                break
        if consumed:
            s = re.sub(r"[*_(\[]+$", "", s[:m.start()]) + " " + rest[consumed:]
    # Bold marks are not words; and a bracket an older Gate left open at the
    # end of a statement, having cut the declaration out of it, is not one
    # either.
    s = norm_ws(s.replace("*", ""))
    return s.rstrip(".([ ").rstrip()


def strip_id_prefix(id_: str, statement: str) -> str:
    """`AC-SYNC-02 — Disjoint field edits…` -> `Disjoint field edits…` for display."""
    return re.sub(rf"^\s*{re.escape(id_)}\s*[—–-]\s*", "", statement or "").strip()


# A "concrete token": a value a reword might change that could be objectively
# grepped for in the code — a number-with-optional-unit (5s, 200ms, 60fps, 1000,
# 3.5), a quoted string literal, or an ALL-CAPS identifier/acronym. Ordinary
# words are excluded so prose rewording doesn't false-flag.
CONCRETE_TOKEN = re.compile(
    r'"[^"]*"|\'[^\']*\'|\b\d+(?:\.\d+)?[A-Za-z%]*\b|\b[A-Z][A-Z0-9_]{2,}\b'
)


def concrete_tokens(s: str) -> set:
    return set(CONCRETE_TOKEN.findall(s or ""))


def find_token_in_file(text: str, tok: str):
    """Return (matched, line_no) if `tok` (verbatim) or its numeric core appears
    in `text`, else None. Verbatim wins; the numeric fallback catches `5s` in the
    statement landing as a bare `5` / `5.0` in code."""
    lines = text.split("\n")
    for i, ln in enumerate(lines, 1):
        if tok and tok in ln:
            return tok, i
    m = re.match(r"^(\d+(?:\.\d+)?)", tok or "")
    if m:
        pat = re.compile(r"\b" + re.escape(m.group(1)) + r"\b")
        for i, ln in enumerate(lines, 1):
            if pat.search(ln):
                return m.group(1), i
    return None


# ---- links (optional; only when PR context is supplied) ----

class Linker:
    """Builds GitHub URLs for files (PR diff hunk) and IDs (registry line).

    Diff-hunk anchors use `#diff-<sha256(repo-relative path)>`, GitHub's stable
    (if undocumented) convention. Blob links are the fully-documented fallback.
    `project_prefix` re-prepends the project dir stripped for manifest matching,
    so a project-relative path becomes repo-relative for the URL.
    """

    def __init__(self, pr_url: str, head_sha: str | None, project_prefix: str):
        m = re.match(r"(https?://[^/]+/[^/]+/[^/]+)/pull/(\d+)", pr_url.rstrip("/"))
        self.ok = bool(m)
        self.pr_url = pr_url.rstrip("/")
        self.repo_url = m.group(1) if m else ""
        self.head_sha = head_sha or "HEAD"
        self.prefix = norm_root(project_prefix)

    def _repo_rel(self, project_rel: str) -> str:
        p = norm(project_rel)
        return f"{self.prefix}/{p}" if self.prefix else p

    def file_hunk(self, project_rel: str) -> str:
        rr = self._repo_rel(project_rel)
        digest = hashlib.sha256(rr.encode("utf-8")).hexdigest()
        return f"{self.pr_url}/files#diff-{digest}"

    def blob_line(self, project_rel: str, line: int | None) -> str:
        rr = self._repo_rel(project_rel)
        anchor = f"#L{line}" if line else ""
        return f"{self.repo_url}/blob/{self.head_sha}/{rr}{anchor}"


# ---- who owns the requirements file ----

# Where GitHub looks for the file, in the order it looks. The first one that
# exists is the only one read.
CODEOWNERS_PLACES = (".github/CODEOWNERS", "CODEOWNERS", "docs/CODEOWNERS")

# A handle as GitHub writes one: a user, or an organization's team. An owner
# given as an email address is not printed: the comment is public, and a
# handle is what a reader can act on.
OWNER_HANDLE = re.compile(r"^@[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:/[A-Za-z0-9._-]+)?$")


def codeowners_regex(pattern: str) -> re.Pattern:
    """One CODEOWNERS pattern as a regex over a repository-relative path.

    The rules are the gitignore ones GitHub keeps: a pattern with a slash
    anywhere but its end is anchored at the root, and one without matches at
    any depth; a pattern that names a directory covers everything under it;
    `*` stays inside one path segment and `**` crosses them. `docs/*` covers
    the files directly in `docs` and not the ones nested below, which is
    GitHub's own exception.
    """
    anchored = "/" in pattern.rstrip("/")
    directory = pattern.endswith("/")
    core = pattern.strip("/")
    out, i, n = [], 0, len(core)
    while i < n:
        c = core[i]
        if core.startswith("**/", i):
            out.append("(?:.*/)?"); i += 3
        elif core.startswith("**", i):
            out.append(".*"); i += 2
        elif c == "*":
            out.append("[^/]*"); i += 1
        elif c == "?":
            out.append("[^/]"); i += 1
        elif c == "\\" and i + 1 < n:
            out.append(re.escape(core[i + 1])); i += 2
        else:
            out.append(re.escape(c)); i += 1
    head = "^" if anchored else "^(?:.*/)?"
    if directory:
        tail = "/.*$"
    elif core.endswith("/*"):
        tail = "$"
    else:
        tail = "(?:/.*)?$"
    return re.compile(head + "".join(out) + tail)


def registry_owners(repo_root: str, registry_path: str) -> list:
    """@covers AC-THREAD-20i -- the handles CODEOWNERS names for the registry.

    Read by GitHub's own rules, so the comment names whoever GitHub would ask
    for a review: the first of the three places that exists, and in it the
    last pattern that matches. A last match with no owner beside it means the
    file is deliberately unowned, and that is what is returned.

    Any failure returns no owner. The comment reports and never refuses, and
    the line this feeds is whole without a name in it.
    """
    path = norm(registry_path).lstrip("/")
    if not path:
        return []
    text = None
    for place in CODEOWNERS_PLACES:
        try:
            text = (Path(repo_root or ".") / place).read_text(
                encoding="utf-8", errors="replace")
            break
        except OSError:
            continue
    if text is None:
        return []
    owners: list = []
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        fields = re.split(r"(?<!\\)\s+", line)
        pattern, rest = fields[0], fields[1:]
        named = []
        for token in rest:
            if token.startswith("#"):
                break
            if OWNER_HANDLE.match(token) and token not in named:
                named.append(token)
        try:
            if codeowners_regex(pattern).match(path):
                owners = named
        except re.error:
            continue
    return owners


def registry_repo_path(cfg: dict, project_root: str, repo_root: str) -> str:
    """The registry file as CODEOWNERS would name it: relative to the
    repository root, where the config names it relative to the project."""
    reg = norm(cfg.get("registry", ""))
    if not reg:
        return ""
    pref = norm_root(project_root)
    if pref and Path(pref).is_absolute():
        try:
            rel = Path(pref).resolve().relative_to(Path(repo_root or ".").resolve())
        except ValueError:
            return ""
        pref = norm_root(rel.as_posix())
    return f"{pref}/{reg}" if pref else reg


def requirements_changed_line(owners: list) -> str:
    """@covers AC-THREAD-20h, AC-THREAD-20i, AC-THREAD-20c

    The one line that says this pull request is a different kind of thing: it
    changes what the code is required to do. No counts, because the verdict
    line above it carries them. Two sentences, so that the first reads whole
    whether or not anyone is named in the second. The line asks: nothing here
    or in any workflow checks who merges.
    """
    lead = "⚠️ This pull request changes what the code is required to do."
    if not owners:
        return f"{lead} Someone who owns the requirements should merge."
    if len(owners) == 1:
        who, verb = owners[0], "owns"
    else:
        who, verb = ", ".join(owners[:-1]) + " and " + owners[-1], "own"
    return f"{lead} {who} {verb} the requirements file and should merge."


# ---- classification ----

def on_thread_paths(head: dict) -> set:
    """Every path the head manifest ties to an intent: coverage marks, proofs,
    and the registry file itself."""
    paths = set()
    for r in head.get("rows", []):
        for h in r.get("implementations", []):
            if h.get("path"):
                paths.add(norm(h["path"]))
        for pr in r.get("proofs", []):
            if pr.get("path"):
                paths.add(norm(pr["path"]))
        reg = r.get("registry")
        if reg and reg.get("path"):
            paths.add(norm(reg["path"]))
    return paths


def spec_folders_on_disk(rels: list, spec_re: re.Pattern, project_dir: Path) -> set:
    """The folders above the given project-relative paths that hold, on disk, a
    file matching the specs glob. The project's root is never one of them.

    Each folder is listed once however many changed files sit under it. A
    folder that is not there, or cannot be read, holds nothing: the report
    never refuses.
    """
    seen, found = set(), set()
    for rel in rels:
        folder = posixpath.dirname(rel)
        while folder and folder not in seen:
            seen.add(folder)
            try:
                names = os.listdir(project_dir / folder)
            except OSError:
                names = []
            if any(spec_re.match(f"{folder}/{name}") for name in names):
                found.add(folder)
            folder = posixpath.dirname(folder)
    return found


def classify_changed(changed: list, head: dict, cfg: dict, project_prefix: str = "",
                     repo_root: str = ".") -> tuple:
    """@covers FR-THREAD-50, AC-THREAD-50a

    Split changed files into on-thread vs off-thread.

    On the thread = the file carries a mark tying it to an intent (it appears in
    the head manifest's coverage/proofs/registry), OR it is a registry / spec /
    tasks file (glob match), OR a folder above it holds a spec. Everything else
    changed is 'off'.

    A spec's folder is found two ways: a file matching the specs glob is in it
    on disk, or one is among the changed files (so a feature folder deleted
    whole, whose spec is no longer on disk, is not listed paper by paper). The
    project's root never counts, or a glob loose enough to match a file there
    would claim the whole project.

    `changed` paths are repo-relative (as `git diff` gives them); manifest paths
    and config globs are relative to the *project* root. `project_prefix` (the
    project dir within the repo, e.g. "examples/example-app") bridges the two:
    files under it are matched project-relative; files outside it belong to no
    SpecAssay project here and are skipped. `repo_root` is where the checkout
    is, for the look on disk.
    """
    on_paths = on_thread_paths(head)
    reg = norm(cfg.get("registry", ""))
    spec_re = glob_to_regex(cfg.get("specs", "specs/**/spec.md"))
    task_re = glob_to_regex(cfg.get("tasks", "specs/**/tasks.md"))
    pref = norm_root(project_prefix)

    rels = []
    for raw in changed:
        p = norm(raw)
        if not p:
            continue
        if pref:
            if p == pref:
                continue
            if p.startswith(pref + "/"):
                rels.append(p[len(pref) + 1:])
            # else: outside the governed project — not this thread's concern
        else:
            rels.append(p)

    project_dir = Path(repo_root or ".") / pref if pref else Path(repo_root or ".")
    spec_dirs = spec_folders_on_disk(rels, spec_re, project_dir)
    spec_dirs |= {posixpath.dirname(r) for r in rels if spec_re.match(r)}
    spec_dirs.discard("")

    def in_spec_folder(rel: str) -> bool:
        folder = posixpath.dirname(rel)
        while folder:
            if folder in spec_dirs:
                return True
            folder = posixpath.dirname(folder)
        return False

    near, far = [], []
    for rel in rels:
        is_on = (
            rel in on_paths
            or rel == reg
            or bool(spec_re.match(rel))
            or bool(task_re.match(rel))
            or in_spec_folder(rel)
        )
        # `distance` is binary today (0 on-thread / 1 far); the field is reserved
        # so a future grader (same-dir, import-adjacent, call-graph) can refine it.
        (near if is_on else far).append({"path": rel, "distance": 0 if is_on else 1})
    return near, far


# ---- what moved ----

def what_moved(base: dict, head: dict) -> dict:
    b, h = rows_by_id(base), rows_by_id(head)
    minted = [i for i in h if i not in b]
    retired = [i for i in b if i not in h]
    changes = []
    restated = []
    for id_ in h:
        if id_ not in b:
            continue
        bo, ho = b[id_], h[id_]
        # Restatement: the intent's own wording moved. Whitespace does not
        # count, and neither does anything promise_words sets aside.
        bs, hs = bo.get("statement", ""), ho.get("statement", "")
        if bs and hs and promise_words(bs) != promise_words(hs):
            restated.append({"id": id_, "was": bs, "now": hs})
        if bo.get("status") != ho.get("status"):
            changes.append({
                "id": id_, "from": bo.get("status"), "to": ho.get("status"),
                "kind": "status",
            })
        else:
            added_proof = len(ho.get("proofs", [])) - len(bo.get("proofs", []))
            added_cover = len(ho.get("implementations", [])) - len(bo.get("implementations", []))
            if added_proof > 0 or added_cover > 0:
                changes.append({
                    "id": id_, "kind": "carrier",
                    "proofs": added_proof, "covers": added_cover,
                })
    return {"minted": minted, "retired": retired, "changes": changes, "restated": restated}


# ---- render ----

def fold(summary: str, body: list) -> list:
    """One click down. GitHub only renders Markdown inside <details> when a
    blank line separates it from the tags, so the blank lines are load-bearing."""
    while body and not body[-1].strip():
        body = body[:-1]
    return ["<details>", f"<summary>{summary}</summary>", ""] + body + ["", "</details>", ""]


def render(base: dict, head: dict, near: list, far: list, ack: str,
           link: Linker | None = None, project_root: str = "",
           intent_ack: str = "off", receipts: str = "",
           authorship: list | None = None,
           owners: list | None = None) -> str:
    moved = what_moved(base, head)
    h = rows_by_id(head)
    said = gate_verdict(head)
    gate_ok = said is True
    near_set = {n["path"] for n in near}
    # Rows whose move is a registry edit (minted or restated) rather than a carrier
    # change — for these, the change that moved the row lives in the registry file.
    registry_moved = set(moved["minted"]) | {r["id"] for r in moved["restated"]}
    out = []

    # What each moved row did, as one line per row. Built once and read twice:
    # by the verdict line's counts and by the family tables. A row can do more
    # than one thing (minted AND restated), so notes accumulate per ID.
    move_note: dict = {}

    def note(id_: str, text: str) -> None:
        move_note.setdefault(id_, []).append(text)

    landed: dict = {}  # status -> how many rows moved INTO it in this PR
    carrier_only = 0
    for c in moved["changes"]:
        if c["kind"] == "status":
            landed[c["to"]] = landed.get(c["to"], 0) + 1
            note(c["id"], f"`{c['from']}` → {BADGE.get(c['to'],'')} **`{c['to']}`**")
        else:
            carrier_only += 1
            got = []
            if c.get("covers", 0) > 0:
                got.append(f"+{c['covers']} `@covers` line")
            if c.get("proofs", 0) > 0:
                got.append(f"+{c['proofs']} test")
            held = h.get(c["id"], {}).get("status", "")
            note(c["id"], f"{', '.join(got)} · state unchanged: {BADGE.get(held,'')} `{held}`")
    for i in moved["minted"]:
        st = h.get(i, {}).get("status", "backlog")
        move_note.setdefault(i, []).insert(0, f"🆕 new ({BADGE.get(st,'')} `{st}`)")
    for r in moved["restated"]:
        note(r["id"], "✍️ reworded")
    for i in moved["retired"]:
        note(i, "🪦 retired (the ID is never reused)")

    # Header — the name, then one line a reader can take in whole: what to do
    # next, and the counts that say what this change did. Everything else folds.
    #
    # @covers FR-THREAD-20, AC-THREAD-20a, AC-THREAD-20c -- ruled 2026-10-02:
    # the first line a stranger reads says the next action in plain words, and
    # every count agrees in number with itself. The house words moved to the
    # footer's "Words used here", where a reader meets each one with its
    # definition beside it rather than in the line they read first.
    #
    # @covers AC-THREAD-20e -- the name and the plain line that says what the
    # comment is are ONE source line, because AC-THREAD-10 holds the verdict to
    # the second non-empty line and nothing may sit between the two. The break
    # and the small type are inline markup inside the heading; no dash of any
    # kind joins the name to the line.
    out.append(f"## {REPORT_NAME}<br><sub>{REPORT_PLAIN_LINE}</sub>")
    out.append("")
    # A required tick is unticked the moment this report renders: a tick attests
    # to a specific head, and the report reposts on every push. So a required
    # ceremony with anything to acknowledge is, here, always waiting on a person.
    required_box = bool(
        (ack == "required" and far) or (intent_ack == "required" and moved["restated"])
    )
    # Amended 2026-11-28: an added or a retired requirement needs a person too,
    # as a reworded one always did. The line under the verdict says of all three
    # that someone who owns the requirements should merge, and a green verdict
    # above that line would contradict it. Only these words change: no status is set from
    # them and no workflow reads them.
    requirements_changed = bool(
        moved["minted"] or moved["retired"] or moved["restated"]
    )
    needs_person = requirements_changed or required_box
    if not gate_ok:
        verdict = "🔴 **Do not merge yet**"
    elif needs_person:
        verdict = "🟡 **Needs a person**"
    else:
        verdict = "🟢 **Ready to review**"
    tally = []
    if landed.get("proven"):
        n = landed["proven"]
        tally.append(f"**{n}** now {'has' if n == 1 else 'have'} a test")
    if landed.get("tracked-debt"):
        n = landed["tracked-debt"]
        tally.append(f"**{n}** now {'has' if n == 1 else 'have'} a declared debt")
    if landed.get("GAP"):
        n = landed["GAP"]
        tally.append(f"**{n}** {'has' if n == 1 else 'have'} neither")
    if landed.get("backlog"):
        tally.append(f"**{landed['backlog']}** back to not started")
    if moved["minted"]:
        n = len(moved["minted"])
        tally.append(f"**{n}** new {'requirement' if n == 1 else 'requirements'}")
    if moved["retired"]:
        tally.append(f"**{len(moved['retired'])}** retired")
    if moved["restated"]:
        tally.append(f"**{len(moved['restated'])}** reworded")
    if carrier_only:
        tally.append(f"**{carrier_only}** gained code or a test, state unchanged")
    if not tally:
        tally.append("**no requirements changed**")
    if far:
        n = len(far)
        # The plural bug this pass fixes: a count of one printed "files".
        noun = "file" if n == 1 else "files"
        tally.append(f"**{n}** changed {noun} no requirement claims")
    else:
        tally.append("**every changed file is claimed**")
    out.append(" · ".join([verdict] + tally))
    out.append("")
    # @covers FR-THREAD-30, AC-THREAD-30a -- the first thing under the verdict,
    # because a reader who has just been told not to merge is owed the reason
    # before anything else on the page.
    # @covers AC-GATE-240b -- a red verdict with no finding under it would
    # leave the reader guessing, so the reason is the first thing under it.
    if said is None:
        out.append(NO_VERDICT_LINE)
        out.append("")
    refused = refusal_line(head)
    if refused:
        out.append(refused)
        out.append("")
    # @covers AC-THREAD-20h -- directly under the verdict, and on a refused run
    # after the line that says what refused, which AC-THREAD-30a keeps first.
    if requirements_changed:
        out.append(requirements_changed_line(owners or []))
        out.append("")
    # @covers FR-THREAD-30, AC-THREAD-30b
    if authorship is not None:
        objectives = objectives_line(authorship, head)
        if objectives:
            out.append(objectives)
            out.append("")
    # @covers FR-GATE-160, AC-GATE-160d -- above the table, unfolded, so who
    # authored the registry is read without opening anything.
    #
    # The objective rows come out here: the sentence counts who authored the
    # project's requirements, and an objective is defined in the case and
    # carries no `**Authorship**` field to fill in. A list that was non-empty
    # and is now empty held nothing but objectives, in which case there are no
    # requirements to count and the sentence is left out rather than reporting
    # a registry it cannot see.
    if authorship is not None:
        requirements = [r for r in authorship if r.get("tier") != "objective"]
        if requirements or not authorship:
            out.append(authorship_sentence(requirements))
            out.append("")
    carries_none = carries_none_sentence(head)
    if carries_none:
        out.append(carries_none)
        out.append("")

    def fmt_id(id_: str) -> str:
        row = h.get(id_)
        reg = (row or {}).get("registry") or {}
        if link and link.ok and reg.get("path"):
            return f"[`{id_}`]({link.blob_line(reg['path'], reg.get('line'))})"
        return f"`{id_}`"

    def changed_carriers(id_: str) -> list:
        """The proof/impl files this PR changed that carry this ID — on-thread
        files, rendered inline so the reviewer can click straight to the change."""
        row = h.get(id_) or {}
        seen, hits = set(), []
        for kind, key in (("proof", "proofs"), ("covers", "implementations")):
            for c in row.get(key, []):
                p = norm(c.get("path", ""))
                if p and p in near_set and p not in seen:
                    seen.add(p)
                    hits.append((kind, p))
        return hits

    def changed_in(id_: str) -> str:
        """Where in this PR the change that moved this row lives — the carrier
        files it touched, or the registry file when the move was a mint or a
        restatement. The word `none` when the move came from a file carrying no
        mark of its own (a task line gaining a **Carries**, say): the table says
        the row moved, and does not invent a link it cannot stand behind.

        @covers AC-THREAD-20j -- this cell held an em dash until 2026-11-28. The
        word reads as absence where a dash read as punctuation, and it was the
        last em dash in the comment's own words."""
        hits = changed_carriers(id_)
        if hits:
            return " ".join(
                f"[`{p.rsplit('/', 1)[-1]}`]({link.file_hunk(p)})" if (link and link.ok)
                else f"`{p.rsplit('/', 1)[-1]}`"
                for _kind, p in hits
            )
        if id_ in registry_moved:
            reg = (h.get(id_) or {}).get("registry", {}).get("path")
            if reg:
                label = reg.rsplit("/", 1)[-1]
                return f"[`{label}`]({link.file_hunk(reg)})" if (link and link.ok) else f"`{label}`"
        return "none"

    # 1. Intent Changed — restated statements of intent + blast-radius re-confirm list
    if moved["restated"]:
        _carrier_cache: dict = {}

        def carrier_text(prel: str) -> str:
            if prel not in _carrier_cache:
                try:
                    base_dir = Path(project_root) if project_root else Path(".")
                    _carrier_cache[prel] = (base_dir / prel).read_text(
                        encoding="utf-8", errors="replace")
                except OSError:
                    _carrier_cache[prel] = ""
            return _carrier_cache[prel]

        def clink(p: str, ln, matched_line=None) -> str:
            target = matched_line or ln
            label = p.rsplit("/", 1)[-1] + (f":{target}" if target else "")
            return f"[`{label}`]({link.blob_line(p, target)})" if (link and link.ok) else f"`{label}`"

        # The two honest shapes of an intent PR, told apart by the carriers:
        # a discovery PR moves them in the same PR as the restatement (coherent),
        # an intent-first PR leaves them untouched (they owe a re-confirm).
        changed_set = {n["path"] for n in near} | {f["path"] for f in far}

        def updated_mark(p: str, inline: bool = False) -> str:
            if p not in changed_set:
                return ""
            label = "changed here" if inline else "◀ changed in this pull request"
            body = f"[{label}]({link.file_hunk(p)})" if (link and link.ok) else label
            return f" ({body})" if inline else f" · {body}"

        out.append("### Reworded requirements")
        n = len(moved["restated"])
        noun = "requirement was" if n == 1 else "requirements were"
        poss = "Its" if n == 1 else "Their"
        out.append(
            f"⚠️ {n} {noun} reworded. {poss} code and tests were written against the "
            "old wording, so check that each still satisfies the new one."
        )
        out.append("")
        for r in moved["restated"]:
            id_ = r["id"]
            out.append(f"- **{fmt_id(id_)}**: reworded")
            out.append(f"  - was: _{strip_id_prefix(id_, r['was'])}_")
            out.append(f"  - now: _{strip_id_prefix(id_, r['now'])}_")
            row = h.get(id_) or {}
            carriers = [(norm(c["path"]), c.get("line"))
                        for c in row.get("implementations", []) + row.get("proofs", [])
                        if c.get("path")]
            left = concrete_tokens(r["was"]) - concrete_tokens(r["now"])
            arrived = concrete_tokens(r["now"]) - concrete_tokens(r["was"])

            if not carriers:
                out.append("  - _no code or tests to check yet; this requirement is not started._")
                continue

            # Look for an old concrete value still living in a carrier (Tier 1).
            hits: dict = {}
            if left:
                for (p, ln) in carriers:
                    txt = carrier_text(p)
                    for tok in sorted(left):
                        found = find_token_in_file(txt, tok) if txt else None
                        if found:
                            hits[(p, ln)] = found  # (matched, line_no)
                            break

            if hits:  # Tier 1 — pinpointed
                out.append("  - check:")
                for (p, ln) in carriers:
                    if (p, ln) in hits:
                        matched, mline = hits[(p, ln)]
                        out.append(f"    - {clink(p, ln, mline)} · ⚠ still contains the old `{matched}`{updated_mark(p)}")
                    else:
                        out.append(f"    - {clink(p, ln)}{updated_mark(p)}")
            elif left:  # Tier 2 — value changed, not found verbatim
                chg = "`" + "`, `".join(sorted(left)) + "`"
                to = (" to `" + "`, `".join(sorted(arrived)) + "`") if arrived else ""
                out.append(
                    f"  - _The value changed from {chg}{to}, and neither appears "
                    "literally in the code or tests. Check by reading._"
                )
                out.append("  - check: " + " · ".join(f"{clink(p, ln)}{updated_mark(p, inline=True)}" for (p, ln) in carriers))
            else:  # Tier 3 — prose / semantic, the default
                out.append(
                    "  - _Wording only, with no value to search for. Read the code "
                    "and its test against the new wording._"
                )
                out.append("  - check: " + " · ".join(f"{clink(p, ln)}{updated_mark(p, inline=True)}" for (p, ln) in carriers))
        # Affirm rung: escalate re-confirmation to a human tick via `intent_ack`.
        if intent_ack == "record":
            out.append("")
            out.append("- [ ] **Every reworded requirement still holds: its code and tests checked.** _(tick to record; informational)_")
        elif intent_ack == "required":
            out.append("")
            out.append("- [ ] **Every reworded requirement still holds: its code and tests checked.** _(a human must tick this before merge, `intent_ack: required`)_")
        out.append("")

    # 2. What moved — the family tables. One section, not two: the table carries
    # the move AND the state, so the reader is not told the same fact twice. Only
    # rows this PR moved are listed; the rest of each family is footnoted with its
    # status counts, so the state is still there without the reading.
    type_rank = {"US": 0, "FR": 1, "NFR": 2, "AC": 3}
    moved_ids = set(move_note)
    if moved_ids:
        families: dict = {}
        for id_ in moved_ids:
            families.setdefault(domain_of(id_), []).append(id_)
        fam_count = len(families)
        row_noun = "requirement" if len(moved_ids) == 1 else "requirements"
        fam_noun = "area" if fam_count == 1 else "areas"
        body = []
        for dom in sorted(families):
            ids = sorted(families[dom], key=lambda i: (type_rank.get(i.split("-")[0], 9), i))
            body.append(f"**{dom}**")
            body.append("")
            body.append("| ID | What changed | Where |")
            body.append("|----|--------------|-------|")
            for id_ in ids:
                body.append(
                    f"| {fmt_id(id_)} | {' · '.join(move_note[id_])} | {changed_in(id_)} |"
                )
            rest: dict = {}
            for r in head.get("rows", []):
                if domain_of(r["id"]) == dom and r["id"] not in moved_ids:
                    rest[r["status"]] = rest.get(r["status"], 0) + 1
            if rest:
                total = sum(rest.values())
                noun = "requirement" if total == 1 else "requirements"
                breakdown = ", ".join(
                    f"{rest[st]} {BADGE.get(st,'')} {st}"
                    for st in sorted(rest, key=lambda k: (-rest[k], k))
                )
                body.append(
                    f"\n<sub>+{total} {noun} in this area did not change, not listed: "
                    f"{breakdown}.</sub>"
                )
            body.append("")
        out.extend(fold(
            f"<b>What changed</b>: {len(moved_ids)} {row_noun} in {fam_count} {fam_noun}",
            body,
        ))

    # 3. Off thread. The list folds; the human tick does not — a checkbox nobody
    # can see is not a ceremony, and `offthread_ack: required` holds a merge on it.
    if far:
        n = len(far)
        noun = "file" if n == 1 else "files"
        pron = "it" if n == 1 else "them"
        # @covers AC-THREAD-50b — the sentence says what classify_changed tests.
        # It used to say "a requirement this pull request moved", and nothing
        # here ever asked whether the requirement moved.
        body = [
            f"Changed, and nothing ties {pron} to a requirement: no `@covers` line "
            "the check read, no test named for a requirement, and not the "
            "requirements file, a spec, a tasks file or a file in a spec's folder. "
            "Not a defect: a refactor and unwanted scope look the same here. "
            "Worth a glance:",
            "",
        ]
        for f in far:
            fp = f["path"]
            body.append(f"- [`{fp}`]({link.file_hunk(fp)})" if (link and link.ok) else f"- `{fp}`")
        out.extend(fold(
            f"<b>Changed files no requirement claims</b>: {n} {noun}", body))
        if ack == "record":
            out.append("- [ ] **These unclaimed changes are incidental.** _(tick to record; informational)_")
            out.append("")
        elif ack == "required":
            out.append("- [ ] **These unclaimed changes are incidental.** _(a human must tick this before merge, `offthread_ack: required`)_")
            out.append("")
    else:
        out.append("_Every changed file is tied to a requirement. Nothing is unclaimed._")
        out.append("")

    # 4. Receipts — the run behind the report. A receipt, not a headline.
    if receipts.strip():
        out.extend(fold("<b>The run behind this report</b>",
                        receipts.rstrip().split("\n")))

    out.append("---")
    # @covers FR-THREAD-20, AC-THREAD-20b -- no house word, here or above, and
    # no list of words to teach. Ruled 2026-10-02: SpecAssay speaks in
    # requirements, tests and pull requests. Until 2026-11-28 this line defined
    # three house words; the comment prints none of them now, so it needs no
    # glossary.
    #
    # @covers AC-THREAD-20f, AC-THREAD-20g -- the footer says what blocks and
    # what never does, and its hint describes the setting in words: a reader
    # who has not opened the config is not handed one of its keys. The tick
    # lines above still end in theirs, which AC-THREAD-20d holds.
    ack_note = (
        "The SpecAssay config can ask a person to tick off the unclaimed files, "
        "for the record or before merge."
        if ack == "off"
        else f"Acknowledgement of unclaimed files: **{ack}**."
    )
    out.append(
        "<sub>This comment reports; it never blocks. The check blocks when the "
        "Gate refuses. A changed file no requirement "
        f"claims is a note, not a failure. {ack_note}</sub>"
    )
    return "\n".join(out).rstrip() + "\n"


def read_changed(arg: str) -> list:
    if arg == "-":
        text = sys.stdin.read()
    else:
        text = Path(arg).read_text(encoding="utf-8")
    return [ln.strip() for ln in text.splitlines() if ln.strip()]


def main() -> int:
    ap = argparse.ArgumentParser(description=f"Emit a {REPORT_NAME} (Markdown).")
    ap.add_argument("--base", required=True, help="base-branch trace-manifest.json")
    ap.add_argument("--head", required=True, help="PR-head trace-manifest.json")
    ap.add_argument("--changed-files", required=True, help="file with one changed path per line, or - for stdin")
    ap.add_argument("--config", default=None, help="specassay-check-config.yml (registry/specs/tasks/offthread_ack)")
    ap.add_argument("--head-v5", default=None,
                    help="PR-head trace-manifest.v5beta.json, which carries authorship; "
                         "defaults to the v5 sibling of --head")
    ap.add_argument("--project-root", default=None,
                    help="project dir within the repo (e.g. examples/example-app); "
                         "defaults to the --config file's directory. Bridges repo-relative "
                         "changed paths to the project-relative manifest paths.")
    ap.add_argument("--repo-root", default=None,
                    help="the repository root, where CODEOWNERS and the folders "
                         "that hold a spec are looked for; defaults to the "
                         "current directory")
    ap.add_argument("--pr-url", default=None,
                    help="PR URL (https://github.com/o/r/pull/N); enables file/ID links")
    ap.add_argument("--head-sha", default=None, help="head commit SHA for blob (ID) links")
    ap.add_argument("--offthread-ack", default=None, choices=ACK_CHOICES,
                    help="the affirm ceremony on the off-thread list; overrides the config key")
    ap.add_argument("--intent-ack", default=None, choices=ACK_CHOICES,
                    help="the affirm ceremony on restated intent; overrides the config key")
    ap.add_argument("--receipts", default=None,
                    help="a Markdown file whose contents render folded at the end of the "
                         "report (a gate log, a toolchain line). The report never reads or "
                         "reformats it; a receipt belongs under one click, not in the lead.")
    ap.add_argument("--out", default="-", help="write report here (default stdout)")
    args = ap.parse_args()

    base = load_manifest(args.base)
    head = load_manifest(args.head, required=True)
    cfg = read_config(args.config)
    read_declaration_patterns(args.config)
    changed = read_changed(args.changed_files)
    project_root = args.project_root
    if project_root is None and args.config:
        project_root = str(Path(args.config).parent)
    project_root = project_root or ""

    ack = args.offthread_ack if args.offthread_ack is not None else cfg.get("offthread_ack", "off")
    intent_ack = args.intent_ack if args.intent_ack is not None else cfg.get("intent_ack", "off")
    link = Linker(args.pr_url, args.head_sha, project_root) if args.pr_url else None

    receipts = ""
    if args.receipts:
        try:
            receipts = Path(args.receipts).read_text(encoding="utf-8", errors="replace")
        except OSError as exc:
            # Illuminate, never refuse: a missing receipt loses the appendix, not
            # the report, and says so on stderr rather than in the reader's face.
            print(f"warning: --receipts {args.receipts}: {exc}", file=sys.stderr)
    repo_root = args.repo_root or "."
    near, far = classify_changed(changed, head, cfg, project_root, repo_root)
    owners = registry_owners(
        repo_root, registry_repo_path(cfg, project_root, repo_root))
    report = render(base, head, near, far, ack, link, project_root,
                    intent_ack=intent_ack, receipts=receipts,
                    authorship=authorship_rows(args.head, args.head_v5),
                    owners=owners)

    if args.out == "-":
        sys.stdout.write(report)
    else:
        Path(args.out).write_text(report, encoding="utf-8")
    return 0  # illuminate, never refuse


if __name__ == "__main__":
    raise SystemExit(main())
