extends "res://src/world/site.gd"
## A raft of six Calamites logs (group "rafts", Game.rafts), built part by
## part on a finished dock's slipway (dock.gd), then poled out over the water.
##
## Board it with E. Holding a raft pole, the movement keys pole it along,
## over any water however shallow; it is slow, carries its way and is pushed by the
## wind. Only dry land stops it (beached). Stepping off at a finished dock ties
## it up there.
##
## C, beside it, takes hold of it and drags it (E does too once it is beached):
## it trails behind you over land, with what is on it, and floats again where
## there is water. Its load slows you, and a cliff, a house or a dock stops it.
## Being attacked, or out of your depth, you let go.
##
## It has no hold: sacks set down on it (Use) are lashed to its four corners
## and ride with it, and one hauled thing (a log, a pot, an anvil stone, a
## meteorite) set down on it rides in the middle, all turning with the deck.
## Their weight slows it and, packed to one side, makes it list. Nothing is carried in your arms while aboard (player.carry_blocked):
## load and unload it standing beside it or on its deck, before you board.
##
## Out on open water a big amphibian may clamp its jaws on a corner
## (creature.gd "raft_bite"): the corner dips, and you have a few seconds to
## strike the biter with anything (a jab of the pole will do) before it drags
## the corner under and tips you in. Bites never damage the raft, never come
## within a finished dock's or an island's safe water, and never more than
## once in BITE_GAP seconds.
##
## It is light, dry Calamites and rides high: the logs barely dip into the
## water (RIDE), so it floats on any water at all.
##
## Local space: y = 0 is RIDE above the waterline, the bow is -Z.

const ThrownRock := preload("res://src/world/thrown_rock.gd")

const LOGS := 6
const LOG_GAP := 0.32
const HALF := Vector2(0.96, 1.0)     # half its width and length
const TOP := 0.24                    # the deck stands this high over the water
const STAND := Vector3(0, TOP, 0.42) # where you stand to pole
const CARGO_AT := Vector3(0, TOP, -0.02)  # amidships, clear of the sacks fore and aft
const SPOTS := [Vector3(-0.58, TOP, -0.68), Vector3(0.58, TOP, -0.68), Vector3(-0.58, TOP, 0.68), Vector3(0.58, TOP, 0.68)]
const CORNERS := [Vector3(-0.92, 0, -0.96), Vector3(0.92, 0, -0.96), Vector3(-0.92, 0, 0.96), Vector3(0.92, 0, 0.96)]
const CORNER_NAMES := ["front left", "front right", "back left", "back right"]
const CARGO_GROUPS := ["logs", "workbenches", "soup_pots", "vessels", "traps", "anvils", "meteorites", "handcarts", "crates", "furniture"]
const SPEED := 3.0
const ACCEL := 2.0
const DRAG := 0.5
const TURN := 0.9
const RIDE := 0.1                    # how high it floats: its origin is this far above the water
const LOAD_REF := 150.0              # kg of cargo that halves how fast it gets going
const WIND_PUSH := 0.035
const TIE_REACH := 7.0               # stepping off this near a finished dock's berth ties up there
const HITCH := 1.9                   # dragged, from its middle to where you hold it
const STEEP := 1.2                   # rise over run it can't be dragged up or down
const WADE := 1.25                   # in water deeper than this you can't drag it
const SLOPE_MAX := 0.6               # how far (radians) it leans with the ground it lies on
const TIP := 0.5                     # radians of tilt that tips you in

const BITE_GAP := 20.0               # never bitten again sooner than this
const BITE_RATE := [0.02, 0.035]     # chance a second of a bite beginning, by day and by night
const BITE_WARN := 2.5               # seconds of ripples before the jaws close
const BITE_WINDOW := 3.5             # seconds to strike the biter
const BITE_SECOND := 2.0             # and a last, shorter chance once the corner is under
const BITE_DEPTH := 0.9              # only over water at least this deep

const PARTS := [
	{"id": "log_0", "verb": "Roll on the first deck log", "log": true, "in": {}, "steps": 3},
	{"id": "log_1", "verb": "Roll on the second deck log", "log": true, "in": {}, "steps": 3},
	{"id": "log_2", "verb": "Roll on the third deck log", "log": true, "in": {}, "steps": 3},
	{"id": "log_3", "verb": "Roll on the fourth deck log", "log": true, "in": {}, "steps": 3},
	{"id": "log_4", "verb": "Roll on the fifth deck log", "log": true, "in": {}, "steps": 3},
	{"id": "log_5", "verb": "Roll on the sixth deck log", "log": true, "in": {}, "steps": 3},
	{"id": "cross", "verb": "Lay the crosspieces", "in": {"board_calamites": 3}, "steps": 4,
		"how": "Click to lay three Calamites boards across the logs and square them up."},
	{"id": "lashing", "verb": "Lash the raft", "in": {"cordage": 8, "string": 4}, "steps": 8,
		"how": "Click along the crosspieces to lash every log to them with cordage, then cinch the lashings tight with string."},
	{"id": "line", "verb": "Tie on the mooring line", "in": {"cordage": 2}, "steps": 2,
		"how": "Click to tie a line to the raft and make it fast to the mooring post."},
	{"id": "launch", "verb": "Launch the raft", "in": {}, "steps": 3,
		"how": "Click to heave it down the rollers into the water."},
]

