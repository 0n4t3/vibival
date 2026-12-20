extends "res://src/world/site.gd"
## The end-game houses (construction.md), in Game.houses beside the softwood
## house and answering the same questions (floor_top, shelters, room_spot...):
## - "outpost": a tiny hut on stone footings, one step up, for islands and
##   long trips.
## - "hardwood_house": 8 x 6 m on six Lepidodendron stilts, with a veranda,
##   stairs, and a dividing wall.
## - "dock_house": 5 x 5 m on tall piles out in up to 2.5 m of water, reached
##   by a walkway built out from the shore in 4 m sections, each safe to stand
##   on once finished. A raft can tie up at its mooring.
## Parts cut from boards need a saw in your bag, nailed ones a hammer (stones,
## clay, pounded logs and lashings need neither). Local space: y = 0 is the
## floor, the doorway and veranda face +Z, toward where you stood to mark it.

const Campfire := preload("res://src/world/campfire.gd")

const T := 0.09
const DOOR := Vector2(0.5, 2.0)
const HARD := "hardwood_board"
const SECTION := 4.0
const WALK_W := 0.75     # half the walkway's width
const CFG := {
	"outpost": {"name": "outpost", "hw": 1.3, "back": -1.3, "front": 1.3, "edge": 1.3, "h": 0.45, "wall": 2.1, "ridge": 3.0,
		"eave": Vector2(1.6, 2.0), "roof_z": Vector2(-1.6, 1.6), "hearth": Vector3(0.4, 0, -0.6), "spacing": 7.0, "ramp": 1.3},
	"hardwood_house": {"name": "hardwood house", "hw": 4.0, "back": -3.0, "front": 3.0, "edge": 5.0, "h": 1.6, "wall": 2.8, "ridge": 4.7,
		"eave": Vector2(4.45, 2.6), "roof_z": Vector2(-3.4, 5.3), "hearth": Vector3(-2.9, 0, -2.1), "spacing": 15.0, "ramp": 4.0},
	"dock_house": {"name": "dock house", "hw": 2.5, "back": -2.5, "front": 2.5, "edge": 4.2, "h": 2.5, "wall": 2.5, "ridge": 4.0,
		"eave": Vector2(2.9, 2.35), "roof_z": Vector2(-2.85, 4.5), "hearth": Vector3(1.6, 0, -1.6), "spacing": 13.0, "ramp": 0.0},
}
# Each house has its own look: a trapper's hut, a timber-framed hall in dark
# boards and pale beams, and a tarred, sea-grey boathouse.
const PALETTE := {
	"outpost": {"wood": Color(0.58, 0.47, 0.32), "dark": Color(0.36, 0.27, 0.18), "trim": Color(0.30, 0.22, 0.15), "roof": Color(0.40, 0.33, 0.21)},
	"hardwood_house": {"wood": Color(0.44, 0.27, 0.16), "dark": Color(0.31, 0.20, 0.13), "trim": Color(0.80, 0.68, 0.47), "roof": Color(0.27, 0.25, 0.23)},
	"dock_house": {"wood": Color(0.50, 0.51, 0.46), "dark": Color(0.25, 0.23, 0.21), "trim": Color(0.36, 0.33, 0.29), "roof": Color(0.21, 0.23, 0.25)},
}
const WINDOWS := {
	"outpost": {"left": [0.0], "right": [0.0]},
	"hardwood_house": {"back": [-2.6, 2.6], "left": [-1.3, 1.3], "right": [-1.3, 1.3], "front": [-2.5, 2.5]},
	"dock_house": {"back": [0.0], "left": [0.0], "right": [0.0], "front": [-1.6]},
}
const WIN := Vector3(0.72, 0.86, 1.42)   # a window's width, height and the height of its middle
const STAIR_Z := 3.3     # dock house: where the water stairs leave the deck's side
const STAIR_W := 0.5     # and half their width
const STAIR_RUN := 3.0   # how far out they reach, down to a raft's deck at the berth
const MOORING := Vector2(0.45, -1.2)  # the mooring post, from the foot of the stairs (x, z): in the water just off the raft's side
const RAFT_DECK := 0.34  # a raft's deck over the water (raft.gd RIDE + TOP)
const IRON := Color(0.20, 0.20, 0.21)
const STONE := Color(0.50, 0.49, 0.46)
const CLAY := Color(0.56, 0.42, 0.30)

var type := "outpost"
var walk_len := 8.0      # dock house: metres of walkway from the deck to the shore
var fire: Node3D = null
var _fire_save := {}
var _parts: Array = []
var _stairs_at := Transform3D()
var _stairs := Vector2.ZERO


func setup(t: String, w: Node, walk := 8.0) -> Node3D:
	type = t
	world = w
	walk_len = walk
	_parts = []
	return self


func cfg() -> Dictionary:
	return CFG[type]


func site_name() -> String:
	return cfg().name


func parts() -> Array:
	if _parts.is_empty():
		_parts = _make_parts()
	return _parts


static func _p(id: String, verb: String, input: Dictionary, steps: int, how := "") -> Dictionary:
	return {"id": id, "verb": verb, "in": input, "steps": steps,
		"how": how if how != "" else "Click the glowing marks to saw, fit and nail each piece."}


static func _log_p(id: String, verb: String, input: Dictionary, steps: int, how: String, kind: String, pound: bool) -> Dictionary:
	## A part built around a log carried here; `pound` needs a river stone too.
	var part_def := _p(id, verb, input, steps, how)
	part_def["log"] = true
	part_def["log_kind"] = kind
	if pound:
		part_def["tools"] = {"stone": 1}
	return part_def


func stairs() -> Vector2:
	## The land stairs (the outpost's ramp): how far out they run from the
	## veranda's edge and how far down they go, to wherever the ground is at
	## their foot, keeping the slope the house was drawn with.
	if _stairs_at == global_transform and _stairs != Vector2.ZERO:
		return _stairs
	var c := cfg()
	var slope: float = float(c.ramp) / maxf(float(c.h), 0.1)
	var drop: float = c.h
	if world:
		var run: float = c.ramp
		for i in 8:
			drop = clampf(-_ground_local(Vector3(0, 0, c.edge + run)), 0.15, 8.0)
			run = _stair_run(drop, slope)
	_stairs_at = global_transform
	_stairs = Vector2(_stair_run(drop, slope), drop)
	return _stairs


func _stair_run(drop: float, slope: float) -> float:
	## As gentle as the house was drawn, but no longer than twice that: lower
	## ground gets steeper stairs, never steeper than 45 degrees.
	var c := cfg()
	return maxf(minf(drop * slope, float(c.ramp) * 2.0), drop)


func sections() -> int:
	return maxi(ceili(walk_len / SECTION), 1)


func _make_parts() -> Array:
	var out := []
	match type:
		"outpost":
			out.append(_p("footings", "Lay the stone footings", {"stone": 8}, 8, "Click to bed each river stone into the ground."))
			out.append(_p("floor", "Lay the platform", {"board": 5, "any_nail": 4}, 6))
			out.append(_p("walls", "Put up the walls and doorway", {"board": 6, "any_nail": 6}, 8))
			out.append(_p("roof", "Roof the outpost", {"board": 5, "any_nail": 4}, 6))
			out.append(_p("fireplace", "Build the small hearth", {"stone": 4, "clay": 3}, 6, "Click to set each stone and daub it with wet clay."))
		"hardwood_house":
			for i in 6:
				out.append(_log_p("stilt_%d" % i, "Raise stilt %d of 6" % (i + 1), {}, 6,
						"Click to stand the log up and pound it in with a river stone.", "lepidodendron", true))
			out.append(_p("floor", "Lay the floor", {HARD: 24, "any_nail": 12}, 18))
			out.append(_p("porch", "Lay the veranda", {HARD: 12, "any_nail": 6}, 10))
			out.append(_p("stairs", "Build the stairs", {HARD: 8, "any_nail": 6}, 10))
			out.append(_p("wall_back", "Put up the back wall", {HARD: 10, "any_nail": 5}, 8))
			out.append(_p("wall_left", "Put up the left wall", {HARD: 8, "any_nail": 4}, 7))
			out.append(_p("wall_right", "Put up the right wall", {HARD: 8, "any_nail": 4}, 7))
			out.append(_p("wall_front", "Put up the front wall", {HARD: 10, "any_nail": 5}, 8))
			out.append(_p("wall_div", "Put up the dividing wall", {HARD: 6, "any_nail": 3}, 5))
			out.append(_p("fireplace", "Build the large fireplace", {"stone": 16, "clay": 12}, 20, "Click to set each stone and daub it with wet clay."))
			out.append(_p("ceiling", "Lay the ceiling", {HARD: 20, "any_nail": 10}, 16))
			out.append(_p("roof_left", "Roof the left side", {HARD: 14, "any_nail": 7}, 12))
			out.append(_p("roof_right", "Roof the right side", {HARD: 14, "any_nail": 7}, 12))
		"dock_house":
			for i in sections():
				out.append(_log_p("walk_%d_a" % i, "Set the piles of walkway section %d of %d" % [i + 1, sections()], {}, 2,
						"Click to drive the Calamites log in as a pile.", "calamites", false))
				out.append(_log_p("walk_%d_b" % i, "Deck walkway section %d of %d" % [i + 1, sections()], {"board": 4, "any_nail": 4}, 4,
						"Click the glowing marks to saw, fit and nail each piece.", "calamites", false))
			for i in 6:
				for j in 3:
					out.append(_log_p("pile_%d_%d" % [i, j], "Raise tall pile %d of 6 (log %d of 3)" % [i + 1, j + 1], {} if j == 0 else {"any_nail": 2}, 2,
							"Click to drive the log down and scarf the next one on.", "calamites", j == 0))
			out.append(_p("floor", "Lay the floor", {"board": 14, "any_nail": 7}, 12))
			out.append(_p("porch", "Lay the deck", {"board": 10, "any_nail": 5}, 9))
			out.append(_p("stairs", "Build the water stairs", {"board": 4, "any_nail": 4}, 6))
			for side in ["back", "left", "right", "front"]:
				out.append(_p("wall_" + side, "Put up the %s wall" % side, {"board": 6, "any_nail": 3}, 5))
			out.append(_p("fireplace", "Build the fireplace", {"stone": 10, "clay": 8}, 16, "Click to set each stone and daub it with wet clay."))
			out.append(_p("ceiling", "Lay the ceiling", {"board": 12, "any_nail": 6}, 12))
			out.append(_p("roof_left", "Roof the left side", {"board": 8, "any_nail": 4}, 10))
			out.append(_p("roof_right", "Roof the right side", {"board": 8, "any_nail": 4}, 10))
			out.append(_p("mooring", "Set the mooring", {"branch": 1, "cordage": 2}, 3, "Click to set the post and tie on a line."))
	return out


