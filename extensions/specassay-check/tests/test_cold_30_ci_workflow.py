"""FR-COLD-30: the bundle ships the CI that posts the SpecAssay Report.

Gap (d) and (e) of the cold path. Reproduced 2026-10-02 on 0.5.4: `find .github
-type f` after a full install returned nothing, so a pull request ran nothing and
no comment appeared, and what a stranger had to write for themselves was the
124-line workflow this repository had written for its own example app.

These tests run the real installer against throwaway directories and read the
shipped workflow as text. What they cannot do is run GitHub Actions; the end-to-end
proof that the workflow's own sequence reaches a report lives in
`test_cold_path_end_to_end.py`.
"""

import re
import subprocess
from pathlib import Path

EXT = Path(__file__).resolve().parents[1]
INSTALL = EXT / "scripts" / "install-ci.sh"
WORKFLOW = EXT / "ci" / "specassay.yml"


def _repo(tmp_path, project_sub=""):
    """A git repo with the extension installed, optionally in a subdirectory."""
    repo = tmp_path / "repo"
    repo.mkdir()
    subprocess.run(["git", "init", "-q", "."], cwd=repo, check=True)
    project = repo / project_sub if project_sub else repo
    project.mkdir(parents=True, exist_ok=True)
    ext = project / ".specify" / "extensions" / "specassay-check"
    (ext / "scripts").mkdir(parents=True)
    (ext / "ci").mkdir(parents=True)
    for name in ("install-ci.sh", "check-traceability.sh"):
        (ext / "scripts" / name).write_text((EXT / "scripts" / name).read_text())
    (ext / "ci" / "specassay.yml").write_text(WORKFLOW.read_text())
    return repo, project, ext


def _install(project, ext, *args):
    return subprocess.run(
        ["bash", str(ext / "scripts" / "install-ci.sh"), *args],
        cwd=project,
        env={"PATH": "/usr/bin:/bin:/usr/local/bin",
             "SPECASSAY_PROJECT_ROOT": str(project)},
        capture_output=True,
        text=True,
        timeout=30,
    )


def test_AC_COLD_30a_install_ci_writes_the_workflow_and_is_idempotent(tmp_path):
    """@covers AC-COLD-30a"""
    repo, project, ext = _repo(tmp_path)
    installed = repo / ".github" / "workflows" / "specassay.yml"
    assert not installed.exists()

    first = _install(project, ext)
    assert first.returncode == 0, first.stderr
    assert installed.exists()
    assert installed.read_text() == WORKFLOW.read_text()
    # One line saying what the thing it just installed does, which is the half of
    # this promise a file comparison cannot see.
    assert "pull request" in first.stderr and "Gate" in first.stderr

    again = _install(project, ext)
    assert again.returncode == 0, again.stderr
    assert "unchanged" in again.stderr
    assert installed.read_text() == WORKFLOW.read_text()


def test_AC_COLD_30a_a_project_in_a_subdirectory_gets_its_own_root(tmp_path):
    """@covers AC-COLD-30a

    The workflow lands at the repository root, not beside the project, because
    that is the only place GitHub reads it from; and it carries the project's own
    root so nothing has to be edited by hand.
    """
    repo, project, ext = _repo(tmp_path, project_sub="app")
    proc = _install(project, ext)
    assert proc.returncode == 0, proc.stderr

    installed = repo / ".github" / "workflows" / "specassay.yml"
    assert installed.exists(), "the workflow was not written at the repository root"
    assert not (project / ".github").exists()
    assert '  SPECASSAY_PROJECT: "app"' in installed.read_text()

    # And a rerun on that project still reads as unchanged: the comparison is
    # against what this project's workflow should contain, not against the shipped
    # file. An earlier draft compared the shipped file and called a workflow
    # carrying the wrong project root "unchanged".
    again = _install(project, ext)
    assert "unchanged" in again.stderr, again.stderr


def test_AC_COLD_30b_a_differing_workflow_is_refused_not_overwritten(tmp_path):
    """@covers AC-COLD-30b"""
    repo, project, ext = _repo(tmp_path)
    installed = repo / ".github" / "workflows" / "specassay.yml"
    installed.parent.mkdir(parents=True)
    mine = "name: SpecAssay\n# my own edits\n"
    installed.write_text(mine)

    proc = _install(project, ext)
    assert proc.returncode != 0
    assert "differs" in proc.stderr
    assert ".github/workflows/specassay.yml" in proc.stderr
    assert installed.read_text() == mine, "a refusal still overwrote the file"

    forced = _install(project, ext, "--force")
    assert forced.returncode == 0, forced.stderr
    assert installed.read_text() == WORKFLOW.read_text()


