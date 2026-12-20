extends Node

const MOD_DIR := "TwiceBakedSteam-Companion"

func _init() -> void:
	# Leave ordinary desktop launches alone. No Steam API or input overrides.
	if not OS.has_environment("TWICEBAKED_PORT") or not OS.has_environment("TWICEBAKED_TOKEN"):
		return
	var companion = load("res://mods-unpacked/%s/companion.gd" % MOD_DIR).new()
	companion.name = "TwiceBakedSteamTelemetry"
	add_child(companion)
	call_deferred("_start_inventory")

func _start_inventory() -> void:
	var script = load("res://mods-unpacked/%s/inventory.gd" % MOD_DIR)
	if script == null or not script.can_instance():
		push_warning("TwiceBaked Steam: inventory module unavailable; core HUD remains active")
		return
	var inventory = script.new()
	inventory.name = "TwiceBakedSteamInventory"
	add_child(inventory)