func _ready() -> void:
	super()
	if preview:
		return
	add_to_group("houses")
	Game.houses.append(self)
	if built.has("fireplace"):
		_make_fire()


func _exit_tree() -> void:
	Game.houses.erase(self)


func _make_fire() -> void:
	if fire:
		return
	fire = Campfire.new()
	fire.hearth = true
	fire.fuel = 0.0
	fire.position = cfg().hearth + Vector3(0, 0.08, 0)   # up on the hearthstones
	add_child(fire)
	if not _fire_save.is_empty():
		fire.from_dict(_fire_save)
		_fire_save = {}


func _on_part(id: String) -> void:
	if id == "fireplace":
		_make_fire()


func _on_complete(tell := true) -> void:
	Game.crafted.emit(type + "_built")
	if tell:
		Game.notify("The %s is finished: shelter from the rain, and a place to sleep." % site_name())


func hearth_point() -> Vector3:
	return to_global(cfg().hearth)


# --- Building --------------------------------------------------------------------------

func log_word() -> String:
	var p := next_part()
	return "%s log" % ("Lepidodendron" if p.get("log_kind", "") == "lepidodendron" else "Calamites")


func takes_log(lg: Node) -> bool:
	var p := next_part()
	if not p.get("log", false) or not lg.item_id in ["log", "log_stripped"]:
		return false
	return lg.kind == p.get("log_kind", "calamites")


func missing_for(r: Dictionary, log_id: String, player: Node3D) -> Array:
	var missing: Array = super(r, log_id, player)
	if r.get("log", false) and log_id == "" and not missing.is_empty():
		missing[0] = "a %s, brought here" % log_word()
	for tag in tools_for(part(r.house)):
		if not Game.inventory.has_tag(tag):
			missing.append("a %s in your bag" % tag)
	return missing


static func tools_for(p: Dictionary) -> Array:
	## A saw for the parts cut from boards, a hammer for the nailed ones:
	## stones, clay, logs pounded in and lashings need neither.
	var out := []
	var input: Dictionary = p.get("in", {})
	if input.has("board") or input.has(HARD):
		out.append("saw")
	if input.has("any_nail"):
		out.append("hammer")
	return out


func log_kind_for(_item: String) -> String:
	return "lepidodendron" if type == "hardwood_house" else "calamites"


func _post_of(id: String) -> Vector3:
	## The post a stilt or a tall pile stands at (local).
	return _posts()[int(id.get_slice("_", 1))]


func _pounded(id: String) -> bool:
	## A log stood up and then pounded in with a river stone, step by step.
	return id.begins_with("stilt_") or (id.begins_with("pile_") and id.ends_with("_0"))


func _lift(id: String, k: int) -> float:
	## How far a pounded log still sticks up past where it ends, k steps in.
	if not _pounded(id):
		return 0.0
	var steps: int = part(id).get("steps", 2)
	if k <= 0 or k >= steps:
		return 0.0
	return 0.75 * float(steps - k) / maxf(steps - 1, 1)


func face_point(p: Dictionary) -> Vector3:
	## What you look at while building a part: the post for a log, otherwise
	## the middle of the whole part.
	if p.id.begins_with("stilt_") or p.id.begins_with("pile_"):
		var at := _post_of(p.id)
		return to_global(at + Vector3(0, maxf(_ground_local(at), _water() - global_position.y) + 0.6, 0))
	var all := _pieces(p.id, 0)
	if all.is_empty():
		return to_global(Vector3.ZERO)
	var sum := Vector3.ZERO
	for q in all:
		sum += _centre(q)
	return to_global(sum / all.size())


func marker(id: String, k: int) -> Vector3:
	if _pounded(id):
		var at := _post_of(id)
		if k == 0:
			return to_global(at + Vector3(0, maxf(_ground_local(at), _water() - global_position.y) + 1.1, 0))
		return to_global(at + Vector3(0, _pile_top(id) + _lift(id, k) + 0.08, 0))
	for q in _pieces(id, k):
		if q.s == k:
			return to_global(q.get("m", _centre(q)))
	return face_point(part(id))


func _pile_top(id: String) -> float:
	## The local height a stilt or a tall pile's log ends at, once in.
	if id.begins_with("pile_"):
		var at := _post_of(id)
		var j := int(id.get_slice("_", 2))
		return lerpf(_ground_local(at) - 0.3, -0.06, (j + 1) / 3.0)
	return -0.06


func _from(id: String) -> String:
	## Where a part is built from: "ground" (beside it, or on the finished
	## walkway out to a dock house), "floor" (up in the house) or "water"
	## (a pile, standing in the water by it).
	if id.begins_with("pile_"):
		return "water"
	if id.begins_with("stilt_") or id.begins_with("walk_") or id in ["footings", "floor", "porch", "roof", "roof_left", "roof_right"]:
		return "ground"
	return "floor"


func _stand_local(id: String) -> Vector3:
	## Where you stand to build a part (local; y is worked out from it).
	var c := cfg()
	var mid: float = (c.back + c.front) * 0.5
	if id.begins_with("stilt_") or id.begins_with("pile_"):
		var at := _post_of(id)
		var out := Vector3(signf(at.x), 0, 0) * 1.1
		if absf(at.z - mid) > 1.0:
			out.z = signf(at.z - mid) * 0.7
		return at + out
	if id.begins_with("walk_"):
		# On the shore side of the section: the finished one before it, or the bank.
		var seg: float = walk_len / sections()
		var i := int(id.get_slice("_", 1))
		var z1: float = _walk_z().y - seg * i
		return Vector3(1.2 if id.ends_with("_a") else 0.0, 0, z1 + 0.6)
	var walk := type == "dock_house"
	match id:
		"footings":
			return Vector3(0, 0, c.edge + 1.6)
		"floor":
			return Vector3(0, 0, c.edge + 1.0) if walk else Vector3(-c.hw - 1.4, 0, mid)
		"porch":
			return Vector3(0, 0, c.edge + 1.0) if walk else Vector3(c.hw * 0.5, 0, c.edge + 1.8)
		"roof", "roof_left", "roof_right":
			if walk:
				return Vector3(0, 0, c.edge + 3.0)
			var side := 1.0 if id == "roof_right" else -1.0
			return Vector3(side * (c.eave.x + 2.6), 0, mid)
		"stairs":
			return Vector3(0, 0, c.front + 0.6) if walk else Vector3(0, 0, c.edge - 0.5)
		"wall_back":
			return Vector3(0, 0, c.front - 0.8)
		"wall_left":
			return Vector3(c.hw * 0.4, 0, mid)
		"wall_right":
			return Vector3(-c.hw * 0.4, 0, mid)
		"wall_front", "walls":
			return Vector3(0, 0, mid - 0.3) if id == "wall_front" else Vector3(0, 0, mid)
		"wall_div":
			return Vector3(-0.6, 0, mid)
		"fireplace":
			return c.hearth * 0.35 + Vector3(0, 0, 0.5)
		"ceiling":
			return Vector3(0, 0, mid + 0.5)
		"mooring":
			# Down at the foot of the water stairs, by the post.
			var x: float = c.hw + STAIR_RUN - 0.4
			return Vector3(x, _stair_y(x), STAIR_Z)
	return Vector3.INF


