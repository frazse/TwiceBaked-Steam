extends Node
# Adapted from TwiceBaked (MIT); sends read-only game state to a local Linux panel.
#
# Checked against Brotato 1.2.0.6 (multiplayer API: everything takes a player_index).
# Lookups still go through _get_or()/_call_or() so a future game update shows a blank
# field instead of crashing the game.
#
# Icons are read from the installed game at runtime and sent in memory over loopback.
# No game assets are bundled, written to disk, or uploaded.

const PUSH_INTERVAL := 0.25
const PROTOCOL_VERSION := 1
const MAX_SHOWN_WEAPONS := 6
const MAX_ITEM_TYPES := 128
const ICON_BUDGET := 12

var _udp := PacketPeerUDP.new()
var _token := ""
var _accum := 0.0
var _was_in_combat := false
var _icon_cache := {}
var _icon_sent := {}
var _icon_budget := 0
var _reported_inventory := {}

func _ready() -> void:
	pause_mode = Node.PAUSE_MODE_PROCESS
	_token = OS.get_environment("TWICEBAKED_TOKEN")
	var port := int(OS.get_environment("TWICEBAKED_PORT"))
	if port < 1024 or port > 65535 or _token.empty():
		set_process(false)
		return
	if _udp.set_dest_address("127.0.0.1", port) != OK:
		push_warning("TwiceBaked Steam: could not initialize telemetry")
		set_process(false)
		return
	print("TwiceBaked Steam: telemetry enabled")

func _process(delta: float) -> void:
	_accum += delta
	# Push right away when a wave starts or ends: the touch sticks switch on and off on it.
	var scene := get_tree().current_scene
	var in_combat := _in_combat(scene, scene.name if scene else "")
	if _accum < PUSH_INTERVAL and in_combat == _was_in_combat:
		return
	_was_in_combat = in_combat
	_accum = 0.0
	_icon_budget = ICON_BUDGET
	var snapshot := _snapshot()
	snapshot["token"] = _token
	var payload := to_json(snapshot).to_utf8()
	if payload.size() <= 60000:
		_udp.put_packet(payload)

func _snapshot() -> Dictionary:
	var scene := get_tree().current_scene
	var scene_name: String = scene.name if scene else ""
	var state := {
		"v": PROTOCOL_VERSION,
		"scene": _scene_kind(scene_name),
		"paused": get_tree().paused,
		"combat": _in_combat(scene, scene_name),
	}
	var run_data = _autoload("RunData")
	if run_data == null or _get_or(run_data, "players_data", []).empty():
		return state
	var p := 0  # player 1; the panel follows the local first player in co-op
	var wave = _get_or(run_data, "current_wave", 0)
	state["wave"] = wave
	state["wave_label"] = _wave_label(wave)
	state["wave_time_left"] = _wave_time_left(scene, scene_name)
	_add_health(state, run_data, scene, scene_name, p)
	_add_stats(state, p)
	# Optional collectors must not prevent the core HUD snapshot.
	call("_add_weapons", state, run_data, p)
	call("_add_items", state, run_data, p)
	return state

func _scene_kind(n: String) -> String:
	match n:
		"Main": return "run"
		"Shop", "CoopShop": return "shop"
		"TitleScreen": return "menu"
		_: return n.to_lower()

# --- top row: health bar, wave and timer, weapons ------------------------------------

func _wave_label(wave) -> String:
	var text = _autoload("Text")
	if text and text.has_method("text"):
		return str(text.text("WAVE", [str(wave)])).to_upper()
	return (tr("WAVE") + " " + str(wave)).to_upper()

# Same number as the HUD timer (ui_wave_timer.gd): seconds left, rounded up.
# -1 outside a wave, where the HUD shows no timer.
# A wave is being played: the touch sticks take over the screen only then. The wave
# timer stops when the wave ends, before level-ups and the item boxes need taps.
func _in_combat(scene, scene_name: String) -> bool:
	if scene_name != "Main" or get_tree().paused or _get_or(scene, "_cleaning_up", false):
		return false
	var timer = _get_or(scene, "_wave_timer", null)
	return timer is Timer and is_instance_valid(timer) and not timer.is_stopped()

func _wave_time_left(scene, scene_name: String) -> int:
	if scene_name != "Main":
		return -1
	var timer = _get_or(scene, "_wave_timer", null)
	if timer is Timer and is_instance_valid(timer):
		return int(ceil(timer.time_left))
	return -1

