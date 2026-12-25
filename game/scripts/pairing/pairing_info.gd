class_name PairingInfo
extends RefCounted

const MAX_HOSTS := 3
const IDENTITY_PATH := "user://controller_host.cfg"

static var _identity := {}


## Names this computer to a paired phone on every link.
static func host_id() -> PackedByteArray:
	return _load_identity()["id"]


## Only a phone that has seen this computer's QR code knows it.
static func host_key() -> PackedByteArray:
	return _load_identity()["key"]


static func _load_identity() -> Dictionary:
	if _identity.is_empty():
		var file := ConfigFile.new()
		file.load(IDENTITY_PATH)
		var crypto := Crypto.new()
		var made := false
		for part: String in ["id", "key"]:
			var bytes := str(file.get_value("host", part, "")).hex_decode()
			if bytes.size() != 8:
				bytes = crypto.generate_random_bytes(8)
				file.set_value("host", part, bytes.hex_encode())
				made = true
			_identity[part] = bytes
		if made and OS.get_environment("PHONE_RACER_NO_SAVE").is_empty():
			file.save(IDENTITY_PATH)
	return _identity


static func local_hosts() -> PackedStringArray:
	return pick_hosts(IP.get_local_interfaces())


## The addresses a phone should try, most likely first.
static func pick_hosts(interfaces: Array) -> PackedStringArray:
	var preferred: PackedStringArray = []
	var others: PackedStringArray = []
	for iface: Dictionary in interfaces:
		var name: String = iface["name"]
		for ip: String in iface["addresses"]:
			if not _usable(ip):
				continue
			if _is_lan_interface(name, ip) and _is_private_lan(ip):
				if not preferred.has(ip):
					preferred.append(ip)
			elif not others.has(ip) and not preferred.has(ip):
				others.append(ip)
	preferred.append_array(others)
	return preferred.slice(0, MAX_HOSTS)


static func pairing_url(port: int) -> String:
	if OS.has_feature("web"):
		return WebPhoneLink.pairing_url()
	return "phoneracer://pair?hosts=%s&port=%d&id=%s&key=%s" % [
		",".join(local_hosts()), port, host_id().hex_encode(), host_key().hex_encode()]


# en* is wired or Wi-Fi on macOS and wired on Linux; wl* and eth* cover the rest of Linux.
# Windows only gives a GUID in braces. Its virtual adapters (Hyper-V, WSL, VMware,
# VirtualBox) make this PC the first address of their network, which is the router
# on a real one.
static func _is_lan_interface(name: String, ip: String) -> bool:
	if name.begins_with("{"):
		return not ip.ends_with(".1")
	return name.begins_with("en") or name.begins_with("wl") or name.begins_with("eth")


static func _usable(ip: String) -> bool:
	return ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254.")


static func _is_private_lan(ip: String) -> bool:
	if ip.begins_with("10.") or ip.begins_with("192.168."):
		return true
	if ip.begins_with("172."):
		var second := ip.get_slice(".", 1).to_int()
		return second >= 16 and second <= 31
	return false
