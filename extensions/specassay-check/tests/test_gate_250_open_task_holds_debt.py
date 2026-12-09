"""FR-GATE-250: an ID that an unchecked task carries is not proven.

Decided 2026-12-08, on the owner's word, from a real pull request: a story
moved to `proven` on the strength of its `@covers` marks while fourteen
unchecked tasks still carried it. The state function asked about proof first
and returned, so a row that had proof was never looked up among the open tasks.

Two changes, proved here on made-up projects run through the real Gate:

- the open task is asked before the proof, for every type of row;
- an unchecked task carries the IDs in its `**Carries**:` list and no others,
  because a task that can hold a row back must not do so by mentioning it.
"""

OVEN_TEST = "def test_AC_OVEN_10a_holds_its_set_heat():\n    assert True\n"


def _criterion(project, task_line, with_test=True):
    project.prd("- AC-OVEN-10a — The oven holds its set heat.")
    project.write("specs/oven/spec.md", "AC-OVEN-10a\n")
    project.write("specs/oven/tasks.md", task_line)
    project.write("src/oven.py", "# @covers AC-OVEN-10a\ndef hold():\n    return True\n")
    if with_test:
        project.write("tests/test_oven.py", OVEN_TEST)
    project.config()
    return project.run()


def test_AC_GATE_250a_a_proven_criterion_with_an_unchecked_task_is_debt(project):
    """@covers FR-GATE-250, AC-GATE-250a"""
    proc, manifest = _criterion(project, "- [ ] T001 Build the oven — **Carries**: AC-OVEN-10a\n")

    assert proc.returncode == 0, proc.stderr
    row = project.row(manifest, "AC-OVEN-10a")
    assert row["status"] == "tracked-debt", "a passing test outvoted the unchecked task that carries the row"
    assert [t["line"] for t in row["carryingTasks"]] == [1]
    assert len(row["proofs"]) == 1, "the test is still on the row; it is the state that waits"


def test_AC_GATE_250a_ticking_the_task_lets_the_proof_decide(project):
    """@covers FR-GATE-250, AC-GATE-250a -- the control."""
    proc, manifest = _criterion(project, "- [x] T001 Build the oven — **Carries**: AC-OVEN-10a\n")

    assert proc.returncode == 0, proc.stderr
    row = project.row(manifest, "AC-OVEN-10a")
    assert row["status"] == "proven"
    assert row["carryingTasks"] == []


def _story(project, task_line):
    project.prd(
        "- US-OVEN-10 — As a cook, I want the oven to hold its heat.",
        "- NFR-OVEN-20 — The gauge reads true.",
    )
    project.write("specs/oven/spec.md", "US-OVEN-10\nNFR-OVEN-20\n")
    project.write("specs/oven/tasks.md", task_line)
    project.write("src/oven.py", "# @covers US-OVEN-10, NFR-OVEN-20\ndef hold():\n    return True\n")
    project.config()
    return project.run()


def test_AC_GATE_250b_a_story_with_a_mark_and_an_unchecked_task_is_debt(project):
    """@covers FR-GATE-250, AC-GATE-250b"""
    proc, manifest = _story(
        project, "- [ ] T001 Build the oven — **Carries**: US-OVEN-10, NFR-OVEN-20\n")

    assert proc.returncode == 0, proc.stderr
    for id_ in ("US-OVEN-10", "NFR-OVEN-20"):
        row = project.row(manifest, id_)
        assert row["status"] == "tracked-debt", f"{id_}: a @covers mark outvoted the unchecked task"
        assert len(row["carryingTasks"]) == 1
        assert len(row["implementations"]) == 1


def test_AC_GATE_250b_ticking_the_task_lets_the_mark_decide(project):
    """@covers FR-GATE-250, AC-GATE-250b -- the control."""
    proc, manifest = _story(
        project, "- [x] T001 Build the oven — **Carries**: US-OVEN-10, NFR-OVEN-20\n")

    assert proc.returncode == 0, proc.stderr
    for id_ in ("US-OVEN-10", "NFR-OVEN-20"):
        assert project.row(manifest, id_)["status"] == "proven"