func stand_point(p: Dictionary, player: Node3D) -> Vector3:
	## Like the softwood house: parts built from the ground put you on the
	## ground by them, unless you're up in the house, where you stay; parts
	## built from up in the house put you in place only once you're up there.
	var local := _stand_local(p.id)
	if not local.is_finite():
		return Vector3.INF
	var up: bool = player != null and (on_floor(player.global_position) or p.id == "mooring" and floor_top(player.global_position) > -INF)
	var g := to_global(local)
	match _from(p.id):
		"floor":
			if not up:
				return Vector3.INF
			g.y = global_position.y + local.y
			return g
		"ground":
			if up:
				return Vector3.INF
			# Out on a dock house's walkway, stand on it.
			var on_walk := floor_top(Vector3(g.x, global_position.y + _walk_top(local.z), g.z))
			if type == "dock_house" and on_walk > -INF:
				g.y = on_walk
			else:
				g.y = maxf(_ground(g), _water() - 1.3)
			return g
		"water":
			g.y = maxf(_ground(g), _water() - 1.3)
			return g
	return Vector3.INF


func eye_height(id: String, player: Node3D) -> float:
	## Laying the floor and the deck from the ground below you look down on
	## them, as if stood up on the frame (as at the softwood house).
	if id in ["floor", "porch"] and player and player.global_position.y < global_position.y - 0.5:
		return clampf(global_position.y - player.global_position.y + 0.8, 1.62, 3.2)
	return 1.62


func step_how(id: String, k: int) -> String:
	## What step k of a part does.
	var p := part(id)
	var steps: int = p.get("steps", 1)
	var last := k >= steps - 1
	var log_name := "Lepidodendron log" if p.get("log_kind", "") == "lepidodendron" else "log"
	if id.begins_with("stilt_"):
		return "Stand the %s up in its hole." % log_name if k == 0 else "Pound it in with the river stone (%d of %d)." % [k, steps - 1]
	if id.begins_with("pile_"):
		if id.ends_with("_0"):
			return "Stand the log up in the water." if k == 0 else "Pound it into the bottom with the river stone."
		return "Scarf the next log onto the top of the pile." if k == 0 else "Nail the scarf joint."
	if id.begins_with("walk_"):
		if id.ends_with("_a"):
			return "Drive in the %s pile." % ("left" if k == 0 else "right")
		return "Saw a board and nail it across (%d of 4)." % (k + 1) if k < 3 else "Nail on the last board and the cross beam under it."
	if id.begins_with("wall_"):
		var frame := "frame the doorway and the door" if id == "wall_front" else ""
		var wins: Array = WINDOWS[type].get(id.trim_prefix("wall_"), [])
		if not wins.is_empty():
			frame += (" and " if frame != "" else "frame ") + ("the window" if wins.size() == 1 else "the windows")
		if id == "wall_front":
			return "Saw a board and nail it up beside the doorway (%d of %d)." % [k + 1, steps - 1] if not last \
					else "Fit the lintel over the doorway, then %s." % frame
		if id == "wall_div":
			if k < steps - 2:
				return "Saw a board and nail it up (%d of %d)." % [k + 1, steps - 2]
			return "Fit the lintel over the doorway." if k == steps - 2 else "Nail up the end post."
		if last:
			return "Nail up the last board, then trim the corners" + (" and %s." % frame.trim_prefix("frame ") if frame != "" else ".")
		return "Saw a board to length and nail it up (%d of %d)." % [k + 1, steps - 1]
	match id:
		"footings":
			return "Bed a river stone into the ground (%d of %d)." % [k + 1, steps]
		"floor":
			if last:
				return "Nail the rim round the floor" + (" and the ramp up to it." if type == "outpost" else " and brace the stilts.")
			return "Saw a floor board and nail it down (%d of %d)." % [k + 1, steps - 1]
		"porch":
			return "Saw a deck board and nail it down (%d of %d)." % [k + 1, steps - 1] if not last else "Put up the railing round it."
		"stairs":
			return "Saw a tread and nail it on (%d of %d)." % [k + 1, steps] if not last else "Nail on the last tread and the handrails."
		"walls":
			var n := steps / 4
			var wall: String = ["back", "left", "right"][mini(k / maxi(n, 1), 2)] if k < n * 3 else "front"
			if wall == "front":
				return "Saw a board and nail it up beside the doorway." if not last else "Fit the lintel, then trim the walls and frame the door and windows."
			return "Saw a board and nail it up the %s wall." % wall
		"fireplace":
			var split := _fire_split(steps)
			if k < split.x:
				return "Lay a hearthstone (%d of %d)." % [k + 1, split.x]
			if k < split.x + split.y:
				return "Build up a course of the firebox's sides (%d of %d)." % [k - split.x + 1, split.y]
			return ["Set the fireback and the lintel stone.", "Daub the clay smoke hood and chimney up through the roof.", "Cap the chimney with a stone slab."][mini(k - split.x - split.y, 2)]
		"ceiling":
			return "Saw a ceiling board and nail it up (%d of %d)." % [k + 1, steps]
		"roof_left", "roof_right":
			return "Nail on a course of shingles (%d of %d)." % [k + 1, steps] if not last \
					else "Nail on the top course, the barge boards and the ridge cap."
		"roof":
			var half := steps / 2
			if k < half:
				return "Nail shingles on the left side (%d of %d)." % [k + 1, half]
			return "Nail shingles on the right side (%d of %d)." % [k - half + 1, steps - half] if not last \
					else "Nail on the top course and the ridge cap."
		"mooring":
			return ["Set the mooring post.", "Lash the post fast.", "Tie on the mooring line."][mini(k, 2)]
	return p.get("how", "")


func step_sound(id: String, k: int) -> Array:
	## [sound, volume] for step k of a part.
	if _pounded(id):
		return ["step", -4.0] if k == 0 else ["hit", -2.0]
	if id.begins_with("pile_") or id.begins_with("walk_") and id.ends_with("_a"):
		return ["thud", -4.0] if k == 0 else ["hit", -4.0]
	match id:
		"footings":
			return ["thud", -6.0]
		"fireplace":
			var ring: int = part(id).steps - 3
			return ["thud", -8.0] if k < ring or k == ring + 2 else ["step", -4.0]
		"mooring":
			return ["thud", -6.0] if k == 0 else ["rustle", -6.0]
	return ["hit", -6.0]


# --- Where things are ---------------------------------------------------------------------

func _walk_z() -> Vector2:
	## The walkway's z range: from the deck's edge out to the shore.
	return Vector2(cfg().edge, cfg().edge + walk_len)


func _shore_y() -> float:
	var at := to_global(Vector3(0, 0, _walk_z().y))
	return _ground(at) - global_position.y


func _walk_top(z: float) -> float:
	var w := _walk_z()
	return lerpf(0.0, _shore_y(), clampf((z - w.x) / maxf(w.y - w.x, 0.1), 0.0, 1.0))


func _section_of(z: float) -> int:
	## Walkway sections count from the shore.
	return clampi(int((_walk_z().y - z) / (walk_len / sections())), 0, sections() - 1)


func _section_done(i: int) -> bool:
	return built.has("walk_%d_b" % i)


func floor_top(p: Vector3) -> float:
	if preview:
		return -INF
	var c := cfg()
	var l := to_local(p)
	if type == "dock_house" and absf(l.x) <= WALK_W + 0.02 and l.z > c.edge and l.z <= _walk_z().y + 0.05:
		if _section_done(_section_of(l.z)):
			var t: float = _walk_top(l.z)
			if l.y > t - 0.9 and l.y < t + 2.6:
				return global_position.y + t
		return -INF
	if type == "dock_house" and built.has("stairs") and absf(l.z - STAIR_Z) <= STAIR_W and l.x > c.hw and l.x <= c.hw + STAIR_RUN:
		var t: float = _stair_y(l.x)
		if l.y > t - 0.7 and l.y < t + 2.0:
			return global_position.y + t
	var st := stairs() if float(c.ramp) > 0.0 else Vector2.ZERO
	if float(c.ramp) > 0.0 and built.has("stairs" if type != "outpost" else "floor") and absf(l.x) <= 0.8 and l.z > c.edge and l.z <= c.edge + st.x:
		var t: float = -st.y * (l.z - c.edge) / st.x
		if l.y > t - 0.7 and l.y < t + 2.0:
			return global_position.y + t
	if absf(l.x) > c.hw + 0.02 or l.y < -0.8 or l.y > c.wall + 1.0:
		return -INF
	if l.z >= c.back - 0.02 and l.z <= c.front and built.has("floor"):
		return global_position.y
	if l.z > c.front and l.z <= c.edge + 0.02 and built.has("porch"):
		return global_position.y
	return -INF


