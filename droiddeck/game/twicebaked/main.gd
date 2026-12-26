extends Node
# Loaded by override.cfg next to the game, so no Workshop item is needed.
# Does nothing unless DroidDeck started the game with this companion turned on.

func _ready() -> void:
	var token := OS.get_environment("DROIDDECK_COMPANION_TOKEN")
	var port := int(OS.get_environment("DROIDDECK_COMPANION_PORT"))
	if token.empty() or port < 1024 or port > 65535:
		return
	var link = load("res://twicebaked/link.gd").new()
	link.name = "Link"
	link.setup(token, port)
	add_child(link)
	for part in ["companion", "inventory"]:
		var script = load("res://twicebaked/%s.gd" % part)
		if script == null or not script.can_instance():
			push_warning("TwiceBaked: %s could not load" % part)
			continue
		var node = script.new()
		node.name = part.capitalize()
		node.link = link
		add_child(node)
