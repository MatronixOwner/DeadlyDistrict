extends SceneTree
## Отладка: план города в JSON (для картинки).  godot --headless --path . -s tests/plan_dump.gd -- OUT.json [seed]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://plan.json"
	var plan := CityPlan.new()
	plan.generate(int(args[1]) if args.size() > 1 else 1)
	print(plan.describe())
	var d := {"edges": [], "faces": [], "junctions": [], "outer": []}
	for e in plan.edges:
		d["edges"].append({"kind": e.kind, "hw": e.hw, "left": _pts(e.left), "right": _pts(e.right), "centre": _pts(e.centre),
			"trim": [e.trim_a, e.trim_b], "len": e.length})
	for f in plan.faces:
		var lots := []
		for l in f.lots:
			lots.append(_pts(l))
		d["faces"].append({"kind": f.kind, "ring": f.ring, "poly": _pts(f.poly), "lots": lots, "area": f.area})
	for nd in plan.nodes:
		d["junctions"].append(_pts(plan.junction_polygon(nd)))
	if plan.outer != null:
		d["outer"] = _pts(plan.outer.poly)
	var coast := []
	for i in 200:
		var x := -500.0 + i * 5.0
		coast.append([x, plan.coast_y(x)])
	d["coast"] = coast
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	# проверки
	var bad := 0
	for e in plan.edges:
		if e.length - e.trim_a - e.trim_b < 6.0:
			print("короткое ребро ", e.id, " ", e.kind, " len ", e.length, " trims ", e.trim_a, " ", e.trim_b)
			bad += 1
	for fc in plan.faces:
		if fc.lots.is_empty():
			print("квартал без участка: ", fc.id, " ", fc.kind, " площадь ", fc.area)
			bad += 1
	print("bad=", bad)
	quit()


func _pts(p: PackedVector2Array) -> Array:
	var a := []
	for v in p:
		a.append([snappedf(v.x, 0.01), snappedf(v.y, 0.01)])
	return a
