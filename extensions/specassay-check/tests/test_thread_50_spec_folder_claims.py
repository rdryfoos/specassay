"""FR-THREAD-50: a file in a spec's folder is claimed.

The comment's list of changed files no requirement claims knew four reasons a
file is claimed, and none of them was the folder it is in. So the papers a
feature is planned with (a plan, research notes, a data model, a checklist)
were listed on every pull request that planned a feature, and a list that
always holds five papers nobody doubts teaches its reader to skip the list.

Every test renders through the real CLI on a made-up project in a scratch
directory, the way CI calls it. The folders are real folders on disk, because
looking on disk is the thing under test.
"""

import json
import subprocess
import sys
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "thread-report.py"

ROW = {
    "id": "AC-SYNC-10",
    "status": "proven",
    "statement": "AC-SYNC-10 — a promise.",
    "registry": {"path": "PRD.md", "line": 10},
    "proofs": [{"name": "test_AC_SYNC_10", "path": "tests/test_sync.py", "line": 1}],
    "implementations": [],
}


def put(root: Path, rel: str, text: str = "x\n") -> None:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def report(repo: Path, changed, **flags) -> str:
    """Render the comment for a pull request that changed `changed`, in `repo`."""
    work = repo / ".report"
    work.mkdir(exist_ok=True)
    manifest = json.dumps({"rows": [ROW], "gate": {"ok": True}})
    (work / "base.json").write_text(manifest)
    (work / "head.json").write_text(manifest)
    (work / "changed.txt").write_text("\n".join(changed) + "\n")
    cmd = [sys.executable, str(SCRIPT),
           "--base", str(work / "base.json"),
           "--head", str(work / "head.json"),
           "--changed-files", str(work / "changed.txt"),
           "--repo-root", str(repo)]
    for key, value in flags.items():
        cmd += ["--" + key.replace("_", "-"), str(value)]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    assert proc.returncode == 0, f"the report refused, which it must never do:\n{proc.stderr}"
    return proc.stdout


def unclaimed(text: str) -> list:
    """The paths in the list of changed files no requirement claims."""
    lines = text.splitlines()
    start = next((i for i, ln in enumerate(lines)
                  if "<b>Changed files no requirement claims</b>" in ln), None)
    if start is None:
        return []
    end = lines.index("</details>", start)
    return [ln[3:-1] for ln in lines[start:end] if ln.startswith("- `")]


def test_AC_THREAD_50a_a_file_in_a_specs_folder_is_claimed(tmp_path):
    # The spec is on disk and this pull request did not touch it: only the
    # papers beside it changed, one of them a folder further down.
    put(tmp_path, "specs/001-login/spec.md")
    for paper in ("plan.md", "research.md", "data-model.md",
                  "checklists/requirements.md"):
        put(tmp_path, f"specs/001-login/{paper}")
    put(tmp_path, "src/metrics.py")

    out = report(tmp_path, [
        "specs/001-login/plan.md",
        "specs/001-login/research.md",
        "specs/001-login/data-model.md",
        "specs/001-login/checklists/requirements.md",
        "src/metrics.py",
    ])

    # The one file the list exists to catch is still there, and now alone.
    assert unclaimed(out) == ["src/metrics.py"], out


def test_AC_THREAD_50a_a_folder_with_no_spec_claims_nothing(tmp_path):
    # The control. Same papers, same place, no spec in the folder: a folder
    # under `specs/` is not a spec's folder until a spec is in it, and a spec
    # in the folder next door claims nothing here.
    put(tmp_path, "specs/001-login/spec.md")
    put(tmp_path, "specs/002-search/plan.md")
    put(tmp_path, "specs/README.md")

    out = report(tmp_path, ["specs/002-search/plan.md", "specs/README.md"])

    assert unclaimed(out) == ["specs/002-search/plan.md", "specs/README.md"], out


def test_AC_THREAD_50a_the_projects_root_never_counts(tmp_path):
    # A glob loose enough to match a file at the project's root must not make
    # every file in the project claimed.
    put(tmp_path, "specassay-check-config.yml", 'specs: "**/spec.md"\n')
    put(tmp_path, "spec.md")
    put(tmp_path, "notes.md")
    put(tmp_path, "src/metrics.py")
    put(tmp_path, "features/login/spec.md")
    put(tmp_path, "features/login/plan.md")

    out = report(tmp_path,
                 ["notes.md", "src/metrics.py", "features/login/plan.md"],
                 config=tmp_path / "specassay-check-config.yml",
                 project_root=".")

    assert unclaimed(out) == ["notes.md", "src/metrics.py"], out


def test_AC_THREAD_50a_a_folder_deleted_whole_is_not_listed_paper_by_paper(tmp_path):
    # Nothing is on disk: the pull request deleted the feature's folder. Its
    # spec is among the changed files, and that is enough to know the folder.
    out = report(tmp_path, [
        "specs/001-login/spec.md",
        "specs/001-login/plan.md",
        "specs/001-login/checklists/requirements.md",
        "docs/notes.md",
    ])

    assert unclaimed(out) == ["docs/notes.md"], out


def test_AC_THREAD_50a_a_project_in_a_subfolder_is_looked_for_where_it_is(tmp_path):
    # The project sits below the repository's root. The changed paths are the
    # repository's; the folder is looked for under the project.
    put(tmp_path, "apps/web/specs/001-login/spec.md")
    put(tmp_path, "apps/web/specs/001-login/plan.md")
    put(tmp_path, "apps/web/src/metrics.py")
    # A spec at the same path under the repository's root is not this
    # project's, and must not be what the look on disk finds.
    put(tmp_path, "specs/002-search/spec.md")
    put(tmp_path, "apps/web/specs/002-search/plan.md")

    out = report(tmp_path,
                 ["apps/web/specs/001-login/plan.md",
                  "apps/web/specs/002-search/plan.md",
                  "apps/web/src/metrics.py"],
                 project_root="apps/web")

    assert unclaimed(out) == ["specs/002-search/plan.md", "src/metrics.py"], out


def test_AC_THREAD_50b_the_intro_says_what_was_tested(tmp_path):
    for changed, pron in ((["docs/notes.md"], "it"),
                          (["docs/notes.md", "Makefile"], "them")):
        out = report(tmp_path, changed)
        intro = next(ln for ln in out.splitlines() if ln.startswith("Changed, "))

        assert intro.startswith(f"Changed, and nothing ties {pron} to a requirement:"), intro
        # Each way a file can be tied is named, the new one included.
        for way in ("`@covers` line", "test named for a requirement",
                    "requirements file", "a spec", "a tasks file",
                    "a file in a spec's folder"):
            assert way in intro, (way, intro)
        # The list never tested whether the requirement moved, and no longer
        # says it did.
        assert "this pull request moved" not in intro
        assert "Not a defect" in intro


def test_the_line_for_an_empty_list_uses_the_same_words(tmp_path):
    # A plan beside a spec names no requirement, and it is claimed. The line
    # shown when nothing is listed says "tied to", as the intro does.
    put(tmp_path, "specs/001-login/spec.md")
    put(tmp_path, "specs/001-login/plan.md")

    out = report(tmp_path, ["specs/001-login/plan.md"])

    assert unclaimed(out) == []
    assert "_Every changed file is tied to a requirement. Nothing is unclaimed._" in out
    assert "names a requirement" not in out
