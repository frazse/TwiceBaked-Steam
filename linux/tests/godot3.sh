#!/usr/bin/env bash
# Parse and exercise the real mod script in Godot 3, with a stub for its only
# game-specific global class. No Brotato game files are required.
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cat > "$stage/project.godot" <<'PROJECT'
config_version=4
[application]
config/name="TwiceBaked telemetry test"
PROJECT
cat > "$stage/unit_stub.gd" <<'UNIT'
extends Node
const MIN_ENEMY_SPEED = -100
UNIT
# Unit is supplied by the actual game; only inject this dependency in the test copy.
sed '1a const Unit = preload("res://unit_stub.gd")' \
    "$here/mod/mods-unpacked/TwiceBakedSteam-Companion/companion.gd" > "$stage/companion.gd"
cp "$here/mod/mods-unpacked/TwiceBakedSteam-Companion/inventory.gd" "$stage/inventory.gd"
cat > "$stage/test.gd" <<'TEST'
extends SceneTree

class RunDataMock:
	extends Reference
	func get_player_weapons_ref(_p):
		return [{"my_id": "weapon", "name": "Weapon", "tier": 1}]

	func get_player_items_ref(_p):
		return [{"my_id":"a", "name":"A", "tier":0}, {"my_id":"a", "name":"A", "tier":0}, {"my_id":"b", "name":"B", "tier":2}]

func _init():
	call_deferred("_test")

func _test():
	var script = load("res://companion.gd")
	if script == null or not script.can_instance():
		push_error("Companion did not parse")
		quit(1)
		return
	var mod = script.new()
	get_root().add_child(mod)
	var state = {"hp": 10}
	var run_data = RunDataMock.new()
	mod._add_weapons(state, run_data, 0)
	if state.get("hp") != 10 or state.get("weapon_count") != 1:
		push_error("Missing HUD or weapon data")
		quit(1)
		return
	if state["weapons"].size() != 1 or state["weapons"][0]["tier"] != 1:
		push_error("Wrong weapon tier")
		quit(1)
		return
	var item_script = load("res://inventory.gd")
	if item_script == null or not item_script.can_instance():
		push_error("Inventory collector failed to parse")
		quit(1)
		return
	var collector = item_script.new()
	get_root().add_child(collector)
	var owned = collector._find_items(run_data, {}, 0)
	if owned == null or owned.size() != 3:
		push_error("Inventory accessor failed")
		quit(1)
		return
	var grouped = collector._group_items(owned)
	if grouped["rows"].size() != 2 or grouped["rows"][0]["count"] != 2:
		push_error("Inventory grouping failed")
		quit(1)
		return
	collector.queue_free()
	mod.queue_free()
	print("TwiceBaked Godot 3 smoke test passed")
	quit(0)
TEST
# Time out even if a parser/runtime failure prevents the SceneTree quitting.
timeout 30s godot3-server --path "$stage" --script res://test.gd 2>&1 | tee "$stage/test.log"
grep -q 'TwiceBaked Godot 3 smoke test passed' "$stage/test.log"
! grep -q 'SCRIPT ERROR:' "$stage/test.log"