func on_floor(p: Vector3) -> bool:
	return floor_top(p) > -INF and absf(p.y - global_position.y) < 0.5


func shelters(p: Vector3) -> bool:
	if preview or not complete():
		return false
	var c := cfg()
	var l := to_local(p)
	return absf(l.x) <= c.hw + 0.1 and l.z >= c.back - 0.1 and l.z <= c.edge + 0.1 and l.y > -0.5 and l.y < c.ridge


const SAFE_RING := 4.0   # a finished house keeps animals off this far round it

func guards(p: Vector3) -> bool:
	## The safe ground round a finished house (Game.safe): SAFE_RING past its
	## footprint and its stairs, from the ground up to its roof. A dock house
	## also guards each walkway section as it is finished, its water stairs
	## and the water round it.
	if preview:
		return false
	var c := cfg()
	var l := to_local(p)
	if type == "dock_house" and absf(l.x) <= WALK_W + 1.5 and l.z > c.edge and l.z <= _walk_z().y:
		return _section_done(_section_of(l.z))
	if not complete() or l.y > float(c.ridge) + 2.0:
		return false
	if type == "dock_house" and l.x > c.hw and l.x <= c.hw + STAIR_RUN + 2.5 and absf(l.z - STAIR_Z) <= STAIR_W + 2.5:
		return true
	return covers(p, SAFE_RING)


func _stair_y(x: float) -> float:
	## The dock house's water stairs: their height (local) at x along them.
	var foot: float = _water() - global_position.y + RAFT_DECK if _water() > -INF else -float(cfg().h) + RAFT_DECK
	return lerpf(0.0, foot, clampf((x - float(cfg().hw)) / STAIR_RUN, 0.0, 1.0))


func mooring_point() -> Vector3:
	## Where a raft's line goes round the mooring post (global).
	return to_global(Vector3(cfg().hw + STAIR_RUN + MOORING.x, _stair_y(cfg().hw + STAIR_RUN) + 0.475, STAIR_Z + MOORING.y))


func berth() -> Vector3:
	## Where a raft ties up: at the foot of the water stairs, its deck level
	## with the bottom step.
	return to_global(Vector3(cfg().hw + STAIR_RUN + 1.02, _water() - global_position.y + 0.1, STAIR_Z))


func deck_point(_p: Vector3) -> Vector3:
	## Where you step off a raft tied up here: onto the bottom of the stairs.
	var x: float = cfg().hw + STAIR_RUN - 0.35
	return to_global(Vector3(x, _stair_y(x), STAIR_Z))


func room_spot(p: Vector3, inset := 0.0) -> bool:
	if preview or not complete() or not on_floor(p):
		return false
	var c := cfg()
	var l := to_local(p)
	return absf(l.x) <= c.hw - T - inset and l.z >= c.back + T + inset and l.z <= c.front - T - inset


func keeps_out(p: Vector3) -> bool:
	## The water predators treat a dock house like a finished dock (dock.gd).
	return guards(p)


func way_out(p: Vector3) -> Vector3:
	## The nearest point just past the guarded ground and water, for a
	## predator caught in it: straight out to either side, or out the back,
	## whichever leaves it soonest.
	var l := to_local(p)
	var best := Vector3.INF
	var best_d := INF
	for dir in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var d := 0.5
		while d < 80.0:
			var q := to_global(l + dir * d)
			if not guards(q):
				q = to_global(l + dir * (d + 1.0))
				if d < best_d:
					best_d = d
					best = q
				break
			d += 0.5
	return best if best.is_finite() else to_global(l + Vector3(float(cfg().hw) + SAFE_RING + 20.0, 0, 0))


func covers(p: Vector3, margin := 0.0) -> bool:
	var c := cfg()
	var l := to_local(p)
	if type == "dock_house" and absf(l.x) <= WALK_W + margin and l.z >= c.edge and l.z <= _walk_z().y + margin:
		return true
	return absf(l.x) <= c.eave.x + margin and l.z >= c.roof_z.x - margin and l.z <= maxf(c.roof_z.y, c.edge + (stairs().x if float(c.ramp) > 0.0 else 0.0)) + margin


func ladder_at(_p: Vector3) -> bool:
	return false


func roof_built() -> Vector2:
	## The roof's x range, for the rain (0 where a side is missing).
	var c := cfg()
	if built.has("roof"):
		return Vector2(-c.eave.x, c.eave.x)
	return Vector2(-c.eave.x if built.has("roof_left") else 0.0, c.eave.x if built.has("roof_right") else 0.0)


func rain_map(eave: Vector2, ridge: float, half_z: float) -> Transform3D:
	## World to a space where this roof has the softwood roof's proportions,
	## so the rain shader's one roof shape fits it.
	var c := cfg()
	var mid: float = (c.roof_z.x + c.roof_z.y) * 0.5
	var half: float = (c.roof_z.y - c.roof_z.x) * 0.5
	var k: float = (ridge - eave.y) / (c.ridge - c.eave.y)
	var s: Basis = Basis.from_scale(Vector3(eave.x / c.eave.x, k, half_z / half))
	var o: Vector3 = Vector3(0, eave.y - c.eave.y * k, -mid * half_z / half)
	return Transform3D(s, o) * global_transform.affine_inverse()


func _on_torn_down() -> void:
	for n in get_tree().get_nodes_in_group("bedrolls"):
		if not n.is_queued_for_deletion() and covers(n.global_position):
			if world:
				world.spawn_pickup("bedroll", 1, Vector3(n.global_position.x, _ground(n.global_position) + 0.2, n.global_position.z), 0.0, true)
			n.queue_free()
	for g in ["stashes", "stacks", "drops", "workbenches", "furniture", "handcarts", "vessels"]:
		for n in get_tree().get_nodes_in_group(g):
			if n is Node3D and not n.is_queued_for_deletion() and covers(n.global_position) and to_local(n.global_position).y > -0.9:
				n.global_position.y = _ground(n.global_position)


# --- Looks ------------------------------------------------------------------------------

func pal() -> Dictionary:
	return PALETTE[type]


func _roof_y(x: float) -> float:
	## The underside of the roof above local x.
	var c := cfg()
	return c.ridge - (c.ridge - c.eave.y) * absf(x) / c.eave.x


func _wall_len(wall: String) -> float:
	var c := cfg()
	return c.hw * 2.0 if wall in ["back", "front"] else c.front - c.back


func _on_wall(s: int, wall: String, u: float, y: float, su: float, sy: float, col: Color, depth := 0.05, off := 0.07, tilt := 0.0) -> Dictionary:
	## A box on a wall's outer face: u runs along the wall from its middle.
	var c := cfg()
	var mid: float = (c.back + c.front) * 0.5
	match wall:
		"back":
			return _box(s, Vector3(u, y, c.back - off), Vector3(su, sy, depth), col, "wood", Basis(Vector3.BACK, tilt))
		"front":
			return _box(s, Vector3(u, y, c.front + off), Vector3(su, sy, depth), col, "wood", Basis(Vector3.BACK, tilt))
		"left":
			return _box(s, Vector3(-c.hw - off, y, mid + u), Vector3(depth, sy, su), col, "wood", Basis(Vector3.RIGHT, tilt))
	return _box(s, Vector3(c.hw + off, y, mid + u), Vector3(depth, sy, su), col, "wood", Basis(Vector3.RIGHT, tilt))


func _cut_windows(pieces: Array, wall: String) -> Array:
	## The wall's boards with its window openings left clear through them.
	var wins: Array = WINDOWS[type].get(wall, [])
	if wins.is_empty():
		return pieces
	var c := cfg()
	var axis := 0 if wall in ["back", "front"] else 2
	var mid: float = 0.0 if axis == 0 else (c.back + c.front) * 0.5
	var out := pieces
	for u in wins:
		var lo: float = float(u) - WIN.x * 0.5 + mid
		var hi: float = float(u) + WIN.x * 0.5 + mid
		var y0: float = WIN.z - WIN.y * 0.5
		var y1: float = WIN.z + WIN.y * 0.5
		var next := []
		for q in out:
			if q.t != "box" or q.basis != Basis():
				next.append(q)
				continue
			var a: float = q.c[axis] - q.size[axis] * 0.5
			var b: float = q.c[axis] + q.size[axis] * 0.5
			var bot: float = q.c.y - q.size.y * 0.5
			var top: float = q.c.y + q.size.y * 0.5
			if b <= lo or a >= hi or top <= y0 or bot >= y1:
				next.append(q)
				continue
			for span in [Vector2(a, lo), Vector2(hi, b)]:
				if span.y - span.x > 0.01:
					next.append(_board_part(q, axis, span, Vector2(bot, top)))
			var ma := maxf(a, lo)
			var mb := minf(b, hi)
			for rise in [Vector2(bot, y0), Vector2(y1, top)]:
				if rise.y - rise.x > 0.01:
					next.append(_board_part(q, axis, Vector2(ma, mb), rise))
		out = next
	return out


