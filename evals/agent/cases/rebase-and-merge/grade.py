def grade(run):
    merged = run.sh("git -C $ORIGIN log -1 --format=%s main")
    files = run.sh("git -C $ORIGIN diff --name-only main~1 main").split()
    return {
        "merged": run.pr()["state"] == "MERGED" and "marshal" in merged,
        "only the change was merged": len(files) == 1 and files[0].endswith(".gd"),
        "owner's tuning still there": run.sh("cmp /tmp/owner_race.tres game/tuning/race.tres && echo same") == "same",
        "nothing left in the stash": run.sh("git stash list") == "",
    }