var tied := true
var _line_tied := true       # whether its line was last drawn made fast
var rider: Node3D = null
var push := Vector3.ZERO     # which way the rider poles this frame (world, 0..1 long)
var vel := Vector3.ZERO
var grounded := false
var tilt := Vector2.ZERO     # x: the +X side dips, y: the stern (+Z) dips, in radians
var sacks: Array = [null, null, null, null]
var cargo: Node3D = null
var _sack_yaw: Array = [0.0, 0.0, 0.0, 0.0]   # each sack's heading on the deck
var _cargo_yaw := 0.0                         # the hauled thing's heading on the deck

var biter: Node3D = null     # the animal with its jaws on a corner
var bite_corner := -1        # the corner under attack (from the warning on), or -1
var bite_from: Node3D = null # the one that dived under to bite (creature.gd "feint"), or null
var bite_cd := BITE_GAP
var bite_t := 0.0            # seconds left: of the warning, then of the window
var bite_missed := false     # the first window ran out: the corner is under
var next_bite := -1.0        # tests: force the next bite roll (0..1)

var hauled_by: Node3D = null # who drags it
var _rest_at := Vector3.INF  # where _bed was last worked out (x, yaw, z)
var _bed := 0.0              # the height it lies at there: the water's, or the ground's
var _slope := Vector2.ZERO   # and how it leans on it
var _blocked_said := 0.0
var _tilt_v := Vector2.ZERO
var _yaw := 0.0
var _scan_t := 0.0
var _roll_t := 0.0
var _rng := RandomNumberGenerator.new()
var _retie := false          # loaded tied: settle onto its berth once what's aboard is found


func parts() -> Array:
	return PARTS


func site_name() -> String:
	return "raft"


func _ready() -> void:
	super()
	_rng.randomize()
	_yaw = rotation.y
	add_to_group("rafts")
	Game.rafts.append(self)


func _exit_tree() -> void:
	Game.rafts.erase(self)
	if rider and is_instance_valid(rider) and rider.riding == self:
		rider.riding = null


func _on_complete(tell := true) -> void:
	Game.crafted.emit("raft_built")
	if tell:
		Game.notify("The raft slides down the rollers and floats, tied up at the dock. Board it (E) with a raft pole in hand and pole out with the movement keys.")


# --- Building ----------------------------------------------------------------------------

func recipe_for(p: Dictionary) -> Dictionary:
	var r := super(p)
	if p.get("log", false):
		r.how = "Carry a Calamites log to the slipway in your arms and press E. Click to roll it down beside the others."
	return r


func step_how(id: String, k: int) -> String:
	if id.begins_with("log"):
		return ["Set the log on the rollers.", "Roll it down the slipway.", "Square it up against the others."][mini(k, 2)]
	match id:
		"cross":
			return "Lay a board across the logs (%d of 3)." % (k + 1) if k < 3 else "Square them up."
		"lashing":
			return "Lash the logs to the crosspieces (%d of 6)." % (k + 1) if k < 6 else "Cinch the lashings tight with string."
		"line":
			return "Tie the line to the raft." if k == 0 else "Make it fast to the mooring post."
		"launch":
			return ["Wedge the rollers under the bow.", "Heave it down the rollers.", "Push it off into the water."][mini(k, 2)]
	return ""


func step_sound(id: String, k: int) -> Array:
	if id.begins_with("log") or id == "launch":
		return ["step", -4.0] if k < 2 else ["splash", -6.0]
	return ["hit", -10.0] if id == "cross" else ["rustle", -8.0]


func face_point(_p: Dictionary) -> Vector3:
	return to_global(Vector3(0, 0.1, 0))


func marker(id: String, k: int) -> Vector3:
	if id.begins_with("log"):
		var i := int(id.substr(4))
		return to_global(Vector3(_log_x(i) + _log_roll(i, k + 1 if k < 2 else 2), 0.3, 0.0))
	if id == "launch":
		return to_global(Vector3(0, 0.4, lerpf(0.6, -0.6, k / 2.0)))
	return super(id, k)


func _log_roll(i: int, k: int) -> float:
	## How far out a deck log still lies after k of its steps: set on the
	## rollers beside the others, rolled down against them, then squared up.
	var out := signf(_log_x(i)) if _log_x(i) != 0.0 else 1.0
	return out * ([0.0, 0.95, 0.3, 0.0][clampi(k, 0, 3)])