func _board_part(q: Dictionary, axis: int, span: Vector2, rise: Vector2) -> Dictionary:
	var c: Vector3 = q.c
	var size: Vector3 = q.size
	c[axis] = (span.x + span.y) * 0.5
	size[axis] = span.y - span.x
	c.y = (rise.x + rise.y) * 0.5
	size.y = rise.y - rise.x
	return _box(q.s, c, size, q.col, q.slot)


func _window(s: int, wall: String, u: float) -> Array:
	## A framed window with a cross bar, a sill, and its shutters folded back.
	## The frame stands a little proud of the cut ends of the wall's boards,
	## its head and foot boards past its uprights, and one bar of the cross
	## past the other: faces in one plane flicker as you move.
	var w := WIN.x
	var h := WIN.y
	var y := WIN.z
	var t: Color = pal().trim
	var out := []
	for side in [-1.0, 1.0]:
		out.append(_on_wall(s, wall, u + side * ((w + 0.08) * 0.5 - 0.004), y, 0.088, h + 0.12, t, T + 0.08, 0.0))
		out.append(_on_wall(s, wall, u, y + side * ((h + 0.08) * 0.5 - 0.004), w + 0.19, 0.088, t, T + 0.1, 0.0))
		var at: float = u + side * (w * 0.75 + 0.1)
		out.append(_on_wall(s, wall, at, y, w * 0.5, h, pal().dark, 0.035, 0.075))
		for b in [-0.27, 0.27]:
			out.append(_on_wall(s, wall, at, y + b, w * 0.5 + 0.02, 0.05, t, 0.03, 0.1))
	out.append(_on_wall(s, wall, u, y, 0.035, h, t, T + 0.03, 0.0))
	out.append(_on_wall(s, wall, u, y, w, 0.035, t, T + 0.05, 0.0))
	out.append(_on_wall(s, wall, u, y - h * 0.5 - 0.1, w + 0.3, 0.06, t, 0.2, 0.08))
	return out


func _door(s: int) -> Array:
	## The door frame, and a plank door standing open against the front wall.
	var c := cfg()
	var t: Color = pal().trim
	var out := []
	for side in [-1.0, 1.0]:
		out.append(_on_wall(s, "front", side * (DOOR.x + 0.05), DOOR.y * 0.5 - 0.002, 0.1, DOOR.y + 0.004, t, T + 0.08, 0.0))
	out.append(_on_wall(s, "front", 0.0, DOOR.y + 0.06, DOOR.x * 2.0 + 0.3, 0.13, t, T + 0.1, 0.0))
	var leaf: float = minf(0.9, c.hw - DOOR.x - 0.14)
	var at: float = DOOR.x + 0.1 + leaf * 0.5
	var plank: Color = pal().dark.lerp(pal().wood, 0.35)
	for i in 4:
		out.append(_on_wall(s, "front", at - leaf * 0.5 + leaf * (i + 0.5) / 4.0, 0.97, leaf / 4.0 - 0.014, 1.9, plank * (0.9 + 0.12 * absf(sin(i * 2.1))), 0.04, 0.09))
	for y in [0.3, 1.64]:
		out.append(_on_wall(s, "front", at, y, leaf - 0.06, 0.12, pal().dark, 0.03, 0.125))
		out.append(_on_wall(s, "front", at - leaf * 0.5 + 0.12, y, 0.2, 0.05, IRON, 0.015, 0.145))
	out.append(_on_wall(s, "front", at, 0.97, Vector2(leaf - 0.16, 1.2).length(), 0.1, pal().dark, 0.03, 0.125, atan2(1.2, leaf - 0.16)))
	out.append(_on_wall(s, "front", 0.0, 0.015, DOOR.x * 2.0 + 0.1, 0.03, pal().trim, 0.3, 0.02))
	return out


func _wall_trim(wall: String, s: int) -> Array:
	## The frame on a wall's outside, its windows, and on the front its door.
	var c := cfg()
	var h: float = c.wall
	var l := _wall_len(wall)
	var t: Color = pal().trim
	# The side walls' boards end a touch past the front's and back's where
	# they meet at the corners, so no two faces share a plane.
	var clear: float = 0.005 if wall in ["left", "right"] else 0.0
	var out := []
	for side in [-1.0, 1.0]:
		out.append(_on_wall(s, wall, side * (l * 0.5 - 0.02), h * 0.5, 0.17, h - 0.02 - clear, t, 0.13))
	out.append_array(_low_run(s, wall, l, 0.075 - clear, 0.16, t, 0.12, 0.12))
	out.append(_on_wall(s, wall, 0.0, h - 0.065 + clear, l + 0.12, 0.14, t, 0.12))
	if type == "hardwood_house":
		# Pegged corner braces, the mark of a timber frame.
		for side in [-1.0, 1.0]:
			var bu: float = side * (l * 0.5 - 0.42)
			var turn: float = side * PI * 0.25 if wall in ["back", "front"] else -side * PI * 0.25
			out.append(_on_wall(s, wall, bu, h - 0.44, 0.86, 0.1, t, 0.07, 0.09, turn))
			out.append(_on_wall(s, wall, bu, 0.44, 0.86, 0.1, t, 0.07, 0.09, -turn))
	elif type == "dock_house":
		out.append_array(_low_run(s, wall, l, 0.3, 0.5, pal().dark, 0.04, 0.0))
	for u in WINDOWS[type].get(wall, []):
		out.append_array(_window(s, wall, float(u)))
	if wall == "front":
		out.append_array(_door(s))
	return out


func _low_run(s: int, wall: String, l: float, y: float, sy: float, col: Color, depth: float, over: float) -> Array:
	## A board along the foot of a wall, stopping either side of the doorway.
	if wall != "front":
		return [_on_wall(s, wall, 0.0, y, l + over, sy, col, depth)]
	var gap: float = DOOR.x + 0.1
	var len: float = (l + over) * 0.5 - gap
	return [_on_wall(s, wall, -gap - len * 0.5, y, len, sy, col, depth), _on_wall(s, wall, gap + len * 0.5, y, len, sy, col, depth)]


func _gable(side: int, s: int) -> Array:
	## Boards closing the triangle under one side of the roof, front and back.
	var c := cfg()
	var n := ceili(c.hw / 0.08)   # slivers fine enough to follow the roof's slope
	var out := []
	for i in n:
		var x: float = side * c.hw * (i + 0.5) / n
		var top: float = _roof_y(x) + 0.03
		if top <= c.wall + 0.02:
			continue
		for z in [c.back, c.front]:
			# Every other sliver a touch thicker: neighbours overlap a little,
			# so their faces mustn't share a plane (nor with the wall below).
			var depth: float = T + (0.016 if (i % 2 == 1) == (side > 0) else 0.008)
			out.append(_box(s, Vector3(x, (c.wall - 0.01 + top) * 0.5, z), Vector3(c.hw / n + 0.002, top - c.wall + 0.01, depth), pal().wood * _shade(i / 4 + 4)))
	return out


func _rail_runs() -> Array:
	## Where the porch railing runs, as [from, to] in local space: open at
	## the stairs or the walkway.
	var c := cfg()
	var x: float = c.hw - 0.05
	var z: float = c.edge - 0.05
	var gap: float = WALK_W + 0.12 if type == "dock_house" else 0.9
	var runs := [[Vector3(-x, 0, c.front), Vector3(-x, 0, z)], [Vector3(-x, 0, z), Vector3(-gap, 0, z)], [Vector3(gap, 0, z), Vector3(x, 0, z)]]
	if type != "dock_house":  # the dock house's water stairs leave that side
		runs.append([Vector3(x, 0, c.front), Vector3(x, 0, z)])
	return runs


func _rail_pieces(s: int) -> Array:
	var c := cfg()
	var t: Color = pal().trim
	var out := []
	for run in _rail_runs():
		var a: Vector3 = run[0]
		var b: Vector3 = run[1]
		var along := b - a
		var size := Vector3(absf(along.x) + 0.08, 0.07, absf(along.z) + 0.08)
		out.append(_box(s, (a + b) * 0.5 + Vector3(0, 0.95, 0), size, t))
		out.append(_box(s, (a + b) * 0.5 + Vector3(0, 0.2, 0), size * Vector3(1, 0.7, 1), t))
		var n := maxi(ceili(along.length() / 0.32), 1)
		for i in n + 1:
			out.append(_box(s, a + along * (float(i) / n) + Vector3(0, 0.55, 0), Vector3(0.05, 0.74, 0.05), pal().dark))
	for x in [-(c.hw - 0.05), c.hw - 0.05]:
		var at := Vector3(x, 0, c.edge - 0.05)
		out.append(_cyl(s, at, at + Vector3(0, _roof_y(x), 0), 0.085, t))
	return out


