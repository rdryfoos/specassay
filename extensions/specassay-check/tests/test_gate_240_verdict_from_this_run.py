"""FR-GATE-240: a pass is read only from a verdict this run wrote.

Found 2026-11-30 and written up as issue 103. Two things, one fault:

- Three readers took a result with no verdict in it as a pass: the verdict step
  of the shipped workflow, the same step in this repository's own workflow, and
  the comment's first line.
- The shipped CI sequence ran the Gate, let it fail, and copied whatever
  manifest was at the path. A project that commits its manifest then handed on
  the last passing run's file when the Gate could not run at all, and the pull
  request got a green tick and a green comment from a check that never ran.

The fixtures are made up. The CI tests drive the shipped script on a real
repository, and the workflow tests run the step's own text as the workflows
carry it, so what is proved is what CI runs.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import textwrap
from pathlib import Path

import pytest

EXT_SRC = Path(__file__).resolve().parents[1]
REPO = EXT_SRC.parents[1]
THREAD_REPORT = EXT_SRC / "scripts" / "thread-report.py"
SHIPPED = ".specify/extensions/specassay-check/scripts"
IMPL = f"{SHIPPED}/check-traceability.impl.sh"
DID_NOT_RUN = "the requirements check did not run on this commit"
NO_VERDICT = "The result carries no verdict."

PASSING = {"ok": True, "failures": []}
ROW = {"id": "AC-OVEN-10a", "statement": "The oven holds its set heat.", "status": "backlog"}


def _run(argv, cwd, check=True):
    proc = subprocess.run(
        argv, cwd=cwd, capture_output=True, text=True, timeout=120,
        env={**os.environ,
             "GIT_AUTHOR_NAME": "This Run", "GIT_AUTHOR_EMAIL": "run@example.com",
             "GIT_COMMITTER_NAME": "This Run", "GIT_COMMITTER_EMAIL": "run@example.com"},
    )
    if check and proc.returncode != 0:
        raise AssertionError(
            f"{' '.join(str(a) for a in argv)} failed ({proc.returncode})\n"
            f"--- stdout ---\n{proc.stdout}\n--- stderr ---\n{proc.stderr}"
        )
    return proc


@pytest.fixture
def committed(tmp_path):
    """A project that commits its manifest with its tree: one promise, a passing
    run, and that run's manifest in the commit. Returns (root, git, base)."""
    root = tmp_path / "repo"
    root.mkdir()

    def git(*args):
        return _run(["git", *args], root).stdout.strip()

    git("init", "-q", "-b", "main", ".")
    ext = root / ".specify" / "extensions" / "specassay-check"
    ext.parent.mkdir(parents=True)
    shutil.copytree(EXT_SRC, ext, ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copy(ext / "config-template.yml", ext / "specassay-check-config.yml")
    (root / ".gitignore").write_text("__pycache__/\nci-out/\n")
    (root / "PRD.md").write_text("# Registry\n\n- AC-OVEN-10a — The oven holds its set heat.\n")
    (root / "specs" / "oven").mkdir(parents=True)
    (root / "specs" / "oven" / "spec.md").write_text("AC-OVEN-10a\n")
    (root / "specs" / "oven" / "tasks.md").write_text("- [ ] T001 Build — **Carries**: AC-OVEN-10a\n")
    _run(["bash", f"{SHIPPED}/check-traceability.sh"], root)
    assert json.loads((root / "trace-manifest.json").read_text())["gate"]["ok"] is True
    git("add", "-A")
    git("commit", "-qm", "One promise, owed; the Gate passes; the manifest is committed")
    assert "trace-manifest.json" in git("ls-files").split()
    return root, git, git("rev-parse", "HEAD")


def _ci(root, base, head):
    out = root / "ci-out"
    shutil.rmtree(out, ignore_errors=True)
    proc = _run(
        ["bash", f"{SHIPPED}/ci-thread-report.sh", "--base-sha", base, "--head-sha", head,
         "--out-dir", str(out), "--pr-url", "https://example.com/acme/oven/pull/3"],
        root, check=False,
    )
    return proc, out


def _break_the_thread(root):
    # A spec cites an ID the registry does not hold. The Gate refuses this.
    (root / "specs" / "oven" / "spec.md").write_text("AC-OVEN-10a\nAC-OVEN-99z\n")


def _break_the_gate(root):
    # The implementation no longer parses, so the check cannot run at all.
    impl = root / IMPL
    impl.write_text(impl.read_text() + "\nif then fi (\n")


def test_AC_GATE_240a_a_gate_that_cannot_run_is_not_read_from_the_committed_manifest(committed):
    """@covers FR-GATE-240, AC-GATE-240a"""
    root, git, base = committed
    git("switch", "-q", "-c", "feature")
    _break_the_thread(root)
    _break_the_gate(root)
    git("add", "-A")
    git("commit", "-qm", "The pull request: a broken thread, and a Gate that cannot run")
    head = git("rev-parse", "HEAD")
    before = (root / "trace-manifest.json").read_bytes()

    proc, out = _ci(root, base, head)

    assert proc.returncode != 0, "a check that did not run exited 0"
    said = [l for l in proc.stdout.splitlines() if DID_NOT_RUN in l]
    assert len(said) == 1 and said[0].startswith("FAIL:"), proc.stdout
    assert said[0] in proc.stderr.splitlines(), "the one line is not on stderr as well"
    assert not (out / "head.json").exists(), "a result was handed on from a run that wrote none"
    assert not (out / "report.md").exists(), "a report was built from no result"
    assert (root / "trace-manifest.json").read_bytes() == before, "the committed manifest was not put back"
    assert git("status", "--porcelain") == "", "the tree was not left as it was found"


def test_AC_GATE_240a_a_gate_that_runs_and_refuses_still_gets_its_report(committed):
    """@covers FR-GATE-240, AC-GATE-240a -- the control: the same broken thread
    with a Gate that runs is a red report, as it always was."""
    root, git, base = committed
    git("switch", "-q", "-c", "feature")
    _break_the_thread(root)
    git("add", "-A")
    git("commit", "-qm", "The pull request: a broken thread")

    proc, out = _ci(root, base, git("rev-parse", "HEAD"))

    assert proc.returncode == 0, proc.stderr
    assert DID_NOT_RUN not in proc.stdout + proc.stderr
    assert json.loads((out / "head.json").read_text())["gate"]["ok"] is False
    assert "🔴 **Do not merge yet**" in (out / "report.md").read_text()


def test_AC_GATE_240a_a_base_that_cannot_run_is_not_read_from_its_committed_manifest(committed):
    """@covers FR-GATE-240, AC-GATE-240a"""
    root, git, _ = committed
    good = (root / IMPL).read_text()
    _break_the_gate(root)
    git("add", "-A")
    git("commit", "-qm", "The base: its Gate cannot run, and it still commits a manifest")
    base = git("rev-parse", "HEAD")
    git("switch", "-q", "-c", "feature")
    (root / IMPL).write_text(good)
    git("add", "-A")
    git("commit", "-qm", "The pull request: the Gate runs again")

    proc, out = _ci(root, base, git("rev-parse", "HEAD"))

    assert proc.returncode == 0, proc.stderr
    assert not (out / "base.json").exists(), "the base's committed manifest was taken as this run's"
    assert "did not run on the base commit" in proc.stderr
    report = (out / "report.md").read_text()
    assert "**1** new requirement" in report, report


def _render(tmp_path, head, base=None, write_head=True):
    (tmp_path / "changed.txt").write_text("")
    if base is not None:
        (tmp_path / "base.json").write_text(json.dumps(base))
    if write_head:
        (tmp_path / "head.json").write_text(json.dumps(head))
    out = tmp_path / "report.md"
    proc = subprocess.run(
        [sys.executable, str(THREAD_REPORT),
         "--base", str(tmp_path / "base.json"), "--head", str(tmp_path / "head.json"),
         "--changed-files", str(tmp_path / "changed.txt"), "--out", str(out)],
        capture_output=True, text=True, timeout=30,
    )
    return proc, out


NO_VERDICTS = [
    ("no gate", {"rows": [ROW]}),
    ("gate with no ok", {"rows": [ROW], "gate": {}}),
    ("ok null", {"rows": [ROW], "gate": {"ok": None}}),
    ("ok the word true", {"rows": [ROW], "gate": {"ok": "true"}}),
    ("ok one", {"rows": [ROW], "gate": {"ok": 1}}),
    ("gate not an object", {"rows": [ROW], "gate": "ok"}),
]


@pytest.mark.parametrize("head", [h for _, h in NO_VERDICTS], ids=[n for n, _ in NO_VERDICTS])
def test_AC_GATE_240b_a_result_with_no_verdict_is_not_a_pass(tmp_path, head):
    """@covers FR-GATE-240, AC-GATE-240b"""
    proc, out = _render(tmp_path, head, base={"rows": [ROW], "gate": PASSING})
    assert proc.returncode == 0, proc.stderr
    lines = [l for l in out.read_text().splitlines() if l.strip()]
    assert lines[1].startswith("🔴 **Do not merge yet**"), lines[1]
    assert lines[2].startswith("⚠️ " + NO_VERDICT), lines[2]


def test_AC_GATE_240b_a_true_verdict_and_a_false_one_read_as_they_did(tmp_path):
    """@covers FR-GATE-240, AC-GATE-240b -- the control on both sides."""
    base = {"rows": [ROW], "gate": PASSING}
    proc, out = _render(tmp_path, {"rows": [ROW], "gate": PASSING}, base=base)
    assert proc.returncode == 0, proc.stderr
    text = out.read_text()
    assert "🟢 **Ready to review**" in text and NO_VERDICT not in text

    refused = {"rows": [ROW], "gate": {"ok": False, "failures": [
        {"kind": "orphan-citation", "detail": "AC-OVEN-99z"}]}}
    proc, out = _render(tmp_path, refused, base=base)
    assert proc.returncode == 0, proc.stderr
    text = out.read_text()
    assert "🔴 **Do not merge yet**" in text and NO_VERDICT not in text


def test_AC_GATE_240c_a_missing_head_is_refused_and_a_missing_base_is_not(tmp_path):
    """@covers FR-GATE-240, AC-GATE-240c"""
    proc, out = _render(tmp_path, None, base={"rows": [ROW], "gate": PASSING}, write_head=False)
    assert proc.returncode != 0, "a report was built from no head result"
    assert str(tmp_path / "head.json") in proc.stderr, proc.stderr
    assert "not a pass" in proc.stderr
    assert not out.exists()

    (tmp_path / "base.json").unlink()
    proc, out = _render(tmp_path, {"rows": [ROW], "gate": PASSING})
    assert proc.returncode == 0, proc.stderr
    assert "**1** new requirement" in out.read_text()


def _verdict_step(workflow: Path):
    """The text of the verdict step's `run: |` block, read from the file as
    plain lines so the proof needs nothing but the standard library: the block
    is every line indented deeper than its `run:` key."""
    lines = workflow.read_text(encoding="utf-8").split("\n")
    named = [i for i, l in enumerate(lines)
             if re.match(r"\s*- name:\s*\"?Gate verdict", l)]
    assert len(named) == 1, f"{workflow}: expected one verdict step, found {len(named)}"
    at = named[0] + 1
    assert re.match(r"\s*run:\s*\|\s*$", lines[at]), f"{workflow}: the step's run block is not where it was"
    key = len(lines[at]) - len(lines[at].lstrip())
    block = []
    for l in lines[at + 1:]:
        if l.strip() and len(l) - len(l.lstrip()) <= key:
            break
        block.append(l)
    return textwrap.dedent("\n".join(block))


WORKFLOWS = [
    (EXT_SRC / "ci" / "specassay.yml", "/tmp/specassay/head.json"),
    (REPO / ".github" / "workflows" / "thread-report.yml", "/tmp/head.json"),
]
VERDICT_CASES = [
    ("no gate", {"rows": []}, 1, "carries no verdict"),
    ("gate with no ok", {"rows": [], "gate": {}}, 1, "carries no verdict"),
    ("ok the word True", {"rows": [], "gate": {"ok": "True"}}, 1, "carries no verdict"),
    ("ok false", {"rows": [], "gate": {"ok": False, "failures": [
        {"kind": "orphan-citation", "detail": "AC-OVEN-99z"}]}}, 1, "Requirements check failed"),
    ("ok true", {"rows": [], "gate": {"ok": True}}, 0, "Requirements check passed."),
]


@pytest.mark.parametrize("workflow,path", WORKFLOWS, ids=["shipped", "own"])
@pytest.mark.parametrize("name,head,code,says", VERDICT_CASES, ids=[c[0] for c in VERDICT_CASES])
def test_AC_GATE_240d_the_verdict_step_passes_only_on_a_true_verdict(
        tmp_path, workflow, path, name, head, code, says):
    """@covers FR-GATE-240, AC-GATE-240d"""
    script = _verdict_step(workflow)
    assert path in script, f"{workflow.name}: the step no longer reads {path}"
    result = tmp_path / "head.json"
    result.write_text(json.dumps(head))
    proc = subprocess.run(
        ["bash", "-c", script.replace(path, str(result))],
        capture_output=True, text=True, timeout=30,
    )
    assert proc.returncode == code, f"{name}: exit {proc.returncode}\n{proc.stdout}\n{proc.stderr}"
    assert says in proc.stdout, f"{name}: {proc.stdout}"
    if code == 0:
        assert "::error::" not in proc.stdout
    if name == "ok false":
        assert "orphan-citation" in proc.stdout and "carries no verdict" not in proc.stdout
