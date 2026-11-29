"""FR-GATE-230 and AC-CASE-30d: a row's statement is the promise, with none of
the line's own marks left in it, and a `Serves` declaration is read and cut
whole in every spelling a hand uses.

Found 2026-11-28 on a real registry, whose line shape is used here with every
word replaced: the ID in bold, then the whole declaration in bold with its full
stop inside, then the sentence. Every statement in that registry began with the
ID and a stray pair of asterisks, tier on or off, and gained a second pair when
the tier was turned on.

Looking for the cause found a worse one beside it: `**Serves:** OBJ-X`, the
colon inside the bold, was not read as a declaration at all.
"""

import pytest

CASE = """# The case

## What are you betting?

- OBJ-COOK-10 — A cook never burns the rice.
- OBJ-COOK-20 — A cook can leave the room.
"""

SENTENCE = "As a cook, I can see the timer"


def _run(project, line, tier_on=True):
    project.write("CASE.md", CASE)
    project.prd(line)
    project.write("specs/demo/spec.md", "US-DEMO-10\n")
    project.write("specs/demo/tasks.md", "- [ ] T1 work — **Carries**: US-DEMO-10\n")
    project.config(**({"case": "CASE.md"} if tier_on else {}))
    proc, manifest = project.run()
    assert manifest is not None, proc.stderr
    return proc, manifest


def _statement(manifest):
    return manifest["rows"][0]["statement"]


@pytest.mark.parametrize("line", [
    "- **US-DEMO-10** As a cook, I can see the timer.",
    "- *US-DEMO-10* As a cook, I can see the timer.",
    "- **US-DEMO-10** — As a cook, I can see the timer.",
], ids=["bold", "italic", "bold-then-dash"])
def test_AC_GATE_230a_a_bold_id_leaves_nothing_behind(project, line):
    """@covers FR-GATE-230, AC-GATE-230a"""
    for tier_on in (False, True):
        _, manifest = _run(project, line, tier_on=tier_on)
        s = _statement(manifest)
        assert "*" not in s, f"tier_on={tier_on}: {s!r}"
        assert SENTENCE in s, s


def test_AC_GATE_230a_a_plain_id_reads_exactly_as_it_did(project):
    """The control: the cut is of an ID's own closing marks, so a line with
    none, and bold elsewhere in it, is untouched."""
    _, manifest = _run(project, "- US-DEMO-10 — As a cook, I can see the **timer**.", tier_on=False)
    assert _statement(manifest) == "US-DEMO-10 — As a cook, I can see the **timer**."


SPELLINGS = {
    "mark-bold-colon-after": "- US-DEMO-10 — As a cook, I can see the timer. **Serves**: OBJ-COOK-10, OBJ-COOK-20",
    "colon-inside-the-bold": "- US-DEMO-10 — As a cook, I can see the timer. **Serves:** OBJ-COOK-10, OBJ-COOK-20",
    "whole-declaration-bold": "- US-DEMO-10 — As a cook, I can see the timer. **Serves OBJ-COOK-10, OBJ-COOK-20**",
    "whole-bold-with-colon": "- US-DEMO-10 — As a cook, I can see the timer. **Serves: OBJ-COOK-10, OBJ-COOK-20.**",
    "in-brackets": "- US-DEMO-10 — As a cook, I can see the timer (**Serves** OBJ-COOK-10, OBJ-COOK-20).",
    "bold-id-then-whole-bold": "- **US-DEMO-10** **Serves OBJ-COOK-10, OBJ-COOK-20.** As a cook, I can see the timer.",
    "bare-word": "- US-DEMO-10 — As a cook, I can see the timer. Serves OBJ-COOK-10, OBJ-COOK-20",
}


@pytest.mark.parametrize("line", list(SPELLINGS.values()), ids=list(SPELLINGS))
def test_AC_CASE_30d_every_spelling_is_read_and_cut_whole(project, line):
    """@covers AC-CASE-30d"""
    proc, manifest = _run(project, line)
    assert proc.returncode == 0, proc.stderr
    kinds = [d["kind"] for d in manifest["gate"]["diagnostics"]]
    assert "orphan-story" not in kinds, "the declaration was not read: the story serves nothing"
    assert "objective-unserved" not in kinds, manifest["gate"]["diagnostics"]

    s = _statement(manifest)
    assert SENTENCE in s, s
    assert "Serves" not in s and "OBJ-" not in s, f"the declaration is still in the statement: {s!r}"
    assert "*" not in s, f"a stray mark is left: {s!r}"
    assert not s.rstrip(".").rstrip().endswith(("(", "[")), f"a stray bracket is left: {s!r}"


def test_AC_CASE_30d_the_word_in_a_sentence_is_still_prose(project):
    """The guard the first build put there, kept: a mark with no objective
    after it is English, and so is one followed by bold that is not an ID."""
    for line in (
        "- US-DEMO-10 — As a cook, I see it. Serves the cook, not the clock.",
        "- US-DEMO-10 — As a cook, I see it. Serves **everyone** in the room.",
    ):
        proc, manifest = _run(project, line)
        assert proc.returncode == 0, proc.stderr
        assert [d["kind"] for d in manifest["gate"]["diagnostics"]].count("orphan-story") == 1
        assert "Serves" in _statement(manifest)


def test_AC_CASE_30d_bold_that_closed_earlier_is_the_statements_own(project):
    """Marks that touch the word opened the declaration; marks a space away
    closed something else and stay."""
    _, manifest = _run(project, "- US-DEMO-10 — As a cook, I can see the **timer** Serves OBJ-COOK-10, OBJ-COOK-20")
    assert _statement(manifest).endswith("I can see the **timer**"), _statement(manifest)


def test_AC_CASE_30d_a_newly_read_declaration_can_be_refused(project):
    """Said in the criterion and held here: the colon-inside-the-bold spelling
    was not read before, so an objective the case does not hold passed
    unnoticed in it. It is read now, and AC-CASE-30a refuses it."""
    proc, manifest = _run(project, "- US-DEMO-10 — As a cook, I can see the timer. **Serves:** OBJ-TYPO-10")
    assert proc.returncode != 0
    assert manifest["gate"]["ok"] is False
    assert any("OBJ-TYPO-10" in f.get("detail", "") for f in manifest["gate"]["failures"]), manifest["gate"]["failures"]
