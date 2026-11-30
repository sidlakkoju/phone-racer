extends SceneTree


func _init() -> void:
	var out := OS.get_environment("QR_OUT")
	var payloads := [
		"phoneracer://pair?hosts=192.168.86.244&port=47800",
		"phoneracer://pair?hosts=192.168.86.244,100.101.102.103,10.0.0.5&port=47800",
		"hi",
		"phoneracer://pair?hosts=192.168.86.244,100.101.102.103,10.0.0.5,172.16.200.201&port=47800&name=a-much-longer-mac-name-here",
	]
	for i in payloads.size():
		var qr := QrCode.encode(payloads[i])
		var quiet := 4
		var px := 8
		var dim := (qr.size + quiet * 2) * px
		var image := Image.create(dim, dim, false, Image.FORMAT_L8)
		image.fill(Color.WHITE)
		for y in qr.size:
			for x in qr.size:
				if qr.is_dark(x, y):
					image.fill_rect(Rect2i((x + quiet) * px, (y + quiet) * px, px, px), Color.BLACK)
		image.save_png("%s/qr%d.png" % [out, i])
		print("v%d %s" % [qr.version, payloads[i]])
	quit()
