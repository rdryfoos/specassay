"""FR-THREAD-40: the comment describes the pull request's own change.

Found 2026-11-28, the day 0.6.2 was published, on real pull requests:

- Two demonstration pull requests that reword nothing each read "10 reworded",
  and a third listed a file it does not touch. Each had been open while the base
  branch moved, and the workflow compared GitHub's merge of the head into
  today's base against the commit the branch last shared with the base.
- A pull request that only turned the objective tier on read "27 reworded".
  The Gate cuts a serves declaration out of a statement when the tier is on and
  leaves it in when the tier is off, so the two sides compared as different text.

Every manifest in this file is written by the real Gate from a real fixture
project, and the first test drives the shipped CI script on a real repository
with a real merge commit, so that what is proved is the path CI runs.
"""

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

EXT_SRC = Path(__file__).resolve().parents[1]
REPO = EXT_SRC.parents[1]
THREAD_REPORT = EXT_SRC / "scripts" / "thread-report.py"
SHIPPED = ".specify/extensions/specassay-check/scripts"


def _run(argv, cwd, check=True):
    proc = subprocess.run(
        argv, cwd=cwd, capture_output=True, text=True, timeout=120,
        env={**os.environ,
             "GIT_AUTHOR_NAME": "Own Change", "GIT_AUTHOR_EMAIL": "own@example.com",
             "GIT_COMMITTER_NAME": "Own Change", "GIT_COMMITTER_EMAIL": "own@example.com"},
    )
    if check and proc.returncode != 0:
        raise AssertionError(
            f"{' '.join(argv)} failed ({proc.returncode})\n"
            f"--- stdout ---\n{proc.stdout}\n--- stderr ---\n{proc.stderr}"
        )
    return proc