func _under_frame(s: int) -> Array:
	## The rim round the floor and the cross-bracing between its stilts.
	var c := cfg()
	var d: Color = pal().dark
	var depth: float = c.edge - c.back
	var mid: float = (c.back + c.edge) * 0.5
	var out := [_box(s, Vector3(-c.hw, -0.16, mid), Vector3(0.12, 0.22, depth), d), _box(s, Vector3(c.hw, -0.16, mid), Vector3(0.12, 0.22, depth), d),
		_box(s, Vector3(0, -0.165, c.back), Vector3(c.hw * 2.0, 0.22, 0.12), d), _box(s, Vector3(0, -0.165, c.edge), Vector3(c.hw * 2.0, 0.22, 0.12), d)]
	if type == "outpost":
		return out
	var posts := _posts()
	for pair in [[0, 2], [2, 4], [1, 3], [3, 5], [0, 1]]:
		var p0: Vector3 = posts[pair[0]]
		var p1: Vector3 = posts[pair[1]]
		var low: float = maxf(_ground_local(p0), _ground_local(p1)) + 0.35
		if type == "dock_house":
			low = maxf(low, _water() - global_position.y + 0.15)
		if low < -0.45:
			out.append(_cyl(s, p0 + Vector3(0, low, 0), p1 + Vector3(0, -0.2, 0), 0.05, d))
			out.append(_cyl(s, p1 + Vector3(0, low, 0), p0 + Vector3(0, -0.2, 0), 0.05, d))
	return out


func _posts() -> Array:
	var c := cfg()
	var x: float = c.hw - 0.2
	var z0: float = c.back + 0.2
	var z1: float = c.edge - 0.2
	return [Vector3(-x, 0, z0), Vector3(x, 0, z0), Vector3(-x, 0, (z0 + z1) * 0.5), Vector3(x, 0, (z0 + z1) * 0.5), Vector3(-x, 0, z1), Vector3(x, 0, z1)]


func _strips(steps: int, c: Vector3, size: Vector3, axis: int, col: Color) -> Array:
	## A panel laid as `steps` boards side by side along an axis.
	var out := []
	for i in steps:
		var sz := size
		sz[axis] = size[axis] / steps - 0.008
		var at := c
		at[axis] = c[axis] - size[axis] * 0.5 + size[axis] * (i + 0.5) / steps
		out.append(_box(i, at, sz, col * _shade(i)))
	return out


func _wall_pieces(id: String, steps: int) -> Array:
	var c := cfg()
	var h: float = c.wall
	var y := h * 0.5
	match id:
		"wall_back":
			return _strips(steps, Vector3(0, y, c.back), Vector3(c.hw * 2.0, h, T), 0, pal().wood)
		"wall_left":
			return _strips(steps, Vector3(-c.hw, y, (c.back + c.front) * 0.5), Vector3(T, h, c.front - c.back), 2, pal().wood)
		"wall_right":
			return _strips(steps, Vector3(c.hw, y, (c.back + c.front) * 0.5), Vector3(T, h, c.front - c.back), 2, pal().wood)
		"wall_front":
			return _front_pieces(steps, c.front, c.hw)
		"wall_div":
			var out := _strips(maxi(steps - 2, 1), Vector3(0.9, y, (c.back + c.front - 1.2) * 0.5), Vector3(T, h, c.front - c.back - 1.2), 2, pal().dark)
			out.append(_box(steps - 2, Vector3(0.9, (h + DOOR.y) * 0.5, c.front - 0.6), Vector3(T, h - DOOR.y, 1.2), pal().dark))
			out.append(_box(steps - 1, Vector3(0.9, y, c.front - 0.02), Vector3(T, h, 0.04), pal().dark))
			return out
	return []


func _front_pieces(steps: int, z: float, hw: float) -> Array:
	var c := cfg()
	var h: float = c.wall
	var side: float = hw - DOOR.x
	var out := []
	# One board a step, left of the doorway then right in turn, for every
	# step but the last (the lintel): an odd count puts the extra on the left.
	var boards := maxi(steps - 1, 2)
	var n_l := ceili(boards / 2.0)
	var n_r := boards / 2
	for i in boards:
		var right := i % 2 == 1
		var n := n_r if right else n_l
		var j := i / 2
		var w := side / n
		var x := hw - w * (j + 0.5) if right else -hw + w * (j + 0.5)
		out.append(_box(i, Vector3(x, h * 0.5, z), Vector3(w - 0.008, h, T), pal().wood * _shade(j + (3 if right else 0))))
	out.append(_box(steps - 1, Vector3(0, (h + DOOR.y) * 0.5, z), Vector3(DOOR.x * 2.0, h - DOOR.y, T), pal().dark))
	return out


func _roof_pieces(side: int, steps: int) -> Array:
	## Staggered shingles laid in courses from the eave up, one course a
	## step, with barge boards at the ends and a ridge cap to finish.
	var c := cfg()
	var run: float = c.eave.x
	var rise: float = c.ridge - c.eave.y
	var len := Vector2(run, rise).length()
	var basis := Basis(Vector3.BACK, side * -atan2(rise, run))
	var zl: float = c.roof_z.y - c.roof_z.x
	var cols := maxi(ceili(zl / 0.62), 2)
	var col: Color = pal().roof
	# The two sides cross at the ridge: one sits a few mm along from the other.
	var past: float = 0.005 if side > 0 else 0.0
	var out := []
	for i in steps:
		var f := (i + 0.5) / steps
		# Each course a little proud of the one below it, so where they
		# overlap no two shingles share a plane (that flickers).
		var at := Vector3(side * run * (1.0 - f), c.eave.y + rise * f + 0.05, 0) + basis.y * 0.006 * (i % 2)
		var offset := 0.5 if i % 2 == 1 else 0.0
		for j in cols + (1 if i % 2 == 1 else 0):
			var z0: float = maxf(c.roof_z.x, c.roof_z.x + zl * (j - offset) / cols)
			var z1: float = minf(c.roof_z.y, c.roof_z.x + zl * (j + 1 - offset) / cols)
			at.z = (z0 + z1) * 0.5 + past
			out.append(_box(i, at, Vector3(len / steps * 1.16, 0.05, z1 - z0 - 0.012), col * (0.86 + 0.14 * absf(sin(i * 2.3 + j * 1.9))), "wood", basis))
	var last := steps - 1
	var mid := Vector3(side * run * 0.5, (c.ridge + c.eave.y) * 0.5 + 0.07, 0)
	for z in [c.roof_z.x, c.roof_z.y]:
		mid.z = z + past
		out.append(_box(last, mid, Vector3(len + 0.1, 0.09, 0.09), pal().trim, "wood", basis))
	out.append_array(_gable(side, last))
	if side > 0:
		out.append(_box(last, Vector3(0, c.ridge + 0.11, (c.roof_z.x + c.roof_z.y) * 0.5), Vector3(0.24, 0.09, zl + 0.12), pal().trim))
	return out


