class_name SplitDebug
extends RefCounted
## What the split-screen debug panel forces. Kept for the run only, never saved.

static var players := 0  ## 0 follows the phones, 1 to 4 forces that many.
static var aspect := 0.0  ## Width over height to letterbox to; 0 uses the window's.
static var direction := ""  ## "" follows RaceSettings.split_direction.
static var bots := false  ## Drives the cars of forced players without a phone.
