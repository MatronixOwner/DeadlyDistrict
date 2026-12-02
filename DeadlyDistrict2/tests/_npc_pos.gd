extends SceneTree
## Печать позиций прохожих и героя для съёмки кадров.

func _init() -> void:
	var world := World.new()
	root.add_child(world)
	world.build(1)
	await process_frame
	for i in world.npcs.size():
		var n: Npc = world.npcs[i]
		print("npc %d %s pos %s ring0 %s" % [i, n.who, n.global_position.snapped(Vector3.ONE * 0.1), n.ring[0].snapped(Vector3.ONE * 0.1)])
	var p: Player = world.player
	print("player pos ", p.global_position.snapped(Vector3.ONE * 0.1))
	print("cars[0] pos ", world.cars[0].global_position.snapped(Vector3.ONE * 0.1))
	quit(0)