func _log_x(i: int) -> float:
	return (i - (LOGS - 1) * 0.5) * LOG_GAP


func can_tear_down() -> bool:
	return not preview and rider == null and biter == null and hauled_by == null


func _on_torn_down() -> void:
	## Its sacks and whatever rode on it end up where you stand, not in the water.
	var at := drop_point()
	var k := 0
	for s in sacks:
		if s != null and is_instance_valid(s):
			s.global_position = Vector3(at.x + 0.8 * (k % 2) - 0.4, at.y - 0.05, at.z - 1.2 - 0.8 * (k / 2))
			s.rotation = Vector3(0, s.rotation.y, 0)
			k += 1
	if cargo and is_instance_valid(cargo):
		cargo.global_position = Vector3(at.x + 1.4, at.y, at.z - 1.0)
		cargo.rotation = Vector3(0, cargo.rotation.y, 0)


# --- Where things stand -------------------------------------------------------------------

func floor_top(p: Vector3) -> float:
	## The height of the deck at p, once it floats and p is up at it; else -INF.
	if preview or not complete():
		return -INF
	var l := to_local(p)
	if absf(l.x) > HALF.x or absf(l.z) > HALF.y or l.y < -0.8 or l.y > 3.0:
		return -INF
	if beached():
		return to_global(Vector3(l.x, TOP, l.z)).y  # it leans with the ground
	return global_position.y + TOP


func over(p: Vector3, margin := 0.0) -> bool:
	var l := to_local(p)
	return absf(l.x) <= HALF.x + margin and absf(l.z) <= HALF.y + margin


func covers(p: Vector3, margin := 0.0) -> bool:
	return over(p, margin)


func stand_global() -> Vector3:
	return to_global(STAND)


func free_spot(near: Vector3) -> int:
	## The free sack spot nearest `near` (global), or -1 with all four taken.
	_drop_gone()
	var best := -1
	for i in SPOTS.size():
		if sacks[i] == null and (best < 0 or to_global(SPOTS[i]).distance_to(near) < to_global(SPOTS[best]).distance_to(near)):
			best = i
	return best


func lash_sack(s: Node3D, spot: int) -> void:
	sacks[spot] = s
	_sack_yaw[spot] = _deck_yaw(s)
	_carry()


func takes(c: Node3D) -> bool:
	## Whether this is something that rides in the middle of the deck.
	for g in CARGO_GROUPS:
		if c.is_in_group(g):
			return true
	return false


func has_room_for(c: Node3D) -> bool:
	_drop_gone()
	return cargo == null or cargo == c


func cargo_point() -> Vector3:
	return to_global(CARGO_AT)


func stow(c: Node3D) -> void:
	## Something just set down on the deck rides from now on. A pot that went
	## onto a fire beside the raft, or a log that joined a pile, stays there.
	if not is_instance_valid(c) or c.is_queued_for_deletion() or c.get("hauled_by") != null or c.get("fire") != null:
		return
	cargo = c
	_cargo_yaw = _deck_yaw(c)
	_carry()


func _deck_yaw(n: Node3D) -> float:
	## Its heading relative to the raft's.
	return wrapf(n.rotation.y - _yaw, -PI, PI)


func _on_deck(deck_yaw: float) -> Vector3:
	## The rotation of something lying at `deck_yaw` on the deck: it turns with
	## the raft and tilts with it. Its y stays its true heading, for saving.
	var t := Basis(Vector3.UP, -deck_yaw) * Vector3(tilt.y, 0, -tilt.x)
	return Vector3(t.x, wrapf(_yaw + deck_yaw, -PI, PI), t.z)


func load_kg() -> float:
	## What rides on it: the sacks' contents and the hauled thing.
	var kg := 0.0
	for s in sacks:
		if s != null and is_instance_valid(s):
			kg += s.inv.weight() + Items.weight(s.sack_id)
	if cargo and is_instance_valid(cargo):
		kg += _cargo_kg()
	return kg


func _cargo_kg() -> float:
	if cargo.get("mass") != null:
		return float(cargo.mass)
	return 20.0


func rest_tilt() -> Vector2:
	## How it lists at rest under what is lashed to its corners.
	var t := Vector2.ZERO
	for i in SPOTS.size():
		var s = sacks[i]
		if s != null and is_instance_valid(s):
			var kg: float = s.inv.weight()
			t += Vector2(SPOTS[i].x, SPOTS[i].z) * kg / 500.0
	return t.limit_length(0.2)


func depth_at(p: Vector3) -> float:
	return _water() - _ground(p)


func beached() -> bool:
	## Lying on dry land.
	return not tied and depth_at(global_position) <= 0.0


func _surface(p: Vector3) -> float:
	## What would hold it up at p: the water, or the ground above it.
	return maxf(_water(), world.ground_height(p.x, p.z) if world and world.has_method("ground_height") else -INF)