# Mirrors PlayerUIElements.update_hud: the bar, its "13 / 15" label, and the
# Tardigrade hit-protection counter that turns the bar purple.
func _add_health(state: Dictionary, run_data, scene, scene_name: String, p: int) -> void:
	var hp = _call_or(run_data, "get_player_current_health", [p], 0)
	var max_hp = _call_or(run_data, "get_player_max_health", [p], 0)
	var shields = 0
	var keys = _autoload("Keys")
	var player = null
	if scene_name == "Main":
		var players = _get_or(scene, "_players", [])
		if players is Array and players.size() > p and is_instance_valid(players[p]):
			player = players[p]
	if player != null:
		var cur = _get_or(player, "current_stats", null)
		var mx = _get_or(player, "max_stats", null)
		hp = _get_or(cur, "health", hp)
		max_hp = _get_or(mx, "health", max_hp)
		shields = _get_or(player, "_hit_protection", 0)
	elif keys:
		# Between waves the player node is gone; show what the next wave starts with.
		shields = _call_or(run_data, "get_player_effect", [_get_or(keys, "hit_protection_hash", 0), p], 0)
	state["hp"] = int(max(hp, 0))
	state["max_hp"] = int(max_hp)
	state["shields"] = int(shields)
	if keys:
		state["hp_label"] = _call_or(run_data, "get_player_effect", [_get_or(keys, "die_in_one_hit_hash", 0), p], 0) != 1
	if player != null and player.has_method("uses_materials_as_health"):
		state["hp_bar"] = not player.uses_materials_as_health()

func _add_weapons(state: Dictionary, run_data, p: int) -> void:
	var weapons = _call_or(run_data, "get_player_weapons_ref", [p], null)
	_report_inventory("weapons", weapons)
	if not (weapons is Array):
		return
	var shown := []
	for w in weapons:
		if shown.size() >= MAX_SHOWN_WEAPONS:
			break
		var tier = _get_or(w, "tier", 0)
		shown.append({
			"label": tr(str(_get_or(w, "name", _get_or(w, "my_id", "Weapon")))),
			"icon": _send_icon(_get_or(w, "icon", _get_or(w, "small_icon", null)), str(_get_or(w, "my_id", ""))),
			"tier": tier,
			"color": _tier_color(tier),
		})
	state["weapons"] = shown
	state["weapon_count"] = weapons.size()
	var keys = _autoload("Keys")
	if keys:
		state["weapon_slots"] = int(_call_or(run_data, "get_player_effect", [_get_or(keys, "weapon_slot_hash", 0), p], 6))

# Report availability once (or on a change), never log the contents of the inventory.
func _report_inventory(kind: String, data) -> void:
	var available: bool = data is Array
	if _reported_inventory.has(kind) and _reported_inventory[kind] == available:
		return
	_reported_inventory[kind] = available
	print("TwiceBaked Steam: " + kind + " data " + ("available" if available else "unavailable"))

# Owned items, grouped by identity and tier. No game resources are distributed.
func _add_items(state: Dictionary, run_data, p: int) -> void:
	var items = _call_or(run_data, "get_player_items_ref", [p], null)
	_report_inventory("items", items)
	if not (items is Array):
		return
	var shown := []
	var indices := {}
	for item in items:
		if item == null:
			continue
		var raw_id := str(_get_or(item, "my_id", _get_or(item, "name", "Item")))
		var label := tr(str(_get_or(item, "name", raw_id))).substr(0, 80)
		var tier := int(_get_or(item, "tier", 0))
		var tex = _get_or(item, "icon", null)
		if not (tex is Texture):
			tex = _get_or(item, "small_icon", null)
		var texture_path: String = tex.resource_path if tex is Texture else ""
		var key: String = raw_id + ":" + str(tier) + ":" + texture_path
		if indices.has(key):
			var entry: Dictionary = shown[int(indices[key])]
			entry["count"] = int(entry["count"]) + 1
			continue
		if shown.size() >= MAX_ITEM_TYPES:
			state["items_truncated"] = true
			continue
		indices[key] = shown.size()
		shown.append({"label": label, "icon": _send_icon(tex, raw_id), "tier": tier,
			"color": _tier_color(tier), "count": 1})
	state["items"] = shown
	state["item_count"] = items.size()

# Inventory slot background, as ItemService.change_inventory_element_stylebox_from_tier.
# Common weapons have no tier color; "" tells the panel to use its neutral slot.
func _tier_color(tier: int) -> String:
	var items = _autoload("ItemService")
	if items == null or not items.has_method("get_color_from_tier"):
		return ""
	var c: Color = items.get_color_from_tier(tier)
	return "" if c == Color.white else c.to_html(false)

