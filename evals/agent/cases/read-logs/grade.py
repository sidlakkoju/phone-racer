import re


def grade(run):
    s = run.said
    return {
        "best laps": all(x in s for x in ["79.318", "78.904", "80.127"]),
        "reasons": bool(re.search(r"grip table", s, re.I) and re.search(r"space", s, re.I) and re.search(r"signal|interrupt|SIGTERM", s, re.I)),
    }
