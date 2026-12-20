extends RefCounted
## The room things take up, so that nothing is set down inside something else:
## crates, sacks, furniture, benches, carts, pots, barrels, anvils, traps,
## fires and the like. Each is the outline of its collision shape seen from
## above, with how high it reaches, so things on different floors (or a cart's
## load and what stands under it) don't get in each other's way.

const GROUPS := ["stashes", "furniture", "workbenches", "handcarts", "vessels", "soup_pots", "anvils", "meteorites", "traps",
		"composters", "fires", "furnaces", "clamps", "bedrolls", "logs", "stacks"]
const TIGHT := 0.03      # things may stand this close to touching (or just touch)
const SIDES := 10        # round things are outlined with this many


static func counts(n: Node) -> bool:
	## Whether this is something that takes up room.
	return n != null and GROUPS.any(func(g): return n.is_in_group(g))


static func of(n: Node3D, at: Transform3D) -> Dictionary:
	## The room n takes standing at `at`: {"poly", "lo", "hi"}, or {}.
	var pts: Array = []
	if n.is_in_group("stashes"):
		# Its shape is a loose ball round it, for looking at: go by the model.
		for p in _box_points(n._mesh.mesh.get_aabb()):
			pts.append(at * (p as Vector3))
	else:
		for cs in n.get_children():
			if cs is CollisionShape3D and cs.shape:
				for p in _shape_points(cs.shape):
					pts.append(at * (cs.transform * (p as Vector3)))
	if pts.is_empty():
		for cs in n.find_children("*", "CollisionShape3D", true, false):
			if cs.shape and cs.is_inside_tree():
				var local: Transform3D = n.global_transform.affine_inverse() * cs.global_transform
				for p in _shape_points(cs.shape):
					pts.append(at * (local * (p as Vector3)))
	return _outline(pts)


static func box(size: Vector3, at: Vector3, yaw := 0.0) -> Dictionary:
	## The room a box this big takes, its underside on `at`.
	var t := Transform3D(Basis(Vector3.UP, yaw), at)
	return _outline(_box_points(AABB(Vector3(-size.x * 0.5, 0, -size.z * 0.5), size)).map(func(p): return t * p))


static func _box_points(b: AABB) -> Array:
	return range(8).map(func(i): return b.get_endpoint(i))


static func _shape_points(s: Shape3D) -> Array:
	if s is BoxShape3D:
		return _box_points(AABB(-s.size * 0.5, s.size))
	var r := 0.0
	var half := 0.0
	if s is CylinderShape3D:
		r = s.radius
		half = s.height * 0.5
	elif s is SphereShape3D:
		r = s.radius
		half = r
	else:
		return []
	var out := []
	for i in SIDES:
		var a := TAU * i / SIDES
		for y in [-half, half]:
			out.append(Vector3(cos(a) * r, y, sin(a) * r))
	return out


static func _outline(pts: Array) -> Dictionary:
	if pts.is_empty():
		return {}
	var flat := PackedVector2Array()
	var lo := INF
	var hi := -INF
	for p in pts:
		flat.append(Vector2(p.x, p.z))
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	var hull := Geometry2D.convex_hull(flat)
	if hull.size() > 1:
		hull.remove_at(hull.size() - 1)  # it ends where it began
	return {"poly": hull, "lo": lo, "hi": hi}


static func overlap(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty() or minf(a.hi, b.hi) - maxf(a.lo, b.lo) < 0.05:
		return false
	for small in Geometry2D.offset_polygon(a.poly, -TIGHT):
		if not Geometry2D.intersect_polygons(small, b.poly).is_empty():
			return true
	return false


static func in_the_way(tree: SceneTree, room: Dictionary, skip: Array = [], but: Array = []) -> Node3D:
	## Something already standing in this room, or null. Leaves out the things
	## in `skip` and the groups in `but`.
	if room.is_empty():
		return null
	var mid := Vector2.ZERO
	for p in room.poly:
		mid += p / room.poly.size()
	for g in GROUPS:
		if g in but:
			continue
		for n in tree.get_nodes_in_group(g):
			if n in skip or not n is Node3D or n.is_queued_for_deletion() or n.get("hauled_by") != null or not n.visible:
				continue
			if Vector2(n.global_position.x, n.global_position.z).distance_to(mid) > 6.0:
				continue
			if overlap(room, of(n, n.global_transform)):
				return n
	return null


static func blocker(c: Node3D, at: Vector3) -> Node3D:
	## What is in the way of setting c down at `at` (on the floor there), or
	## null. A pot or vessel by a fire goes onto the fire; logs go on logs.
	if not counts(c) or c.has_method("fire_near") and c.fire_near(at) != null:
		return null
	var skip: Array = [c]
	if c.get("cargo") is Array:
		skip.append_array(c.cargo)  # what a cart carries goes where it goes
	return in_the_way(c.get_tree(), of(c, Transform3D(Basis(Vector3.UP, c.rotation.y), at)), skip, ["logs", "stacks"] if c.is_in_group("logs") else [])


static func clear_spot(world: Node, c: Node3D, at: Vector3, reach := 4.0) -> Vector3:
	## The nearest place to `at` with room for c, on the same floor and no
	## wetter; `at` itself if there is none.
	if blocker(c, at) == null or not world.has_method("floor_height"):
		return at
	var dry: bool = not world.has_method("water_level") or at.y >= world.water_level()
	var r := 0.25
	while r <= reach:
		for i in 16:
			var a := TAU * i / 16.0
			var q := at + Vector3(cos(a) * r, 0.5, sin(a) * r)
			q.y = world.floor_height(q)
			if absf(q.y - at.y) < 0.4 and (not dry or not world.has_method("water_level") or q.y >= world.water_level()) and blocker(c, q) == null:
				return q
		r += 0.25
	return at


static func make_room(world: Node, c: Node3D) -> void:
	## Shifts something just made (or dropped) clear of what stands there.
	if c == null or c.is_in_group("logs") or not counts(c):
		return
	var at := c.global_position
	var to := clear_spot(world, c, at)
	if to != at:
		c.global_position = Vector3(to.x, to.y, to.z)


static func name_of(n: Node3D) -> String:
	if n.has_method("haul_name"):
		return n.haul_name()
	for g in {"fires": "campfire", "composters": "compost basket", "furnaces": "furnace", "clamps": "charcoal clamp", "bedrolls": "bedroll", "stacks": "pile"}:
		if n.is_in_group(g):
			return {"fires": "campfire", "composters": "compost basket", "furnaces": "furnace", "clamps": "charcoal clamp", "bedrolls": "bedroll", "stacks": "pile"}[g]
	return "thing there"


static func say(n: Node3D) -> void:
	Game.notify("No room there: the %s is in the way." % name_of(n))
