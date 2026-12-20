extends Node
# Independently published read-only inventory. Never modifies the core HUD.
const INTERVAL = 0.75
const MAX_TYPES = 128
const ICONS_PER_TICK = 4
var _udp = PacketPeerUDP.new()
var _token = ""
var _elapsed = 0.0
var _cursor = 0
var _last_status = ""
var _cache = {}
var _sent = {}

func _ready():
	pause_mode = Node.PAUSE_MODE_PROCESS
	_token = OS.get_environment("TWICEBAKED_TOKEN")
	var port = int(OS.get_environment("TWICEBAKED_PORT"))
	if port < 1024 or port > 65535 or _token.empty():
		set_process(false)
		return
	if _udp.set_dest_address("127.0.0.1", port) != OK:
		set_process(false)
		return
	print("TwiceBaked Steam: independent inventory enabled")

func _process(delta):
	_elapsed += delta
	if _elapsed < INTERVAL:
		return
	_elapsed = 0.0
	var rd = get_tree().root.get_node_or_null("RunData")
	if rd == null or not rd.has_method("get_player_items_ref"):
		_report("API unavailable")
		return
	var players = _get(rd, "players_data", [])
	if not (players is Array) or players.empty():
		_send({"scene":"inventory", "items":[], "item_count":0})
		return
	var items = rd.call("get_player_items_ref", 0)
	if not (items is Array):
		_report("unexpected item collection type")
		return
	var textures = {}
	var packet = collect_items(items, textures)
	# Publish names/tiers first; even if PNG handling fails, item data remains usable.
	_send(packet)
	_report("item API available")
	_publish_icons(textures)

func collect_items(items: Array, textures: Dictionary) -> Dictionary:
	var groups = []
	var indices = {}
	var truncated = false
	for item in items:
		if item == null:
			continue
		var id = str(_get(item, "my_id", _get(item, "name", "Item")))
		var label = tr(str(_get(item, "name", id))).substr(0, 80)
		var tier = int(_get(item, "tier", 0))
		var tex = _get(item, "icon", null)
		if not (tex is Texture):
			tex = _get(item, "small_icon", null)
		var path = ""
		if tex is Texture:
			path = str(tex.resource_path)
		var key = id + ":" + str(tier) + ":" + path
		if indices.has(key):
			var entry = groups[int(indices[key])]
			entry["count"] = int(entry["count"]) + 1
			continue
		if groups.size() >= MAX_TYPES:
			truncated = true
			continue
		var icon_key = ""
		if tex is Texture:
			icon_key = "item-%x" % hash(path if not path.empty() else id)
			textures[icon_key] = tex
		indices[key] = groups.size()
		groups.append({"label":label,"icon":icon_key,"tier":tier,"color":_tier_color(tier),"count":1})
	return {"scene":"inventory","items":groups,"item_count":items.size(),"items_truncated":truncated}

func _tier_color(tier: int) -> String:
	var service = get_tree().root.get_node_or_null("ItemService")
	if service != null and service.has_method("get_color_from_tier"):
		var c = service.call("get_color_from_tier", tier)
		if c is Color:
			return "" if c == Color.white else c.to_html(false)
	return ""

func _publish_icons(textures: Dictionary):
	var ids = textures.keys()
	if ids.empty():
		return
	if _cache.size() > 512:
		_cache.clear()
		_sent.clear()
	var budget = ICONS_PER_TICK
	var now = OS.get_ticks_msec()
	for _i in range(ids.size()):
		_cursor = _cursor % ids.size()
		var key = ids[_cursor]
		_cursor += 1
		if _sent.has(key) and now - int(_sent[key]) < 10000:
			continue
		budget -= 1
		if not _cache.has(key):
			_cache[key] = _encode(textures[key])
		if not str(_cache[key]).empty():
			if _send({"scene":"icon","id":key,"png":_cache[key]}):
				_sent[key] = now
		else:
			_sent[key] = now
		if budget <= 0:
			break

func _encode(tex) -> String:
	var img = tex.get_data()
	if img == null or img.is_empty():
		return ""
	if img.is_compressed():
		img.decompress()
	if img.is_compressed():
		return ""
	var dims = img.get_size()
	if dims.x <= 0 or dims.y <= 0:
		return ""
	var ratio = min(1.0, 64.0 / max(dims.x, dims.y))
	if ratio < 1.0:
		img.resize(max(1, int(dims.x * ratio)), max(1, int(dims.y * ratio)), Image.INTERPOLATE_NEAREST)
	return Marshalls.raw_to_base64(img.save_png_to_buffer())

func _send(packet: Dictionary) -> bool:
	packet["v"] = 1
	packet["token"] = _token
	var bytes = to_json(packet).to_utf8()
	return bytes.size() <= 60000 and _udp.put_packet(bytes) == OK

func _report(status: String):
	if status != _last_status:
		_last_status = status
		print("TwiceBaked Steam inventory: " + status)

func _get(obj, name: String, fallback):
	if obj is Dictionary:
		return obj.get(name, fallback)
	if obj is Object and name in obj:
		return obj.get(name)
	return fallback