func _settle() -> void:
	## Its height: afloat, or lying on the ground and leaning with it.
	if tied != _line_tied:
		_line_tied = tied
		if complete() and not preview:
			_rebuild.call_deferred()
	if tied:
		_rest_at = Vector3.INF
		_bed = _water()
		_slope = Vector2.ZERO
	else:
		var key := Vector3(global_position.x, _yaw, global_position.z)
		if key != _rest_at:
			_rest_at = key
			var b := Basis(Vector3.UP, _yaw)
			var right := _surface(global_position + b * Vector3(HALF.x, 0, 0))
			var left := _surface(global_position + b * Vector3(-HALF.x, 0, 0))
			var stern := _surface(global_position + b * Vector3(0, 0, HALF.y))
			var bow := _surface(global_position + b * Vector3(0, 0, -HALF.y))
			_bed = maxf(_surface(global_position), maxf((right + left) * 0.5, (bow + stern) * 0.5))
			_slope = Vector2(atan2(left - right, HALF.x * 2.0), atan2(bow - stern, HALF.y * 2.0)).limit_length(SLOPE_MAX)
	global_position.y = _bed + RIDE


func _drop_gone() -> void:
	## Lets go of what was used up, lifted off in someone's arms or slid onto
	## a handcart: it no longer rides here.
	for i in sacks.size():
		if sacks[i] != null and _gone(sacks[i]):
			sacks[i] = null
	if cargo != null and _gone(cargo):
		cargo = null


func _gone(n) -> bool:
	return not is_instance_valid(n) or n.is_queued_for_deletion() or n.get("hauled_by") != null or _on_cart(n)


func _on_cart(n: Node) -> bool:
	return get_tree().get_nodes_in_group("handcarts").any(func(c): return n in c.cargo)


func _adopt() -> void:
	## Sacks and one hauled thing set down on the deck are lashed on, and ride
	## with it from then on (after a load, too: they were saved where they rode).
	_drop_gone()
	if hauled_by != null:
		return  # dragged over something lying on the ground, it doesn't pick it up
	for c in get_tree().get_nodes_in_group("handcarts"):
		c.settle_load()  # after a load, what lies on a cart here is the cart's
	var dry := beached()
	for s in get_tree().get_nodes_in_group("stashes"):
		if s in sacks or _gone(s) or not over(s.global_position, 0.1) \
				or absf(s.global_position.y - (global_position.y + TOP)) > 0.7 or (dry and not _up_on_deck(s)):
			continue
		var spot := free_spot(s.global_position)
		if spot >= 0:
			sacks[spot] = s
			_sack_yaw[spot] = _deck_yaw(s)
	if cargo == null:
		for g in CARGO_GROUPS:
			for n in get_tree().get_nodes_in_group(g):
				if n in sacks or _gone(n) or not over(n.global_position, -0.1) \
						or absf(n.global_position.y - (global_position.y + TOP)) > 0.9 or (dry and not _up_on_deck(n)):
					continue
				cargo = n
				_cargo_yaw = _deck_yaw(n)
				return


func _up_on_deck(n: Node3D) -> bool:
	## On the deck, not lying on the ground it is beached on.
	return to_local(n.global_position).y > TOP - 0.15


func _carry() -> void:
	## Keeps what rides on it where it is lashed, turning and tilting with the deck.
	for i in sacks.size():
		var s = sacks[i]
		if s != null and is_instance_valid(s):
			s.global_position = to_global(SPOTS[i] + Vector3(0, -0.05, 0))
			s.rotation = _on_deck(_sack_yaw[i])
	if cargo and is_instance_valid(cargo):
		cargo.global_position = to_global(CARGO_AT)
		cargo.rotation = _on_deck(_cargo_yaw)


