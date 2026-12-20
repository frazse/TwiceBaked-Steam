extends Node

const MOD_DIR := "TwiceBakedSteam-Companion"

func _init() -> void:
	# Leave ordinary desktop launches alone. No Steam API or input overrides.
	if not OS.has_environment("TWICEBAKED_PORT") or not OS.has_environment("TWICEBAKED_TOKEN"):
		return
	var companion = load("res://mods-unpacked/%s/companion.gd" % MOD_DIR).new()
	companion.name = "TwiceBakedSteamTelemetry"
	add_child(companion)