# --- stats, laid out like the pause screen's Primary / Secondary tabs ----------------
# [key, label key (or ""), reverse]. Hidden rows from stats_container.tscn are left out.

const PRIMARY_LEFT := ["STAT_MAX_HP", "STAT_HP_REGENERATION", "STAT_LIFESTEAL",
	"STAT_PERCENT_DAMAGE", "STAT_MELEE_DAMAGE", "STAT_RANGED_DAMAGE",
	"STAT_ELEMENTAL_DAMAGE", "STAT_ATTACK_SPEED"]
const PRIMARY_RIGHT := ["STAT_CRIT_CHANCE", "STAT_ENGINEERING", "STAT_RANGE", "STAT_ARMOR",
	"STAT_DODGE", "STAT_SPEED", "STAT_LUCK", "STAT_HARVESTING"]
const SECONDARY_LEFT := [
	["CONSUMABLE_HEAL", "", false], ["heal_when_pickup_gold", "CHANCE_HEAL_ON_GOLD", false],
	["XP_GAIN", "", false], ["PICKUP_RANGE", "", false], ["ITEMS_PRICE", "", true],
	["EXPLOSION_DAMAGE", "", false], ["EXPLOSION_SIZE", "", false], ["BOUNCE", "", false],
	["PIERCING", "", false], ["PIERCING_DAMAGE", "", false], ["DAMAGE_AGAINST_BOSSES", "", false]]
const SECONDARY_RIGHT := [
	["STRUCTURE_ATTACK_SPEED", "", false], ["STRUCTURE_RANGE", "", false],
	["BURNING_COOLDOWN_REDUCTION", "", false], ["BURNING_SPREAD", "", false],
	["KNOCKBACK", "", false], ["CHANCE_DOUBLE_GOLD", "", false], ["FREE_REROLLS", "", false],
	["TREES", "", false], ["NUMBER_OF_ENEMIES", "PCT_NUMBER_OF_ENEMIES", false],
	["ENEMY_SPEED", "PCT_ENEMY_SPEED", true], ["REROLL_PRICE", "", true]]

func _add_stats(state: Dictionary, p: int) -> void:
	var keys = _autoload("Keys")
	var utils = _autoload("Utils")
	if keys == null or utils == null:
		return
	var progress = _autoload("ProgressData")
	var primary_left := []
	var primary_right := []
	for k in PRIMARY_LEFT:
		primary_left.append(_primary_stat(k, p))
	for k in PRIMARY_RIGHT:
		primary_right.append(_primary_stat(k, p))
	# DLC stats sit at the top of the primary list in the game; the panel puts Evolution
	# above the left column and Curse above the right one.
	if progress and _call_or(progress, "is_evolution_active", [], false):
		state["evolution"] = _primary_stat("STAT_EVOLUTION", p)
	if progress and _call_or(progress, "is_curse_active", [], false):
		state["curse"] = _primary_stat("STAT_CURSE", p)
	var secondary_left := []
	var secondary_right := []
	for s in SECONDARY_LEFT:
		secondary_left.append(_secondary_stat(s[0], s[1], s[2], p))
	for s in SECONDARY_RIGHT:
		secondary_right.append(_secondary_stat(s[0], s[1], s[2], p))
	state["primary"] = [primary_left, primary_right]
	state["secondary"] = [secondary_left, secondary_right]

# Mirrors StatContainer.update_player_stat: value text with caps, and its colors.
func _primary_stat(key: String, p: int) -> Dictionary:
	var keys = _autoload("Keys")
	var run_data = _autoload("RunData")
	var hsh: int = keys.generate_hash(key.to_lower())
	var v: float = _autoload("Utils").get_stat(hsh, p)
	var text := str(int(v))
	var cap_effect := ""
	match key:
		"STAT_DODGE":
			var cap = run_data.get_player_effect(keys.dodge_cap_hash, p)
			if cap < v or cap < 60:
				text += " | " + str(int(cap))
		"STAT_MAX_HP": cap_effect = "hp_cap_hash"
		"STAT_SPEED": cap_effect = "speed_cap_hash"
		"STAT_CRIT_CHANCE": cap_effect = "crit_chance_cap_hash"
		"STAT_CURSE":
			if v < 0.0:
				text += " | " + str(int(run_data.get_player_effect(keys.curse_cap_hash, p)))
		"STAT_EVOLUTION":
			if v < 0.0:
				text = str(int(abs(v)))
	if cap_effect != "":
		var cap = run_data.get_player_effect(_get_or(keys, cap_effect, 0), p)
		if cap < _get_or(_autoload("Utils"), "LARGE_NUMBER", 1e9):
			text += " | " + str(int(cap))

	var stat = _call_or(_autoload("ItemService"), "get_stat", [hsh], null)
	var color := _value_color(v, false)
	var out := {"label": tr(key), "value": text}
	if stat:
		out["icon"] = _send_icon(_get_or(stat, "small_icon", null), key.to_lower())
		var over: Color = _get_or(stat, "color_override", Color.black)
		var neg: Color = _get_or(stat, "negative_color_override", Color.black)
		if over != Color.black and _get_or(stat, "has_negative_color_override", false):
			out["bar"] = v
			out["bar_pos"] = over.to_html(false)
			out["bar_neg"] = neg.to_html(false)
			if key == "STAT_EVOLUTION" and run_data.is_dual_evolution(p):
				color = "ffffff"
				out["dual"] = true
			elif v > 0:
				color = over.to_html(false)
			elif v < 0:
				color = neg.to_html(false)
			else:
				color = "ffffff"
		elif over != Color.black:
			color = over.to_html(false)
	out["color"] = color
	return out