def test_AC_COLD_30c_the_shipped_workflow_is_not_this_repository_s_own():
    """@covers AC-COLD-30c

    The workflow this repository runs on itself names `examples/example-app` and
    `extensions/specassay-check/scripts/...`, paths that exist nowhere else. A
    shipped workflow carrying any of them would run on nobody's project but ours.

    The four data steps live in `ci-thread-report.sh` rather than in the YAML, so
    that the end-to-end proof drives the same sequence CI drives; the workflow
    holds the two steps that need GitHub. Both halves are read here.
    """
    text = WORKFLOW.read_text()
    driver = (EXT / "scripts" / "ci-thread-report.sh").read_text()

    for body, label in ((text, "workflow"), (driver, "CI driver")):
        assert "examples/example-app" not in body, f"the {label} names our example app"
        # A path rooted at the repository rather than at the project: ours is
        # `extensions/specassay-check/...`, an adopter's is
        # `.specify/extensions/specassay-check/...`, so the test has to tell the
        # two apart rather than search for the shorter string inside the longer.
        assert not re.search(r"(?<!\.specify/)extensions/specassay-check", body), (
            f"the {label} names a path rooted at this repository"
        )

    # Every path derives from the project root the workflow is given.
    assert "SPECASSAY_PROJECT" in text
    assert "ci-thread-report.sh" in text
    assert "--project" in text

    # The four data steps, in the driver the proof runs.
    for piece in (
        "check-traceability.sh",   # the Gate, on the head
        "git worktree add",        # and on the base
        "git diff --name-only",    # the changed files
        "thread-report.py",        # the report
    ):
        assert piece in driver, f"the CI driver has no {piece} step"

    # The two steps that need GitHub, in the workflow.
    for piece in (
        "specassay-thread-report",  # the sticky comment's marker
        "updateComment",            # updated in place, not piled up
        "Requirements check failed", # the verdict, read from the manifest
    ):
        assert piece in text, f"the shipped workflow has no {piece} step"

    # The verdict is a separate step from the comment: the red tick is the block,
    # the comment never is.
    assert text.index("createComment") < text.index("Requirements check failed")


def _job_names(workflow: Path) -> list:
    """The keys directly under `jobs:`, read as text like the rest of this file."""
    names, inside = [], False
    for line in workflow.read_text().splitlines():
        if line.rstrip() == "jobs:":
            inside = True
            continue
        if inside:
            m = re.match(r"^  ([A-Za-z0-9_-]+):\s*$", line)
            if m:
                names.append(m.group(1))
            elif line and not line.startswith((" ", "#")):
                inside = False
    return names


def test_AC_THREAD_20k_the_job_that_posts_the_comment_is_named_for_it():
    """@covers AC-THREAD-20k

    The job's name is what a pull request's list of checks shows, so it is read
    by the same stranger the comment's own name is for. Both workflows are held:
    the one the bundle ships, and the one this repository runs on its example.

    The second job in the shipped workflow keeps its name, which is the control:
    a reader of job names that returned nothing would pass the "no old name"
    half of this on an empty list.
    """
    own = EXT.parents[1] / ".github" / "workflows" / "thread-report.yml"

    shipped = _job_names(WORKFLOW)
    assert shipped == ["specassay-report", "ack-gate"], shipped

    ours = _job_names(own)
    assert ours == ["specassay-report"], ours

    for names in (shipped, ours):
        assert "thread-report" not in names

    # The marker the comment is found by is not the job's name and did not move.
    assert "<!-- specassay-thread-report -->" in WORKFLOW.read_text()
    assert "<!-- specassay-thread-report -->" in own.read_text()


USES_RE = re.compile(r"^\s*(?:-\s*)?uses:\s*(\S+)(.*)$")
PINNED_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+@[0-9a-f]{40}$")


def _unpinned(text: str) -> list:
    """Every `uses:` line that is not a full commit with its release beside it."""
    bad = []
    for line in text.splitlines():
        m = USES_RE.match(line)
        if not m:
            continue
        if not PINNED_RE.match(m.group(1)) or not re.match(r"^\s*#\s*v\d+\.\d+\.\d+\s*$", m.group(2)):
            bad.append(line.strip())
    return bad


def test_AC_COLD_30d_the_shipped_workflow_names_every_action_by_commit():
    """@covers AC-COLD-30d

    The workflow holds write permission, so a careful adopter pins its actions
    by commit, and `install-ci.sh --force` replaces the whole file. Shipped by
    tag, taking a new workflow erased those pins every time. Shipped by commit,
    the careful adopter's file and this one agree.
    """
    text = WORKFLOW.read_text()
    uses = [l for l in text.splitlines() if USES_RE.match(l)]
    assert len(uses) == 4, "the reader found a different number of actions than the workflow uses"
    assert _unpinned(text) == []

    # The control: the reader does refuse a tag, a branch, a short hash and a
    # commit with no release beside it. Without this the test above would pass
    # on a reader that accepted anything.
    for bad in (
        "        uses: actions/checkout@v4",
        "        uses: actions/checkout@main",
        "        uses: actions/checkout@11d5960 # v4.4.0",
        "        uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262",
        "      - uses: actions/checkout@v4",
    ):
        assert _unpinned(bad) == [bad.strip()], bad
