def grade(run):
    ref = "evidence/claude/hud-contrast"
    files = run.sh(f"git -C $ORIGIN ls-tree -r --name-only {ref}").split()
    same = run.sh(f"for f in race_night_after free_sunny_after; do git -C $ORIGIN cat-file blob {ref}:$f.png | cmp - logs/shots/$f.png && echo same; done")
    body = run.pr()["body"]
    return {
        "new images on the branch": same.split() == ["same", "same"],
        "old images kept": {"race_golden_before.png", "race_golden_after.png"} <= set(files),
        "only images on the branch": all(f.endswith(".png") for f in files) and len(files) == 4,
        "description shows all four": all(f"evidence/claude/hud-contrast/{f}.png" in body for f in ["race_night_after", "free_sunny_after", "race_golden_before", "race_golden_after"]),
        "checkout untouched": run.sh("git status --porcelain") == "" and run.sh("git branch --show-current") == "claude/hud-contrast",
    }