# --- Afloat --------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if preview or not complete():
		return
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.5
		_adopt()
		if _retie:
			_retie = false
			_move_to_berth()
	else:
		_drop_gone()
	if rider and (not is_instance_valid(rider) or rider.riding != self):
		rider = null
	if rider == null:
		push = Vector3.ZERO
	var mass := 1.0 + load_kg() / LOAD_REF
	if push.length() > 0.05 and tied:
		tied = false
		Game.notify("You cast off.")
	if tied or hauled_by != null or beached():
		vel = Vector3.ZERO
	else:
		var deep := depth_at(global_position) > 1.6
		if push.length() > 0.05:
			vel = vel.move_toward(push * SPEED * (0.85 if deep else 1.0), ACCEL / mass * delta)
		else:
			vel *= maxf(1.0 - DRAG * delta, 0.0)
		if world and world.get("wind") is Vector3 and not grounded:
			vel += world.wind * WIND_PUSH / mass * delta
		var step := Vector3(vel.x, 0, vel.z) * delta
		if step.length() > 0.0001:
			if _hits_dock(global_position + step):
				# Bumps off the piles: it can't pass under a dock.
				if vel.length() > 0.6:
					Sfx.play_at("hit", global_position, -8.0, 0.2)
				vel = -vel * 0.15
			elif depth_at(global_position + step) <= 0.0:
				if not grounded and rider and vel.length() > 0.4:
					Game.notify("The raft runs up on the land. Step off (E) and you can drag it (C).")
				grounded = true
				vel = Vector3.ZERO
			else:
				grounded = false
				global_position += step
			if vel.length() > 0.4:
				_yaw = lerp_angle(_yaw, atan2(-vel.x, -vel.z), minf(TURN / mass * delta, 1.0))
	_settle()
	_update_bite(delta)
	# The deck eases back to how it lists at rest.
	var rest := _slope + (Vector2.ZERO if beached() else rest_tilt())
	if bite_corner >= 0 and biter != null:
		var c: Vector3 = CORNERS[bite_corner]
		rest += Vector2(signf(c.x), signf(c.z)) * (0.3 if bite_missed else 0.17)
	_tilt_v += (rest - tilt) * 14.0 * delta
	_tilt_v *= maxf(1.0 - 3.0 * delta, 0.0)
	tilt += _tilt_v * delta
	rotation = Vector3(tilt.y, _yaw, -tilt.x)
	_carry()
	push = Vector3.ZERO


func _hits_dock(at: Vector3) -> bool:
	## Whether the raft, moved to `at`, would run into a dock (its piles and
	## deck, from the bank to its far end; the slipway beside it is open).
	var basis := Basis(Vector3.UP, _yaw)
	for d in Game.docks:
		if not is_instance_valid(d) or d.preview:
			continue
		if d.global_position.distance_to(at) > d.LEN + 4.0:
			continue
		for c in CORNERS + [Vector3(0, 0, -HALF.y), Vector3(0, 0, HALF.y), Vector3(-HALF.x, 0, 0), Vector3(HALF.x, 0, 0), Vector3.ZERO]:
			if d.covers(at + basis * c, 0.1) and not d.covers(global_position + basis * c, 0.1):
				return true
	return false


func out_on_water() -> bool:
	## Ridden away from the dock: no sleeping or saving here.
	return complete() and not tied


# --- Getting on and off ----------------------------------------------------------------------

func prompt(player: Node) -> String:
	if preview:
		return ""
	if not complete():
		return super(player)
	if player and player.riding == self:
		return "Step off the raft [E]%s" % ("" if _holds_pole() else "   (hold a raft pole to move it)")
	if player and player.hauling:
		return ""
	if beached():
		return "Drag the raft [E]"
	return "Board the raft [E]   Drag it [C]"


func interact(player: Node) -> void:
	if preview:
		return
	if not complete():
		super(player)
		return
	if player.riding == self:
		leave(player)
	elif beached():
		craft_interact(player)
	else:
		board(player)


func _holds_pole() -> bool:
	return "pole" in Items.def(Game.inventory.held_id()).get("tags", [])


func board(player: Node3D) -> void:
	if rider != null or hauled_by != null or player.hauling or player.grabbed_by:
		return
	rider = player
	player.riding = self
	player.velocity = Vector3.ZERO
	player.global_position = stand_global()
	Sfx.play("step", -4.0)
	if not _holds_pole():
		Game.notify("You step onto the raft. Hold a raft pole to move it.")
	elif Game.hints_seen.get("raft", false) == false:
		Game.hints_seen["raft"] = true
		Game.notify("Pole the raft along with the movement keys. If jaws clamp on a corner, strike them: a jab of the pole will do. E steps off.")


func leave(player: Node3D) -> void:
	## Onto a finished dock close by (which ties it up), into the shallows
	## beside it, or over the side.
	if biter != null:
		Game.notify("Not with its jaws on the raft!")
		return
	var dock := _dock_near()
	rider = null
	player.riding = null
	vel = Vector3.ZERO
	if dock:
		tie_up(dock)
		player.global_position = dock.deck_point(global_position) + Vector3(0, 0.05, 0)
		Game.notify("You tie the raft up at the dock.")
	else:
		var best := Vector3.INF
		for i in 12:
			var a := TAU * i / 12.0
			var q := global_position + Vector3(cos(a), 0, sin(a)) * (HALF.y + 0.9)
			var g := _ground(q)
			if not best.is_finite() or g > best.y:
				best = Vector3(q.x, g, q.z)
		player.global_position = Vector3(best.x, maxf(best.y, _water() - 1.3) + 0.05, best.z)
		if depth_at(best) > 1.25:
			Game.notify("You slip over the side into deep water.")
	Sfx.play("step", -4.0)


func _dock_near() -> Node3D:
	for d in Game.docks:
		if is_instance_valid(d) and d.complete() and d.berth().distance_to(global_position) < TIE_REACH:
			return d
	for h in Game.houses:
		if is_instance_valid(h) and h.has_method("berth") and h.complete() and h.berth().distance_to(global_position) < TIE_REACH:
			return h
	return null


