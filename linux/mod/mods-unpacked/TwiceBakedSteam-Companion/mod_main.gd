extends Node

const MOD_DIR := "TwiceBakedSteam-Companion"

func _init() -> void:
	# Leave ordinary desktop launches alone. No Steam API or input overrides.
	if not OS.has_environment("TWICEBAKED_PORT") or not OS.has_environment("TWICEBAKED_TOKEN"):
		return
	var companion = load("res://mods-unpacked/%s/companion.gd" % MOD_DIR).new()
	companion.name = "TwiceBakedSteamTelemetry"
	add_child(companion)

	# Load the optional inventory node dynamically so a failure cannot block the HUD.
	if OS.get_environment("TWICEBAKED_ITEMS") != "0":
		var inventory_script = load("res://mods-unpacked/%s/inventory.gd" % MOD_DIR)
		if inventory_script != null and inventory_script.can_instance():
			var inventory = inventory_script.new()
			inventory.name = "TwiceBakedSteamInventory"
			add_child(inventory)
		else:
			push_warning("TwiceBaked Items: collector could not load; HUD remains active")