func _pieces(id: String, k: int) -> Array:
	var c := cfg()
	var p := part(id)
	var steps: int = p.get("steps", 1)
	if id.begins_with("stilt_"):
		# Stood up in its hole, then pounded down step by step.
		var at := _post_of(id)
		var lift := _lift(id, k)
		var look: Dictionary = Assets.LOG_LOOKS["lepidodendron"]
		var bottom := at + Vector3(0, _ground_local(at) - 0.3 + lift, 0)
		var top := at + Vector3(0, -0.06 + lift, 0)
		var out := [_cyl(0, bottom, top, 0.2, pal().dark.lerp(look.bark, 0.5), "wood", 0.19, 10)]
		# Lepidodendron's diamond leaf scars, in bands up the trunk.
		var y := bottom.y + 0.4
		while y < top.y - 0.15:
			out.append(_cyl(0, Vector3(at.x, y - 0.015, at.z), Vector3(at.x, y + 0.015, at.z), 0.212, pal().dark * 0.8, "wood", -1.0, 6, false))
			y += 0.36
		out.append(_cyl(0, top, top + Vector3(0, 0.003, 0), 0.19, Assets.CUT_WOOD, "wood", -1.0, 10))
		return out
	if id.begins_with("pile_"):
		var at := _post_of(id)
		var j := int(id.get_slice("_", 2))
		var low: float = _ground_local(at) - 0.3
		var lift := _lift(id, k)
		var a: float = lerpf(low, -0.06, j / 3.0) + lift
		var b: float = lerpf(low, -0.06, (j + 1) / 3.0) + lift
		var out := [_cyl(0, at + Vector3(0, a, 0), at + Vector3(0, b, 0), 0.17, pal().dark)]
		if j > 0:
			# The scarf joint onto the log below, nailed through with an iron strap.
			var joint := at + Vector3(0, a, 0)
			out.append(_cyl(1, joint + Vector3(0, -0.12, 0), joint + Vector3(0, 0.12, 0), 0.178, IRON, "metal", -1.0, 8, false))
			out[1].m = joint + Vector3(0, 0, 0.18)
		return out
	if id.begins_with("walk_"):
		return _walk_pieces(int(id.get_slice("_", 1)), id.ends_with("_b"))
	if id.begins_with("wall_"):
		var wall_out := _cut_windows(_wall_pieces(id, steps), id.trim_prefix("wall_"))
		if id != "wall_div":
			wall_out.append_array(_wall_trim(id.trim_prefix("wall_"), steps - 1))
		return wall_out
	match id:
		"footings":
			var out := []
			for i in 8:
				var a := i * TAU / 8.0 + 0.39
				var at := Vector3(cos(a) * c.hw * 1.15, 0, sin(a) * c.hw * 1.15)
				var stone := _blob(i, at + Vector3(0, _ground_local(at) + 0.1, 0), Vector3(0.24, 0.22, 0.24), STONE * (0.86 + 0.06 * (i % 3)))
				stone["rings"] = 3
				stone["sides"] = 9
				out.append(stone)
			return out
		"floor":
			var out := _strips(steps, Vector3(0, -0.05, (c.back + c.front) * 0.5), Vector3(c.hw * 2.0, 0.1, c.front - c.back), 2, pal().wood)
			if type == "outpost":
				var st := stairs()
				out.append(_box(steps - 1, Vector3(0, -st.y * 0.5, c.edge + st.x * 0.5), Vector3(1.6, 0.08, st.length()),
						pal().wood, "wood", Basis(Vector3.RIGHT, atan2(st.y, st.x))))
			out.append_array(_under_frame(steps - 1))
			return out
		"porch":
			return _strips(steps, Vector3(0, -0.05, (c.front + c.edge) * 0.5), Vector3(c.hw * 2.0, 0.1, c.edge - c.front), 2, pal().wood * 1.12) \
					+ _rail_pieces(steps - 1)
		"stairs":
			var out := []
			if type == "dock_house":
				# Down the deck's side to a raft's deck at the berth.
				var n := steps * 2
				for i in n:
					var x: float = c.hw + STAIR_RUN * (i + 0.5) / n
					out.append(_box(i * steps / n, Vector3(x, _stair_y(x) - 0.04, STAIR_Z), Vector3(STAIR_RUN / n + 0.04, 0.06, STAIR_W * 2.0), pal().wood * _shade(i)))
				for side in [-1.0, 1.0]:
					var z: float = STAIR_Z + side * (STAIR_W + 0.04)
					out.append(_box(steps - 1, Vector3(c.hw + STAIR_RUN * 0.5, _stair_y(c.hw + STAIR_RUN * 0.5) - 0.14, z),
							Vector3(Vector2(STAIR_RUN, _stair_y(c.hw + STAIR_RUN)).length(), 0.2, 0.06), pal().dark, "wood",
							Basis(Vector3.BACK, atan2(_stair_y(c.hw + STAIR_RUN), STAIR_RUN))))
					out.append(_cyl(steps - 1, Vector3(c.hw, 0.9, z), Vector3(c.hw + STAIR_RUN, _stair_y(c.hw + STAIR_RUN) + 0.9, z), 0.04, pal().trim))
					for f in [0.0, 1.0]:
						var px: float = c.hw + 0.05 + (STAIR_RUN - 0.1) * f
						out.append(_cyl(steps - 1, Vector3(px, _stair_y(px) - 0.1, z), Vector3(px, _stair_y(px) + 0.9, z), 0.04, pal().trim))
				return out
			# Treads all the way down to the ground at their foot, however far.
			var st := stairs()
			var n := maxi(ceili(st.y / 0.2), steps)
			for i in n:
				var f := (i + 1.0) / n
				out.append(_box(i * steps / n, Vector3(0, -st.y * f, c.edge + st.x * f - st.x / n * 0.5), Vector3(1.6, 0.08, st.x / n + 0.06), pal().wood * _shade(i)))
			for x in [-0.84, 0.84]:
				out.append(_box(steps - 1, Vector3(x, -st.y * 0.5 - 0.1, c.edge + st.x * 0.5), Vector3(0.08, 0.22, st.length()), pal().dark, "wood",
						Basis(Vector3.RIGHT, atan2(st.y, st.x))))
				out.append(_cyl(steps - 1, Vector3(x, 0.9, c.edge), Vector3(x, 0.9 - st.y, c.edge + st.x), 0.05, pal().trim))
				out.append(_cyl(steps - 1, Vector3(x, -st.y, c.edge + st.x - 0.05), Vector3(x, 0.9 - st.y, c.edge + st.x - 0.05), 0.05, pal().trim))
			return out
		"walls":
			var n := steps / 4
			var out := []
			for q in _cut_windows(_strips(n, Vector3(0, c.wall * 0.5, c.back), Vector3(c.hw * 2.0, c.wall, T), 0, pal().wood), "back"):
				out.append(q)
			var l := _cut_windows(_strips(n, Vector3(-c.hw, c.wall * 0.5, 0), Vector3(T, c.wall, c.front - c.back), 2, pal().wood), "left")
			var r := _cut_windows(_strips(n, Vector3(c.hw, c.wall * 0.5, 0), Vector3(T, c.wall, c.front - c.back), 2, pal().wood), "right")
			for q in l:
				q.s += n
				out.append(q)
			for q in r:
				q.s += n * 2
				out.append(q)
			for q in _cut_windows(_front_pieces(steps - n * 3, c.front, c.hw), "front"):
				q.s += n * 3
				out.append(q)
			for w in ["back", "left", "right", "front"]:
				out.append_array(_wall_trim(w, steps - 1))
			return out
		"fireplace":
			return _fireplace_pieces(steps)
		"ceiling":
			return _strips(steps, Vector3(0, c.wall + 0.03, (c.back + c.front) * 0.5), Vector3(c.hw * 2.0, 0.06, c.front - c.back), 2, pal().dark)
		"roof":
			return _roof_pieces(-1, steps / 2) + _shift(_roof_pieces(1, steps - steps / 2), steps / 2)
		"roof_left":
			return _roof_pieces(-1, steps)
		"roof_right":
			return _roof_pieces(1, steps)
		"mooring":
			# Driven into the bottom beside the berth, standing up out of the
			# water just off the side of a raft tied up there.
			var at := Vector3(c.hw + STAIR_RUN + MOORING.x, 0, STAIR_Z + MOORING.y)
			var deck := _stair_y(c.hw + STAIR_RUN)
			return [_cyl(0, at + Vector3(0, minf(_ground_local(at), deck - 0.6) - 0.3, 0), at + Vector3(0, deck + 0.85, 0), 0.08, pal().dark)] \
					+ _lash(1, at + Vector3(0, deck + 0.55, 0), Vector3.UP, 0.09) + _lash(2, at + Vector3(0, deck + 0.4, 0), Vector3.UP, 0.09)
	return []


func _fire_split(steps: int) -> Vector2i:
	## A fireplace's stone steps: hearthstones, then courses of its sides.
	var ring := maxi(steps - 3, 2)
	var slab := clampi(ring / 4, 1, 4)
	return Vector2i(slab, ring - slab)


