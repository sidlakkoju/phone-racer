class_name PairingInfo
extends RefCounted

const MAX_HOSTS := 3


static func local_hosts() -> PackedStringArray:
	var preferred: PackedStringArray = []
	var others: PackedStringArray = []
	for iface in IP.get_local_interfaces():
		var name: String = iface["name"]
		for ip: String in iface["addresses"]:
			if not _usable(ip):
				continue
			if _is_lan_interface(name) and _is_private_lan(ip):
				if not preferred.has(ip):
					preferred.append(ip)
			elif not others.has(ip) and not preferred.has(ip):
				others.append(ip)
	preferred.append_array(others)
	return preferred.slice(0, MAX_HOSTS)


static func pairing_url(port: int) -> String:
	if OS.has_feature("web"):
		return WebPhoneLink.pairing_url()
	return "phoneracer://pair?hosts=%s&port=%d" % [",".join(local_hosts()), port]


# en* is wired or Wi-Fi on macOS and wired on Linux; wl* and eth* cover the rest of Linux.
static func _is_lan_interface(name: String) -> bool:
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