def test_AC_GATE_250c_a_mention_outside_the_carries_list_holds_nothing_back(project):
    """@covers FR-GATE-250, AC-GATE-250c"""
    project.prd(
        "- AC-OVEN-10a — The oven holds its set heat.",
        "- AC-OVEN-20a — The lamp comes on when the door opens.",
    )
    project.write("specs/oven/spec.md", "AC-OVEN-10a\nAC-OVEN-20a\n")
    project.write(
        "specs/oven/tasks.md",
        "- [x] T001 Build the oven — **Carries**: AC-OVEN-10a\n"
        "- [ ] T002 Fit the lamp — **Carries**: AC-OVEN-20a (this follows AC-OVEN-10a,\n"
        "  which shipped first)\n",
    )
    project.write("tests/test_oven.py", OVEN_TEST)
    project.config()

    proc, manifest = project.run()

    assert proc.returncode == 0, proc.stderr
    done = project.row(manifest, "AC-OVEN-10a")
    assert done["status"] == "proven", "a mention in another task's prose held a proven row in debt"
    assert done["carryingTasks"] == [], "a task that only mentions the row is listed as carrying it"
    owed = project.row(manifest, "AC-OVEN-20a")
    assert owed["status"] == "tracked-debt" and len(owed["carryingTasks"]) == 1


def test_AC_GATE_250c_a_criterion_excused_only_by_a_mention_is_refused_and_told_where(project):
    """@covers FR-GATE-250, AC-GATE-250c"""
    project.prd(
        "- AC-OVEN-10a — The oven holds its set heat.",
        "- AC-OVEN-20a — The lamp comes on when the door opens.",
    )
    project.write("specs/oven/spec.md", "AC-OVEN-10a\nAC-OVEN-20a\n")
    project.write(
        "specs/oven/tasks.md",
        "- [x] T001 Build the oven — **Carries**: AC-OVEN-10a\n"
        "- [x] T002 Wire the door — **Carries**: AC-OVEN-20a\n"
        "- [ ] T003 Fit the lamp — **Carries**: none. The lamp is for AC-OVEN-20a.\n",
    )
    project.write("tests/test_oven.py", OVEN_TEST)
    project.config()

    proc, manifest = project.run()

    assert proc.returncode != 0, "a criterion with no test and no task that carries it passed"
    gaps = [f for f in manifest["gate"]["failures"] if f["kind"] == "silent-gap"]
    assert [f["id"] for f in gaps] == ["AC-OVEN-20a"], manifest["gate"]["failures"]
    assert "specs/oven/tasks.md:3" in gaps[0]["detail"], gaps[0]["detail"]
    assert "does not carry it" in gaps[0]["detail"]
    assert gaps[0]["detail"] in proc.stderr


def test_AC_GATE_250c_an_id_in_a_retires_record_is_excused_as_it_was(project):
    """@covers FR-GATE-250, AC-GATE-250c"""
    project.prd(
        "- AC-OVEN-10a — The oven holds its set heat.",
        "- AC-OVEN-30a — The oven plays a tune when done.",
    )
    project.write("specs/oven/spec.md", "AC-OVEN-10a\n")
    project.write(
        "specs/oven/tasks.md",
        "- [x] T001 Build the oven — **Carries**: AC-OVEN-10a\n"
        "- [ ] T002 Drop the tune — **Retires**: AC-OVEN-30a (2026-12-08): nobody wanted it\n",
    )
    project.write("tests/test_oven.py", OVEN_TEST)
    project.config()

    proc, manifest = project.run()

    assert proc.returncode == 0, proc.stderr
    assert not manifest["gate"]["failures"], manifest["gate"]["failures"]