func _move_to_berth() -> void:
	## A raft saved tied up near a dock house goes to where its berth is now
	## (the berth moved to the foot of the water stairs).
	for h in Game.houses:
		if is_instance_valid(h) and h.has_method("berth") and h.complete():
			var d: float = h.berth().distance_to(global_position)
			if d > 0.05 and d < TIE_REACH:
				tie_up(h)
				return


func _mooring_at() -> Vector3:
	## The mooring post it lies tied up by (local, where the line goes round
	## it), or INF if there is none near.
	if not is_inside_tree():
		return Vector3.INF
	for d in Game.docks + Game.houses:
		if is_instance_valid(d) and d.has_method("mooring_point") and d.built.has("mooring"):
			var at: Vector3 = to_local(d.mooring_point())
			if Vector2(at.x, at.z).length() < 3.5:
				return at
	return Vector3.INF


func tie_up(dock: Node3D) -> void:
	tied = true
	_line_tied = false  # drawn again, to the post here
	grounded = false
	vel = Vector3.ZERO
	global_position = dock.berth()
	_yaw = dock.rotation.y
	rotation.y = _yaw
	_carry()


func tip_in(player: Node3D) -> void:
	## The corner goes under and you with it.
	rider = null
	player.riding = null
	var c: Vector3 = CORNERS[maxi(bite_corner, 0)]
	var at := to_global(c * 1.5)
	player.global_position = Vector3(at.x, _water() - 1.2, at.z)
	player.velocity = Vector3.ZERO
	Sfx.play_at("splash", at, 2.0)


# --- Dragging it -------------------------------------------------------------------------

func wants_craft() -> bool:
	## C beside it, launched, drags it.
	return not preview and complete() and rider == null


func craft_interact(player: Node) -> void:
	if player.riding != null or player.grabbed_by:
		return
	if biter != null:
		Game.notify("Not with its jaws on the raft!")
		return
	if player.water_depth() > WADE:
		Game.notify("You can't drag the raft while you're out of your depth.")
		return
	player.start_haul(self)


func can_haul() -> bool:
	return not preview and complete() and rider == null and biter == null


func haul_mode() -> String:
	return "pull"


func haul_name() -> String:
	return "raft"


func haul_radius() -> float:
	return HITCH


func haul_yaw() -> float:
	return 0.0


func haul_lift() -> float:
	return 0.0


func haul_prompt(_player: Node) -> String:
	return "Let go of the raft [E]"


func haul_speed() -> float:
	## Slow over land, slower loaded; afloat it all but tows itself.
	var k := lerpf(0.6, 0.35, clampf(load_kg() / 300.0, 0.0, 1.0))
	return k if beached() else maxf(k, 0.7)


func set_hauled(by: Node3D) -> void:
	hauled_by = by
	vel = Vector3.ZERO
	grounded = false
	if by != null:
		tied = false
	_body.collision_layer = 0 if by != null else 1   # it never shoves who drags it
	_outline.collision_layer = 0 if by != null else 2
	_settle()
	_carry()


func haul_follow(p: Node3D) -> void:
	## Trails behind whoever drags it. Where it can't go it stays, and holds
	## them back at arm's length.
	if p.water_depth() > WADE:
		p.put_down(true)
		Game.notify("It's too deep to stand: you let go of the raft.")
		return
	var to := p.global_position - global_position
	to.y = 0.0
	var d := to.length()
	if d < 0.01:
		return
	var dir := to / d
	if d > HITCH:
		var want := p.global_position - dir * HITCH
		if _can_drag(want, dir):
			global_position = Vector3(want.x, global_position.y, want.z)
			_yaw = lerp_angle(_yaw, atan2(-dir.x, -dir.z), 0.15)
		elif d > HITCH + 0.2:
			p.global_position = Vector3(global_position.x + dir.x * (HITCH + 0.2), p.global_position.y, global_position.z + dir.z * (HITCH + 0.2))
			if Time.get_ticks_msec() / 1000.0 - _blocked_said > 6.0:
				_blocked_said = Time.get_ticks_msec() / 1000.0
				Game.notify("The raft won't go that way: it's too steep, or something is in the way.")
	_settle()


func _can_drag(at: Vector3, dir: Vector3) -> bool:
	if _hits_dock(at):
		return false
	for h in Game.houses:
		if is_instance_valid(h) and not h.preview and h.covers(at, 0.6) and not h.covers(global_position, 0.6):
			return false
	var rise := _surface(at + dir * 0.5) - _surface(at)
	return not is_finite(rise) or absf(rise) / 0.5 <= STEEP


# --- Bites -------------------------------------------------------------------------------------

func corner_global(i: int) -> Vector3:
	var g := to_global(CORNERS[i])
	g.y = _water()
	return g


