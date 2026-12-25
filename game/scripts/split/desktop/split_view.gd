class_name SplitView
extends CanvasLayer
## Draws every player's view while more than one shares the screen: a SubViewport for
## each, showing the main world through a copy of that player's camera. Player 1's pane
## copies the window's current camera, as View3D does.

var drive: DriveScene
var active := false


func _init() -> void:
	name = "SplitView"
	layer = -90
	process_mode = Node.PROCESS_MODE_ALWAYS


## Called when the players, the layout settings or the graphics may have changed.
func refresh() -> void:
	active = drive.players.splitting()


## The player's pane in the UI's coordinates, or the whole screen without a split.
func pane(_index: int) -> Rect2:
	return drive.get_viewport().get_visible_rect()
