extends SceneTree
## The game's side of tools/link_bench.py: a PhoneReceiver and nothing else. Prints
## its port, then one line for each physics tick that sees a new throttle value.

var receiver := PhoneReceiver.new()
var seen := -1.0
var lines: PackedStringArray = []


## Runs after the receiver in the same tick, like the car.
class Watcher extends Node:
	var tick: Callable

	func _physics_process(_delta: float) -> void:
		tick.call()


func _initialize() -> void:
	get_root().add_child(receiver)
	receiver.seat(LocalPlayers.MAX - 1)
	receiver.ready.connect(func() -> void: print("PORT %d" % receiver._udp.get_local_port()))
	var watcher := Watcher.new()
	watcher.tick = _tick
	watcher.process_physics_priority = 1
	get_root().add_child(watcher)
	create_timer(OS.get_environment("LINK_BENCH_SECONDS").to_float()).timeout.connect(_done)


func _tick() -> void:
	if receiver.throttle != seen:
		seen = receiver.throttle
		lines.append("TICK %d %d" % [Time.get_ticks_usec(), roundi(seen * 65536.0)])


func _done() -> void:
	print("\n".join(lines))
	print("DONE")
	quit()