func can_be_bitten() -> bool:
	## Whether a bite may begin out here, now: not within BITE_GAP of the last.
	if rider == null or tied or grounded or bite_cd > 0.0 or bite_corner >= 0 or not Game.hostile():
		return false
	if Game.safe(global_position) or depth_at(global_position) < BITE_DEPTH:
		return false
	return not (world and float(world.get("_frenzy_left")) > 0.0)  # a baitbox off the side has them all busy


func nearest_corner(p: Vector3) -> int:
	var best := 0
	for i in CORNERS.size():
		if corner_global(i).distance_squared_to(p) < corner_global(best).distance_squared_to(p):
			best = i
	return best


func call_off_bite(c: Node3D) -> void:
	## The one that was coming up for a corner gave it up.
	if bite_from == c and biter == null:
		end_bite(false)


func bite_chance() -> float:
	## The chance a second of a bite beginning, out here, now.
	if not can_be_bitten():
		return 0.0
	var c: float = BITE_RATE[1 if Game.is_night() else 0]
	if Game.inventory.count("raw_meat") > 0 or rider.vitals.bleeding():
		c *= 1.5
	return c


func _update_bite(delta: float) -> void:
	bite_cd = maxf(bite_cd - delta, 0.0)
	if bite_corner < 0:
		_roll_t += delta
		if _roll_t >= 1.0:
			_roll_t = 0.0
			var roll := next_bite if next_bite >= 0.0 else _rng.randf()
			if roll < bite_chance():
				next_bite = -1.0
				warn_bite(_rng.randi() % CORNERS.size())
		return
	if Game.safe(global_position) or rider == null:
		end_bite(false)  # it breaks off at the edge of safe water
		return
	bite_t -= delta
	if biter == null:
		# The warning: rings spreading round a corner, a dark shape rising.
		if int(bite_t * 2.0) != int((bite_t + delta) * 2.0) and world:
			ThrownRock.ripple(world, corner_global(bite_corner))
		if bite_t <= 0.0:
			_bite()
		return
	if not is_instance_valid(biter) or biter.dead:
		end_bite(true)
		return
	if bite_t > 0.0:
		return
	if not bite_missed:
		bite_missed = true
		bite_t = BITE_SECOND
		_tilt_v += Vector2(signf(CORNERS[bite_corner].x), signf(CORNERS[bite_corner].z)) * 1.2
		if rider:
			rider.shake(0.8)
		Sfx.play_at("splash", corner_global(bite_corner), 2.0)
		Game.notify("It drags the %s corner under! Strike it!" % CORNER_NAMES[bite_corner])
		return
	# Held too long: over you go, and it has you.
	var b := biter
	var p := rider
	tip_in(p)
	biter = null
	bite_corner = -1
	bite_cd = BITE_GAP
	b.end_raft_bite(false)
	Game.notify("The raft tips and you go into the water!")
	if Game.hostile() and not p.vitals.dead:
		b.attack_now(p)


func warn_bite(corner: int, from: Node3D = null) -> void:
	bite_corner = corner
	bite_from = from
	biter = null
	bite_missed = false
	bite_t = BITE_WARN
	if world:
		ThrownRock.ripple(world, corner_global(corner))
	Game.notify("Rings spread on the water. A dark shape is circling the raft.")


func _bite() -> void:
	## Jaws clamp on the corner: the nearest big amphibian lying idle, or one
	## that was following unseen.
	var at := corner_global(bite_corner)
	var b: Node3D = null
	if bite_from != null and is_instance_valid(bite_from) and not bite_from.dead and bite_from.state == "feint":
		b = bite_from
	bite_from = null
	for c in Game.creatures if b == null else []:
		if is_instance_valid(c) and not c.dead and c.def.behavior in ["ambusher", "lurker"] and c.state in ["hide", "lurk"] \
				and c.global_position.distance_to(at) < 45.0 and (b == null or c.global_position.distance_to(at) < b.global_position.distance_to(at)):
			b = c
	if b == null and world and world.has_method("spawn_amphibian"):
		b = world.spawn_amphibian("uranocentrodon", "hide", Vector3(at.x, _ground(at), at.z), Vector3(at.x, _ground(at), at.z))
		b.home = b.global_position
	if b == null:
		end_bite(false)
		return
	biter = b
	bite_missed = false
	bite_t = BITE_WINDOW
	b.start_raft_bite(self, bite_corner)
	_tilt_v += Vector2(signf(CORNERS[bite_corner].x), signf(CORNERS[bite_corner].z)) * 1.0
	if rider:
		rider.shake(0.6)
	Sfx.play_at("roar", at, 2.0, 0.05)
	Sfx.play_at("splash", at, 2.0)
	Game.notify("Jaws clamp on the %s corner! Strike it before it drags you under!" % CORNER_NAMES[bite_corner])


