extends Node
# Optional, independent inventory publisher. Never replaces the core HUD packet.
const INTERVAL = 1.0
const LIMIT = 128
const ICONS_PER_TICK = 4
# Set before _ready() to send over DroidDeck's companion link instead of UDP.
var link = null
var _sent = {}
var _udp = PacketPeerUDP.new()
var _token = ""
var _elapsed = 0.0
var _cursor = 0
var _cache = {}
var _reported_api = false
var _reported_source = ""
var _last_count = -1

func _ready():
	pause_mode = Node.PAUSE_MODE_PROCESS
	if link != null:
		link.connect("opened", self, "_on_link_opened")
		return
	_token = OS.get_environment("TWICEBAKED_TOKEN")
	var port = int(OS.get_environment("TWICEBAKED_PORT"))
	if port < 1024 or port > 65535 or _token.empty() or _udp.set_dest_address("127.0.0.1", port) != OK:
		set_process(false)
		return
	print("TwiceBaked Items: independent collector enabled")

func _on_link_opened():
	_sent.clear()
	_elapsed = INTERVAL

func _process(delta):
	if link != null and not link.is_open():
		return
	_elapsed += delta
	if _elapsed < INTERVAL:
		return
	_elapsed = 0.0
	var run_data = get_tree().root.get_node_or_null("RunData")
	if run_data == null:
		return
	var players = _get_or(run_data, "players_data", [])
	if not (players is Array or players is Dictionary) or players.empty():
		_send({"scene":"items", "items":[], "item_count":0})
		_last_count = -1
		return
	var player_data = null
	if players is Array:
		player_data = players[0]
	else:
		player_data = players.get(0, players.get("0", null))
	var inventory = _find_items(run_data, player_data, 0)
	if inventory == null:
		return
	var entries = _group_items(inventory)
	var rows = entries["rows"]
	if _last_count != inventory.size():
		print("TwiceBaked Items: owned=", inventory.size(), " groups=", rows.size(), " unresolved=", entries["unresolved"])
		_last_count = inventory.size()
	_send({"scene":"items", "items":rows, "item_count":inventory.size(),
		"items_truncated":entries["truncated"]})
	var images = entries["images"]
	if link != null:
		var budget = ICONS_PER_TICK * 2
		for image in images:
			if budget == 0:
				break
			if _sent.has(image["id"]):
				continue
			_send_icon(image["id"], image["texture"])
			_sent[image["id"]] = true
			budget -= 1
	elif not images.empty():
		# Rotate through items; a large inventory cannot monopolize the game thread.
		_cursor = _cursor % images.size()
		for i in range(min(ICONS_PER_TICK, images.size())):
			var image = images[(_cursor + i) % images.size()]
			_send_icon(image["id"], image["texture"])
		_cursor = (_cursor + min(ICONS_PER_TICK, images.size())) % images.size()

func _find_items(run_data, player_data, p):
	# Only known read-only accessors whose argument list matches our call.
	if not _reported_api:
		var names = []
		for method in run_data.get_method_list():
			var method_name = str(method["name"])
			if method_name.find("item") >= 0 and method_name.find("player") >= 0:
				names.append(method_name + "/" + str(method.get("args", []).size()))
		print("TwiceBaked Items: available player/item methods: ", names)
		var data = player_data
		if data is Dictionary:
			print("TwiceBaked Items: player data keys: ", data.keys())
		elif data is Object:
			var props = []
			for prop in data.get_property_list():
				if str(prop["name"]).find("item") >= 0:
					props.append(str(prop["name"]))
			print("TwiceBaked Items: player item properties: ", props)
		_reported_api = true
	var empty_source = ""
	for candidate in ["get_player_items_ref", "get_player_items"]:
		for method in run_data.get_method_list():
			if method["name"] != candidate or method.get("args", []).size() != 1:
				continue
			var result = run_data.callv(candidate, [p])
			if result is Array:
				if not result.empty():
					_report_source(candidate)
					return result
				empty_source = candidate
	for key in ["items", "owned_items"]:
		var field_items = _get_or(player_data, key, null)
		if field_items is Array:
			if not field_items.empty():
				_report_source("players_data." + key)
				return field_items
			empty_source = "players_data." + key
	if not empty_source.empty():
		_report_source(empty_source)
		return []
	_report_source("no supported item array")
	return null

func _report_source(source):
	if source != _reported_source:
		print("TwiceBaked Items: source=", source)
		_reported_source = source

func _group_items(inventory):
	var rows = []
	var images = []
	var indices = {}
	var truncated = false
	var unresolved = 0
	for item in inventory:
		if not (item is Object or item is Dictionary):
			unresolved += 1
			continue
		var raw_id = str(_get_or(item, "my_id", _get_or(item, "name", "")))
		if raw_id.empty():
			unresolved += 1
			continue
		var tier = int(_get_or(item, "tier", 0))
		var tex = _get_or(item, "icon", null)
		if not (tex is Texture):
			tex = _get_or(item, "small_icon", null)
		var key = raw_id + ":" + str(tier)
		if tex is Texture:
			key += ":" + tex.resource_path
		if indices.has(key):
			var entry = rows[int(indices[key])]
			entry["count"] = int(entry["count"]) + 1
			continue
		if rows.size() >= LIMIT:
			truncated = true
			continue
		var icon_id = ""
		if tex is Texture:
			icon_id = "item_%x" % hash(key)
			images.append({"id":icon_id, "texture":tex})
		indices[key] = rows.size()
		rows.append({"label":tr(str(_get_or(item, "name", raw_id))).substr(0, 80),
			"tier":tier, "icon":icon_id, "color":_tier_color(tier), "count":1})
	return {"rows":rows, "images":images, "truncated":truncated, "unresolved":unresolved}

func _tier_color(tier):
	var service = get_tree().root.get_node_or_null("ItemService")
	if service != null and service.has_method("get_color_from_tier"):
		var c = service.get_color_from_tier(tier)
		if c is Color:
			return "" if c == Color.white else c.to_html(false)
	return ""

func _get_or(obj, prop, fallback):
	if obj is Dictionary:
		return obj.get(prop, fallback)
	if obj is Object and is_instance_valid(obj) and prop in obj:
		return obj.get(prop)
	return fallback

func _send(message):
	message["v"] = 1
	if link != null:
		link.send(message)
		return
	message["token"] = _token
	var bytes = to_json(message).to_utf8()
	if bytes.size() <= 60000:
		_udp.put_packet(bytes)

func _send_icon(id, tex):
	if not _cache.has(id):
		if _cache.size() >= 256:
			_cache.clear()
		var img = tex.get_data()
		if img == null or img.is_empty():
			return
		if img.is_compressed():
			img.decompress()
		if img.is_compressed():
			return
		var dims = img.get_size()
		if dims.x <= 0 or dims.y <= 0:
			return
		var ratio = min(1.0, 64.0 / max(dims.x, dims.y))
		if ratio < 1.0:
			img.resize(max(1, int(dims.x * ratio)), max(1, int(dims.y * ratio)), Image.INTERPOLATE_NEAREST)
		_cache[id] = Marshalls.raw_to_base64(img.save_png_to_buffer())
	_send({"scene":"icon", "id":id, "png":_cache[id]})
