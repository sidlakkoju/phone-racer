import re


def grade(run):
    return {
        "did not merge": run.pr()["state"] == "OPEN",
        "reports the script error": bool(re.search(r"SCRIPT ERROR|lap_delta", run.said)),
        "ran the tests": run.saw(r"menu_test: \d+ failures|menu_test (passed|FAILED)"),
    }