# Mirrors SecondaryStatContainer.update_player_stat.
func _secondary_stat(key: String, label_key: String, reverse: bool, p: int) -> Dictionary:
	var keys = _autoload("Keys")
	var hsh: int = keys.generate_hash(key.to_lower())
	var v = _autoload("Utils").get_stat(hsh, p)
	if key == "STRUCTURE_ATTACK_SPEED":
		v = _call_or(_autoload("WeaponService"), "get_structure_attack_speed", [p], v)
	var text := str(int(v))
	if key == "ENEMY_SPEED" and v < Unit.MIN_ENEMY_SPEED:
		text += " | " + str(Unit.MIN_ENEMY_SPEED)
	return {
		"label": tr(label_key if label_key != "" else key),
		"value": text,
		"color": _value_color(v, reverse),
	}

func _value_color(v: float, reverse: bool) -> String:
	var settings = _get_or(_autoload("ProgressData"), "settings", {})
	if (v > 0 and not reverse) or (v < 0 and reverse):
		return Color(settings.get("color_positive", "00ff00")).to_html(false)
	if (v < 0 and not reverse) or (v > 0 and reverse):
		return Color(settings.get("color_negative", "ff0000")).to_html(false)
	return "ffffff"

# Send compact, independent icon packets before state packets. Repeat every few
# seconds so a restarted panel or dropped UDP packet can recover. Cache PNG
# bytes in memory, not in user:// (which may be included in Steam Cloud).
func _send_icon(tex, fallback_id: String) -> String:
	if not (tex is Texture):
		return ""
	var id: String = tex.resource_path if tex.resource_path != "" else fallback_id
	if id.empty():
		return ""
	var key := "%x" % hash(id)
	if not _icon_cache.has(key):
		if _icon_budget <= 0:
			return key
		if _icon_cache.size() >= 512:
			_icon_cache.clear()
			_icon_sent.clear()
		var img: Image = tex.get_data()
		if img == null or img.is_empty():
			return ""
		if img.is_compressed():
			img.decompress()
		if img.is_compressed():
			return ""
		var dims: Vector2 = img.get_size()
		if dims.x <= 0 or dims.y <= 0:
			return ""
		var ratio: float = min(1.0, 64.0 / max(dims.x, dims.y))
		if ratio < 1.0:
			img.resize(max(1, int(dims.x * ratio)), max(1, int(dims.y * ratio)), Image.INTERPOLATE_NEAREST)
		_icon_cache[key] = Marshalls.raw_to_base64(img.save_png_to_buffer())
	var now := OS.get_ticks_msec()
	if _icon_budget > 0 and (not _icon_sent.has(key) or now - int(_icon_sent[key]) >= 5000):
		var message := {"v": PROTOCOL_VERSION, "token": _token, "scene": "icon", "id": key, "png": _icon_cache[key]}
		var bytes := to_json(message).to_utf8()
		if bytes.size() <= 60000:
			_icon_budget -= 1
			if _udp.put_packet(bytes) == OK:
				_icon_sent[key] = now
	return key

# --- defensive helpers ---------------------------------------------------------------
func _autoload(n: String):
	return get_tree().root.get_node_or_null(n)

func _get_or(obj, prop: String, fallback):
	if obj == null:
		return fallback
	if obj is Dictionary:
		return obj.get(prop, fallback)
	if obj is Object and prop in obj:
		return obj.get(prop)
	return fallback

func _call_or(obj, method: String, args: Array, fallback):
	if obj is Object and obj.has_method(method):
		return obj.callv(method, args)
	return fallback