@pytest.fixture
def moved_base(tmp_path):
    """A repository whose base branch moved after the pull request branched.

    Returns (root, branch_point, base_tip, pr_head, merge):
      branch_point  the commit `feature` was cut from, which is what GitHub
                    hands a workflow as the pull request's base sha;
      base_tip      main, one commit later: it rewords AC-BETA-10 and adds a file;
      pr_head       feature's one commit: a single unmarked file;
      merge         pr_head merged into base_tip, as a pull_request run checks out.
    """
    root = tmp_path / "repo"
    root.mkdir()

    def git(*args):
        return _run(["git", *args], root).stdout.strip()

    git("init", "-q", "-b", "main", ".")
    ext = root / ".specify" / "extensions" / "specassay-check"
    ext.parent.mkdir(parents=True)
    shutil.copytree(EXT_SRC, ext, ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copy(ext / "config-template.yml", ext / "specassay-check-config.yml")
    (root / ".gitignore").write_text("trace-manifest*.json\n__pycache__/\nci-out/\n")
    (root / "PRD.md").write_text(
        "# Registry\n\n"
        "- AC-ALPHA-10 — The list can be sorted by date.\n"
        "- AC-BETA-10 — A search returns within 5s.\n"
    )
    (root / "specs" / "demo").mkdir(parents=True)
    (root / "specs" / "demo" / "spec.md").write_text("AC-ALPHA-10\nAC-BETA-10\n")
    (root / "specs" / "demo" / "tasks.md").write_text(
        "- [ ] T001 Sort — **Carries**: AC-ALPHA-10\n"
        "- [ ] T002 Search — **Carries**: AC-BETA-10\n"
    )
    git("add", "-A")
    git("commit", "-qm", "Two promises, both owed")
    branch_point = git("rev-parse", "HEAD")

    git("switch", "-q", "-c", "feature")
    (root / "src").mkdir()
    (root / "src" / "helper.py").write_text("def helper():\n    return 1\n")
    git("add", "-A")
    git("commit", "-qm", "The pull request: one helper file")
    pr_head = git("rev-parse", "HEAD")

    git("switch", "-q", "main")
    (root / "PRD.md").write_text(
        "# Registry\n\n"
        "- AC-ALPHA-10 — The list can be sorted by date.\n"
        "- AC-BETA-10 — A search returns within 2s.\n"
    )
    (root / "NOTES.md").write_text("A file the base branch added.\n")
    git("add", "-A")
    git("commit", "-qm", "The base branch moves: a rewording and a file")
    base_tip = git("rev-parse", "HEAD")

    git("switch", "-q", "--detach", base_tip)
    git("merge", "-q", "--no-ff", "-m", "Merge the pull request into the base", pr_head)
    merge = git("rev-parse", "HEAD")
    return root, branch_point, base_tip, pr_head, merge


def _ci(root, base_sha, head_sha):
    out = root / "ci-out"
    shutil.rmtree(out, ignore_errors=True)
    proc = _run(
        ["bash", f"{SHIPPED}/ci-thread-report.sh",
         "--base-sha", base_sha, "--head-sha", head_sha, "--out-dir", str(out),
         "--pr-url", "https://example.com/acme/demo/pull/7"],
        root,
    )
    changed = (out / "changed.txt").read_text().split()
    return (out / "report.md").read_text(), changed, proc


def test_AC_THREAD_40a_the_base_branchs_changes_are_not_the_pull_requests(moved_base):
    """@covers FR-THREAD-40, AC-THREAD-40a"""
    root, branch_point, base_tip, pr_head, merge = moved_base

    # As a pull_request run has it: the merge checked out, the stale base sha.
    report, changed, proc = _ci(root, branch_point, pr_head)

    assert changed == ["src/helper.py"], changed
    assert "NOTES.md" not in report, "a file the base branch added was counted as the pull request's"
    assert "reworded" not in report, "the base branch's rewording was counted as the pull request's"
    assert "🟢 **Ready to review**" in report
    assert "changes what the code is required to do" not in report
    assert "src/helper.py" in report, "the pull request's own file is missing"
    assert base_tip[:12] in proc.stderr, "the run does not say which commit it compared against"

    # And when the checkout is the pull request's own head, not a merge, the
    # comparison is against the commit given, as it always was.
    _run(["git", "switch", "-q", "--detach", pr_head], root)
    report, changed, _ = _ci(root, branch_point, pr_head)
    assert changed == ["src/helper.py"], changed
    assert "reworded" not in report


def test_AC_THREAD_40a_a_merge_that_is_the_head_itself_is_not_mistaken(moved_base):
    """A pull request whose own head is a merge commit (its author merged the
    base branch in) is a checkout of the head, not GitHub's merge of it, and
    its second parent is not the head. The base given is used."""
    root, branch_point, base_tip, pr_head, merge = moved_base
    # Here the merge commit IS the head the run is told about.
    report, changed, proc = _ci(root, base_tip, merge)
    assert changed == ["src/helper.py"], changed
    assert "comparing against that" not in proc.stderr


def test_AC_THREAD_40a_this_repositorys_own_workflow_uses_the_same_rule():
    """The workflow this repository runs on its example app builds the report
    inline rather than through the shipped script, so it has to carry the rule
    itself. Held here so the two cannot part."""
    text = (REPO / ".github" / "workflows" / "thread-report.yml").read_text()
    assert "HEAD^2" in text and "HEAD^1" in text
    assert text.count("github.event.pull_request.base.sha") == 1, (
        "base.sha is used somewhere other than as the fallback for the base"
    )
    assert '"$REPORT_BASE...HEAD"' in text


# ---- the words ----

def _gate(project):
    proc, manifest = project.run()
    assert manifest is not None, proc.stderr
    return manifest


def _report(tmp_path, base, head, config=None):
    (tmp_path / "base.json").write_text(json.dumps(base))
    (tmp_path / "head.json").write_text(json.dumps(head))
    (tmp_path / "changed.txt").write_text("PRD.md\n")
    out = tmp_path / "report.md"
    argv = [sys.executable, str(THREAD_REPORT),
            "--base", str(tmp_path / "base.json"), "--head", str(tmp_path / "head.json"),
            "--changed-files", str(tmp_path / "changed.txt"), "--out", str(out)]
    if config:
        argv += ["--config", str(config), "--project-root", "."]
    proc = subprocess.run(argv, capture_output=True, text=True, timeout=30)
    assert proc.returncode == 0, proc.stderr
    return out.read_text()


def _one_row(project, line):
    project.prd(line)
    project.write("specs/demo/spec.md", "AC-DEMO-10\n")
    project.write("specs/demo/tasks.md", "- [ ] T001 work — **Carries**: AC-DEMO-10\n")
    project.config()
    return _gate(project)


PLAIN = "- AC-DEMO-10 — The list can be sorted by date."


@pytest.mark.parametrize("after", [
    PLAIN + " **Authorship**: design",          # the field arrives, as on the demos
    "- AC-DEMO-10 — The list can be sorted by date",          # the full stop goes
    "- AC-DEMO-10 — The **list** can be sorted by date.",     # a word is made bold
], ids=["authorship-field", "closing-full-stop", "bold-marks"])
def test_AC_THREAD_40b_what_is_not_a_word_of_the_promise_is_not_a_rewording(project, tmp_path, after):
    """@covers FR-THREAD-40, AC-THREAD-40b"""
    base = _one_row(project, PLAIN)
    head = _one_row(project, after)
    assert base["rows"][0]["statement"] != head["rows"][0]["statement"] or after.endswith("date"), (
        "the fixture no longer exercises a difference between the two statements"
    )
    report = _report(tmp_path, base, head)
    assert "reworded" not in report, report
    assert "🟢 **Ready to review**" in report
    assert "changes what the code is required to do" not in report


def test_AC_THREAD_40b_one_changed_word_is_still_a_rewording(project, tmp_path):
    """The control. Everything above would pass on a report that never called
    anything reworded."""
    base = _one_row(project, PLAIN + " **Authorship**: design")
    head = _one_row(project, "- AC-DEMO-10 — The list can be sorted by name. **Authorship**: design")
    report = _report(tmp_path, base, head)
    assert "**1** reworded" in report, report
    assert "🟡 **Needs a person**" in report


@pytest.mark.parametrize("older, newer", [
    # A bold ID and a whole-bold declaration: the two stray pairs the older
    # Gate left, against the clean statement the newer one writes.
    ("US-DEMO-10** ** As a cook, I can see the timer.",
     "US-DEMO-10 As a cook, I can see the timer."),
    # The colon inside the bold: not read by the older Gate, so still there.
    ("US-DEMO-10 — As a cook, I can see the timer. **Serves:** OBJ-COOK-10, OBJ-COOK-20",
     "US-DEMO-10 — As a cook, I can see the timer."),
    # Brackets: the older Gate cut the declaration and left the bracket open.
    ("US-DEMO-10 — As a cook, I can see the timer (",
     "US-DEMO-10 — As a cook, I can see the timer"),
], ids=["stray-pairs", "colon-inside-the-bold", "open-bracket"])
def test_AC_THREAD_40b_an_older_gates_statement_is_the_same_promise(tmp_path, older, newer):
    """Upgrade day. The base manifest is written by the Gate the base commit
    has installed and the head's by the new one, which reads more spellings
    and leaves fewer marks. The statements differ; the promise does not."""
    def manifest(statement):
        return {"gate": {"ok": True}, "rows": [{
            "id": "US-DEMO-10", "type": "US", "status": "backlog",
            "statement": statement, "proofs": [], "implementations": []}]}
    report = _report(tmp_path, manifest(older), manifest(newer))
    assert "reworded" not in report, report


CASE = """# The case

## What are you betting?

- OBJ-COOK-10 — A cook never burns the rice.
- OBJ-COOK-20 — A cook can leave the room.
"""

SERVING_REGISTRY = [
    "- US-DEMO-10 — As a cook, I can see the timer. **Serves**: OBJ-COOK-10",
    "- US-DEMO-20 — As a cook, I hear the timer end. Serves OBJ-COOK-10, OBJ-COOK-20",
    "  - AC-DEMO-10 — Given a timer at zero, when it ends, then it rings once.",
]


def _tier_fixture(project, registry, case_text, tier_on, **config):
    project.write("CASE.md", case_text)
    project.prd(*registry)
    ids = [ln.replace("*", "").strip().lstrip("- ").split(" ")[0] for ln in registry]
    project.write("specs/demo/spec.md", "\n".join(ids) + "\n")
    project.write("specs/demo/tasks.md",
                  "".join(f"- [ ] T{n} work — **Carries**: {i}\n" for n, i in enumerate(ids, 1)))
    if tier_on:
        config["case"] = "CASE.md"
    cfg = project.config(**config)
    return _gate(project), cfg


def test_AC_THREAD_40c_turning_the_objective_tier_on_rewords_nothing(project, tmp_path):
    """@covers FR-THREAD-40, AC-THREAD-40c"""
    base, _ = _tier_fixture(project, SERVING_REGISTRY, CASE, tier_on=False)
    head, cfg = _tier_fixture(project, SERVING_REGISTRY, CASE, tier_on=True)

    # The fixture is the fault's own shape: the Gate did cut the declarations
    # on one side and not the other, so the raw statements differ.
    b = {r["id"]: r["statement"] for r in base["rows"]}
    h = {r["id"]: r["statement"] for r in head["rows"]}
    assert "OBJ-COOK-10" in b["US-DEMO-10"] and "OBJ-COOK-10" not in h["US-DEMO-10"]
    assert "OBJ-COOK-20" in b["US-DEMO-20"] and "OBJ-COOK-20" not in h["US-DEMO-20"]

    report = _report(tmp_path, base, head, config=cfg)
    assert "reworded" not in report, report
    assert "changes what the code is required to do" not in report


def test_AC_THREAD_40c_a_projects_own_objective_shape_and_a_bold_declaration(project, tmp_path):
    """The shape a real upgrade met, with every word replaced: the ID in bold,
    the whole declaration in bold with its full stop inside, objectives in the
    project's own short shape, and the sentence after."""
    case = CASE.replace("OBJ-COOK-10", "OBJ-2").replace("OBJ-COOK-20", "OBJ-6")
    registry = [
        "- **US-DEMO-10** **Serves OBJ-2, OBJ-6.** As a cook, I can see the timer.",
        "- **US-DEMO-20** **Serves OBJ-6.** As a cook, I hear the timer end.",
    ]
    base, _ = _tier_fixture(project, registry, case, tier_on=False, objective_regex="OBJ-[0-9]+")
    head, cfg = _tier_fixture(project, registry, case, tier_on=True, objective_regex="OBJ-[0-9]+")

    b = {r["id"]: r["statement"] for r in base["rows"]}
    h = {r["id"]: r["statement"] for r in head["rows"]}
    assert b["US-DEMO-10"] != h["US-DEMO-10"], "the fixture no longer shows the fault"
    assert "OBJ-2" in b["US-DEMO-10"] and "OBJ-2" not in h["US-DEMO-10"]

    report = _report(tmp_path, base, head, config=cfg)
    assert "reworded" not in report, report

    # Without the project's config the report does not know that shape, and
    # says so by calling the rows reworded: the config is what the fix reads.
    assert "**2** reworded" in _report(tmp_path, base, head)