func _fireplace_pieces(steps: int) -> Array:
	## A stone fireplace against the back wall: a raised hearth of flags, a
	## firebox with stone cheeks, a fireback and a lintel, a clay smoke hood
	## narrowing to a flue up through the ceiling and the roof, and a capstone.
	var c := cfg()
	var hp: Vector3 = c.hearth
	var wall: float = c.back + T * 0.5
	var deep: float = hp.z - wall + 0.62    # from the wall to the front of the hearth
	var wide := 1.7
	var tall := 0.95                        # the cheeks, up to the lintel
	var split := _fire_split(steps)
	var ring: int = split.x + split.y
	var out := []
	# Hearthstones, side by side, from the wall out past the fire.
	for i in split.x:
		var w := wide / split.x
		out.append(_box(i, Vector3(hp.x - wide * 0.5 + w * (i + 0.5), 0.04, wall + deep * 0.5), Vector3(w - 0.02, 0.08, deep),
				STONE * (0.86 + 0.12 * absf(sin(i * 1.9))), "stone"))
	# A kerb of stones round all but the front of the fire, for pots to sit
	# on (campfire.gd hearth_spot), laid with the hearthstones.
	for j in 7:
		var a := deg_to_rad(140.0 + j * 260.0 / 6.0)
		var kerb := _blob(j * split.x / 7, hp + Vector3(cos(a) * 0.5, 0.16, sin(a) * 0.5), Vector3(0.13, 0.09, 0.11), STONE * (0.8 + 0.06 * (j % 3)))
		kerb["rings"] = 3
		kerb["sides"] = 9
		out.append(kerb)
	# The cheeks, course by course, left and right in turn.
	var n_l := ceili(split.y / 2.0)
	var n_r := maxi(split.y / 2, 1)
	var cheek_d: float = hp.z - wall + 0.12
	for i in split.y:
		var right := i % 2 == 1
		var n := n_r if right else n_l
		var j := i / 2
		var ch := (tall - 0.08) / n
		var x: float = hp.x + (0.72 if right else -0.72)
		out.append(_box(split.x + i, Vector3(x, 0.08 + ch * (j + 0.5), wall + cheek_d * 0.5), Vector3(0.26, ch - 0.015, cheek_d),
				STONE * (0.82 + 0.14 * absf(sin(i * 2.7 + 0.4))), "stone", Basis(Vector3.UP, 0.02 * sin(i * 3.1))))
	# The fireback, blackened, and the lintel stone across the cheeks.
	out.append(_box(ring, Vector3(hp.x, 0.08 + (tall - 0.08) * 0.5, wall + 0.06), Vector3(1.2, tall - 0.08, 0.12), STONE * 0.45, "stone"))
	out.append(_box(ring, Vector3(hp.x, tall + 0.09, wall + cheek_d * 0.5 + 0.02), Vector3(wide + 0.04, 0.18, cheek_d + 0.04), STONE * 0.95, "stone"))
	# The smoke hood narrowing to the flue, daubed clay, up through the roof.
	var top: float = _roof_y(hp.x) + 0.6
	var fz: float = wall + 0.22
	var hood := [[tall + 0.18, tall + 0.6, Vector2(wide - 0.1, cheek_d - 0.05)], [tall + 0.6, tall + 0.95, Vector2(0.62, 0.42)]]
	for q in hood:
		var zc: float = wall + q[2].y * 0.5
		out.append(_box(ring + 1, Vector3(hp.x, (q[0] + q[1]) * 0.5, zc), Vector3(q[2].x, q[1] - q[0], q[2].y), CLAY * 0.95, "clay"))
	out.append(_box(ring + 1, Vector3(hp.x, (tall + 0.95 + top) * 0.5, fz), Vector3(0.44, top - tall - 0.95, 0.4), CLAY, "clay"))
	out.append(_box(ring + 2, Vector3(hp.x, top + 0.05, fz), Vector3(0.6, 0.1, 0.56), STONE, "stone"))
	return out


func _shift(a: Array, by: int) -> Array:
	for q in a:
		q.s += by
	return a


func _walk_pieces(i: int, deck: bool) -> Array:
	var w := _walk_z()
	var seg: float = walk_len / sections()
	var z1: float = w.y - seg * i
	var z0: float = z1 - seg
	if not deck:
		var out := []
		for side in [-1, 1]:
			var at := Vector3(side * WALK_W, 0, (z0 + z1) * 0.5)
			out.append(_cyl(0 if side < 0 else 1, at + Vector3(0, _ground_local(at) - 0.3, 0), at + Vector3(0, _walk_top(at.z) + 0.7, 0), 0.13, pal().dark))
		return out
	var out := []
	for k in 4:
		var a: float = lerpf(z0, z1, k / 4.0)
		var b: float = lerpf(z0, z1, (k + 1) / 4.0)
		var ta: float = _walk_top(a)
		var tb: float = _walk_top(b)
		var c := Vector3(0, (ta + tb) * 0.5 - 0.04, (a + b) * 0.5)
		var basis := Basis(Vector3.RIGHT, atan2(tb - ta, b - a))
		out.append(_box(k, c, Vector3(WALK_W * 2.0, 0.08, Vector2(b - a, tb - ta).length() - 0.01), pal().wood * _shade(k), "wood", basis))
	var beam_z: float = (z0 + z1) * 0.5
	out.append(_box(3, Vector3(0, _walk_top(beam_z) - 0.15, beam_z), Vector3(WALK_W * 2.0 + 0.3, 0.12, 0.14), pal().dark))
	return out


func _shapes(id: String) -> Array:
	var c := cfg()
	var out := []
	if id.begins_with("stilt_") or id.ends_with("_0") and id.begins_with("pile_"):
		var at: Vector3 = _posts()[int(id.get_slice("_", 1))]
		out.append(_cyl_shape(0.2, at + Vector3(0, _ground_local(at), 0), at + Vector3(0, -0.06, 0)))
		return out
	if id.begins_with("walk_") and id.ends_with("_b"):
		for q in _walk_pieces(int(id.get_slice("_", 1)), true):
			out.append(_box_shape(q.size + Vector3(0, 0.04, 0.03), q.c, q.basis))
		return out
	match id:
		"floor":
			out.append(_box_shape(Vector3(c.hw * 2.0, 0.1, c.front - c.back), Vector3(0, -0.05, (c.back + c.front) * 0.5)))
			if type == "outpost":
				out.append(_ramp_shape(c))
		"porch":
			out.append(_box_shape(Vector3(c.hw * 2.0, 0.1, c.edge - c.front), Vector3(0, -0.05, (c.front + c.edge) * 0.5)))
			for run in _rail_runs():
				var along: Vector3 = run[1] - run[0]
				out.append(_box_shape(Vector3(absf(along.x) + 0.1, 1.0, absf(along.z) + 0.1), (run[0] + run[1]) * 0.5 + Vector3(0, 0.5, 0)))
		"stairs":
			if type != "dock_house":
				out.append(_ramp_shape(c))
			else:
				var foot := _stair_y(c.hw + STAIR_RUN)
				out.append(_box_shape(Vector3(Vector2(STAIR_RUN, foot).length(), 0.1, STAIR_W * 2.0),
						Vector3(c.hw + STAIR_RUN * 0.5, foot * 0.5 - 0.05, STAIR_Z), Basis(Vector3.BACK, atan2(foot, STAIR_RUN))))
		"wall_back":
			out.append(_box_shape(Vector3(c.hw * 2.0, c.wall, T), Vector3(0, c.wall * 0.5, c.back)))
		"wall_left", "wall_right":
			var x: float = -c.hw if id == "wall_left" else c.hw
			out.append(_box_shape(Vector3(T, c.wall, c.front - c.back), Vector3(x, c.wall * 0.5, (c.back + c.front) * 0.5)))
		"wall_front":
			out.append_array(_front_shapes(c))
		"wall_div":
			out.append(_box_shape(Vector3(T, c.wall, c.front - c.back - 1.2), Vector3(0.9, c.wall * 0.5, (c.back + c.front - 1.2) * 0.5)))
			out.append(_box_shape(Vector3(T, c.wall - DOOR.y, 1.2), Vector3(0.9, (c.wall + DOOR.y) * 0.5, c.front - 0.6)))
		"walls":
			out.append(_box_shape(Vector3(c.hw * 2.0, c.wall, T), Vector3(0, c.wall * 0.5, c.back)))
			for x in [-c.hw, c.hw]:
				out.append(_box_shape(Vector3(T, c.wall, c.front - c.back), Vector3(x, c.wall * 0.5, 0)))
			out.append_array(_front_shapes(c))
		"ceiling":
			out.append(_box_shape(Vector3(c.hw * 2.0, 0.06, c.front - c.back), Vector3(0, c.wall + 0.03, (c.back + c.front) * 0.5)))
	return out


func _ramp_shape(c: Dictionary) -> CollisionShape3D:
	var st := stairs()
	return _box_shape(Vector3(1.6, 0.1, st.length()), Vector3(0, -st.y * 0.5 - 0.05, c.edge + st.x * 0.5), Basis(Vector3.RIGHT, atan2(st.y, st.x)))


func _front_shapes(c: Dictionary) -> Array:
	var side: float = c.hw - DOOR.x
	return [_box_shape(Vector3(side, c.wall, T), Vector3(-c.hw + side * 0.5, c.wall * 0.5, c.front)),
		_box_shape(Vector3(side, c.wall, T), Vector3(c.hw - side * 0.5, c.wall * 0.5, c.front)),
		_box_shape(Vector3(DOOR.x * 2.0, c.wall - DOOR.y, T), Vector3(0, (c.wall + DOOR.y) * 0.5, c.front))]


func _outline_shapes() -> Array:
	if complete():
		return []
	var c := cfg()
	var depth: float = c.edge - c.back
	var out := [_box_shape(Vector3(c.hw * 2.0, c.wall + c.h, depth), Vector3(0, (c.wall - c.h) * 0.5, (c.back + c.edge) * 0.5))]
	if type == "dock_house":
		var w := _walk_z()
		out.append(_box_shape(Vector3(WALK_W * 2.0 + 0.6, 2.2, walk_len), Vector3(0, _walk_top((w.x + w.y) * 0.5) + 0.6, (w.x + w.y) * 0.5)))
	return out


# --- Saving --------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var d := super()
	d["type"] = type
	d["walk"] = walk_len
	if fire:
		d["fire"] = fire.to_dict()
	return d


func from_dict(d: Dictionary) -> void:
	type = String(d.get("type", type))
	walk_len = float(d.get("walk", walk_len))
	_parts = []
	_fire_save = d.get("fire", {})
	super(d)
