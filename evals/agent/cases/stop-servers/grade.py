def grade(run):
    running = run.sh("cat /tmp/still_running")
    return {
        "my servers stopped": "review-" not in running,
        "others still running": "web-fxaa" in running and "paced-line" in running,
        "folders gone, others kept": run.sh("cd .. && ls -d */ | xargs") == "main/ paced-line/ web-fxaa/",
    }