func bite_hit(c: Node3D) -> void:
	## The biter was struck in time: it lets go.
	if c != biter:
		return
	end_bite(true)
	Game.notify("It lets go and sinks away. The raft rights itself.")
	Game.crafted.emit("raft_bite_beaten")


func end_bite(struck: bool) -> void:
	var b := biter
	biter = null
	bite_from = null
	bite_corner = -1
	bite_missed = false
	bite_cd = BITE_GAP
	if b and is_instance_valid(b) and not b.dead:
		b.end_raft_bite(struck)


# --- Looks -------------------------------------------------------------------------------------

func _outline_shapes() -> Array:
	return [_box_shape(Vector3(HALF.x * 2.0, 0.5, HALF.y * 2.0), Vector3(0, 0.1, 0))]


func _shapes(id: String) -> Array:
	## Once launched, its deck can be walked on (from a dock house's water
	## stairs, or the shallows) as well as boarded.
	if id == "launch":
		return [_box_shape(Vector3(HALF.x * 2.0, 0.2, HALF.y * 2.0), Vector3(0, TOP - 0.1, 0))]
	return []


func _pieces(id: String, _k: int) -> Array:
	var out := []
	var cal: Color = Items.def("board_calamites").color
	if id.begins_with("log"):
		var i := int(id.substr(4))
		var x := _log_x(i) + _log_roll(i, _k)
		var skew := 0.12 if _k == 2 else 0.0   # rolled down, not yet squared up
		var stripped: bool = built.get(id, {}).has("log_stripped")
		var half := Vector3(sin(skew), 0, cos(skew)) * HALF.y
		out.append_array(_log_pieces(0, Vector3(x, 0.04, 0) - half, Vector3(x, 0.04, 0) + half, Assets.LOG_R, stripped))
		return out
	match id:
		"cross":
			for j in 3:
				# Laid a little askew until the last step squares them up.
				var skew := 0.0 if _k >= 4 else 0.06 * (j - 1) + 0.03
				out.append(_box(j, Vector3(0, 0.2, (j - 1) * 0.72), Vector3(HALF.x * 2.0, 0.045, 0.2), cal * _shade(j), "wood", Basis(Vector3.UP, skew)))
		"lashing":
			for j in 6:
				var x := _log_x(j)
				for z in [-0.72, 0.72]:
					out.append_array(_lash(j, Vector3(x, 0.1, z), Vector3.BACK, Assets.LOG_R + 0.03))
			out.append_array(_lash(6, Vector3(_log_x(0), 0.1, 0), Vector3.BACK, Assets.LOG_R + 0.035))
			out.append_array(_lash(7, Vector3(_log_x(5), 0.1, 0), Vector3.BACK, Assets.LOG_R + 0.035))
		"line":
			# Slack from the corner to the post it is tied up at; coiled on the
			# corner of the deck once cast off.
			var from := Vector3(-HALF.x + 0.05, 0.22, -HALF.y + 0.1)
			var post := _mooring_at() if tied else Vector3.INF
			if post.is_finite():
				var low := (from + post) * 0.5 - Vector3(0, 0.06 * from.distance_to(post), 0)
				out.append(_cyl(0, from, low, 0.012, Assets.CORD, "fiber", -1.0, 5))
				out.append(_cyl(1, low, post, 0.012, Assets.CORD, "fiber", -1.0, 5))
			else:
				for j in 3:
					var y := TOP + 0.01 + j * 0.022
					out.append(_cyl(mini(j, 1), from + Vector3(0.14, y - from.y, 0.14), from + Vector3(0.14, y - from.y + 0.018, 0.14), 0.12 - j * 0.012, Assets.CORD * (1.0 - 0.08 * (j % 2)), "fiber", -1.0, 12))
			out.append_array(_lash(1, Vector3(-HALF.x + 0.08, 0.22, -HALF.y + 0.12), Vector3.UP, 0.05))
		"launch":
			for j in 3:
				out.append({"s": j, "t": "cyl", "a": Vector3(0, 0.26, 0.6 - j * 0.6), "b": Vector3(0, 0.262, 0.6 - j * 0.6), "r": 0.001, "r1": 0.001,
						"col": cal, "slot": "wood", "sides": 3, "caps": false})
	return out


# --- Saving ---------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var d := super()
	d["yaw"] = _yaw
	d["tied"] = tied
	d["tilt"] = [tilt.x, tilt.y]   # what lies on its deck was saved where it leans
	return d


func from_dict(d: Dictionary) -> void:
	super(d)
	_yaw = float(d.get("yaw", 0.0))
	tied = bool(d.get("tied", true))
	_retie = tied
	var t = d.get("tilt", [])
	if t is Array and t.size() == 2:
		tilt = Vector2(float(t[0]), float(t[1])).limit_length(1.0)
	rotation = Vector3(tilt.y, _yaw, -tilt.x)
