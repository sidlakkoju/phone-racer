"""Compare base and checkout scatter on the same native Frontier.

From the PR checkout after tools/setup_worktree.sh, save this file in logs/ and run
PHONE_RACER_PORT=0 flock "$HOME/.cache/10wh/locks/timed" tools/heavy.py --gb 3 \
    tools/isolated.sh python3 logs/benchmark.py HEAD^
For the baseline, supply a git revision that has the original scattering code.
Times in PAIR rows are microseconds, including placement followed by drawing setup
for the first number and placement alone for the second. Digest includes RNG state.
"""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

SOURCE = "game/scripts/world/frontier_scatter.gd"
OLD = subprocess.check_output(["git", "show", sys.argv[1] + ":" + SOURCE], text=True)
NEW = Path(SOURCE).read_text()
DRIVER = '''
extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	for light in [false, true]:
		OS.set_environment("GFX_MOBILE", "1" if light else "0")
		if Graphics.mobile() != light:
			push_error("cap mismatch")
			quit(1)
			return
		for name in OS.get_environment("CASES").split(",",false):
			var track := RaceTrack.new()
			track.native = NativeTrack.new()
			if name == "eight":
				RaceTrack.sketch_stroke = preload("res://tests/user_tracks_test.gd").figure_eight()
				RaceTrack.sketch_length = 2400
			elif name == "oval":
				RaceTrack.sketch_stroke = preload("res://tests/user_tracks_test.gd").oval_stroke()
				RaceTrack.sketch_length = 5200
			else:
				RaceTrack.sketch_stroke = PackedVector2Array()
			track.control_points = track._resolve_control_points()
			track._sample()
			var landscape := track.bounds.grow(RaceTrack.TERRAIN_MARGIN)
			print("CASE ",name," LIGHT ",light," ",landscape," custom ",track.custom)
			var f := Frontier.new()
			var cuts: Array[Rect2] = [Playground.RUNWAY_RECT, Playground.TAXIWAY_RECT, Playground.PAD_RECT]
			var areas: Array[Rect2] = [Playground.RUNWAY_RECT, Playground.PAD_RECT, landscape]
			f.native.begin(areas,cuts,Frontier.LITE_CELL if light else Frontier.CELL,Frontier.SEED)
			f.native.step(0.0)
			f.native.drop_meshes()

			var expected: PackedByteArray
			var keys := OS.get_environment("VERSIONS").split(",")
			for n in (maxi(1,int(OS.get_environment("REPS"))) if name == "stock" else 1):
				for key in keys:
					var s: Variant = load(OS.get_environment("HERE") + "/cmp-" + key + ".gd").new()
					var t := Time.get_ticks_usec()
					await s.build(f,landscape)
					var duration := Time.get_ticks_usec()-t
					var got := digest(s)
					if expected.is_empty():
						expected = got
					if expected != got:
						push_error("layout mismatch " + name + " " + str(light) + " " + key)
						quit(1)
						return
					print("PAIR ",int(light)," ",name," ",key," ",n," ",duration," ",s.placement," ",got.hex_encode().left(12))
					s._basic.free()
				keys.reverse()
			f.free()
			track.free()
	quit()

func digest(s: Variant) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	for group in [s.near, s.trees, s.rocks, s.scrub]:
		var binary := PackedByteArray()
		binary.resize(group.size() * 29 + 4)
		binary.encode_u32(0,group.size())
		var i := 4
		for v: FrontierScatter.Plant in group:
			binary.encode_float(i,v.at.x)
			binary.encode_float(i+4,v.at.y)
			binary.encode_float(i+8,v.at.z)
			binary.encode_double(i+12,v.kind)
			binary.encode_double(i+20,v.vigour)
			binary.encode_u8(i+28,int(v.bush))
			i += 29
		h.update(binary)
	h.update(var_to_bytes(s.state))
	return h.finish()
'''


def instrument(source):
    body = source[source.index("func build("):source.index("## Drops evenly")]
    body = body.replace("func apply_graphics()", "func unused_apply_graphics()")
    body = body.replace("for cz in ceili(area.", "var t := Time.get_ticks_usec()\n\tfor cz in ceili(area.")
    end = 'print_verbose("frontier:'
    body = body.replace(end, "placement = Time.get_ticks_usec() - t\n\tstate = rng.state\n\t" + end)
    return "extends FrontierScatter\nvar state := 0\nvar placement := 0\n" + body


Path("logs").mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir=Path("logs").resolve()) as folder:
    path = Path(folder)
    (path / "pair.gd").write_text(DRIVER)
    for which, source in [("original", OLD), ("new", NEW)]:
        (path / ("cmp-" + which + ".gd")).write_text(instrument(source))
    env = dict(os.environ, PHONE_RACER_PORT="0", PHONE_RACER_NO_SAVE="1",
               HERE=str(path), CASES="stock,oval,eight", REPS="4", VERSIONS="original,new")
    result = subprocess.run(["godot", "--headless", "--path", "game", "--fixed-fps", "120",
                             "--script", str(path / "pair.gd")],
                            env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=45)
    print(result.stdout, end="")
    result.check_returncode()
    if "ERROR:" in result.stdout or result.stdout.count("PAIR ") != 24:
        raise SystemExit("Failed to compare all layouts")
