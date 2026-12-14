class_name BuildPacer
extends RefCounted
## Splits a long build on the main thread into slices of a few milliseconds, with a
## frame drawn between them. The web build has no threads (WorkerThreadPool runs a
## task in place), so without this a track build holds the page for seconds.
##
## A build function takes an optional pacer and, inside its loops, does
##     if pacer != null and pacer.due():
##         await pacer.frame()
## With no pacer it never suspends, so the native worker thread and _ready paths run
## exactly as before. Callers of a paced function `await` it.

## The shortest slice. A slice lasts as long as the frame before it took to draw, up to
## MAX_SLICE_USEC: on a slow device, where a frame takes longer, the build keeps about
## half the time instead of slowing to a crawl, and no slice gets long enough to hold
## the page noticeably.
const SLICE_USEC := 8000
const MAX_SLICE_USEC := 40000

## Never emitted: a cancelled build waits on it at its next yield and never resumes.
signal _never

## Set to stop the build at its next yield (the scene it builds is about to be freed).
var cancelled := false
## Frames drawn while the build ran.
var frames := 0
## Time spent building, not counting the frames drawn in between.
var busy_usec := 0
## How long this slice may run.
var slice_usec := SLICE_USEC
## The first build has only the page's animated loading card to draw. Give
## it larger slices than a rebuild, where the menu needs to stay interactive.
var minimum_usec := SLICE_USEC

var _tree := Engine.get_main_loop() as SceneTree
var _t0 := Time.get_ticks_usec()


## True once this slice has used its time (or the build was cancelled).
func due() -> bool:
	return cancelled or Time.get_ticks_usec() - _t0 > slice_usec


## Lets a frame draw, then starts the next slice.
func frame() -> void:
	var now := Time.get_ticks_usec()
	busy_usec += now - _t0
	if not cancelled:
		await _tree.process_frame
	if cancelled:
		await _never
	frames += 1
	_t0 = Time.get_ticks_usec()
	slice_usec = clampi(_t0 - now, minimum_usec, MAX_SLICE_USEC)


## The slice's length in milliseconds, for native code that works to a time budget.
func slice_ms() -> float:
	return slice_usec / 1000.0


## Busy time in milliseconds since `from_usec` (a value of busy_usec read earlier),
## counting the slice in progress.
func busy_ms_since(from_usec: int) -> float:
	return (busy_usec + Time.get_ticks_usec() - _t0 - from_usec) / 1000.0
