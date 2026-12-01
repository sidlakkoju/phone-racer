class_name TuningRemote
extends RefCounted

var receiver: PhoneReceiver
var schema: TuningSchema
var on_goto: Callable
var on_racing_line: Callable
var on_watch: Callable
var on_overlay: Callable
var status := ""


func _init(target_receiver: PhoneReceiver, target_schema: TuningSchema, goto_handler: Callable) -> void:
	receiver = target_receiver
	schema = target_schema
	on_goto = goto_handler


func process() -> void:
	for command: Dictionary in receiver.take_commands():
		var msg = JSON.parse_string(command["body"])
		if typeof(msg) != TYPE_DICTIONARY:
			continue
		var index := int(msg.get("i", -1))
		var valid_index := index >= 0 and index < schema.rows.size()
		var reply_schema := false
		match String(msg.get("op", "")):
			"schema":
				reply_schema = true
			"values":
				pass
			"set":
				if valid_index:
					schema.set_value(index, float(msg.get("v", 0.0)))
					status = ""
			"default":
				if valid_index:
					schema.reset(index)
					status = ""
			"defaults":
				for i in schema.rows.size():
					schema.reset(i)
				status = "All values back to default (not saved)"
			"save":
				status = schema.save()
			"goto":
				on_goto.call(String(msg.get("to", "track")))
			"racing_line":
				if on_racing_line.is_valid():
					on_racing_line.call()
			"watch":
				if on_watch.is_valid():
					on_watch.call(int(msg.get("dir", 1)))
			"overlay":
				if on_overlay.is_valid():
					on_overlay.call()
			_:
				continue
		var body: Dictionary = schema.schema_dict() if reply_schema else {"t": "values", "v": schema.values()}
		body["status"] = status
		receiver.send_message(command["ip"], command["port"], PhoneReceiver.TYPE_TUNING, JSON.stringify(body).to_utf8_buffer())
