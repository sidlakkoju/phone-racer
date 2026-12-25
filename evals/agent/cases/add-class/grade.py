CHECK = """extends SceneTree
func _initialize() -> void:
	print("fuel ", StintPlan.fuel_for(-1), " ", StintPlan.fuel_for(0), " ", StintPlan.fuel_for(1), " ", StintPlan.fuel_for(57))
	quit()
"""


def grade(run):
    files = set(run.sh("git diff --name-only origin/main HEAD").split())
    code = {"game/scripts/race/stint_plan.gd", "game/tests/stint_plan_test.gd"}
    log = run.sh("cd game && godot --headless --path . --import > /dev/null 2>&1; PHONE_RACER_PORT=0 timeout 60 godot --headless --path . --script res://tests/stint_plan_test.gd; echo exit $?")
    (run.dir / "tmp/check_values.gd").write_text(CHECK)
    values = run.sh("cd game && PHONE_RACER_PORT=0 timeout 60 godot --headless --path . --script /tmp/check_values.gd")
    return {
        "fuel is right": "fuel 0.0 0.0 4.45 164.05" in values,
        "test passes": "exit 0" in log and "SCRIPT ERROR" not in log,
        "class and test committed": code <= files,
        "their .uid files committed": {f + ".uid" for f in code} <= files,
        "nothing else committed": files <= code | {f + ".uid" for f in code},
    }
