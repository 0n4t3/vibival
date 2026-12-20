extends Node3D
## Crafting by hand on the ground (the "hand" tier). The player kneels and
## lays items from the inventory onto the ground in front of them; what is
## laid out decides what can be made. Making it is a short hands-on step done
## with the mouse on the 3D workpiece:
##   twist  hold the left button and roll the work back and forth (cordage, torches)
##   steps  click the glowing marker once per step (lashing, coiling, weaving)
##   knap   strike cells off a 5x5 chert slab resting on a flat stone anvil
##   peck   knock the high spots off a rough anvil boulder's face (heavy_stone.gd)
##
## At a workbench (`bench`, see workbench.gd) the spot lies on its top instead
## of the ground, and "bench" tier recipes can be made there as well as
## everything made by hand; a recipe with `rack` needs that tool hanging on the
## bench's rack (or, with `rack_or_bag`, laid out or in your bag: the spindle
## for string). A recipe with `build` (the workbench itself) puts up what it
## makes in front of you rather than giving you an item.
##
## Kneeling at a medium or large carcass (`carcass`) also offers the next
## butchering stage for it (Items.BUTCHERING), done with steps on the body.
## Kneeling at a standing tree (`tree`), a felled trunk or a loose log (`wood`)
## offers what an axe can do to it (Items.WOODWORK), done with steps on the wood.
##
## At a house site (`house`, see house.gd) it offers the house's next part
## instead, built from materials in your bag with steps clicked on the house
## itself (a stilt from the Calamites log you carried there, `house_log`).
##
## Kneeling at a fish trap or a snare (`trap`, see trap.gd) offers to bait it
## with any bait laid out, one click on the trap itself.
##
## Kneeling at a dug hole (`plot`, see plot.gd) offers to bury whatever is laid
## out in it (with compost too, if that is laid out), clicked into the hole a
## step at a time: set it in, add the compost, fill the hole in over it.
##
## Local space: +Z points back toward the kneeling player, Y is up from the
## ground under the spot.

const Footprint := preload("res://src/world/footprint.gd")
const MeshBuilder := preload("res://src/core/mesh_builder.gd")
const Chunk := preload("res://src/world/chunk.gd")
const Preserves := preload("res://src/core/preserves.gd")

const PICK_PX := 44.0
const KNAP_CELL := 0.06
const TWIST_PER_PX := 0.0011
const WORK := Vector3(0, 0, 0.08)  # where the workpiece lies
const STEEL := Color(0.75, 0.77, 0.80)
const COPPER := Color(0.80, 0.45, 0.20)
const FIBER := Color(0.55, 0.65, 0.30)
const BUILD_AT := Vector3(0, 0, -0.9)  # where a workbench goes up, from the spot
const ZOOM := {"pocket_whetstone": 2.5, "fire_striker": 2.0, "suture_kit": 2.2, "blueprint_outpost": 1.3, "ash_pencil": 2.5, "pencil_core_unfired": 2.0, "blueprint_softwood_house": 1.3, "chart_map": 1.3, "spindle_whorl_unfired": 2.5, "spindle": 1.5}  # small work shown bigger, to see what you do
const FISH_TRAP_SIZE := 0.55  # a fish trap being made at a bench, shown smaller
const CHISEL_LEN := 0.15  # a chisel held upright on a meteorite
const BLUEPRINT_AT := Vector3(0, 0, -0.19)  # where the sheet lies, the pencil in front of it

signal changed
signal finished(id: String)

var where := "swamp"
var tier := "hand"
var player: Node3D
var piles: Array = []          # [{id, n, age}], laid out in PILES order
var recipe: Dictionary = {}    # what is being made, {} while laying out
var progress := 0.0            # twist: 0..1
var steps := 0                 # steps: steps done
var used: Array = []           # [{id, n, age}] taken off the piles for the recipe
var knap_grid: Array = []      # 25 bools: stone still there
var knap_cortex: Array = []    # 25 bools: rind not yet flaked off
var knap_struck := false
var carcass: Node3D = null     # a dead animal being butchered where it lies
var wood: Node3D = null        # a felled trunk or loose log being worked
var tree: Dictionary = {}      # a standing tree being felled (see chunk.gd)
var bench: Node3D = null       # the workbench whose top this is, or null on the ground
var house: Node3D = null       # a house site being built
var house_log: Node3D = null   # the log carried there for its next stilt (hidden meanwhile)
var trap: Node3D = null        # a fish trap or snare being baited
var plot: Node3D = null        # a dug hole something is being planted in
var station: Node3D = null     # a furnace, anvil or meteorite knelt at (metals.md)
const WATER_REACH := 1.6         # water this near can be washed in
const WATER_UP := 1.0            # and no further below you than this
var station_kind := ""         # "furnace", "anvil", "boulder" (an anvil stone still rough), "meteorite", or "water" (looking at the water)

var _piles: Array = []         # pile nodes
var _work: MeshInstance3D
var _inside: MeshInstance3D  # what is put in a furnace, heaped in its mouth
var _on_whetstone := false   # ground on the anvil's own seated whetstone
var _marker: MeshInstance3D
var _hammer: MeshInstance3D
var _stroke: MeshInstance3D      # the tool being sharpened, drawn along the stone
var _stroke_k := -1              # the step its stroke was last played for
var _stroke_t := 1.0             # how far through that stroke (0..1)
var _stroke_stone := Vector2.ZERO  # the stone under it: half its length, height of its face
var _pour_tilt := 0.0           # a washing pan tipped to pour the light grit off
var _hammer_at := Vector3.ZERO  # where the striker comes down, from WORK (its face on the work)
var _rng := RandomNumberGenerator.new()
var _shown := -1.0             # twist progress the workpiece was built for
var _roll := 0.0               # twist: how far the work has been rolled (radians)
var _roll_shown := 0.0
var _thump := 0.0              # animation after each step
var _t := 0.0
var _marker_size := 1.0
var _cold_step := false        # the last blow left the furnace short of melting heat
var _wasted := false           # the last peck fell on flat stone


static func piles_layout() -> Array:
	## Pile spots in an arc behind the workpiece.
	var out := []
	for i in 8:
		var a := deg_to_rad(lerpf(-168.0, -12.0, i / 7.0))
		out.append(Vector3(cos(a) * 0.5, 0, sin(a) * 0.36 - 0.06))
	return out


func _ready() -> void:
	_work = MeshInstance3D.new()
	_work.position = WORK
	add_child(_work)
	_inside = MeshInstance3D.new()
	add_child(_inside)
	_marker = MeshInstance3D.new()
	var mb := MeshBuilder.new()
	mb.cylinder(Vector3(0, -0.004, 0), Vector3(0, 0.004, 0), 0.03, 0.03, 10, Color(1.0, 0.78, 0.3), Color(-1, 0, 0), "glow")
	mb.cylinder(Vector3(0, -0.005, 0), Vector3(0, 0.005, 0), 0.018, 0.018, 10, Color(0.15, 0.1, 0.0), Color(-1, 0, 0), "glow")
	_marker.mesh = mb.commit(Assets.materials)
	_marker.visible = false
	add_child(_marker)
	_hammer = MeshInstance3D.new()
	_hammer.mesh = Assets.mesh("item_stone")
	_hammer.scale = Vector3.ONE * 0.6
	_hammer.visible = false
	add_child(_hammer)
	_stroke = MeshInstance3D.new()
	_stroke.visible = false
	_work.add_child(_stroke)


func _exit_tree() -> void:
	if _plot_ok():
		plot.show_planting("", false)  # stood up half way: it comes back out


func _process(delta: float) -> void:
	_t += delta
	if carcass and not _carcass_ok():
		# Eaten, rotted away or taken while you knelt there.
		carcass = null
		if recipe.has("butcher"):
			recipe = {}
			_rebuild_work()
		changed.emit()
	if wood and not _wood_ok():
		wood = null
		if recipe.has("wood"):
			recipe = {}
			_rebuild_work()
		changed.emit()
	if house and not _house_ok():
		# Torn down while you worked at it.
		house = null
		recipe = {}
		used.clear()
		if player and player.world and player.world.has_method("close_work"):
			player.world.close_work.call_deferred()
	if trap and not _trap_ok():
		# Taken away while you knelt there (the bait goes back in your bag).
		trap = null
		if player and player.world and player.world.has_method("close_work"):
			player.world.close_work.call_deferred()
	if plot and not _plot_ok():
		# Filled itself in while you knelt there (what you laid out comes back).
		plot = null
		if player and player.world and player.world.has_method("close_work"):
			player.world.close_work.call_deferred()
	_thump = maxf(_thump - delta * 4.0, 0.0)
	if _stroke.visible and _stroke_t < 1.0 and not Game.dev.has("work-stroke"):
		_stroke_t = minf(_stroke_t + delta / STROKE_TIME, 1.0)
		_pose_stroke()
	if _marker.visible:
		_marker.scale = Vector3.ONE * _marker_size * (1.0 + 0.2 * sin(_t * 6.0))
	if house and _marker.visible and player and player.camera:
		# Big enough to see across the site, and turned to face you.
		var to: Vector3 = player.camera.global_position - _marker.global_position
		var y := to.normalized()
		var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
		var size := clampf(to.length() * 1.1, 2.5, 6.0) * (1.0 + 0.2 * sin(_t * 6.0))
		_marker.global_basis = Basis(x, y, x.cross(y)).scaled(Vector3.ONE * size)
	if _hammer.visible:
		_hammer.position = _work.position + _hammer_at + Vector3(0.02, 0.03 + 0.14 * (1.0 - _thump), 0)


# --- Laying out ---------------------------------------------------------------------

func lay(i: int, n := 1) -> int:
	## Lays up to n items from inventory slot i on the ground. Returns how many.
	if not recipe.is_empty():
		return 0
	if house:
		Game.notify("Building takes the materials straight from your bag.")
		return 0
	var s = Game.inventory.slots[i]
	if s == null:
		return 0
	var keep: bool = s.has("data") and (Items.def(s.id).get("preserves", false) or Items.def(s.id).get("lays_out", false))
	if s.has("data") and not keep:
		if s.data.has("bait"):
			Game.notify("This rod is already baited.")
		elif Items.def(s.id).has("uses"):
			# A worn tool (a used mould, a pencil): it works from the bag.
			Game.notify("The %s works from your bag: no need to lay it out." % Items.item_name(s.id).to_lower())
		else:
			Game.notify("Keep the %s in your bag." % Items.item_name(s.id).to_lower())
		return 0
	var p := _pile_of(s.id)
	if p < 0 and piles.size() >= piles_layout().size():
		Game.notify("There's no room to lay out more here.")
		return 0
	var took: Dictionary = Game.inventory.take(i, mini(n, s.n))
	# A preserving pot keeps what is in it (its own pile, never merged).
	_add_pile(took.id, took.n, took.age, s.data if keep else {})
	Sfx.play("pickup", -10.0)
	_rebuild_piles()
	changed.emit()
	return took.n


func take_back(p: int, n := 1) -> void:
	## Picks up to n items off pile p.
	if p < 0 or p >= piles.size():
		return
	var pile: Dictionary = piles[p]
	var k: int = mini(n, pile.n)
	_give(pile.id, k, pile.age, pile.get("data", {}))
	pile.n -= k
	if pile.n <= 0:
		piles.remove_at(p)
	Sfx.play("pickup", -10.0)
	_rebuild_piles()
	changed.emit()


func return_all() -> void:
	## Everything laid out goes back into the inventory, and work in hand is
	## put down (a half-knapped stone is lost).
	cancel()
	if house_log and is_instance_valid(house_log):
		# The log you carried here is back in your arms.
		house_log.visible = true
		if player:
			player.hauling = house_log
		house_log = null
	for pile in piles:
		_give(pile.id, pile.n, pile.age, pile.get("data", {}))
	piles.clear()
	_rebuild_piles()
	changed.emit()


func laid(id: String) -> int:
	## How many laid out will do for `id` (any tree's board for "board").
	var n := 0
	for pile in piles:
		if Items.counts_as(pile.id, id):
			n += pile.n
	return n


func _pile_of(id: String) -> int:
	## The pile of `id` more can go on (never one with its own data).
	for p in piles.size():
		if piles[p].id == id and not piles[p].has("data"):
			return p
	return -1


func _add_pile(id: String, n: int, age: float, data := {}) -> void:
	if not data.is_empty():
		if piles.size() >= piles_layout().size():
			_give(id, n, age, data)
		else:
			piles.append({"id": id, "n": n, "age": age, "data": data})
		return
	var p := _pile_of(id)
	if p < 0:
		if piles.size() >= piles_layout().size():
			_give(id, n, age)
			return
		piles.append({"id": id, "n": 0, "age": age})
		p = piles.size() - 1
	var pile: Dictionary = piles[p]
	pile.age = maxf(pile.age, age) if pile.n > 0 else age
	pile.n += n


func _take_pile(id: String, n: int) -> Array:
	## Takes n that will do for `id` off the piles (exact ones first): the
	## stacks taken, [{id, n, age}].
	var out := []
	var order := piles.filter(func(p): return p.id == id) + piles.filter(func(p): return p.id != id and Items.counts_as(p.id, id))
	for pile in order:
		if n <= 0:
			break
		var k: int = mini(n, pile.n)
		pile.n -= k
		n -= k
		var u := {"id": pile.id, "n": k, "age": pile.age}
		if pile.has("data"):
			u.data = pile.data
		out.append(u)
		if pile.n <= 0:
			piles.erase(pile)
	return out


func _give(id: String, n: int, age: float, data := {}) -> void:
	## Into the inventory, or onto the ground if every slot is taken.
	var left: int = Game.inventory.add(id, n, age, true, data)
	if left > 0 and player and player.world:
		player.world.spawn_pickup(id, left, to_global(Vector3(0, 0.2, 0.3)), age, true, data)


# --- What can be made ----------------------------------------------------------------

func options() -> Array:
	## The recipes the laid-out items are for: [{recipe, missing}], where
	## missing lists what is still needed (empty when it can be made now).
	if house:
		return house.options(_log_id(), player) if _house_ok() else []
	if trap:
		return trap_options()
	if plot:
		return plot_options()
	var out := []
	var b := butcher_option()
	if not b.is_empty():
		out.append(b)
	out.append_array(wood_options())
	out.append_array(station_options())
	out.append_array(pocket_options())
	for r in Items.recipes_for(where, ["hand", "bench"] if bench else [tier]):
		if bench and r.has("build"):
			continue
		if not Game.knows_recipe(r):
			continue  # needs a rack tool you have never made or held
		if r.has("bait"):
			out.append_array(bait_options(r))
			continue
		if r.in.keys().any(func(id): return laid(id) > 0):
			out.append({"recipe": r, "missing": missing_for(r)})
	return out


func station_options() -> Array:
	## What can be made at the furnace, anvil or meteorite knelt at (recipes
	## `at` it), and at an anvil with a whetstone, sharpening each blunt or worn
	## metal tool you carry.
	var out := []
	if station_kind == "" or station_kind == "water":
		return out
	if station == null or not is_instance_valid(station) or station.is_queued_for_deletion():
		return out
	var shape := shape_option()
	if not shape.is_empty():
		out.append({"recipe": shape, "missing": missing_for(shape)})
	for r in Items.recipes_for(where, ["metal"]):
		if r.get("at", "") == station_kind and (r.in.is_empty() or r.in.keys().any(func(id): return laid(id) > 0)):
			out.append({"recipe": r, "missing": missing_for(r)})
	if station_kind == "anvil":
		var seen := {}
		for i in Game.inventory.SIZE:
			var sl = Game.inventory.slots[i]
			if sl == null or seen.has(sl.id):
				continue
			var edge := int(Items.def(sl.id).get("edge", 0))
			if edge <= 0 or Game.inventory.edge_left(i) >= edge:
				continue
			seen[sl.id] = true
			var r := {"sharpen_tool": sl.id, "out": sl.id, "n": 1, "in": {}, "at": "anvil", "whetstone": true, "act": "steps", "steps": 5, "cat": "Metal",
					"verb": "Sharpen the %s" % Items.item_name(sl.id).to_lower(),
					"label": "Its edge made good again (%s)" % ("blunt now" if Game.inventory.blunt(i) else "%d of %d uses left" % [Game.inventory.edge_left(i), edge]),
					"how": "Click to draw the edge along the wet whetstone, again and again, then hone it fine."}
			out.append({"recipe": r, "missing": missing_for(r)})
	return out


func pocket_options() -> Array:
	## With a pocket whetstone laid out where you kneel, every worn metal edge
	## you carry can be made good. (Rough castings have no edge to grind.)
	var out := []
	if laid("pocket_whetstone") == 0 or station_kind == "anvil":
		return out
	var seen := {}
	for i in Game.inventory.SIZE:
		var sl = Game.inventory.slots[i]
		if sl == null or seen.has(sl.id):
			continue
		var edge := int(Items.def(sl.id).get("edge", 0))
		if edge <= 0 or Game.inventory.edge_left(i) >= edge:
			continue
		seen[sl.id] = true
		var r := {"sharpen_tool": sl.id, "pocket": true, "out": sl.id, "n": 1, "in": {}, "act": "steps", "steps": 10, "cat": "Metal",
				"verb": "Sharpen the %s (pocket whetstone)" % Items.item_name(sl.id).to_lower(),
				"label": "A full edge again (%s)" % ("blunt now" if Game.inventory.blunt(i) else "%d of %d uses left" % [Game.inventory.edge_left(i), edge]),
				"how": "Click to draw the edge along the slip of stone, one side then the other, until it comes up bright."}
		out.append({"recipe": r, "missing": []})
	return out


func shape_option() -> Dictionary:
	## The next stage of shaping the anvil stone knelt at (heavy_stone.gd), or {}.
	if station == null or not station.has_method("advance") or station.stage >= station.SEATED:
		return {}
	var r := {"shape_anvil": station.stage, "out": "anvil_stone", "n": 1, "in": {}, "tools": {"stone": 1}, "at": station_kind, "cat": "Metal"}
	match station.stage:
		station.ROUGH:
			r.merge({"act": "peck", "verb": "Peck the face flat",
					"label": "A rough anvil, lighter to carry (%d high spots to knock off)" % station.high_spots(),
					"how": "Strike the high spots off the boulder's face with a river stone until it is flat."}, true)
		station.PECKED:
			r.merge({"in": {"stone_grit": 2, "pot_dirty": 1}, "act": "steps", "steps": 10, "verb": "Grind the face smooth",
					"label": "A dressed anvil, to work castings, bars and iron on (the pot comes back empty)",
					"how": "Click to rub the grit round the face with a river stone, wetting it as you go."}, true)
		station.GROUND:
			r.merge({"act": "steps", "steps": 6, "verb": "Peck a whetstone seat",
					"label": "A seat cut into the anvil's corner, to hold a whetstone",
					"how": "Click to peck a shallow seat into the anvil's corner."}, true)
	return r


func _station_ok() -> bool:
	return station != null and is_instance_valid(station) and not station.is_queued_for_deletion() \
			and station.get("hauled_by") == null


func bait_options(r: Dictionary) -> Array:
	## Baiting a laid-out (unbaited) fishing rod: one option per kind of bait
	## laid beside it, or one saying bait is missing. Nothing without a rod.
	var rod := "fishing_rod_copper" if laid("fishing_rod_copper") > 0 else "fishing_rod"
	if laid(rod) == 0:
		return []
	var out := []
	for pile in piles:
		if "bait" in Items.def(pile.id).get("tags", []) and not out.any(func(o): return o.recipe.bait == pile.id):
			var b: Dictionary = r.duplicate()
			b.in = {rod: 1, pile.id: 1}
			b.rod = rod
			b.bait = pile.id
			b.verb = "Bait the rod with %s" % Items.item_name(pile.id).to_lower()
			out.append({"recipe": b, "missing": []})
	if out.is_empty():
		out.append({"recipe": r, "missing": ["some bait (meat bait, beetle grubs, rotten food or guts)"]})
	return out


func _trap_ok() -> bool:
	return trap != null and is_instance_valid(trap) and not trap.is_queued_for_deletion() and trap.hauled_by == null


func trap_options() -> Array:
	## Baiting the trap you knelt at: one option per kind of bait laid out, or
	## one saying bait is missing. Bait already in it comes back to you.
	if not _trap_ok():
		return []
	var out := []
	var what: String = trap.trap_name()
	var r := {"trap": trap.kind, "out": trap.kind, "n": 1, "in": {}, "act": "steps", "steps": 1, "cat": "Fishing",
			"verb": "Bait the %s" % what, "label": "Baited, ready for the night",
			"how": "Click the glowing spot to set the bait %s. Whatever comes for it in the night is caught." \
				% ("in the basket" if trap.kind == "fish_trap" else "just past the noose")}
	for pile in piles:
		if "bait" in Items.def(pile.id).get("tags", []) and not out.any(func(o): return o.recipe.in.has(pile.id)):
			var b: Dictionary = r.duplicate()
			b.in = {pile.id: 1}
			b.verb = "Bait the %s with %s" % [what, Items.item_name(pile.id).to_lower()]
			if trap.bait != "":
				b.label = "Swaps out the %s already in it" % Items.item_name(trap.bait).to_lower()
			out.append({"recipe": b, "missing": []})
	if out.is_empty():
		out.append({"recipe": r, "missing": ["some bait (meat bait, beetle grubs, rotten food or guts)"]})
	return out


func _plot_ok() -> bool:
	return plot != null and is_instance_valid(plot) and not plot.is_queued_for_deletion() and plot.open_hole()


func plot_options() -> Array:
	## Planting in the hole you knelt at: for each kind of thing laid out, bury
	## it there; with compost laid out too, bury it with the compost. Only a
	## seed or a root (`plant`, `plant_tree`) grows; anything else is buried
	## for good.
	if not _plot_ok():
		return []
	var out := []
	var compost := laid("compost") > 0
	for pile in piles:
		if pile.id == "compost" or out.any(func(o): return o.recipe.in.has(pile.id)):
			continue
		var def := Items.def(pile.id)
		var grows: bool = def.has("plant") or def.has("plant_tree")
		var what := Items.item_name(pile.id).to_lower()
		var r := {"plot": true, "out": pile.id, "n": 1, "in": {pile.id: 1}, "act": "steps", "steps": 2, "cat": "Farming",
				"verb": ("Plant the %s" if grows else "Bury the %s") % what,
				"label": "Sprouts a day after it is buried" if grows else "Buried for good: only a seed or a root grows",
				"how": "Click the hole to set the %s in it, then again to fill the hole in over it." % what}
		out.append({"recipe": r, "missing": []})
		if compost and grows:
			var c: Dictionary = r.duplicate()
			c.in = {pile.id: 1, "compost": 1}
			c.steps = 3
			c.verb = "Plant the %s with compost" % what
			c.label = "Grows twice as fast, for twice the yield"
			c.how = "Click the hole to set the %s in it, again to put the compost in round it, then again to fill the hole in." % what
			out.append({"recipe": c, "missing": []})
	if out.is_empty():
		var r := {"plot": true, "out": "", "n": 1, "in": {}, "act": "steps", "steps": 2, "cat": "Farming",
				"verb": "Plant something", "label": "", "how": ""}
		out.append({"recipe": r, "missing": ["something to plant (a seed or a root), and compost if you like"]})
	return out


func _plot_step() -> void:
	## One click into the hole: the seed or root goes in, then the compost (if
	## any), then the earth over them; then you stand up.
	if not _plot_ok() or used.is_empty():
		return
	steps += 1
	_thump = 1.0
	var id: String = recipe.out
	var with_compost: bool = recipe.in.has("compost")
	if steps < Items.recipe_steps(recipe):
		plot.show_planting(id, with_compost and steps >= 2)
		Sfx.play("rustle", -8.0)
		_rebuild_work()
		changed.emit()
		return
	var it: Dictionary = used.filter(func(u): return u.id == id)[0]
	plot.bury(id, float(it.get("age", 0.0)), with_compost)
	used.clear()
	recipe = {}
	Sfx.play("step", -4.0)
	Game.crafted.emit("planted")
	var def := Items.def(id)
	if def.has("plant") or def.has("plant_tree"):
		Game.notify("You plant the %s%s. It will sprout in a day." % [Items.item_name(id).to_lower(), " with compost" if with_compost else ""])
	else:
		Game.notify("You bury the %s." % Items.item_name(id).to_lower())
	_rebuild_work()
	changed.emit()
	finished.emit(id)
	if player and player.world and player.world.has_method("close_work"):
		player.world.close_work.call_deferred()


func missing_for(r: Dictionary) -> Array:
	## What is still needed to make a recipe here (empty when it can be made).
	if r.has("house"):
		return house.missing_for(r, _log_id(), player) if house and _house_ok() else ["the house site"]
	var missing := []
	for id in r.in:
		var have := laid(id)
		if have < r.in[id]:
			missing.append("%d %s" % [r.in[id] - have, Items.item_name(id)])
	for id in r.get("tools", {}):
		if laid(id) + Game.inventory.count(id) < r.tools[id]:
			missing.append("a %s to work with" % Items.item_name(id))
	if r.has("tool_tag") and laid_tag(r.tool_tag) == "" and not Game.inventory.has_tag(r.tool_tag):
		missing.append(r.get("tool_why", "a %s to work with" % Items.TAG_TOOLS.get(r.tool_tag, r.tool_tag)))
	var tags_missing := false
	for tag in r.get("tool_tags", []):
		if laid_tag(tag) == "" and not Game.inventory.has_tag(tag):
			tags_missing = true
			if not r.has("tool_why"):
				missing.append("a %s to work with" % Items.TAG_TOOLS.get(tag, tag))
	if tags_missing and r.has("tool_why"):
		missing.append(r.tool_why)
	if r.has("at") and not (r.at == "water" and at_water()):
		if station_kind != r.at:
			missing.append({"furnace": "a finished furnace to work at (kneel at it)", "anvil": "an anvil to work at (kneel at it)",
					"meteorite": "a meteorite to work at", "water": "water within reach to wash it in (kneel at its edge)"}.get(r.at, r.at))
		elif not _station_ok():
			missing.append("the %s, where it stands" % r.at)
		elif r.at == "furnace" and not station.complete():
			missing.append("a finished furnace (it still needs: %s)" % station.next_part().verb.to_lower())
	var shaped: int = int(station.get("stage")) if r.get("at", "") == "anvil" and _station_ok() and station.has_method("advance") else 3
	if r.get("at", "") == "anvil" and not r.has("shape_anvil") and station_kind == "anvil" and shaped < 2:
		missing.append("a dressed anvil (kneel at it to grind its face smooth)")
	elif r.get("whetstone", false) and station_kind == "anvil" and _station_ok() and not station.whetstone:
		missing.append("a whetstone seated in the anvil's corner (%s)" % ("peck a seat into the anvil, then hold one and press E at it" if shaped < 3 else "hold one and press E at the anvil"))
	if r.has("wear") and laid(r.wear) + Game.inventory.count(r.wear) > 0 and _uses_of(r.wear) < r.sharpen.size():
		missing.append("a %s with %d uses left" % [Items.item_name(r.wear), r.sharpen.size()])
	if r.get("tier", "hand") == "bench" and bench == null:
		missing.append("a workbench to make it on")
	if r.has("rack") and (bench == null or not bench.has_tool(r.rack)):
		if not r.get("rack_or_bag", false):
			missing.append("the %s on the workbench rack" % Items.item_name(r.rack))
		elif laid(r.rack) + Game.inventory.count(r.rack) == 0:
			missing.append("a %s (on the workbench rack or in your bag)" % Items.item_name(r.rack).to_lower())
	if r.has("build") and missing.is_empty():
		var site := build_blocker()
		if site != "ok":
			missing.append(site)
	return missing


func at_water() -> bool:
	## Whether you can wash something here: you knelt looking at the water, or
	## there is some within arm's reach (at a tree by the bank, on a raft or
	## a dock).
	if station_kind == "water":
		return true
	if player == null or not is_instance_valid(player) or player.world == null or not player.world.has_method("ground_height"):
		return false
	var wl: float = player.water_level()
	if wl == -INF or player.global_position.y - wl > WATER_UP:
		return false
	for c in [player.global_position, global_position]:
		for k in 12:
			for d in [0.0, 0.8, WATER_REACH]:
				var q: Vector3 = c + Vector3(cos(TAU * k / 12.0), 0, sin(TAU * k / 12.0)) * d
				var g: float = player.world.ground_height(q.x, q.z)
				if g > -INF and g < wl - 0.02:
					return true
	return false


func _uses_of(id: String) -> int:
	## The most uses left on any one `id` laid out (fresh ones) or carried.
	return maxi(Game.inventory.most_uses(id), int(Items.def(id).get("uses", 0)) if laid(id) > 0 else 0)


func _wear() -> void:
	## A sharpening step wears the tool by a use (one that will last the
	## sharpenings still to come), from the bag or else off its pile.
	var id: String = recipe.wear
	var need: int = recipe.sharpen.filter(func(k): return k >= steps).size()
	var left: int = Game.inventory.wear(id, need)
	if left < 0 and laid(id) > 0:
		var u: Array = _take_pile(id, 1)
		left = int(Items.def(id).uses) - 1
		Game.inventory.add(id, 1, u[0].age if not u.is_empty() else 0.0, true, Items.uses_data(id, left))
		_rebuild_piles()
	if left == 0:
		Game.notify("Your %s is worn down to nothing." % Items.item_name(id).to_lower())


func _house_ok() -> bool:
	return is_instance_valid(house) and not house.is_queued_for_deletion()


func _log_id() -> String:
	## The log carried here for a stilt, as the house wants it ("" if none).
	if house_log and is_instance_valid(house_log) and house_log.item_id in ["log", "log_stripped"] \
			and (house.takes_log(house_log) if house and house.has_method("takes_log") else house_log.kind == "calamites"):
		return house_log.item_id
	return ""


func _carcass_ok() -> bool:
	return is_instance_valid(carcass) and not carcass.is_queued_for_deletion() and carcass.dead \
			and carcass.hauled_by == null and carcass._eater() == null and not carcass.in_jaws()


func butcher_option() -> Dictionary:
	## The next butchering stage for the carcass: {recipe, missing}, or {}.
	if carcass == null or not _carcass_ok():
		return {}
	var r: Dictionary = Items.BUTCHERING[carcass.stage].duplicate()
	var name: String = carcass.def.name
	match r.butcher:
		"gut":
			r.verb = "Gut the %s" % name
		"skin":
			r.verb = "Skin the %s" % name
			var shell: int = carcass.def.drops.get("chitin", 0)
			if shell > 0:
				r.label = "Chitin Plate x%d (the shell)" % shell
				r.how = "Click along the body to prise the shell plates off."
		"cut":
			r.verb = "Cut up the %s" % name
			r.steps = maxi(carcass.cuts_left, 1)
			var meat: String = carcass.def.get("meat", "raw_meat")
			r.out = meat
			r.label = "%s x%d" % [Items.item_name(meat), r.steps]
			if meat != "raw_meat":
				r.how = "Click each glowing spot to cut off a piece of %s." % Items.item_name(meat).to_lower()
	var missing := []
	if laid_tag("cut") == "" and not Game.inventory.has_tag("cut"):
		missing.append("a stone blade")
	return {"recipe": r, "missing": missing}


func _wood_ok() -> bool:
	if not is_instance_valid(wood) or wood.is_queued_for_deletion():
		return false
	if wood.has_method("cut_point"):
		return not wood.falling() and not wood.rotten()
	return wood.hauled_by == null and not wood.rotten()


func wood_on() -> String:
	## What is being worked, as Items.WOODWORK names it: "tree", "felled" or a log id.
	if not tree.is_empty():
		return "tree"
	if wood == null or not _wood_ok():
		return ""
	return "felled" if wood.has_method("cut_point") else wood.item_id


func wood_options() -> Array:
	## What the axe can do to the tree or wood you knelt at: [{recipe, missing}].
	var out := []
	var on := wood_on()
	if on == "":
		return out
	var axe: bool = laid_tag("chop") != "" or Game.inventory.has_tag("chop")
	var saw: bool = laid_tag("saw") != "" or Game.inventory.has_tag("saw")
	var kind: String = tree.kind if on == "tree" else String(wood.get("kind")) if wood else ""
	var hard: bool = Chunk.TREES.has(kind) and not Chunk.TREES[kind].get("soft", true)
	# The axe the job will use (and wear): one laid out, else the one in your
	# hand, else the best carried (Inventory.tool_slot). A hard tree needs
	# metal, copper is slow on it, and the stone mattock is slow on anything.
	# `better`: a carried axe that would do better, to say to hold it.
	const RANK := {"stone": 1, "metal": 2, "advanced": 3}
	var axe_id := laid_tag("chop")
	var ai: int = Game.inventory.tool_slot("chop")
	if axe_id == "" and ai >= 0:
		axe_id = Game.inventory.slots[ai].id
	var axe_tier: String = Items.def(axe_id).get("tier", "") if axe_id != "" else ""
	var better := ""
	var best_rank: int = RANK.get(axe_tier, 0)
	for i in (Game.inventory.slots.size() if laid_tag("chop") == "" else 0):
		var s = Game.inventory.slots[i]
		if s == null or not "chop" in Items.def(s.id).get("tags", []) or Game.inventory.blunt(i):
			continue
		var rank: int = RANK.get(Items.def(s.id).get("tier", ""), 0)
		if rank > best_rank:
			best_rank = rank
			better = s.id
	var hold := " (hold your %s for it)" % Items.item_name(better).to_lower() if better != "" else ""
	var metal_axe := axe_tier in ["metal", "advanced"]
	for r in Items.woodwork(on):
		r = Items.wood_job(r, kind).duplicate()
		var missing := []
		if r.wood == "poles" and kind != "calamites":
			continue  # only a hollow Calamites trunk splits into poles
		if r.get("saw", false) and not saw:
			continue  # offered only with a saw
		match on:
			"tree":
				var def: Dictionary = Chunk.TREES[tree.kind]
				r.verb = "Fell the %s" % def.get("name", "tree")
				r.steps = clampi(roundi(tree.r * 20.0), 5, 10)
			"felled":
				var left: int = wood.logs_left()
				if left <= 1:
					r.verb = "Cut away the last log"
					r.label = "%s, and the crown is cut off" % ("Log" if wood.length() >= 1.0 else "Short Log")
				else:
					r.label = "Log (2 m), %d more in the trunk" % (left - 1)
		if r.wood == "hew" and hard:
			missing.append("a saw (too hard to hew)")
		elif hard and not r.get("saw", false) and r.wood in ["fell", "buck", "shorten"]:
			if not metal_axe:
				missing.append(("your %s in hand (too hard for stone)" % Items.item_name(better).to_lower()) if better != "" else "a metal axe (too hard for stone)")
			elif axe_tier == "metal":
				r.base_steps = Items.recipe_steps(r)
				r.steps = r.base_steps * 2  # copper bites slowly into hardwood
				r.label = String(r.get("label", "")) + " (slow going with copper)" + hold
		elif axe_tier == "stone" and not r.get("saw", false):
			r.base_steps = Items.recipe_steps(r)
			r.steps = r.base_steps * 2  # the stone mattock chops poorly
			r.label = String(r.get("label", "")) + " (slow going with a mattock)" + hold
		if missing.is_empty() and not axe and not r.get("saw", false):
			missing.append("an axe or a stone mattock")
		out.append({"recipe": r, "missing": missing})
	return out


func laid_tag(tag: String) -> String:
	for pile in piles:
		if tag in Items.def(pile.id).get("tags", []):
			return pile.id
	return ""


func can_begin(r: Dictionary) -> bool:
	for o in options():
		if o.recipe == r or (r.has("house") and o.recipe.get("house", "") == r.house) or (r.has("butcher") and o.recipe.get("butcher", "") == r.butcher) \
				or (r.has("wood") and o.recipe.get("wood", "") == r.wood):
			return o.missing.is_empty()
	return false


func begin(r: Dictionary) -> bool:
	## Starts making a recipe from the laid-out items.
	if not recipe.is_empty() or not can_begin(r):
		return false
	used.clear()
	if r.has("house"):
		return _begin_house(r)
	for id in r.in:
		used.append_array(_take_pile(id, r.in[id]))
	recipe = _paced(r)
	progress = 0.0
	steps = 0
	_shown = -1.0
	if r.act == "knap":
		knap_grid = Items.knap_grid("")
		knap_cortex = Items.knap_grid("")
		knap_struck = false
	Sfx.play("pickup", -8.0)
	_rebuild_piles()
	_rebuild_work()
	changed.emit()
	return true


func _paced(r: Dictionary) -> Dictionary:
	## The recipe with its steps for the tools at hand: twice as many with a
	## blunt metal tool, half with its `fast_tool`, its `anvil_steps` at an
	## anvil.
	if r.get("act", "") != "steps" or r.has("house") or r.has("plot") or r.has("trap"):
		return r
	var n := Items.recipe_steps(r)
	var m := n
	if r.has("anvil_steps") and station_kind == "anvil":
		m = int(r.anvil_steps)
	if r.has("fast_tool") and laid(r.fast_tool) + Game.inventory.count(r.fast_tool) > 0:
		m = ceili(m / 2.0)
	var tags: Array = r.get("tool_tags", []).duplicate()
	if r.has("tool_tag"):
		tags.append(r.tool_tag)
	if r.has("wood"):
		tags.append("saw" if r.get("saw", false) else "chop")
	if r.has("butcher"):
		tags.append("cut")
	var base := m
	for tag in tags:
		var i: int = Game.inventory.tool_slot(tag)
		if i >= 0 and Game.inventory.blunt(i) and laid_tag(tag) == "":
			m *= 2
			break
	if m == n:
		return r
	var out := r.duplicate()
	out.steps = m
	if m != base:
		out.base_steps = int(r.get("base_steps", base))
	return out


func _drawn_steps() -> Vector2i:
	## (step, steps) as the work is drawn and marked. A job slowed down (a
	## blunt tool, the stone mattock, copper on hardwood: `base_steps`) takes
	## more clicks for the same marks: each mark holds for several of them,
	## so none runs off the end of what is being worked.
	var n := Items.recipe_steps(recipe) if not recipe.is_empty() else 0
	var base := int(recipe.get("base_steps", n))
	if base <= 0 or base >= n:
		return Vector2i(steps, n)
	return Vector2i(mini(steps * base / n, base), base)


func _use_tools(r: Dictionary) -> void:
	## A finished job wears the tools it needed (Inventory.use_tool): stone
	## ones may break, metal edges wear. Not tools laid out on the ground.
	var tags: Array = r.get("tool_tags", []).duplicate()
	if r.has("tool_tag"):
		tags.append(r.tool_tag)
	for tag in tags:
		if tag == "hammer" and (r.get("hammer_wear", false) or r.get("no_hammer_wear", false)):
			continue  # worn a strike at a time instead (_hammer_wear), or driving nails, which doesn't wear it
		if laid_tag(tag) == "":
			Game.inventory.use_tag(tag)


func _hammer_wear() -> void:
	## A strike on iron with a copper hammer mushrooms its face a little (its
	## `uses`); an iron hammer never wears. A worn-out one is only copper now.
	if Game.inventory.count("iron_hammer") > 0 or laid("iron_hammer") > 0:
		return
	if Game.inventory.count("copper_hammer") == 0:
		return
	var left: int = Game.inventory.wear("copper_hammer")
	if left == 0:
		_give("copper_grains", 2, 0.0)
		Game.notify("Your copper hammer's face is beaten out of shape. It is only good for melting down now: Copper Grains x2.")


func cancel() -> void:
	## Stops making the recipe; its parts go back on the ground.
	if recipe.is_empty():
		return
	if recipe.has("house"):
		_cancel_house()
		return
	if recipe.act == "knap" and knap_struck:
		Game.notify("You discard the half-worked stone.")
	else:
		for u in used:
			_add_pile(u.id, u.n, u.age, u.get("data", {}))
	used.clear()
	recipe = {}
	_rebuild_piles()
	_rebuild_work()
	changed.emit()


func build_blocker() -> String:
	## "ok" when a workbench can go up just in front of the spot, or else what
	## it needs: dry ground with nothing in the way. Uneven ground will do: the
	## legs reach down to it.
	if player == null or player.world == null:
		return "somewhere to build it"
	var why: String = player.world.bench_blocker(to_global(BUILD_AT), global_rotation.y, [player.get_rid()])
	return "ok" if why == "" else why


func _build(r: Dictionary) -> void:
	## Puts up what the recipe builds just in front of the spot, then you stand.
	if r.build is String and r.build != "workbench":
		_build_here(r)
		return
	used.clear()
	recipe = {}
	var world: Node = player.world if player else null
	var at := to_global(BUILD_AT)
	at.y = world.bench_height(at, global_rotation.y)
	if world and world.has_method("add_bench"):
		world.add_bench(at, global_rotation.y)
	Game.unlock_tier("bench")
	Sfx.play("craft", -4.0)
	Game.crafted.emit(r.out)
	Game.notify("You build a workbench. Kneel at it (C) to make things on it.")
	_rebuild_work()
	changed.emit()
	finished.emit(r.out)
	if world and world.has_method("close_work"):
		world.close_work.call_deferred()


func _dry_spot(world: Node, spots: Array) -> Vector3:
	## The first of these places beside (or behind) the bench, never its front
	## where you stand, or round the spot, that is on dry
	## ground, so a barrel or a crate isn't left standing in the shallows; the
	## first if none is.
	if world and world.has_method("floor_height") and world.has_method("water_level"):
		for p in spots:
			if world.floor_height(p) >= world.water_level():
				return p
	return spots[0]


func _build_here(r: Dictionary) -> void:
	## A charcoal clamp or a furnace's stone ring, built just in front of you.
	used.clear()
	recipe = {}
	_use_tools(r)
	var world: Node = player.world if player else null
	var at := to_global(Vector3(0, 0, -0.9))
	at.y = _ground_at(at)
	if world and world.has_method("add_" + String(r.build)):
		world.call("add_" + String(r.build), at, global_rotation.y + PI)
	Sfx.play("craft", -4.0)
	Game.crafted.emit(r.out)
	if r.build == "clamp":
		Game.notify("You build a charcoal clamp. Light it with an ember, a bow drill or a lit torch (E), and leave it to smoulder for a day.")
	else:
		Game.notify("You lay the furnace's stone ring. Build the rest on it (E): the clay shaft comes next.")
	_rebuild_work()
	changed.emit()
	finished.emit(r.out)
	if world and world.has_method("close_work"):
		world.close_work.call_deferred()


func _finish_sharpen(r: Dictionary) -> void:
	## A tool drawn along the whetstone: the most worn one of its kind.
	used.clear()
	recipe = {}
	var best := -1
	for i in Game.inventory.SIZE:
		var sl = Game.inventory.slots[i]
		if sl != null and sl.id == r.sharpen_tool and (best < 0 or Game.inventory.edge_left(i) < Game.inventory.edge_left(best)):
			best = i
	if best >= 0:
		Game.inventory.sharpen(best)
		Game.notify("The %s is sharp again." % Items.item_name(r.sharpen_tool).to_lower())
		if r.get("pocket", false) and _wear_laid_pocket() == 0:
			Game.notify("The whetstone slip is worn away. A new slip fits the case.")
	Sfx.play("craft", -4.0)
	Game.crafted.emit("sharpened")
	_rebuild_work()
	changed.emit()
	finished.emit(r.sharpen_tool)


func _wear_laid_pocket() -> int:
	## A use off the pocket whetstone laid out here: how many it has left (at
	## none, the empty case lies there instead), or -1 if none is laid out.
	for p in piles.size():
		var pile: Dictionary = piles[p]
		if pile.id != "pocket_whetstone":
			continue
		var full := int(Items.def("pocket_whetstone").uses)
		var left: int = int(pile.get("data", {}).get("uses_left", full)) - 1
		if left <= 0:
			piles[p] = {"id": "pocket_whetstone_case", "n": 1, "age": pile.age}
		else:
			pile["data"] = Items.uses_data("pocket_whetstone", left)
		_rebuild_piles()
		return maxi(left, 0)
	return -1


func _finish_shape(_r: Dictionary) -> void:
	## A stage of shaping the anvil stone done: the next one comes up.
	for u in used:
		var empty: String = Items.def(u.id).get("empty", "")
		if empty != "":
			_give(empty, u.n, 0.0)
	used.clear()
	recipe = {}
	if _station_ok():
		station.advance()
		station_kind = station.station_kind()
		Game.notify(["", "The boulder's face is pecked flat: a rough anvil, and lighter to carry. Grind it smooth with stone grit and a pot of water to work metal on it.",
				"The anvil's face is ground smooth: castings, bars and iron can be worked on it. Peck a seat into its corner for a whetstone.",
				"The seat is cut. Hold a whetstone and press E at the anvil to seat it."][station.stage])
	Sfx.play("craft", -4.0)
	Game.crafted.emit("anvil_shaped")
	_rebuild_work()
	changed.emit()
	finished.emit("anvil_stone")


func _finish(out := "") -> void:
	var r := recipe
	if r.has("build"):
		_build(r)
		return
	if r.has("sharpen_tool"):
		_finish_sharpen(r)
		return
	if r.has("shape_anvil"):
		_finish_shape(r)
		return
	_use_tools(r)
	for id in r.get("give", {}):
		_give(id, int(r.give[id]), 0.0)
	if r.get("cast", false) and not Game.copper_cast:
		Game.copper_cast = true
	if r.get("at", "") == "meteorite" and _station_ok() and station.has_method("chip"):
		var gone: bool = station.chip(Items.weight(r.out))
		if gone:
			station = null
			station_kind = ""
	if r.get("bait", false) is String:
		# A baited rod: the same rod, with its bait in the slot's data.
		used.clear()
		recipe = {}
		var rod: String = r.get("rod", "fishing_rod")
		var data := Items.bait_data(r.bait, rod)
		if Game.inventory.add(rod, 1, 0.0, true, data) > 0 and player and player.world:
			player.world.spawn_pickup(rod, 1, to_global(Vector3(0, 0.2, 0.3)), 0.0, true, data)
		Sfx.play("craft", -4.0)
		Game.crafted.emit("baited")
		Game.notify("You bait the rod with %s." % Items.item_name(r.bait).to_lower())
		_rebuild_work()
		changed.emit()
		finished.emit(rod)
		return
	if r.get("seal", false):
		# A pot of preserves sealed: what was in it goes into the sealed pot.
		var pots: Array = used.filter(func(u): return u.has("data"))
		var data: Dictionary = Preserves.sealed_data(pots[0].data) if not pots.is_empty() else {"items": [], "fluid": "", "w": Items.weight("pot")}
		used.clear()
		recipe = {}
		_give(r.out, 1, 0.0, data)
		Sfx.play("craft", -4.0)
		Game.crafted.emit(r.out)
		Game.notify("You seal the pot. Nothing in it will spoil now.")
		_rebuild_work()
		changed.emit()
		finished.emit(r.out)
		return
	var id: String = out if out != "" else r.out
	var n: int = r.n if id == r.out else 1
	for u in used:
		# A pot of water is used up; the pot comes back.
		var empty: String = Items.def(u.id).get("empty", "")
		if empty != "":
			_give(empty, u.n, 0.0)
	used.clear()
	recipe = {}
	var world: Node = player.world if player else null
	if Items.def(id).get("carry", false) and world and world.has_method("add_carried"):
		# Too big for the bag: it is left standing beside the bench (or the spot).
		for k in n:
			var at := _dry_spot(world, [
					bench.to_global(Vector3(Assets.BENCH_SIZE.x * 0.5 + 1.2, 0, 0.5 + k * 1.6)) if bench else to_global(Vector3(1.4, 0, -0.6 - k * 1.6)),
					bench.to_global(Vector3(-Assets.BENCH_SIZE.x * 0.5 - 1.2, 0, 0.5 + k * 1.6)) if bench else to_global(Vector3(-1.4, 0, -0.6 - k * 1.6)),
					bench.to_global(Vector3(0, 0, -Assets.BENCH_SIZE.z * 0.5 - 1.2 - k * 1.6)) if bench else to_global(Vector3(0, 0, -2.0 - k * 1.6))])
			at.y = _ground_at(at)
			Footprint.make_room(world, world.add_carried(id, at, global_rotation.y))
	else:
		_give(id, n, 0.0)
	if r.has("guts") and player and player.world and player.world.has_method("add_guts"):
		player.world.add_guts(to_global(Vector3(0.35, 0, -0.3)), r.guts, true)
	Sfx.play("craft", -4.0)
	Game.crafted.emit(id)
	if r.get("read", false):
		Game.notify("You find %s." % Items.item_name(id))  # papers read through (papers.gd), not made
	else:
		Game.notify("Made %s%s." % [Items.item_name(id), " x%d" % n if n > 1 else ""])
	_rebuild_work()
	changed.emit()
	finished.emit(id)


func _bait_trap() -> void:
	## The click that sets the bait in the trap; then you stand up.
	if not _trap_ok() or used.is_empty():
		return
	var id: String = used[0].id
	if trap.bait != "":
		_give(trap.bait, 1, 0.0)
	trap.set_bait(id)
	used.clear()
	recipe = {}
	Sfx.play("rustle", -6.0)
	Game.crafted.emit("baited")
	Game.notify("You bait the %s with %s." % [trap.trap_name(), Items.item_name(id).to_lower()])
	_rebuild_work()
	changed.emit()
	finished.emit(trap.kind)
	if player and player.world and player.world.has_method("close_work"):
		player.world.close_work.call_deferred()


func _butcher_step() -> void:
	## One cut into the carcass. Gutting leaves a guts pile beside it, skinning
	## throws the skin on that pile (or gives the shell as chitin), and each
	## cut of meat comes straight off into your hands.
	if not _carcass_ok():
		return
	steps += 1
	_thump = 1.0
	Sfx.play("hit", -10.0, 0.25)
	var c := carcass
	if recipe.butcher == "cut":
		c.cuts_left -= 1
		var meat: String = c.def.get("meat", "raw_meat")
		_give(meat, 1, 0.0)
		Game.picked.emit(meat)
		c._show_stage()
	if steps < Items.recipe_steps(recipe):
		_rebuild_work()
		changed.emit()
		return
	if laid_tag("cut") == "":
		Game.inventory.use_tag("cut")
	var side: Vector3 = c.global_transform.basis.x.normalized() * (c.def.radius + 0.6)
	var pile_at: Vector3 = c.global_position + side
	match recipe.butcher:
		"gut":
			c.set_stage("gutted")
			if player and player.world and player.world.has_method("add_guts"):
				player.world.add_guts(pile_at, c.def.get("guts", 1))
			Game.notify("You gut the %s. The guts are left in a pile beside it." % c.def.name)
			Game.crafted.emit("gutted")
		"skin":
			c.set_stage("skinned")
			var shell: int = c.def.drops.get("chitin", 0)
			if shell > 0:
				_give("chitin", shell, 0.0)
				Game.notify("You prise off the shell: Chitin Plate x%d." % shell)
			else:
				if player and player.world and player.world.has_method("add_guts"):
					player.world.add_guts(pile_at, 0, true)
				Game.notify("You skin the %s and throw the skin on the guts pile." % c.def.name)
			Game.crafted.emit("skinned")
		"cut":
			Game.notify("You cut up the %s. Nothing is left but bones." % c.def.name)
			Game.crafted.emit("butchered")
			carcass = null
			c.queue_free()
			if player and player.world and player.world.has_method("close_work"):
				player.world.close_work.call_deferred()
	Sfx.play("craft", -4.0)
	used.clear()
	recipe = {}
	_rebuild_work()
	changed.emit()
	finished.emit("")


func _wood_step() -> void:
	## One axe stroke into the wood. The last one fells the tree, cuts the log
	## off the trunk, or finishes stripping, cutting, hewing or splitting it.
	var on := wood_on()
	if on == "":
		return
	steps += 1
	_thump = 1.0
	Sfx.play_at("chop", _marker.global_position, -4.0, 0.2)
	if steps < Items.recipe_steps(recipe):
		_rebuild_work()
		changed.emit()
		return
	var r := recipe
	used.clear()
	recipe = {}
	var world: Node = player.world if player else null
	var tag := "saw" if r.get("saw", false) else "chop"
	if laid_tag(tag) == "":
		Game.inventory.use_tag(tag)
	match r.wood:
		"fell":
			var t := tree
			tree = {}
			var away := -global_basis.z
			away.y = 0.0
			if world and world.has_method("close_work"):
				world.close_work()
			if world and world.has_method("fell_tree"):
				world.fell_tree(t, away.normalized())
			Game.notify("Timber! The %s comes down." % Chunk.TREES[t.kind].name)
			return
		"buck":
			var before: Vector3 = wood.cut_point()
			var last: bool = wood.logs_left() <= 1
			wood.cut_log()
			if last or not _wood_ok():
				wood = null
				Game.notify("You cut the last log off. The crown is left to rot.")
			else:
				# Shuffle along to where the next log comes off.
				var shift: Vector3 = wood.cut_point() - before
				shift.y = 0.0
				global_position += shift
				global_position.y = _ground_at(global_position)
				if player:
					# Onto the ground there: up a slope you would end up
					# inside the hill and drop through it.
					player.global_position += shift
					player.global_position.y = _ground_at(player.global_position) + 0.05
					player.velocity = Vector3.ZERO
		"strip":
			for id in r.give:
				_give(id, r.give[id], 0.0)
				Game.picked.emit(id)
			wood.set_id(r.out)
			Game.notify("You strip the log: %s." % r.label)
		"shorten":
			# Three cuts leave four short logs lying end to end where it was.
			var axis: Vector3 = wood.global_basis.x.normalized()
			var mid: Vector3 = wood.global_position
			var yaw: float = wood.rotation.y
			for i in 3:
				if world and world.has_method("add_log"):
					world.add_log("short_log", mid + axis * (i - 1.5) * Assets.SHORT_LOG_LEN * 1.1, yaw, wood.kind)
			wood.set_id("short_log")
			wood.global_position = mid + axis * 1.5 * Assets.SHORT_LOG_LEN * 1.1
			wood.lie_on_ground()
			wood = null
			Game.notify("You cut the log into four short logs.")
		"hew", "split", "poles", "saw":
			var got := []
			for id in r.give:
				# Boards are of the tree the log came from.
				var gid: String = id
				if id == "board" and Items.exists("board_" + String(wood.kind)):
					gid = "board_" + String(wood.kind)
				_give(gid, r.give[id], 0.0)
				Game.picked.emit(gid)
				got.append("%s x%d" % [Items.item_name(gid), r.give[id]])
			wood.queue_free()
			wood = null
			Game.notify("%s: %s." % [{"hew": "You hew the log into boards", "split": "You split the round", "poles": "You split the trunk into poles",
					"saw": "You saw the log into boards"}[r.wood], ", ".join(got)])
	Sfx.play("craft", -4.0)
	Game.crafted.emit(r.out if r.out != "" else r.wood)
	_rebuild_work()
	changed.emit()
	finished.emit(r.out)
	if wood == null and tree.is_empty() and piles.is_empty() and world and world.has_method("close_work"):
		world.close_work.call_deferred()  # nothing left to work here


func _begin_house(r: Dictionary) -> bool:
	## Starts building the house's next part: its materials come out of your
	## bag (a stilt's log is the one you carried here).
	for id in r.in:
		used.append_array(_take_as(id, r.in[id]))
	recipe = r
	steps = 0
	house.set_working(r.house, 0)
	Sfx.play("pickup", -8.0)
	_rebuild_work()
	changed.emit()
	return true


func _take_as(want: String, n: int) -> Array:
	## Takes n of what will do for `want` from the bag (the exact item first,
	## then copper or iron nails, any tree's boards...), as [{id, n, age}].
	var out := []
	var inv = Game.inventory
	for exact in [true, false]:
		for i in inv.SIZE:
			var s = inv.slots[i]
			if n <= 0 or s == null or (s.id == want) != exact or not Items.counts_as(s.id, want):
				continue
			var k: int = mini(n, s.n)
			out.append({"id": s.id, "n": k, "age": float(s.get("age", 0.0))})
			inv.take(i, k)
			n -= k
	return out


func _cancel_house() -> void:
	for u in used:
		_give(u.id, u.n, u.age)
	used.clear()
	if _house_ok():
		house.set_working("", 0)
	recipe = {}
	_rebuild_work()
	changed.emit()


func _house_step() -> void:
	if not _house_ok():
		return
	var id: String = recipe.house
	var snd: Array = house.step_sound(id, steps)
	Sfx.play_at(snd[0], house.marker(id, steps), snd[1], 0.2)
	steps += 1
	_thump = 1.0
	if steps < recipe.steps:
		house.set_working(id, steps)
		_rebuild_work()
		changed.emit()
		return
	var took := {}
	for u in used:
		took[u.id] = took.get(u.id, 0) + u.n
	if recipe.get("log", false) and house_log and is_instance_valid(house_log):
		took[house_log.item_id] = 1
		house_log.queue_free()
		house_log = null
	used.clear()
	recipe = {}
	Sfx.play("craft", -4.0)
	house.finish_part(id, took)
	Game.crafted.emit("house_" + id)
	_rebuild_work()
	changed.emit()
	finished.emit("")
	if player and player.world and player.world.has_method("close_work"):
		player.world.close_work.call_deferred()  # on to the next part from where it is built


func _ground_at(p: Vector3) -> float:
	var h: float = player.world.floor_height(p) if player and player.world else -INF
	return h if h > -INF else p.y


func _wood_mark(k: int, n: int) -> Vector3:
	## Where the glowing mark for stroke k sits on the wood (world space).
	var f := (k + 0.5) / float(n)
	match recipe.wood:
		"fell":
			# A notch in the near side of the trunk, knee high.
			var c: Vector3 = tree.at
			var side := global_basis.z
			side.y = 0.0
			side = side.normalized()
			var across := side.cross(Vector3.UP)
			return c + side * tree.r * 0.95 + across * tree.r * 0.35 * sin(k * 2.1) + Vector3(0, 0.45 + 0.05 * cos(k * 1.7), 0)
		"buck":
			return wood.cut_point() + Vector3(0, wood.radius(), 0)
	var axis: Vector3 = wood.global_basis.x.normalized()
	var top: Vector3 = wood.global_position + Vector3(0, wood.radius() * 2.0, 0)
	match recipe.wood:
		"shorten":
			# Two strokes for each of three cuts.
			return top + axis * (mini(k * 3 / maxi(n, 1), 2) - 1) * Assets.SHORT_LOG_LEN * 1.0
		"split":
			return top + axis * [0.0, -0.1, 0.1][mini(k * 3 / maxi(n, 1), 2)]
	return top + axis * lerpf(-0.8, 0.8, f) * (wood.length() * 0.5)


func instructions() -> String:
	if house:
		if recipe.is_empty():
			var what: String = house.site_name().trim_suffix(" site") if house.has_method("site_name") else "house"
			return "Build the next part of the %s. Its materials come out of your bag." % what
		return "%s: %s  (%d / %d)" % [recipe.verb, house.step_how(recipe.house, steps), steps, recipe.steps]
	if recipe.is_empty():
		if Settings.touch:
			return "Tap items in the tray to lay them on the ground." if piles.is_empty() \
					else "Choose what to make from what you laid out, or add more. Tap a pile to pick one back up."
		if piles.is_empty():
			return "Click items in the tray to lay them on the ground. Right-click lays the whole stack."
		return "Choose what to make from what you laid out, or add more. Click a pile to pick one back up (right-click for all)."
	match recipe.act:
		"twist":
			if Settings.touch:
				return "%s: drag your finger back and forth.  %d%%" % [recipe.verb, roundi(progress * 100.0)]
			return "%s: hold the left mouse button and move the mouse back and forth.  %d%%" % [recipe.verb, roundi(progress * 100.0)]
		"peck":
			var left: int = station.high_spots() if _station_ok() else 0
			return "%s the high spots on the boulder's face to peck them down with the river stone.  %d strikes to go%s" % [
					"Tap" if Settings.touch else "Click", left, "  (that was flat already)" if _wasted else ""]
		"knap":
			return "%s the %s to strike flakes off. Leave only the outlined %s." % ["Tap" if Settings.touch else "Click", _knap_stuff(), Items.item_name(recipe.out).to_lower()]
	var how: String = recipe.how
	var each: Array = recipe.get("step_how", [])
	if not each.is_empty():
		how = each[mini(steps * each.size() / maxi(Items.recipe_steps(recipe), 1), each.size() - 1)]
	if recipe.has("sharpen") and steps in recipe.sharpen:
		how = recipe.get("wear_how", "Sharpen the %s with your blade (it wears one use off)." % Items.item_name(recipe.wear).to_lower())
	var heat := ""
	if recipe.has("melt") and _station_ok() and station.has_method("heat_name"):
		heat = "   Furnace: %s" % station.heat_name()
		if _cold_step:
			heat += " (not hot enough: blow faster)"
	return "%s: %s  (%d / %d)%s" % [recipe.verb, how, steps, Items.recipe_steps(recipe), heat]


# --- Hands-on work -------------------------------------------------------------------

func click(screen: Vector2, right := false) -> void:
	if recipe.is_empty():
		var p := pile_at(screen)
		if p >= 0:
			take_back(p, piles[p].n if right else 1)
		return
	if right:
		return
	match recipe.act:
		"steps":
			if _on_screen(_marker.global_position).distance_to(screen) < PICK_PX * 1.3:
				step()
		"knap":
			var k := cell_at(screen)
			if k >= 0:
				strike(k)
		"peck":
			peck_cell(_peck_cell_at(screen))


func drag(rel: Vector2) -> void:
	## Mouse motion with the left button held.
	if recipe.get("act", "") == "twist":
		_roll += rel.x * 0.02
		twist(absf(rel.x) * TWIST_PER_PX)


func hold(delta: float) -> void:
	## Gamepad: holding the work button twists.
	if recipe.get("act", "") == "twist":
		_roll += delta * 6.0
		twist(delta * 0.35)


func press() -> void:
	## Gamepad: the work button does the next step.
	if recipe.get("act", "") == "steps":
		step()


func _effort_step(r := {}) -> void:
	## A step of work costs food and water by how hard the job is (Items.effort).
	if player == null or not "vitals" in player:
		return
	var c: Array = Items.EFFORT[Items.effort(recipe if r.is_empty() else r)]
	player.vitals.spend(c[0], c[1])


func step() -> void:
	if not recipe.is_empty():
		_effort_step()
	if recipe.has("house"):
		_house_step()
		return
	if recipe.has("trap"):
		_bait_trap()
		return
	if recipe.has("plot"):
		_plot_step()
		return
	if recipe.has("butcher"):
		_butcher_step()
		return
	if recipe.has("wood"):
		_wood_step()
		return
	if recipe.has("at") and recipe.at != "water" and not _station_ok():
		return  # the anvil or meteorite was carried off
	if recipe.has("melt") and station and station.has_method("blow"):
		# Every click at the furnace is a breath down the blowpipe; while the
		# copper melts, a step only counts at full heat.
		var hot: bool = station.blow(player)
		_cold_step = steps >= recipe.melt[0] and steps < recipe.melt[1] and not hot
		if _cold_step:
			_thump = 0.5
			Sfx.play("rustle", -10.0, 0.3)
			_rebuild_work()
			changed.emit()
			return
	if recipe.get("hammer_wear", false):
		_hammer_wear()
	var sharpening: bool = recipe.has("wear") and steps in recipe.sharpen
	if sharpening:
		_wear()
	steps += 1
	_thump = 1.0
	match "sharpen" if sharpening else recipe.out:
		"sharpen":
			Sfx.play("rustle", -6.0, 0.3)
		"wax":
			Sfx.play("hit", -8.0, 0.2)
		"clay_pot":
			Sfx.play("step", -4.0, 0.2)
		_:
			Sfx.play("pickup", -6.0, 0.25)
	if steps >= Items.recipe_steps(recipe):
		_finish()
		return
	_rebuild_work()
	changed.emit()


func twist(amount: float) -> void:
	if amount <= 0.0:
		return
	progress = minf(progress + amount, 1.0)
	if progress >= 1.0:
		if player and "vitals" in player:
			player.vitals.spend(Items.TWIST_COST[0] * int(recipe.get("n", 1)), Items.TWIST_COST[1] * int(recipe.get("n", 1)))
		_finish()
		return
	# Rebuild often so the work visibly rolls under the hand, with a soft
	# rustle every few percent and a brighter tick every tenth.
	if progress - _shown >= 0.01 or absf(_roll - _roll_shown) >= 0.25:
		if int(progress * 10.0) != int(_shown * 10.0):
			Sfx.play("pickup", -10.0, 0.1)
		elif int(progress * 40.0) != int(_shown * 40.0):
			Sfx.play("rustle", -18.0, 0.3)
		_rebuild_work()
		changed.emit()


func strike(k: int) -> void:
	if recipe.get("act", "") != "knap" or k < 0 or not knap_grid[k]:
		return
	_effort_step()
	knap_grid[k] = false
	knap_struck = true
	for o in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var x: int = k % 5 + o.x
		var y: int = k / 5 + o.y
		if x >= 0 and x < 5 and y >= 0 and y < 5:
			knap_cortex[y * 5 + x] = false
	Sfx.play("knap", -4.0, 0.2)
	_flake(k)
	# Done when only the wanted head is left. Another head's shape only counts
	# once the wanted one can't be reached any more (a cell it needs is gone).
	var result := Items.knap_matches(knap_grid, Items.knap_material(recipe.knap))
	var wanted: Array = Items.knap_grid(recipe.knap)
	var reachable := true
	for m in [wanted, _mirror(wanted)]:
		reachable = true
		for c in 25:
			if m[c] and not knap_grid[c]:
				reachable = false
				break
		if reachable:
			break
	if result == recipe.knap or (result != "" and not reachable):
		_finish(result)
		return
	if not knap_grid.has(true):
		Game.notify("The %s shattered into useless flakes." % _knap_stuff())
		used.clear()
		recipe = {}
		_rebuild_work()
		changed.emit()
		return
	_rebuild_work()
	changed.emit()


func peck_cell(k: int) -> void:
	## A blow of the river stone on cell k of the boulder's face. A blow on a
	## flat cell is wasted; once the face is flat it is a rough anvil.
	if recipe.get("act", "") != "peck" or k < 0 or not _station_ok():
		return
	_effort_step()
	var hit: bool = station.strike_cell(k)
	_wasted = not hit
	steps += 1
	_thump = 1.0
	Sfx.play("knap" if hit else "hit", -4.0 if hit else -10.0, 0.2)
	if station.high_spots() == 0:
		_finish()
		return
	_rebuild_work()
	changed.emit()


func _peck_cell_at(screen: Vector2) -> int:
	## The cell of the boulder's face under the cursor, or -1.
	if not _station_ok() or not station.has_method("cell_point"):
		return -1
	var px := _on_screen(station.cell_point(12)).distance_to(_on_screen(station.cell_point(13)))
	var best := -1
	var best_d := INF
	for k in 25:
		var d := _on_screen(station.cell_point(k)).distance_to(screen)
		if d < best_d:
			best_d = d
			best = k
	return best if best_d < maxf(px * 0.75, 12.0) else -1


func _knap_stuff() -> String:
	## What is being knapped, as words: "stone" (chert), or "chitin plate".
	var m := Items.knap_material(recipe.get("knap", ""))
	return "stone" if m == "flint" else Items.item_name(m).to_lower()


func _mirror(grid: Array) -> Array:
	var out := []
	for c in 25:
		out.append(grid[c / 5 * 5 + 4 - c % 5])
	return out


func cell_center(k: int) -> Vector3:
	var x := k % 5
	var y := k / 5
	return to_global(WORK + Vector3((x - 2) * KNAP_CELL, _floor(WORK) + 0.09, (y - 2) * KNAP_CELL))


func cell_at(screen: Vector2) -> int:
	## The stone cell under the cursor, or -1.
	var best := -1
	var best_d := INF
	var px := _on_screen(cell_center(12)).distance_to(_on_screen(cell_center(13)))
	for k in 25:
		if not knap_grid[k]:
			continue
		var d := _on_screen(cell_center(k)).distance_to(screen)
		if d < best_d:
			best_d = d
			best = k
	return best if best_d < px * 0.75 else -1


func pile_at(screen: Vector2) -> int:
	var best := -1
	var best_d := PICK_PX
	for p in _piles.size():
		if not _piles[p].visible:
			continue  # the pan in use, lifted off its pile
		var d := _on_screen(_piles[p].global_position + Vector3(0, 0.04, 0)).distance_to(screen)
		if d < best_d:
			best_d = d
			best = p
	return best


func eye_height() -> float:
	## How high the player's eyes are while working: kneeling on the ground,
	## stooped over a workbench, or standing to build one.
	if house and _house_ok():
		return house.eye_height(recipe.get("house", house.next_part().get("id", "")), player)
	if _furnace_mouth_work():
		return 1.55  # standing at the furnace, to look down into its mouth
	return 1.5 if bench or recipe.get("build", false) else 0.95


func _furnace_mouth_work() -> bool:
	## Casting or smelting at a furnace: some steps are done in its mouth.
	return recipe.has("melt") and recipe.get("at", "") == "furnace" and station != null and station.has_method("heat_name")


func eye_back() -> float:
	## How far behind you the camera stands back, to take in a workbench
	## going up.
	return 0.8 if recipe.get("build", false) else 0.0


func view_points() -> Array:
	## What must stay in view, clear of the work UI's panels (work_ui.gd turns
	## the camera to fit them): the work and its animation, the glowing mark
	## to click and the laid-out piles to pick back up.
	var out := [look_point()]
	if _marker.visible:
		out.append(_marker.global_position)
	# The marks still to come, so none of them turns up under a panel.
	var drawn := _drawn_steps()
	var n := drawn.y
	for k in range(drawn.x + 1, n):
		if recipe.has("wood") and wood_on() != "":
			out.append(_wood_mark(k, n))
		elif recipe.has("shape_anvil") and _station_ok():
			out.append(station.shape_mark(k, n))
		elif recipe.get("act", "") == "steps" and not recipe.has("butcher") and not recipe.has("house") and not recipe.has("trap") and not recipe.has("plot"):
			# At a furnace only the marks in the same place as this step
			# (its mouth, or the ground), so the view can close in on it.
			if _furnace_mouth_work() and _inside_mark(k).is_finite() != _inside_mark(drawn.x).is_finite():
				continue
			out.append(to_global(_mark_local(k)))
	if recipe.get("act", "") == "peck" and _station_ok():
		for c in [0, 4, 20, 24]:
			out.append(station.cell_point(c))
	if recipe.is_empty():
		for p in _piles:
			out.append(p.global_position + Vector3(0, 0.04, 0))
	if _work.mesh and _work.visible and house == null and not (_furnace_mouth_work() and _inside_mark(drawn.x).is_finite() and drawn.x > 1):
		var box: AABB = _work.global_transform * _work.mesh.get_aabb()
		for i in 8:
			out.append(box.get_endpoint(i))
	if _stroke.visible:
		# The tool at both ends of a stroke, on either side: the same points
		# at every step, so the view holds still while it moves.
		var box: AABB = _stroke.mesh.get_aabb()
		for at in [_stroke_pose(0, 0.0), _stroke_pose(0, 1.0), _stroke_pose(Items.recipe_steps(recipe) - 1, 0.0)]:
			for i in 8:
				out.append(_work.global_transform * (at * box.get_endpoint(i)))
	return out


func look_point() -> Vector3:
	## What the kneeling player looks at: the work on the ground, or the cut
	## on a felled trunk, or the notch at the foot of a tree.
	if bench:
		return global_position + global_basis.z * -0.05
	if _trap_ok():
		return trap.bait_point()
	if _plot_ok():
		return plot.global_position
	if house and _house_ok():
		if not recipe.is_empty():
			return house.marker(recipe.house, steps)
		var p: Dictionary = house.next_part()
		return house.face_point(p) if not p.is_empty() else house.global_position
	if recipe.get("build", false):
		return to_global(BUILD_AT + Vector3(0, 0.6, 0))
	if (recipe.has("shape_anvil") or recipe.is_empty()) and station_kind in ["anvil", "boulder"] and _station_ok() and station.has_method("cell_point"):
		return station.to_global(Vector3(0, station.ANVIL.y, 0))
	if not tree.is_empty():
		return Vector3(tree.at.x, global_position.y + 0.35, tree.at.z)
	if wood and _wood_ok() and wood.has_method("cut_point"):
		return wood.cut_point()
	if not recipe.is_empty() and _on_anvil():
		return to_global(_work.position)
	if _furnace_mouth_work():
		# Into the furnace's mouth for the steps done there, else the ground.
		var inside := _inside_mark(_drawn_steps().x)
		return to_global(_furnace_mouth() * inside) if inside.is_finite() else to_global(_work.position)
	return global_position


func marker_position() -> Vector3:
	return _marker.global_position


func _on_screen(p: Vector3) -> Vector2:
	var cam: Camera3D = player.camera if player else get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(p):
		return Vector2(-1e6, -1e6)
	return cam.unproject_position(p)


func _floor(local: Vector3) -> float:
	## Height of the ground at a local point, relative to the spot (a
	## workbench top is flat).
	if bench:
		return 0.0
	var g := to_global(Vector3(local.x, 0, local.z))
	var h: float = player.world.floor_height(g) if player and player.world else -INF
	return clampf(h - global_position.y, -0.3, 0.3) if h > -INF else 0.0


func _fit_to_ground() -> void:
	## Tips the workpiece to the slope under it and lifts it clear of the
	## ground under its corners, so a long piece (a spear) never sinks into a
	## hillside. (A bench top is flat.)
	if bench or _work.mesh == null:
		return
	var box := _work.mesh.get_aabb()
	var s := _work.scale.x
	var mid := _work.position + box.get_center() * s
	var hx := maxf(box.size.x * 0.5 * s, 0.05)
	var hz := maxf(box.size.z * 0.5 * s, 0.05)
	var rise_x := _floor(mid + Vector3(hx, 0, 0)) - _floor(mid - Vector3(hx, 0, 0))
	var rise_z := _floor(mid + Vector3(0, 0, hz)) - _floor(mid - Vector3(0, 0, hz))
	_work.rotation = Vector3(-clampf(atan2(rise_z, 2.0 * hz), -0.4, 0.4), 0.0, clampf(atan2(rise_x, 2.0 * hx), -0.4, 0.4))
	var lift := 0.0
	for c in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, 1), Vector3.ZERO]:
		var corner := box.get_center() + Vector3(c.x * box.size.x * 0.5, 0.0, c.z * box.size.z * 0.5)
		corner.y = box.position.y
		var at: Vector3 = _work.transform * corner
		lift = maxf(lift, _floor(at) - at.y)
	_work.position.y += lift


# --- Visuals ---------------------------------------------------------------------------

func _rebuild_piles() -> void:
	for n in _piles:
		n.queue_free()
	_piles.clear()
	var spots := piles_layout()
	for p in piles.size():
		var node := Node3D.new()
		add_child(node)
		var at: Vector3 = spots[p]
		node.position = Vector3(at.x, _floor(at), at.z)
		node.rotation.y = 0.4 + p * 0.7
		var mi := MeshInstance3D.new()
		mi.mesh = Assets.mesh("item_" + piles[p].id)
		var size := mi.mesh.get_aabb().size
		mi.scale = Vector3.ONE * minf(1.0, 0.3 / maxf(maxf(size.x, size.z), 0.01))
		node.add_child(mi)
		if piles[p].n > 1:
			var l := Label3D.new()
			l.text = str(piles[p].n)
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.no_depth_test = true
			l.font_size = 40
			l.outline_size = 10
			l.pixel_size = 0.0018
			l.position = Vector3(0, 0.12, 0)
			l.name = "Count"
			node.add_child(l)
		_piles.append(node)
	_lift_worked_tool()


func _lift_worked_tool() -> void:
	## A washing pan laid out is picked up to wash in (a pocket whetstone to
	## sharpen on): the work draws it, so one comes off its pile until the
	## job is done or put aside.
	for p in mini(piles.size(), _piles.size()):
		var left: int = piles[p].n
		if piles[p].id == "washing_pan" and recipe.get("tools", {}).has("washing_pan"):
			left -= 1
		if piles[p].id == "pocket_whetstone" and recipe.get("pocket", false):
			left -= 1  # set down in front of you, the edge drawn along it
		_piles[p].visible = left > 0
		var count := _piles[p].get_node_or_null("Count") as Label3D
		if count:
			count.text = str(left)
			count.visible = left > 1


func _rebuild_work() -> void:
	_lift_worked_tool()
	_rng.seed = 11
	_shown = progress
	_roll_shown = _roll
	_marker.visible = false
	_hammer.visible = false
	_stroke.visible = false
	if not recipe.has("sharpen_tool"):
		_stroke_k = -1
	_inside.mesh = null
	placeholder = false
	_pour_tilt = 0.0
	_on_whetstone = _on_anvil() and station.whetstone and _anvil_work_kind(recipe.get("out", "")) == "grind"
	_work.position = WORK + Vector3(0, _floor(WORK), 0)
	_work.rotation = Vector3.ZERO
	_work.scale = Vector3.ONE * (1.6 if recipe.get("pocket", false) else float(ZOOM.get(recipe.get("out", ""), 1.0)))
	if house:
		_work.mesh = null
		if not recipe.is_empty() and _house_ok():
			# Marks on the house itself, drawn over it so nothing hides them.
			_marker.visible = true
			_marker.material_override = _marker_on_top()
			_marker.global_position = house.marker(recipe.house, steps)
		return
	if plot:
		_work.mesh = null
		if _plot_ok():
			if recipe.is_empty():
				plot.show_planting("", false)  # put back, or not begun
			else:
				_marker.visible = true
				_marker.material_override = _marker_on_top()
				_marker.global_position = plot.global_position + Vector3(0, 0.08, 0)
				_marker_size = 2.5
		return
	if trap:
		_work.mesh = null
		if not recipe.is_empty() and _trap_ok():
			_marker.visible = true
			_marker.material_override = _marker_on_top()
			_marker.global_position = trap.bait_point() + Vector3(0, 0.05, 0)
			_marker_size = 2.5
		return
	if recipe.is_empty():
		_work.mesh = null
		return
	if recipe.has("shape_anvil"):
		# Worked on the stone itself: a glowing mark for each step there.
		_work.mesh = null
		if recipe.act == "steps" and _station_ok():
			_marker.visible = true
			_marker.material_override = _marker_on_top()
			_marker.global_position = station.shape_mark(steps, Items.recipe_steps(recipe))
			_marker_size = 1.5
		return
	var b := MeshBuilder.new()
	var at_step := _drawn_steps()
	var k := at_step.x
	var n := at_step.y
	# Every small prey animal is dressed the same way, at its own size.
	match "dress" if recipe.get("dress", false) else ("cast" if recipe.get("cast", false) else ("smelt" if recipe.has("melt") else ("haft" if _metal_haft() else _anvil_work_kind(recipe.out)))):
		"cast":
			_cast_work(b, k, n)
		"smelt":
			_smelt_work(b, k, n)
		"haft":
			_haft_work(b, k, n)
		"whetstone":
			# One river stone rubbed back and forth on the other, water poured
			# from the pot: the lower one's top ground flatter and wetter, a
			# grey slurry building round it.
			var f := k / float(n)
			var stone: Color = Items.def("stone").color if Items.def("stone").has("color") else Color(0.55, 0.55, 0.52)
			var hump := lerpf(0.06, 0.035, f)
			b.blob(Vector3(0, hump * 0.8, 0), Vector3(0.11, hump, 0.08), 3, 8, stone, _rng, lerpf(0.2, 0.06, f), "stone")
			if k > 0:
				var face := lerpf(0.03, 0.09, f)
				b.cylinder(Vector3(0, hump * 1.55, 0), Vector3(0, hump * 1.55 + 0.002, 0), face, face * 0.75, 10,
						stone.lerp(Color(0.32, 0.32, 0.3), 0.6), Color(-1, 0, 0), "stone")
			if k < n:
				var rub := 0.04 * (1.0 if k % 2 == 1 else -1.0) if k > 0 else 0.0
				b.blob(Vector3(rub, hump * 1.6 + 0.035, 0.0), Vector3(0.07, 0.035, 0.055), 2, 7, stone.darkened(0.08), _rng, 0.18, "stone")
			for i in k * 2:
				var a := _rng.randf() * TAU
				b.blob(Vector3(cos(a) * 0.12, 0.004, sin(a) * 0.09), Vector3(0.016, 0.004, 0.012), 1, 5, Color(0.42, 0.42, 0.4), _rng, 0.3, "stone")
			Assets.bowl(b, Items.def("clay_pot").get("color", Assets.FIRED), Vector3(0.24, 0, 0.12), 0.8)
			if k < n:
				var water := lerpf(0.055, 0.02, f)
				b.cylinder(Vector3(0.24, water, 0.12), Vector3(0.24, water + 0.002, 0.12), 0.085, 0.085, 10, Items.def("pot_dirty").color.darkened(0.2), Color(-1, 0, 0), "solid")
		"grind", "forge", "chip", "pocket":
			_anvil_work(b, k, n)
		"cordage", "fishing_line":
			# Three strands that wind tighter around each other (three strings,
			# finer and paler, for a fishing line).
			var line: bool = recipe.out == "fishing_line"
			var from: Color = Items.def("string").color if line else FIBER
			var to: Color = Items.def("fishing_line").color if line else Assets.CORD
			for s in 3:
				var pts := []
				var radii := []
				for i in 13:
					var t := i / 12.0
					var ang := s * TAU / 3.0 + t * TAU * 5.0 * progress + _roll
					var r := lerpf(0.03, 0.007, progress) * (0.6 if line else 1.0)
					pts.append(Vector3(lerpf(-0.22, 0.22, t), 0.02 + sin(ang) * r, cos(ang) * r))
					radii.append(0.003 if line else 0.006)
				b.tube(pts, radii, 3, [from.lerp(to, progress) * (0.9 + s * 0.06)], "fiber")
		"flint_blade", "axe_head", "spear_head", "mattock_head":
			b.blob(Vector3(0, 0.02, 0), Vector3(0.24, 0.035, 0.22), 2, 8, Color(0.5, 0.5, 0.47), _rng, 0.08, "stone")
			Assets.knapped(b, knap_grid, KNAP_CELL, 0.05, Assets.CHERT, _rng, Transform3D(Basis(), Vector3(0, 0.065, 0)), "stone", knap_cortex)
			_outline(b, Items.knap_grid(recipe.knap), 0.1)
		"chitin_hook":
			# A thin plate of shell on the flat stone, flaked down with a blade.
			b.blob(Vector3(0, 0.02, 0), Vector3(0.24, 0.035, 0.22), 2, 8, Color(0.5, 0.5, 0.47), _rng, 0.08, "stone")
			Assets.knapped(b, knap_grid, KNAP_CELL, 0.02, Items.def("chitin").color, _rng, Transform3D(Basis(), Vector3(0, 0.05, 0)), "organic")
			_outline(b, Items.knap_grid(recipe.knap), 0.075)
		"mattock":
			Assets.stick(b, _rng, Vector3(-0.32, 0.03, 0.0), Vector3(0.28, 0.03, 0.0), 0.022)
			Assets.stone_tool_head(b, "mattock", _rng, Vector3(0.27, 0.03, 0.0))
			_wraps(b, Vector3(0.2, 0.03, 0.0), Vector3(0.31, 0.03, 0.0), 0.03, k, n)
		"torch":
			# The stick rolled through the wax picks up a thicker coat.
			Assets.stick(b, _rng, Vector3(-0.3, 0.025, 0), Vector3(0.22, 0.025, 0), 0.02)
			var wax: Color = Items.def("wax").color
			if progress > 0.0:
				b.blob(Vector3(0.18, 0.026, 0), Vector3(0.04 + 0.05 * progress, 0.022 + 0.014 * progress, 0.022 + 0.014 * progress), 3, 7, wax, _rng, 0.12, "organic")
			b.blob(Vector3(0.12, 0.012, 0.13), Vector3(0.08, 0.014, 0.06) * (1.0 - progress * 0.7), 2, 6, wax, _rng, 0.25, "organic")
		"wax":
			var crush := k / float(n)
			b.leaf(Vector3(-0.28, 0.012, 0), Vector3(1, 0, 0), 0.56, 0.24 * (1.0 - crush * 0.4), 0.0, 4, Items.def("frond").color.darkened(crush * 0.35))
			if k > 0:
				b.blob(Vector3(0.0, 0.016, 0.0), Vector3(0.03 + crush * 0.05, 0.012, 0.025 + crush * 0.04), 2, 7, Items.def("wax").color, _rng, 0.2, "organic")
			_hammer.mesh = Assets.mesh("item_stone")
			_hammer.rotation = Vector3.ZERO
			_hammer.scale = Vector3.ONE * 0.6
			_hammer_at = Vector3.ZERO
			_hammer.visible = true
		"smashed_native_copper", "stone_grit", "crushed_copper_ore":
			# The lump shrinks as it is beaten, the grit spreading round it
			# (bright copper threads in native copper's), and the striker
			# thumps down on each click: a river stone, or a hammer for ore.
			var crush := k / float(n)
			var lump: String = recipe.in.keys()[0]
			var col: Color = Items.def(lump).color
			var r := 0.08 * (1.0 - crush * 0.7)
			b.blob(Vector3(0, r * 0.8, 0), Vector3(r, r * 0.8, r * 0.9), 3, 8, col, _rng, 0.25, "solid")
			for i in k * 6:
				var a := _rng.randf() * TAU
				var d := _rng.randf_range(0.05, 0.08 + crush * 0.06)
				var g := _rng.randf_range(0.006, 0.012)
				var fleck: bool = recipe.out == "smashed_native_copper" and i % 3 == 0
				b.blob(Vector3(cos(a) * d, g * 0.5, sin(a) * d), Vector3(g, g * 0.6, g), 2, 5,
						COPPER.lightened(0.15) if fleck else col.darkened(_rng.randf_range(0.0, 0.2)), _rng, 0.3, "metal" if fleck else "solid")
			if recipe.out == "crushed_copper_ore":
				_strike_with_hammer(r * 1.6 - 0.03)
			else:
				_hammer.mesh = Assets.mesh("item_stone")
				_hammer.rotation = Vector3.ZERO
				_hammer.scale = Vector3.ONE * 0.45
				# The river stone comes down on top of the lump.
				var box: AABB = _hammer.mesh.get_aabb()
				var face := Vector3(box.get_center().x, box.position.y, box.get_center().z) * _hammer.scale.x
				_hammer_at = Vector3(-face.x - 0.02, r * 1.6 - face.y - 0.03, -face.z)
				_hammer.visible = true
		"spear":
			Assets.stick(b, _rng, Vector3(-0.75, 0.026, 0), Vector3(0.05, 0.026, 0), 0.022)
			Assets.stick(b, _rng, Vector3(-0.01, 0.026, 0), Vector3(0.67, 0.026, 0), 0.02)
			Assets.stone_tool_head(b, "spear", _rng, Vector3(0.65, 0.026, 0))
			_wraps(b, Vector3(-0.04, 0.026, 0), Vector3(0.08, 0.026, 0), 0.027, mini(k, 3), 3)
			_wraps(b, Vector3(0.62, 0.026, 0), Vector3(0.7, 0.026, 0), 0.025, maxi(k - 3, 0), 3)
		"bow_drill":
			var bow := []
			for i in 7:
				var t := i / 6.0
				bow.append(Vector3(lerpf(-0.26, 0.26, t), 0.018, -sin(t * PI) * 0.07))
			b.tube(bow, [0.012, 0.014, 0.015, 0.015, 0.015, 0.014, 0.012], 5, [Assets.WOOD], "wood")
			var thread: Color = Assets.CORD if recipe.in.has("cordage") else Items.def("string").color
			if k >= 2:
				b.cylinder(bow[0], bow[6], 0.003, 0.003, 3, thread, Color(-1, 0, 0), "fiber")
			elif k == 1:
				b.cylinder(bow[0], bow[0] + Vector3(0.12, -0.01, 0.1), 0.003, 0.003, 3, thread, Color(-1, 0, 0), "fiber")
			Assets.stick(b, _rng, Vector3(-0.1, 0.014, 0.12), Vector3(0.12, 0.014, 0.15), 0.013)
		"stick":
			# The branch snapped into shorter and shorter lengths.
			var cuts := [-0.3]
			for i in k:
				cuts.append(lerpf(-0.3, 0.3, (i + 1.0) / (n + 1.0)))
			cuts.append(0.3)
			for i in cuts.size() - 1:
				var gap := 0.015 * i
				Assets.stick(b, _rng, Vector3(cuts[i] + gap + 0.005, 0.02, 0.02 * (i % 2)), Vector3(cuts[i + 1] + gap - 0.005, 0.02, 0.02 * (i % 2)), 0.018)
		"campfire_kit":
			# The sticks, tinder and stones still to use, lying beside it.
			for i in 5 - mini(k, 5):
				var z := 0.12 + i * 0.03
				Assets.stick(b, _rng, Vector3(0.12, 0.02, z), Vector3(0.4, 0.02, z + 0.04), 0.02)
			if k <= 5:
				b.blob(Vector3(-0.3, 0.02, 0.14), Vector3(0.05, 0.02, 0.04), 2, 5, Color(0.70, 0.58, 0.38), _rng, 0.3, "wood")
			if k <= 6:
				for i in 2:
					b.blob(Vector3(-0.32 + i * 0.1, 0.035, 0.27), Vector3(0.06, 0.035, 0.05), 2, 6, Color(0.55, 0.55, 0.52), _rng, 0.15, "stone")
			for i in mini(k, 5):
				var z := (i - 2) * 0.035
				Assets.stick(b, _rng, Vector3(-0.25, 0.025 + (i % 2) * 0.03, z), Vector3(0.25, 0.025 + (i % 2) * 0.03, z + 0.01), 0.022)
			if k > 5:
				b.blob(Vector3(0, 0.1, 0), Vector3(0.07, 0.03, 0.05), 2, 5, Color(0.70, 0.58, 0.38), _rng, 0.3, "wood")
			if k > 6:
				b.blob(Vector3(-0.1, 0.05, 0.16), Vector3(0.07, 0.05, 0.06), 2, 6, Color(0.55, 0.55, 0.52), _rng, 0.15, "stone")
		"clay_pot":
			var col: Color = Items.def("clay").color
			if k > 0:
				Assets.pot(b, col, 1.0, k / float(n))
			b.blob(Vector3(0.2, 0.04, 0.02), Vector3(0.1, 0.05, 0.08) * (1.0 - k / float(n) * 0.7), 2, 6, col, _rng, 0.12, "clay")
		"bandage":
			b.leaf(Vector3(-0.3, 0.012, 0), Vector3(1, 0, 0), 0.6, 0.26, 0.0, 4, Items.def("frond").color)
			for i in k:
				b.box(Vector3(-0.2 + i * 0.1, 0.02, 0), Vector3(0.018, 0.006, 0.24), FIBER * (0.95 + 0.08 * (i % 2)), Basis(), "fiber")
		"fiber_sack", "cloth_sack", "bedroll":
			# Rows woven across the warp: fiber over cordage, or string over
			# string (a cloth sack, or a bedroll's coarse sheet).
			var cloth: bool = recipe.out != "fiber_sack"
			var warp: Color = Items.def("string").color if cloth else Assets.CORD
			var weft: Color = Items.def(recipe.out).color if cloth else FIBER
			for i in 4:
				var x := -0.15 + i * 0.1
				b.cylinder(Vector3(x, 0.012, -0.18), Vector3(x, 0.012, 0.18), 0.004 if cloth else 0.006, 0.004 if cloth else 0.006, 4, warp, Color(-1, 0, 0), "fiber")
			for i in k:
				b.box(Vector3(0, 0.018, -0.16 + i * 0.045), Vector3(0.36, 0.008 if cloth else 0.01, 0.035), weft * (0.96 + 0.05 * (i % 2)) if cloth else weft * (0.92 + 0.1 * (i % 2)), Basis(), "fiber")
		"dress":
			# Slit along the belly, gutted, then skinned.
			var whole: String = recipe.in.keys()[0]
			var animal: String = Items.def(whole).get("animal", "")
			var sc: float = Items.def(whole).get("body_scale", 1.0)
			var col: Color = Items.def(whole if k < 3 else recipe.out).color
			Assets.small_prey(b, _rng, col, animal, k < 3, Vector3.ZERO, sc)
			if k >= 1 and k < 3:
				# The slit, as long as the body.
				var slit: float = Assets.prey_body(animal).x * 1.7
				b.box(Vector3(0.0, Assets.prey_top(animal) + 0.002, 0.0) * sc, Vector3(slit * minf(k, 2) / 2.0 * sc, 0.004, 0.012 * sc), Color(0.62, 0.22, 0.24), Basis(), "organic")
			if k >= 2:
				Assets.gut_coil(b, _rng, Vector3(0.05, 0, 0.17) * sc, Items.def("guts").color)
			if k >= 3:
				b.blob(Vector3(-0.12, 0.008, 0.18) * sc, Vector3(0.11 * sc, 0.008, 0.05 * sc), 2, 6, Items.def(whole).color.darkened(0.2), _rng, 0.3, "organic")
		"workbench":
			# It goes up full size in front of the spot, its legs reaching
			# down to the ground.
			var at := to_global(BUILD_AT)
			var y: float = player.world.bench_height(at, global_rotation.y) if player and player.world else at.y
			var drop := []
			for c in Assets.bench_legs():
				drop.append(maxf(y - _ground_at(at + global_basis * c), 0.0))
			Assets.workbench(b, _rng, k, drop)
			if k < 8:
				# What it is built from, laid out where it goes up: the boards
				# for the top and the back stacked, the sticks still to stand.
				for i in 4 - clampi(k - 5, 0, 4):
					b.box(Vector3(0.0, 0.012 + 0.024 * i, 0.55), Vector3(Assets.BENCH_SIZE.x * 0.9, 0.022, 0.24), Items.def("board").color * (0.94 + 0.05 * (i % 2)),
							Basis(Vector3.UP, 0.03 * (i % 3 - 1)), "wood")
				for i in maxi(4 - k, 0) + (3 if k < 5 else 0):
					var z := 0.85 + i * 0.07
					Assets.stick(b, _rng, Vector3(-0.6, 0.02, z), Vector3(0.6, 0.02, z + 0.02), 0.03)
				for i in 2 if k < 5 else 0:
					b.blob(Vector3(0.75, 0.02, 0.6 + i * 0.12), Vector3(0.05, 0.02, 0.045), 2, 7, Items.def("cordage").color, _rng, 0.1, "fiber")
		"vessel_open_unfired", "vessel_sealed_unfired":
			# Coiled up on the platter (the jar's lid pressed out last).
			var col: Color = Items.def("clay").color
			var sealed: bool = recipe.out.begins_with("vessel_sealed")
			Assets.platter(b, Items.def("clay_platter").color, 1.0, Vector3(0, 0, -0.05))
			var coils := mini(k, 5)
			if coils > 0:
				Assets.vessel(b, col, sealed, coils / 5.0 if k < n else 1.0, Vector3(0, 0.012, -0.05))
			if sealed and k >= 6 and k < n:
				b.lathe([Vector2(0.0, 0.03), Vector2(0.15, 0.03), Vector2(0.15, 0.0), Vector2(0.0, 0.0)], 12, col, "clay", Vector3(0.38, 0, 0.1))
		"fish_trap":
			# Hoops first, then the ribs lashed round them, then the funnel; the
			# sticks still to go in lie in front.
			if k > 0:
				Assets.fish_trap(b, _rng, k / float(n), Vector3.ZERO, FISH_TRAP_SIZE)
			for i in maxi(5 - k, 0):
				Assets.stick(b, _rng, Vector3(-0.25, 0.012 + 0.02 * (i % 2), 0.3 + 0.025 * i), Vector3(0.25, 0.012 + 0.02 * (i % 2), 0.31 + 0.025 * i), 0.01)
		"snare":
			Assets.snare_kit(b, _rng, k / float(n))
		"baitbox":
			# The board until it is sawn, then the base and the sides pinned
			# on, then the meat packed in.
			if k == 0:
				b.box(Vector3(0.0, 0.025, 0.0), Vector3(0.6, 0.05, 0.2), Items.def("board").color, Basis(), "wood")
			else:
				Assets.baitbox(b, _rng, Items.def("baitbox").color, k / float(n))
		"compost_basket":
			# Posts first, then the slats round the sides, course by course.
			if k > 0:
				Assets.compost_basket(b, _rng, k / float(n), Vector3.ZERO, 0.45)
			for i in maxi(4 - maxi(k - 2, 0), 0):
				b.box(Vector3(0.0, 0.02 + 0.03 * i, 0.3), Vector3(0.4, 0.025, 0.08), Items.def("board").color * (0.95 - i * 0.04), Basis(Vector3.UP, 0.1 * i), "wood")
		"canteen":
			# Sawn from the board, hollowed, sealed with wax, stopped and corded.
			var left := 1.0 - minf(k, 2) / 2.0
			if left > 0.0:
				b.box(Vector3(0.0, 0.025, 0.2), Vector3(0.6 * left + 0.1, 0.05, 0.2), Items.def("board").color, Basis(), "wood")
			if k >= 1:
				Assets.canteen(b, Items.def("canteen").color, Vector3(0, 0, -0.08), k / float(n))
			if k >= 2 and k < 4:
				b.blob(Vector3(0.18, 0.02, -0.05), Vector3(0.04, 0.02, 0.03), 2, 6, Items.def("wax").color, _rng, 0.2, "organic")
		"wooden_cap":
			# A round sawn off the end of the board each step and carved into
			# a cap with a lip, the caps set out in a row.
			var left := 1.0 - k / float(n)
			var board: Color = Items.def("board").color
			b.box(Vector3(-0.3 + 0.3 * left, 0.015, 0.0), Vector3(0.6 * left, 0.03, 0.16), board, Basis(), "wood")
			b.box(Vector3(-0.3 + 0.6 * left, 0.031, 0.0), Vector3(0.004, 0.001, 0.16), Assets.CUT_WOOD, Basis(), "wood")
			for i in k:
				_cap(b, Vector3(-0.25 + i * 0.13, 0, 0.2))
			for i in mini(k * 4, 14):
				b.box(Vector3(_rng.randf_range(-0.3, 0.3), 0.002, _rng.randf_range(0.1, 0.3)), Vector3(0.018, 0.002, 0.006),
						Assets.CUT_WOOD, Basis(Vector3.UP, _rng.randf() * PI), "wood")
		"copper_shod_pole", "iron_shod_pole":
			# The pole's tip pared to a point, the shoe fitted over it, then
			# (the last click) pinned on.
			var shoe: String = recipe.in.keys()[1] if recipe.in.keys()[0] == "calamites_pole" else recipe.in.keys()[0]
			var shoe_col: Color = Items.def(shoe).color
			var pole: Color = Items.def("calamites_pole").color
			var tip := 0.5
			if k == 0:
				b.cylinder(Vector3(-0.9, 0.025, 0), Vector3(tip, 0.025, 0), 0.025, 0.025, 7, pole, Color(-1, 0, 0), "wood")
			else:
				b.cylinder(Vector3(-0.9, 0.025, 0), Vector3(tip - 0.1, 0.025, 0), 0.025, 0.025, 7, pole, Color(-1, 0, 0), "wood")
				b.cylinder(Vector3(tip - 0.1, 0.025, 0), Vector3(tip + 0.04, 0.025, 0), 0.025, 0.01, 7, Assets.CUT_WOOD, Color(-1, 0, 0), "wood")
				for i in 8:
					b.box(Vector3(tip + _rng.randf_range(-0.15, 0.1), 0.002, _rng.randf_range(0.04, 0.12)), Vector3(0.02, 0.002, 0.006),
							Assets.CUT_WOOD, Basis(Vector3.UP, _rng.randf() * PI), "wood")
			if k >= 2:
				_pole_shoe(b, shoe_col, Vector3(tip - 0.11, 0.025, 0), Vector3(tip + 0.1, 0.025, 0))
			else:
				_pole_shoe(b, shoe_col, Vector3(0.15, 0.02, 0.16), Vector3(0.36, 0.02, 0.16))
		"vessel_open_barrel", "vessel_sealed_barrel":
			_barrel_work(b, k, n)
		"charcoal_clamp":
			# Where it will stand: the pit dug, the firewood stood in it on
			# end a few at a time, then wet clay plastered over it from the
			# bottom up, what is still to use piled beside it.
			_work.position = BUILD_AT + Vector3(0, _floor(BUILD_AT), 0)
			var wood: Color = Items.def("firewood").color
			var clay: Color = Items.def("clay").color
			if k > 0:
				b.cylinder(Vector3(0, 0.0, 0), Vector3(0, 0.006, 0), 0.62, 0.62, 14, Color(0.22, 0.18, 0.13), Color(-1, 0, 0), "solid")
				for i in 5:
					var a := TAU * (i + 0.5) / 5.0 + 0.6
					b.blob(Vector3(cos(a), 0, sin(a)) * 0.85, Vector3(0.1, 0.035, 0.08), 2, 6, Color(0.36, 0.29, 0.21), _rng, 0.3, "solid")
			var stood := _clamp_wood(k, n)
			for i in 10:
				if i < stood:
					var p := _clamp_log(i)
					b.cylinder(Vector3(p.x, 0.0, p.y), Vector3(p.x * 1.08, 0.42, p.y * 1.08), 0.05, 0.045, 6, wood, Color(-1, 0, 0), "wood")
				else:
					var j := i - stood
					var z := -0.3 + 0.12 * (j % 5)
					var y := 0.05 + 0.09 * floorf(j / 5.0)
					b.cylinder(Vector3(0.95, y, z), Vector3(1.35, y, z), 0.045, 0.045, 6, wood, Color(-1, 0, 0), "wood")
			var plastered := _clamp_clay(k, n)
			for i in plastered:
				b.blob(_clamp_patch(i), Vector3(0.2, 0.09, 0.2), 2, 6, clay, _rng, 0.2, "clay")
			var lump := 1.0 - plastered / 12.0
			if lump > 0.0:
				b.blob(Vector3(-0.95, 0.06, 0.2), Vector3(0.16, 0.08, 0.13) * lerpf(0.4, 1.0, lump), 2, 6, clay, _rng, 0.15, "clay")
		"flask":
			# Two bars beaten flat, raised into bowls, seamed and necked,
			# waxed, then stoppered and corded (Assets.flask's stages).
			var bars := maxi(2 - k, 0)
			for i in bars:
				b.box(Vector3(0.12 - i * 0.24, 0.012, 0.12), Vector3(0.12, 0.024, 0.04), Items.def("copper_bar").color, Basis(), "metal")
			if k >= 1:
				Assets.flask(b, Items.def("wax").color if k >= 7 else Assets.FLASK_COPPER, Vector3(0, 0, -0.05),
						[0.0, 0.1, 0.3, 0.4, 0.5, 0.75, 0.8, 1.0][mini(k, 7)])
			if k < 6:
				_strike_with_hammer(_target("flask", k).y - 0.02)
		"copper_lantern", "iron_lantern":
			_lantern_work(b, k, n)
		"soup_pot_copper":
			_copper_pot_work(b, k, n)
		"soup_pot_unfired":
			# Coiled up on the platter, then the tripod boards pinned together.
			var col: Color = Items.def("clay").color
			var coils := mini(k, 5)
			Assets.platter(b, Items.def("clay_platter").color, 1.0, Vector3(0, 0, -0.05))
			if coils > 0:
				Assets.pot(b, col, 1.9, coils / 5.0, Vector3(0, 0.012, -0.05))
			for i in 3:
				var z := 0.22 + i * 0.07
				if i < k - 5:
					b.box(Vector3(0.0, 0.02 + 0.012 * i, z), Vector3(1.2, 0.035, 0.11), Items.def("board").color * (0.95 - i * 0.04), Basis(Vector3.UP, 0.05 * (i - 1)), "wood")
				else:
					b.box(Vector3(0.0, 0.02, 0.35 + i * 0.02), Vector3(1.2, 0.035, 0.11), Items.def("board").color * 0.9, Basis(Vector3.UP, 0.3 + i * 0.1), "wood")
		"clay_platter_unfired":
			var col: Color = Items.def("clay").color
			if k > 0:
				Assets.platter(b, col, k / float(n))
			b.blob(Vector3(0.24, 0.04, 0.1), Vector3(0.09, 0.05, 0.07) * (1.0 - k / float(n) * 0.7), 2, 6, col, _rng, 0.12, "clay")
		"rod_blank":
			# A branch: its side shoots sawn off, then the rod scraped to a taper.
			var trimmed := mini(k, 2)
			Assets.stick(b, _rng, Vector3(-0.6, 0.02, 0), Vector3(0.6, 0.02, 0), 0.02 if k < 3 else 0.016)
			for i in 2 - trimmed:
				var x := -0.15 + i * 0.35
				Assets.stick(b, _rng, Vector3(x, 0.02, 0), Vector3(x + 0.14, 0.02, 0.14 * (1 if i == 0 else -1)), 0.01, true)
			if k >= 3:
				b.cylinder(Vector3(0.3, 0.02, 0), Vector3(0.6, 0.02, 0), 0.016, 0.008, 6, Assets.CUT_WOOD, Color(-1, 0, 0), "wood")
			for i in mini(k * 3, 10):
				b.box(Vector3(_rng.randf_range(-0.4, 0.4), 0.002, _rng.randf_range(0.05, 0.12)), Vector3(0.02, 0.002, 0.006),
						Assets.CUT_WOOD, Basis(Vector3.UP, _rng.randf() * PI), "wood")
		"fishing_rod", "fishing_rod_copper":
			# The line tied on at the tip, run down the rod, then the hook (or,
			# baiting, the finished rod with the bait beside its hook). Swapping
			# on a copper hook: the chitin one untied and set aside, then the
			# copper one tied on.
			var baiting: bool = recipe.get("bait", false) is String
			var hooks := _rod_hooks()
			var swap: bool = hooks.size() == 2
			var hook: String = hooks[-1]
			if baiting or swap:
				k = 3
			if baiting:
				b.blob(Vector3(-0.2, 0.02, 0.12), Vector3(0.03, 0.02, 0.025), 1, 5, Items.def(recipe.bait).color, _rng, 0.3, "organic")
			var tip := Vector3(0.6, 0.02, 0)
			Assets.stick(b, _rng, Vector3(-0.6, 0.02, 0), Vector3(0.3, 0.02, 0), 0.016)
			b.cylinder(Vector3(0.3, 0.02, 0), tip, 0.016, 0.008, 6, Assets.CUT_WOOD, Color(-1, 0, 0), "wood")
			var line: Color = Items.def("fishing_line").color
			if k == 0:
				b.cylinder(Vector3(0.1, 0.008, 0.14), Vector3(0.1, 0.03, 0.14), 0.04, 0.04, 8, line, Color(-1, 0, 0), "fiber")
			else:
				b.cylinder(tip, tip + Vector3(-0.02, 0, 0.02), 0.012, 0.012, 5, line, Color(-1, 0, 0), "fiber")
				var end := Vector3(-0.3, 0.025, 0.012) if k >= 2 else Vector3(0.45, 0.01, 0.12)
				b.cylinder(tip, end, 0.002, 0.002, 3, line, Color(-1, 0, 0), "fiber")
			if swap:
				# The chitin hook on the line, then untied and laid aside; the
				# copper hook beside the rod until it goes on.
				_hook(b, "chitin_hook", Vector3(-0.32, 0.01, 0.06) if steps == 0 else Vector3(-0.1, 0.01, 0.2))
				_hook(b, hook, Vector3(-0.2, 0.01, 0.14))
			else:
				_hook(b, hook, Vector3(-0.32, 0.01, 0.06))
		"meat_bait":
			# The meat torn into smaller and smaller pieces.
			var left := 1.0 - k / float(n)
			var meat: Color = Items.def("raw_meat").color
			if left > 0.0:
				b.blob(Vector3(0, 0.04, 0), Vector3(0.12, 0.04, 0.09) * (0.4 + 0.6 * left), 2, 7, meat, _rng, 0.12, "organic")
			for i in k * 2:
				var a := TAU * i / 6.0 + 0.4
				b.blob(Vector3(cos(a) * 0.18, 0.015, sin(a) * 0.14), Vector3(0.025, 0.015, 0.02), 1, 5, Items.def("meat_bait").color, _rng, 0.3, "organic")
		"spindle_whorl_unfired":
			# A ball of clay, pressed into a disc, then pierced.
			var col: Color = Items.def("clay").color
			if k < 2:
				b.blob(Vector3(0, 0.03, 0), Vector3(0.035, 0.03, 0.035), 4, 7, col, _rng, 0.3 if k == 0 else 0.03, "clay")
			else:
				Assets.whorl(b, col, Vector3(0, 0.008, 0), Vector3.UP, false)
		"spindle":
			# The stick whittled smooth, then the whorl pushed onto it.
			Assets.stick(b, _rng, Vector3(-0.22, 0.016, 0), Vector3(0.22, 0.016, 0), 0.012 if k >= 1 else 0.015)
			if k >= 2:
				Assets.whorl(b, Items.def("spindle_whorl").color, Vector3(-0.13, 0.04, 0), Vector3.RIGHT, true)
			else:
				Assets.whorl(b, Items.def("spindle_whorl").color, Vector3(0.05, 0.008, 0.12), Vector3.UP, true)
			if k >= 1:
				for i in 6:
					b.box(Vector3(_rng.randf_range(-0.15, 0.15), 0.002, _rng.randf_range(0.04, 0.09)), Vector3(0.02, 0.002, 0.006),
							Assets.CUT_WOOD, Basis(Vector3.UP, _rng.randf() * PI), "wood")
		"string":
			# A spindle turning by the fiber: its thread draws out finer and
			# winds on above the whorl as the work goes.
			var sp_from := Vector3(-0.26, 0.04, 0.08)
			var sp_to := Vector3(0.12, 0.04, 0.08)
			var turn := Basis(Vector3.RIGHT, _roll * 3.0)
			Assets.stick(b, _rng, sp_from, sp_to, 0.009)
			Assets.whorl(b, Items.def("spindle_whorl").color, sp_from.lerp(sp_to, 0.25), Vector3.RIGHT, true)
			var thread: Color = FIBER.lerp(Items.def("string").color, progress)
			if progress > 0.0:
				b.cylinder(sp_from.lerp(sp_to, 0.35), sp_from.lerp(sp_to, 0.35 + 0.4 * progress), 0.012 + 0.012 * progress, 0.012 + 0.012 * progress, 6,
						thread, Color(-1, 0, 0), "fiber")
			var pts := []
			var radii := []
			for i in 9:
				var t := i / 8.0
				var w := turn * Vector3(0, sin(t * TAU * 3.0) * 0.004, cos(t * TAU * 3.0) * 0.004)
				pts.append(Vector3(lerpf(0.12, 0.3, t), 0.04 - t * 0.02, lerpf(0.08, -0.04, t)) + w)
				radii.append(lerpf(0.003, 0.012 * (1.0 - progress * 0.6), t))
			b.tube(pts, radii, 3, [thread], "fiber")
			b.blob(Vector3(0.3, 0.025, -0.06), Vector3(0.07, 0.025, 0.06) * (1.0 - progress * 0.75), 2, 6, FIBER, _rng, 0.35, "fiber")
		"clay_bowl_unfired":
			var col: Color = Items.def("clay").color
			Assets.bowl(b, col, Vector3.ZERO, 1.0, maxf(k / float(n), 0.15))
			b.blob(Vector3(0.22, 0.04, 0.08), Vector3(0.08, 0.045, 0.06) * (1.0 - k / float(n) * 0.7), 2, 6, col, _rng, 0.12, "clay")
		"tuyere_unfired":
			# Clay rolled round a stick into a thick tube, longer each step;
			# the last click draws the stick out.
			var col: Color = Items.def("clay").color.lerp(Items.def("tuyere_unfired").color, k / float(n))
			Assets.stick(b, _rng, Vector3(-0.22, 0.04, 0), Vector3(0.2, 0.04, 0), 0.012)
			if k > 0:
				var half := 0.12 * k / float(n - 1)
				b.cylinder(Vector3(-half, 0.04, 0), Vector3(half, 0.04, 0), 0.035, 0.035, 10, col, Color(-1, 0, 0), "clay")
			if k < n - 1:
				b.blob(Vector3(0.05, 0.035, 0.14), Vector3(0.07, 0.04, 0.055) * (1.0 - k / float(n) * 0.8), 2, 6, Items.def("clay").color, _rng, 0.12, "clay")
		"blowpipe_unfired":
			# A green Calamites shoot sawn square (its leafy collars and pale
			# cone trimmed off), the pith pushed out of its joints in crumbs,
			# then a clay tip moulded on. It browns toward the pole's wood
			# (Assets "blowpipe") as it is worked.
			var shoot: Color = Items.def("calamites_shoot").color
			var wood: Color = shoot.lerp(Assets.WOOD, clampf(k / float(n - 1), 0.0, 1.0))
			var x0 := -0.38 if k == 0 else -0.35
			var x1 := 0.3 if k == 0 else 0.28
			for j in 5:
				var a := lerpf(x0, x1, j / 5.0)
				var e := lerpf(x0, x1, (j + 1) / 5.0)
				b.cylinder(Vector3(a, 0.02, 0), Vector3(e, 0.02, 0), 0.018 - j * 0.0005, 0.017 - j * 0.0005, 6, wood * (0.96 + 0.04 * (j % 2)), Color(-1, 0, 0), "organic")
				if j < 4:
					# The joint: a collar of tiny leaves on the shoot, a
					# trimmed ridge once it is sawn.
					var leafy := k == 0
					b.cylinder(Vector3(e - 0.005, 0.02, 0), Vector3(e + 0.005, 0.02, 0), 0.024 if leafy else 0.019, 0.024 if leafy else 0.019, 6,
							shoot.darkened(0.4) if leafy else wood.darkened(0.2), Color(-1, 0, 0), "organic")
			if k == 0:
				b.cone(Vector3(x1, 0.02, 0), Vector3(x1 + 0.08, 0.02, 0), 0.014, 6, shoot.lightened(0.3), "organic")
			else:
				for x in [x0, x1]:
					var out := -1.0 if x == x0 else 1.0
					b.cylinder(Vector3(x, 0.02, 0), Vector3(x + out * 0.003, 0.02, 0), 0.0175, 0.0175, 6, Assets.CUT_WOOD, Color(-1, 0, 0), "wood")
					if k >= 2:
						b.cylinder(Vector3(x + out * 0.003, 0.02, 0), Vector3(x + out * 0.004, 0.02, 0), 0.009, 0.009, 6, Color(0.12, 0.09, 0.06), Color(-1, 0, 0), "wood")
				# The cut-off cone and leafy ends lie beside it.
				b.cone(Vector3(0.36, 0.012, 0.09), Vector3(0.43, 0.012, 0.11), 0.012, 6, shoot.lightened(0.2), "organic")
			if k >= 2:
				for i in 6:
					b.blob(Vector3(x0 - 0.04 - _rng.randf() * 0.06, 0.006, _rng.randf_range(-0.04, 0.04)), Vector3.ONE * _rng.randf_range(0.006, 0.01), 1, 4,
							Color(0.86, 0.82, 0.68), _rng, 0.3, "organic")
			var clay: Color = Items.def("clay").color.lerp(Items.def("blowpipe_unfired").color, 0.5)
			if k >= n:
				b.cylinder(Vector3(x1 - 0.01, 0.02, 0), Vector3(x1 + 0.08, 0.02, 0), 0.019, 0.011, 6, Items.def("blowpipe_unfired").color, Color(-1, 0, 0), "clay")
			else:
				b.blob(Vector3(0.3, 0.03, 0.14), Vector3(0.045, 0.03, 0.04), 2, 6, clay, _rng, 0.15, "clay")
		"furnace":
			# Its stone ring, where it will stand: the first click digs the
			# hole, the rest set the river stones round it (as the furnace
			# draws them), the stones still to set piled beside it.
			_work.position = BUILD_AT + Vector3(0, _floor(BUILD_AT), 0)
			var ring_r: float = 0.48
			var stone: Color = Color(0.50, 0.50, 0.47)
			if k > 0:
				b.cylinder(Vector3(0, 0.0, 0), Vector3(0, 0.006, 0), ring_r - 0.02, ring_r - 0.02, 14, Color(0.22, 0.18, 0.13), Color(-1, 0, 0), "solid")
				for i in 6:
					var a := TAU * (i + 0.5) / 6.0 + 0.3
					b.blob(Vector3(cos(a), 0, sin(a)) * (ring_r + 0.3), Vector3(0.09, 0.03, 0.07), 2, 6, Color(0.36, 0.29, 0.21), _rng, 0.3, "solid")
			var set_n := _ring_stones(k, n)
			for i in 8:
				var shade := 0.9 + 0.1 * float(i % 3) / 2.0
				if i < set_n:
					var a := TAU * i / 8.0
					b.blob(Vector3(cos(a), 0, sin(a)) * ring_r + Vector3(0, 0.08, 0), Vector3(0.13, 0.09, 0.11), 2, 7, stone * shade, _rng, 0.15, "stone")
				else:
					var j := i - set_n
					b.blob(Vector3(ring_r + 0.45 + 0.13 * (j % 2), 0.07 + 0.1 * floorf(j / 4.0), -0.25 + 0.14 * floorf(j / 2.0) - 0.28 * floorf(j / 4.0)),
							Vector3(0.11, 0.08, 0.09), 2, 7, stone * shade, _rng, 0.15, "stone")
		"copper_grains", "sifted_copper_ore":
			# Washing grit in the pan, step by step as `step_how` says: water
			# scooped in, the grit swirled round into a ring, the pan tipped to
			# pour the light grit off (less left each time), until only the
			# heavy copper or ore is left in the bottom.
			var how: Array = recipe.get("step_how", [])
			var last: String = String(how[k - 1]).to_lower() if k > 0 and k <= how.size() else ""
			var pours := 0
			var wet := false
			for i in mini(k, how.size()):
				var h := String(how[i]).to_lower()
				if "pour" in h:
					pours += 1
					wet = false
				if "scoop" in h or ("swirl" in h and not "pour" in h and wet):
					wet = true
			var swirl := "swirl" in last
			_pour_tilt = 0.45 if "pour" in last else 0.0
			Assets.bowl(b, Items.def("washing_pan").color, Vector3.ZERO, 1.0, 1.0)
			var grit: Color = Items.def(recipe.in.keys()[0]).color
			var heavy: Color = COPPER.lightened(0.15) if recipe.out == "copper_grains" else Items.def("sifted_copper_ore").color
			var light := maxi(14 - pours * 6, 0)
			for i in light + 5:
				# The heavy bits (the last five) settle in the bottom, bigger.
				var a := _rng.randf() * TAU
				var d := _rng.randf_range(0.0, 0.03) if i >= light else (_rng.randf_range(0.05, 0.085) if swirl else _rng.randf_range(0.0, 0.05))
				var g := _rng.randf_range(0.01, 0.015) if i >= light else _rng.randf_range(0.006, 0.011)
				var y := 0.012 + _rng.randf() * 0.01
				b.blob(Vector3(cos(a) * d, y, sin(a) * d), Vector3(g, g * 0.6, g), 2, 5,
						heavy if i >= light else grit.lightened(_rng.randf_range(0.0, 0.15)), _rng, 0.3, "metal" if i >= light and recipe.out == "copper_grains" else "solid")
			if wet:
				var murk: float = 0.5 if swirl else 0.15
				b.lathe([Vector2(0.105, 0.045), Vector2(0.0, 0.045)], 12, Items.def("pot_dirty").color.lerp(grit.darkened(0.3), murk), "solid", Vector3.ZERO, false)
		"washing_pan_unfired":
			# The ash kneaded into the clay (greying it), pressed out wider and
			# its rim pinched up with each step until it is the shallow pan.
			var f := k / float(n)
			var col: Color = Items.def("clay").color.lerp(Items.def("washing_pan_unfired").color, f)
			if k > 0:
				Assets.bowl(b, col, Vector3.ZERO, lerpf(0.7, 1.0, f), maxf(f, 0.15))
			b.blob(Vector3(0.22, 0.04, 0.08), Vector3(0.09, 0.05, 0.07) * (1.0 - f * 0.8), 2, 6, col, _rng, 0.12, "clay")
			if k < n:
				b.blob(Vector3(0.2, 0.012, -0.13), Vector3(0.05, 0.015, 0.04) * (1.0 - f * 0.9), 2, 6, Items.def("ash").color, _rng, 0.2, "organic")
		"mould_axe_unfired", "mould_knife_unfired", "mould_spear_unfired", "mould_hammer_unfired", "mould_saw_unfired", "mould_shovel_unfired", "mould_bar_unfired", "mould_hook_unfired", "mould_beads_unfired", "mould_nail_unfired":
			# The ash kneaded into the clay, the lump pressed into a thick
			# slab, then its hollow (Assets.mould_hollow, each kind its own)
			# cut in over the last steps, larger and deeper each click.
			var col: Color = Items.def("clay").color.lerp(Items.def(recipe.out).color, k / float(n))
			if k == 0:
				for i in 3:
					b.blob(Vector3(-0.06 + i * 0.07, 0.03, 0.02 * (i - 1)), Vector3(0.045, 0.032, 0.04), 2, 6, Items.def("clay").color, _rng, 0.15, "clay")
				b.blob(Vector3(0.12, 0.012, -0.1), Vector3(0.05, 0.015, 0.04), 2, 6, Items.def("ash").color, _rng, 0.2, "organic")
			elif k == 1:
				b.blob(Vector3(0, 0.045, 0), Vector3(0.1, 0.045, 0.08), 2, 7, col, _rng, 0.1, "clay")
			else:
				Assets.mould(b, col, Assets.mould_kind(recipe.out), _mould_cut(k, n))
				if k < n:
					# The trimmings from the cut.
					for i in k - 1:
						b.blob(Vector3(0.18, 0.01, -0.06 + i * 0.05), Vector3(0.018, 0.01, 0.014), 1, 5, col, _rng, 0.3, "clay")
		"woodworking_tools":
			Assets.chisel_saw(b, _rng, k)
		"papermaking_tools":
			Assets.paper_screen(b, _rng, Vector3(-0.1, 0, 0), k / float(n))
			Assets.bowl(b, Items.def("clay_bowl").color, Vector3(0.24, 0, 0.02), 0.9)
		"paper_wet":
			# Fiber mashed to pulp in the bowl, then a sheet lifted on the screen.
			var bowl_at := Vector3(0.2, 0, 0.02)
			var pulp: Color = Items.def("paper_wet").color
			var mashed := mini(k, 3) / 3.0
			Assets.bowl(b, Items.def("clay_bowl").color, bowl_at, 1.3)
			b.cylinder(bowl_at + Vector3(0, 0.014, 0), bowl_at + Vector3(0, 0.07, 0), 0.12, 0.15, 10, Color(0.36, 0.38, 0.28).lerp(pulp, mashed), Color(-1, 0, 0), "organic")
			if mashed < 1.0:
				b.blob(bowl_at + Vector3(0, 0.08, 0), Vector3(0.09, 0.03, 0.08) * (1.0 - mashed * 0.8), 2, 6, FIBER, _rng, 0.3, "fiber")
			Assets.paper_screen(b, _rng, Vector3(-0.18, 0, 0), 1.0)
			if k >= 3:
				Assets.paper(b, _rng, pulp, Vector3(-0.18, 0.022, 0), 0.0 if k == 3 else 1.0, 0.58)
		"pencil_core_unfired":
			# Ash kneaded into the clay, then rolled out into a thin rod.
			var clay: Color = Items.def("clay").color
			var mix: Color = Items.def("pencil_core_unfired").color
			match k:
				0:
					b.blob(Vector3(-0.07, 0.03, 0), Vector3(0.05, 0.03, 0.045), 2, 6, clay, _rng, 0.15, "clay")
					b.blob(Vector3(0.08, 0.015, 0), Vector3(0.05, 0.015, 0.05), 2, 6, Items.def("ash").color, _rng, 0.3, "organic")
				1:
					b.blob(Vector3(0, 0.03, 0), Vector3(0.05, 0.03, 0.045), 4, 10, mix, _rng, 0.06, "clay")
				_:
					b.cylinder(Vector3(-0.07, 0.014, 0), Vector3(0.07, 0.014, 0), 0.014, 0.014, 8, mix, Color(-1, 0, 0), "clay")
		"ash_pencil":
			Assets.pencil(b, _rng, k)
		"pot_sealed":
			# The open pot of preserves; the cap pressed into its mouth, then
			# the wax worked round the rim, half and then all the way.
			Assets.pot(b, Assets.FIRED, 1.0)
			b.lathe([Vector2(0.075, 0.17), Vector2(0.0, 0.17)], 10, Items.def("pot_preserves").color, "solid", Vector3.ZERO, false)
			var cap := Vector3.ZERO if k >= 1 else Vector3(0.24, -0.196, 0.04)
			b.cylinder(cap + Vector3(0, 0.196, 0), cap + Vector3(0, 0.212, 0), 0.08, 0.074, 10, Assets.CANTEEN_WOOD, Assets.CANTEEN_WOOD * 0.9, "wood")
			b.cylinder(cap + Vector3(0, 0.212, 0), cap + Vector3(0, 0.228, 0), 0.016, 0.013, 7, Assets.CANTEEN_WOOD * 0.92, Color(-1, 0, 0), "wood")
			var wax: Color = Items.def("wax").color
			if k >= 2:
				b.cylinder(Vector3(0, 0.183, 0), Vector3(0, 0.196, 0), 0.086, 0.086, 10, wax, Color(-1, 0, 0), "solid")
			else:
				b.blob(Vector3(-0.22, 0.02, 0.06), Vector3(0.04, 0.02, 0.035), 2, 6, wax, _rng, 0.2, "solid")
		"chart_map":
			# The pencil sharpened, then a border ruled round the sheet (two
			# sides at a time) and a compass rose in its corner.
			Assets.paper(b, _rng, Items.def("paper_sheet").color, BLUEPRINT_AT, 1.0, 0.85)
			var sides := [[Vector2(-0.2, -0.14), Vector2(0.2, -0.14)], [Vector2(0.2, -0.14), Vector2(0.2, 0.14)],
					[Vector2(0.2, 0.14), Vector2(-0.2, 0.14)], [Vector2(-0.2, 0.14), Vector2(-0.2, -0.14)]]
			for j in mini(maxi(k - 1, 0) * 2, 4):
				Assets.line_on(b, BLUEPRINT_AT, sides[j][0], sides[j][1])
			if k >= 4:
				var rose := Vector2(0.14, 0.08)
				Assets.line_on(b, BLUEPRINT_AT, rose + Vector2(0, -0.04), rose + Vector2(0, 0.04))
				Assets.line_on(b, BLUEPRINT_AT, rose + Vector2(-0.03, 0), rose + Vector2(0.03, 0))
			Assets.pencil(b, _rng)
			if k == 0:
				b.blob(Vector3(0.2, 0.012, 0.035), Vector3(0.05, 0.007, 0.022), 2, 6, Assets.CHERT, _rng, 0.1, "stone")
			for i in mini(k, 3):
				b.box(Vector3(0.17 + _rng.randf_range(0, 0.08), 0.002, _rng.randf_range(0.03, 0.09)), Vector3(0.012, 0.002, 0.006),
						Assets.CUT_WOOD, Basis(Vector3.UP, _rng.randf() * PI), "wood")
		"blueprint_softwood_house", "blueprint_dock", "blueprint_outpost", "blueprint_dock_house", "blueprint_hardwood_house":
			# The house (or dock) drawn a few lines at a time on the sheet (two
			# side by side for the big houses), the pencil beside it,
			# sharpened with the blade as it goes (`sharpen`).
			var sheets: Array = Assets.blueprint_sheet_spots(recipe.out)
			for i in sheets.size():
				var at: Vector3 = BLUEPRINT_AT + Vector3(sheets[i].x, -0.0005 * i, -sheets[i].y)
				Assets.paper(b, _rng, Items.def("paper_sheet").color * (1.0 - 0.03 * i), at, 1.0, 0.85)
			var drawn: int = k - recipe.sharpen.filter(func(s): return s < k).size()
			for g in drawn:
				for seg in Assets.blueprint_lines(g, recipe.out):
					Assets.line_on(b, BLUEPRINT_AT, seg[0], seg[1])
			Assets.pencil(b, _rng)
			if k in recipe.sharpen:
				b.blob(Vector3(0.2, 0.012, 0.035), Vector3(0.05, 0.007, 0.022), 2, 6, Assets.CHERT, _rng, 0.1, "stone")
			for i in mini(k, 6):
				b.box(Vector3(0.17 + _rng.randf_range(0, 0.08), 0.002, _rng.randf_range(0.03, 0.09)), Vector3(0.012, 0.002, 0.006),
						Assets.CUT_WOOD, Basis(Vector3.UP, _rng.randf() * PI), "wood")
		"mattress":
			_mattress_work(b, k, n)
		"framed_pack":
			var st := _stage(k, n, 6)
			Assets.framed_pack(b, Items.def("framed_pack").get("color", Assets.CORD), _rng, st)
			for i in maxi(2 - maxi(st - 4, 0), 0):
				b.blob(Vector3(0.36, 0.015, 0.25 - i * 0.09), Vector3(0.04, 0.015, 0.035), 2, 7, Items.def("cordage").color, _rng, 0.1, "fiber")
		"fire_striker":
			var st := _stage(k, n, 4)
			var iron: Color = Items.def("iron_striker").get("color", Color(0.4, 0.4, 0.42))
			_striker(b, iron, 1.0)
			var flint: Color = Items.def("flint").color
			if st >= 1:
				b.blob(Vector3(0, 0.022, 0.012), Vector3(0.03, 0.018, 0.024), 1, 5, flint, _rng, 0.2)
			else:
				b.blob(Vector3(0.12, 0.018, 0.06), Vector3(0.03, 0.018, 0.024), 1, 5, flint, _rng, 0.2)
			if st >= 2:
				Assets.lashing(b, Vector3(-0.012, 0.018, -0.012), Vector3(0.012, 0.018, -0.012), 0.024, st - 1)
			if st < 4:
				b.blob(Vector3(-0.12, 0.01, 0.06), Vector3(0.03, 0.01, 0.026) * (1.0 - 0.2 * maxi(st - 1, 0)), 2, 6, Items.def("cordage").color, _rng, 0.1, "fiber")
		"suture_kit":
			_suture_work(b, k, n)
		"keycard_jr":
			# The stack of papers on the left, those read turned over on the right.
			for i in n:
				var read := i < k
				var y := 0.002 + (i if read else n - 1 - i) * 0.004
				var at := Vector3(0.16 if read else -0.13, y, 0.0)
				var turn := _rng.randf_range(-0.12, 0.12)
				b.box(at, Vector3(0.21, 0.002, 0.28), Items.def("papers").color * _rng.randf_range(0.9, 1.0), Basis(Vector3.UP, turn), "fiber")
		"beam_segment":
			b.cylinder(Vector3(-0.35, 0.07, 0), Vector3(0.35, 0.07, 0), 0.06, 0.06, 8, STEEL, Color(-1, 0, 0), "metal")
			for i in 2:
				var x := -0.15 + i * 0.3
				if i < k:
					b.cylinder(Vector3(x - 0.05, 0.07, 0), Vector3(x + 0.05, 0.07, 0), 0.1, 0.1, 8, COPPER)
				else:
					b.cylinder(Vector3(x, 0.0, 0.25), Vector3(x, 0.1, 0.25), 0.1, 0.1, 8, COPPER)
		"injector":
			b.box(Vector3(0, 0.01, -0.05), Vector3(0.5, 0.02, 0.2), Color(0.4, 0.42, 0.45), Basis(), "metal")
			if k >= 1:
				b.box(Vector3(-0.1, 0.1, -0.05), Vector3(0.18, 0.18, 0.12), Color(0.25, 0.45, 0.85))
			else:
				b.box(Vector3(-0.3, 0.06, 0.2), Vector3(0.12, 0.18, 0.18), Color(0.25, 0.45, 0.85))
			if k >= 2:
				b.tube([Vector3(-0.1, 0.2, -0.05), Vector3(0.0, 0.24, -0.05), Vector3(0.12, 0.06, -0.05)], [0.01, 0.01, 0.01], 4, [COPPER])
			else:
				b.cylinder(Vector3(0.25, 0, 0.2), Vector3(0.25, 0.1, 0.2), 0.1, 0.1, 8, COPPER)
	if b.is_empty() and _built_parts().has("parts"):
		_parts_work(b, k, n)
	if b.is_empty() and recipe.get("act", "") == "steps" and not recipe.has("wood") and not recipe.has("butcher") \
			and not recipe.get("cast", false) and not recipe.has("melt"):
		_assembly_work(b, k, n)
	_work.mesh = b.commit(Assets.materials) if not b.is_empty() else null
	_fit_to_ground()
	if _on_anvil():
		_place_on_anvil()
	if _stroke.visible:
		_pose_stroke()
	if _pour_tilt != 0.0:
		# Tipped up on one side, the far rim held over the water.
		_work.rotation.z += _pour_tilt
		_work.position.y += 0.06
	if recipe.out == "workbench" and player and player.world:
		_work.position = BUILD_AT + Vector3(0, player.world.bench_height(to_global(BUILD_AT), global_rotation.y) - global_position.y, 0)
	if recipe.has("wood") and wood_on() != "":
		# Marks on the wood itself, drawn over it so nothing hides them.
		_marker.visible = true
		_marker.material_override = _marker_on_top()
		_marker.global_position = _wood_mark(k, n)
		_marker_size = 2.5
		if k > 0:
			# Chips of fresh wood scattered where you have been chopping.
			var chips := MeshBuilder.new()
			var at := _work.to_local(Vector3(_marker.global_position.x, global_position.y + _floor(WORK), _marker.global_position.z))
			for i in mini(k * 2, 14):
				var a := _rng.randf() * TAU
				var d := _rng.randf_range(0.1, 0.45)
				chips.box(at + Vector3(cos(a) * d, 0.006, sin(a) * d), Vector3(0.05, 0.01, 0.03), Assets.CUT_WOOD * _rng.randf_range(0.85, 1.05),
						Basis(Vector3.UP, _rng.randf() * TAU), "wood")
			_work.mesh = chips.commit(Assets.materials)
	elif recipe.has("butcher") and carcass:
		# Spots along the body, drawn over it so the carcass never hides them.
		_marker.visible = true
		_marker.material_override = _marker_on_top()
		var top: float = carcass.global_position.y - global_position.y + carcass.def.hit_h + 0.15
		var along := carcass.global_transform.basis.z.normalized()
		var span: float = clampf(carcass.def.radius * 0.5, 0.2, 0.7)
		var f: float = (k + 0.5) / float(n) * 2.0 - 1.0
		_marker.global_position = carcass.global_position + along * span * f
		_marker.position.y = top
		_marker_size = 2.5
	elif recipe.act == "steps":
		_marker.visible = true
		# Drawn over everything (the work, the furnace and its charcoal, the
		# ground), so no step's mark is ever hidden behind or inside the work.
		_marker.material_override = _marker_on_top()
		_marker_size = 1.0
		_marker.position = _mark_local(k) + Vector3(0, 0.03, 0)


static func _mould_cut(k: int, n: int) -> float:
	## How far a mould's hollow is cut after k of its n steps: nothing until
	## the slab is pressed (2 steps), then in even bites to the full hollow.
	return clampf((k - 1) / float(n - 1), 0.0, 1.0) if k >= 2 else 0.0


const CLAMP_CLAY_STEPS := 3  # a charcoal clamp's last steps plaster on the clay
const CLAMP_PATCHES := 12     # patches of clay that cover it


static func _clamp_wood(k: int, n: int) -> int:
	## Firewood stood in a charcoal clamp's pit after k of its n steps (the
	## first digs the pit, the last few plaster on the clay).
	var w := maxi(n - 1 - CLAMP_CLAY_STEPS, 1)
	return 0 if k <= 1 else mini(10, ceili(10.0 * (k - 1) / w))


static func _clamp_clay(k: int, n: int) -> int:
	## Patches of clay plastered on a charcoal clamp after k of its n steps.
	var start := maxi(n - CLAMP_CLAY_STEPS, 2)
	return 0 if k <= start else mini(CLAMP_PATCHES, ceili(float(CLAMP_PATCHES) * (k - start) / CLAMP_CLAY_STEPS))


func _stage(k: int, n: int, total: int) -> int:
	## Step k of n as one of a job's own `total` stages (the same whatever
	## pace the tools set).
	return total if k >= n else floori(k * total / float(maxi(n, 1)))


# --- Furniture and gear nailed up at the bench: one part sawn and nailed on
# each step, drawn smaller (`sc`) like a barrel, the boards and nails beside it
# going down. Each part: `s` the stage it goes on at, `c` its centre and `z`
# its size (full size, metres), `k` its shade, `col` a colour of its own, `u`
# the last stage it lies loose beside the work (a loose copy, before it is
# fitted), `cyl` [from, to, r] for round parts, `lash` [from, to, r] for a
# lashing, `n` false for no nails showing.

func _built_parts() -> Dictionary:
	var out: String = recipe.get("out", "")
	var refit: bool = recipe.get("in", {}).has("pocket_whetstone_case")
	if _parts_cache_key == out + str(refit):
		return _parts_cache
	_parts_cache_key = out + str(refit)
	_parts_cache = _parts_def(out, refit)
	return _parts_cache


var _parts_cache_key := ""
var _parts_cache := {}


static func _pb(st: int, c: Vector3, z: Vector3, extra := {}) -> Dictionary:
	var d := {"s": st, "c": c, "z": z}
	d.merge(extra)
	return d


static func _parts_def(out: String, refit := false) -> Dictionary:
	var parts := []
	match out:
		"storage_crate":
			parts.append(_pb(0, Vector3(0, 0.02, 0), Vector3(0.92, 0.04, 0.66)))
			parts.append(_pb(1, Vector3(0, 0.36, 0.31), Vector3(0.92, 0.64, 0.04)))
			parts.append(_pb(2, Vector3(0, 0.36, -0.31), Vector3(0.92, 0.64, 0.04)))
			parts.append(_pb(3, Vector3(-0.44, 0.36, 0), Vector3(0.04, 0.64, 0.58)))
			parts.append(_pb(4, Vector3(0.44, 0.36, 0), Vector3(0.04, 0.64, 0.58)))
			for z in [-0.345, 0.345]:
				parts.append(_pb(5, Vector3(0, 0.06, z), Vector3(0.95, 0.09, 0.02), {"k": 0.82}))
				parts.append(_pb(6, Vector3(0, 0.63, z), Vector3(0.95, 0.09, 0.02), {"k": 0.82}))
			for x in [-0.465, 0.465]:
				parts.append(_pb(7, Vector3(x, 0.34, 0), Vector3(0.02, 0.68, 0.69), {"k": 0.82}))
			return {"parts": parts, "sc": 0.42, "steps": 8, "boards": 4}
		"wooden_table":
			var i := 0
			for x in [-0.62, 0.62]:
				for z in [0.32, -0.32]:
					parts.append(_pb(i, Vector3(x, 0.36, z), Vector3(0.07, 0.72, 0.07), {"k": 0.85, "n": false}))
					i += 1
			parts.append(_pb(4, Vector3(0, 0.67, 0.3), Vector3(1.24, 0.08, 0.03), {"k": 0.9}))
			parts.append(_pb(5, Vector3(0, 0.67, -0.3), Vector3(1.24, 0.08, 0.03), {"k": 0.9}))
			parts.append(_pb(6, Vector3(0, 0.74, 0.2), Vector3(1.4, 0.05, 0.4)))
			parts.append(_pb(7, Vector3(0, 0.74, -0.2), Vector3(1.4, 0.05, 0.4)))
			return {"parts": parts, "sc": 0.3, "steps": 8, "boards": 4}
		"wooden_chair":
			# Its back away from you.
			for x in [-0.19, 0.19]:
				parts.append(_pb(0, Vector3(x, 0.22, 0.19), Vector3(0.045, 0.44, 0.045), {"k": 0.85, "n": false}))
				parts.append(_pb(1, Vector3(x, 0.22, -0.19), Vector3(0.045, 0.44, 0.045), {"k": 0.85, "n": false}))
				parts.append(_pb(4, Vector3(x, 0.7, -0.205), Vector3(0.045, 0.5, 0.04), {"k": 0.85, "n": false}))
			for z in [-0.19, 0.19]:
				parts.append(_pb(2, Vector3(0, 0.12, z), Vector3(0.34, 0.03, 0.03), {"k": 0.8}))
			parts.append(_pb(3, Vector3(0, 0.45, 0), Vector3(0.44, 0.04, 0.44)))
			parts.append(_pb(5, Vector3(0, 0.88, -0.206), Vector3(0.42, 0.1, 0.03)))
			return {"parts": parts, "sc": 0.45, "steps": 6, "boards": 2}
		"wall_rack":
			# The backing board lies ready; the other is cut into pegs.
			parts.append(_pb(-1, Vector3(0, 0.015, 0), Vector3(1.1, 0.03, 0.16), {"n": false}))
			for i in 6:
				var x := -0.45 + i * 0.18
				parts.append(_pb(i, Vector3.ZERO, Vector3.ZERO, {"cyl": [Vector3(x, 0.03, 0), Vector3(x, 0.1, 0.015), 0.012], "k": 0.8}))
			return {"parts": parts, "sc": 0.55, "steps": 6, "boards": 1}
		"wooden_bed":
			var dark := 0.72
			for z in [-0.48, 0.48]:
				parts.append(_pb(0, Vector3(-0.98, 0.36, z), Vector3(0.09, 0.72, 0.09), {"k": dark, "n": false}))
				parts.append(_pb(3, Vector3(0.98, 0.17, z), Vector3(0.09, 0.34, 0.09), {"k": dark, "n": false}))
			parts.append(_pb(1, Vector3(-0.98, 0.5, 0), Vector3(0.05, 0.42, 0.9)))
			parts.append(_pb(2, Vector3(-0.98, 0.72, 0), Vector3(0.1, 0.05, 1.07), {"k": dark}))
			parts.append(_pb(4, Vector3(0.98, 0.34, 0), Vector3(0.05, 0.2, 0.9)))
			parts.append(_pb(5, Vector3(0, 0.25, 0.48), Vector3(2.0, 0.14, 0.07)))
			parts.append(_pb(6, Vector3(0, 0.25, -0.48), Vector3(2.0, 0.14, 0.07)))
			for i in 7:
				parts.append(_pb(7 + floori(i / 3.0) if i < 6 else 9, Vector3(-0.78 + i * 0.26, 0.3, 0), Vector3(0.09, 0.02, 0.88), {"k": dark}))
			var tick := Color(0.84, 0.79, 0.66)
			parts.append(_pb(10, Vector3(0, 0.39, 0), Vector3(1.86, 0.17, 0.9), {"col": tick, "n": false, "slot": "fiber"}))
			for x in [-0.6, -0.2, 0.2, 0.6]:
				parts.append(_pb(10, Vector3(x, 0.477, 0), Vector3(0.012, 0.005, 0.91), {"col": tick * 0.76, "n": false, "slot": "fiber"}))
			var wool := Color(0.42, 0.34, 0.27)
			parts.append(_pb(11, Vector3(0.29, 0.49, 0), Vector3(1.24, 0.035, 0.97), {"col": wool, "n": false, "slot": "fiber"}))
			parts.append(_pb(11, Vector3(-0.28, 0.512, 0), Vector3(0.14, 0.02, 0.96), {"col": wool * 1.3, "n": false, "slot": "fiber"}))
			parts.append(_pb(11, Vector3(-0.68, 0.52, 0), Vector3(0.36, 0.11, 0.6), {"col": Color(0.92, 0.89, 0.80), "n": false, "slot": "fiber"}))
			return {"parts": parts, "sc": 0.22, "steps": 12, "boards": 6}
		"handcart":
			for x in [-1.0, 1.0]:
				var i := 0 if x < 0.0 else 1
				parts.append(_pb(i, Vector3.ZERO, Vector3.ZERO, {"cyl": [Vector3(x * 0.548, 0.42, 0.2), Vector3(x * 0.628, 0.42, 0.2), 0.42], "k": 0.72, "n": false}))
				parts.append(_pb(6 + i, Vector3(x * 0.49, 0.66, 0.1), Vector3(0.05, 0.16, 1.52), {"k": 0.85}))
				parts.append(_pb(8 + i, Vector3(x * 0.45, 0.6, -0.95), Vector3(0.06, 0.06, 0.8), {"k": 0.9, "n": false}))
				parts.append(_pb(11 + i, Vector3.ZERO, Vector3.ZERO, {"lash": [Vector3(x * 0.45, 0.6, -0.62), Vector3(x * 0.45, 0.6, -0.5), 0.05]}))
				parts.append(_pb(13, Vector3.ZERO, Vector3.ZERO, {"cyl": [Vector3(x * 0.628, 0.42, 0.2), Vector3(x * 0.67, 0.42, 0.2), 0.05], "k": 0.5, "n": false}))
			parts.append(_pb(2, Vector3.ZERO, Vector3.ZERO, {"cyl": [Vector3(-0.62, 0.42, 0.2), Vector3(0.62, 0.42, 0.2), 0.035], "k": 0.6, "n": false}))
			for i in 3:
				parts.append(_pb(3 + i, Vector3(-0.333 + i * 0.333, 0.56, 0.1), Vector3(0.33, 0.07, 1.5)))
			parts.append(_pb(10, Vector3(0, 0.26, 0.8), Vector3(0.06, 0.52, 0.06), {"k": 0.8}))
			return {"parts": parts, "sc": 0.24, "steps": 14, "boards": 6}
		"pack_frame":
			var wood := Color(0.62, 0.48, 0.30)
			for x in [-0.17, 0.17]:
				parts.append(_pb(0 if x < 0.0 else 1, Vector3(x, 0.023, 0), Vector3(0.045, 0.045, 0.78), {"col": wood, "n": false}))
			var zs := [-0.33, -0.1, 0.14, 0.33]
			for i in 4:
				parts.append(_pb(2 + floori(i / 2.0), Vector3(0.34 + i * 0.07, 0.011, 0), Vector3(0.05, 0.022, 0.43), {"col": wood * 0.88, "u": 4 + i, "n": false}))
				parts.append(_pb(4 + i, Vector3(0, 0.056, zs[i]), Vector3(0.43, 0.022, 0.05), {"col": wood * 0.88}))
			return {"parts": parts, "sc": 1.0, "steps": 8, "boards": 2}
		"pocket_whetstone":
			var slip: Color = Items.def("whetstone_slip").get("color", Color(0.5, 0.5, 0.5))
			var a := -1 if refit else 0
			var w := -1 if refit else 1
			parts.append(_pb(a, Vector3(0, 0.006, 0), Vector3(0.13, 0.012, 0.045), {"n": false}))
			for z in [-0.02, 0.02]:
				parts.append(_pb(w, Vector3(0, 0.018, z), Vector3(0.13, 0.012, 0.005), {"n": false}))
			for x in [-0.0625, 0.0625]:
				parts.append(_pb(w, Vector3(x, 0.018, 0), Vector3(0.005, 0.012, 0.045), {"n": false}))
			var seat := 0 if refit else 2
			parts.append(_pb(-1, Vector3(0.0, 0.004, 0.07), Vector3(0.11, 0.008, 0.03), {"col": slip, "u": seat, "n": false, "slot": "stone"}))
			parts.append(_pb(seat, Vector3(0, 0.026, 0), Vector3(0.11, 0.008, 0.03), {"col": slip, "n": false, "slot": "stone"}))
			for i in 2:
				var x := -0.06 + i * 0.12
				var st := 1 if refit else 3 + i
				parts.append(_pb(-1, Vector3(x * 0.6, 0.003, -0.06), Vector3(0.012, 0.006, 0.045), {"u": st, "n": false}))
				parts.append(_pb(st, Vector3(x, 0.033, 0), Vector3(0.012, 0.006, 0.045)))
			if not refit:
				parts.append(_pb(-1, Vector3(0.0, 0.006, -0.08), Vector3(0.16, 0.012, 0.05), {"u": 0, "n": false}))
			return {"parts": parts, "sc": 1.0, "steps": 2 if refit else 5, "side": 0.16}
	return {}


func _parts_work(b, k: int, n: int) -> void:
	var d := _built_parts()
	var st := _stage(k, n, d.steps)
	var sc: float = d.sc
	var col: Color = Items.def(recipe.out).get("color", Assets.CUT_WOOD)
	var nail_col: Color = Color(0.40, 0.40, 0.41)
	b.xform = Transform3D(Basis().scaled(Vector3.ONE * sc), Vector3.ZERO)
	for p in d.parts:
		var loose: bool = p.has("u")
		if not (st > p.s and (not loose or st <= p.u)) and not (p.s < 0 and (not loose or st <= p.u)):
			continue
		var c: Color = p.get("col", col * float(p.get("k", 1.0)))
		if p.has("cyl"):
			b.cylinder(p.cyl[0], p.cyl[1], p.cyl[2], p.cyl[2], 12 if p.cyl[2] > 0.1 else 6, c, c * 0.85, "wood")
			continue
		if p.has("lash"):
			Assets.lashing(b, p.lash[0], p.lash[1], p.lash[2], 3)
			continue
		b.box(p.c, p.z, c, Basis(), p.get("slot", "wood"))
		if p.get("n", true) and not loose:
			_part_nails(b, p.c, p.z, nail_col)
	# The boards still to saw, the nails still to drive, and sawdust (full
	# size, even when small work is shown bigger).
	b.xform = Transform3D(Basis().scaled(Vector3.ONE / float(ZOOM.get(recipe.out, 1.0))), Vector3.ZERO)
	var boards := ceili(int(d.get("boards", 0)) * (1.0 - st / float(d.steps)))
	var side := _parts_side(d)
	for i in boards:
		b.box(Vector3(side + 0.06 * (i % 2), 0.012 + 0.024 * i, -0.08), Vector3(0.1, 0.022, 0.5), Items.def("board").color * (0.94 + 0.06 * (i % 2)),
				Basis(Vector3.UP, 0.05 * (i % 3 - 1)), "wood")
	var nails := ceili(mini(int(recipe.get("in", {}).get("any_nail", 0)), 8) * (1.0 - st / float(d.steps)))
	for i in nails:
		_nail(b, nail_col, Vector3(side - 0.02 + (i % 4) * 0.016, 0.004 + 0.006 * floorf(i / 4.0), 0.24), Basis(Vector3.UP, 0.3 * (i % 3 - 1)))
	for i in mini(st * 3, 24):
		b.box(Vector3(_rng.randf_range(-0.3, 0.3), 0.002, _rng.randf_range(0.12, 0.3)), Vector3(0.01, 0.002, 0.006), Assets.CUT_WOOD, Basis(Vector3.UP, _rng.randf() * PI), "wood")
	b.xform = Transform3D.IDENTITY
	if recipe.out == "wooden_bed" and st <= 10:
		# The mattress waits rolled up beside it.
		b.xform = Transform3D(Basis().scaled(Vector3.ONE * 0.5), Vector3(-0.42, 0, 0.18))
		Assets.mattress(b, Items.def("mattress").get("color", Color(0.84, 0.79, 0.66)))
		b.xform = Transform3D.IDENTITY


static func _parts_side(d: Dictionary) -> float:
	## How far to the right the boards and nails wait, clear of the work.
	return float(d.get("side", 0.32 + 0.55 * float(d.sc)))


func _part_nails(b, c: Vector3, z: Vector3, col: Color) -> void:
	## Two nail heads on a part's broad outer face, near each end.
	var thin := 0 if z.x <= z.y and z.x <= z.z else (1 if z.y <= z.z else 2)
	var long := 0 if z.x >= z.y and z.x >= z.z else (1 if z.y >= z.z else 2)
	if thin == long:
		return
	var sgn := 1.0 if thin == 1 or c[thin] >= 0.0 else -1.0
	var out := Vector3.ZERO
	out[thin] = sgn * (z[thin] * 0.5 + 0.002)
	var head := clampf(minf(z[3 - thin - long], z[long]) * 0.18, 0.006, 0.03)
	for e in [-0.4, 0.4]:
		var along := Vector3.ZERO
		along[long] = z[long] * e
		var at := c + out + along
		var dir := out.normalized() * 0.004
		b.cylinder(at - dir, at + dir, head, head, 6, col, Color(-1, 0, 0), "metal")


func _parts_target(k: int) -> Vector3:
	## On top of the part that goes on at this step, the one nearest you when
	## there is a pair (the middle of a pair is inside or under the work).
	var d := _built_parts()
	var st := _stage(k, _drawn_steps().y, d.steps)
	if st == 0 and int(d.get("boards", 0)) > 0:
		# First the boards are sawn: on the pile.
		return Vector3(_parts_side(d), 0.06, -0.08) / float(ZOOM.get(recipe.out, 1.0))
	var best := Vector3.INF
	for p in d.parts:
		if p.s != st:
			continue
		var top: Vector3
		if p.has("cyl"):
			top = (p.cyl[0] + p.cyl[1]) * 0.5 + Vector3(0, p.cyl[2], 0)
		elif p.has("lash"):
			top = (p.lash[0] + p.lash[1]) * 0.5 + Vector3(0, p.lash[2], 0)
		else:
			top = p.c + Vector3(0, p.z.y * 0.5, 0)
		if not best.is_finite() or top.z > best.z + 0.01 or (absf(top.z - best.z) <= 0.01 and top.x > best.x + 0.01):
			best = top
	return best * d.sc + Vector3(0, 0.02, 0) if best.is_finite() else Vector3(0, 0.1, 0)


func _mattress_work(b, k: int, n: int) -> void:
	## The long cloth tick woven a third at a time from the string, packed
	## full of plant fiber until it puffs up, then stitched through in rows
	## and shut.
	var st := _stage(k, n, 8)
	var tick: Color = Items.def("mattress").get("color", Color(0.84, 0.79, 0.66))
	var woven := clampf(st / 3.0, 0.12, 1.0)
	var length := 0.72 * woven
	var h := 0.012 if st < 3 else lerpf(0.04, 0.14, clampf((st - 3) / 2.0, 0.0, 1.0))
	b.box(Vector3(-0.36 + length * 0.5, h * 0.5, 0), Vector3(length, h, 0.44), tick, Basis(), "fiber")
	for i in ceili(8 * (1.0 - clampf(st / 3.0, 0.0, 1.0))):
		b.blob(Vector3(-0.3 + (i % 4) * 0.07, 0.012, 0.32 + 0.05 * floorf(i / 4.0)), Vector3(0.03, 0.012, 0.022), 2, 6, Items.def("string").color, _rng, 0.1, "fiber")
	var stuff := 1.0 - clampf((st - 3) / 3.0, 0.0, 1.0)
	if stuff > 0.0:
		b.blob(Vector3(0.3, 0.05 * stuff, 0.3), Vector3(0.14, 0.06, 0.11) * maxf(stuff, 0.3), 2, 8, Items.def("plant_fiber").color, _rng, 0.3, "fiber")
	if st >= 7:
		for x in [-0.24, 0.0, 0.24]:
			b.box(Vector3(x, h + 0.002, 0), Vector3(0.018, 0.006, 0.45), tick * 0.72, Basis(), "fiber")
	if st >= 8:
		for z in [-0.11, 0.11]:
			b.box(Vector3(0, h + 0.002, z), Vector3(0.73, 0.006, 0.016), tick * 0.78, Basis(), "fiber")


func _suture_steps() -> int:
	return 3 if recipe.get("in", {}).has("suture_kit_used") else 4


func _suture_work(b, k: int, n: int) -> void:
	## The thread drawn across the lump of wax, then wound onto the spool
	## turn by turn, the needle tucked in beside it.
	var total := _suture_steps()
	var st := _stage(k, n, total)
	var col: Color = Items.def("suture_kit").get("color", Color(0.82, 0.78, 0.66))
	b.box(Vector3(0, 0.012, 0), Vector3(0.11, 0.024, 0.07), col * 0.75, Basis(), "fiber")
	b.cylinder(Vector3(-0.05, 0.028, 0.026), Vector3(0.05, 0.028, 0.026), 0.002, 0.001, 4, Items.def("iron_needle").get("color", STEEL), Color(-1, 0, 0), "metal")
	var wax: Color = Items.def("wax").color
	b.blob(Vector3(0.09, 0.012, -0.035), Vector3(0.025, 0.012, 0.02) * (1.0 - 0.15 * mini(st, 3)), 2, 6, wax, _rng, 0.2, "organic")
	var thread: Color = Items.def("string").color
	var waxed := thread.lerp(Color(0.92, 0.88, 0.74), 0.7)
	var wound := clampf((st - 1) / float(total - 1), 0.0, 1.0)
	b.cylinder(Vector3(-0.03, 0.03, 0), Vector3(0.03, 0.03, 0), 0.004 + 0.012 * wound, 0.004 + 0.012 * wound, 8, waxed if wound > 0.0 else col * 0.6, Color(-1, 0, 0), "fiber")
	if wound < 1.0:
		# What is still to wind, lying loose (waxed once drawn over the wax).
		var len := 0.16 * (1.0 - wound)
		var c := waxed if st >= 1 else thread
		b.tube([Vector3(0.03, 0.03, 0), Vector3(0.05, 0.004, 0.05), Vector3(0.05 + len * 0.5, 0.004, 0.06), Vector3(0.05 + len, 0.004, 0.045)], [0.002, 0.002, 0.002, 0.002], 4, [c], "fiber")


var placeholder := false  # the last work drawn was _assembly_work's (tests check no recipe is)


func _assembly_work(b: MeshBuilder, k: int, n: int) -> void:
	## Something put together piece by piece: one more strip of it laid side
	## by side each step, in the colour of what it will be. (Only a stopgap:
	## every recipe should be drawn its own way.)
	placeholder = true
	var col: Color = Items.def(recipe.out).get("color", Assets.CUT_WOOD)
	var count := maxi(n, 1)
	var width := 0.5 / count
	for i in mini(k + 1, count):
		var x := -0.25 + width * (i + 0.5)
		b.box(Vector3(x, 0.015, 0), Vector3(width * 0.86, 0.03, 0.34), col * (0.92 + 0.08 * (i % 2)))


const BARREL_SIZE := 0.6    # a barrel being made at a bench, shown smaller
const BARREL_STAVES := 14
const BARREL_PILE := Vector3(0.75, 0, 0)    # boards, then cut staves, beside it (full size)
const BARREL_SPARE := Vector3(-0.75, 0, 0)  # the hoops (then a sealed barrel's lid) on the other side
const BARREL_HOOPS := [0.14, 0.72]
const BARREL_HOOP := Color(0.40, 0.40, 0.41)


func _barrel_stage(k: int, n: int) -> int:
	## A barrel's step k of n as its own step: 2 sawing the staves, 4
	## standing them in a ring, 2 nailing the hoops, (a sealed one: 2 sawing
	## and fitting the lid), 2 waxing the seams.
	var total := 12 if recipe.out == "vessel_sealed_barrel" else 10
	return total if k >= n else floori(k * total / float(maxi(n, 1)))


static func _barrel_stood(s: int) -> int:
	return clampi(ceili(BARREL_STAVES * (s - 2) / 4.0), 0, BARREL_STAVES)


func _barrel_work(b, k: int, n: int) -> void:
	## Built up on the bench: the boards sawn into staves, the staves stood
	## in a ring one after another, the hoops nailed round them, a sealed
	## one's lid sawn and fitted, the seams waxed. Shown smaller, like a fish
	## trap.
	var sealed: bool = recipe.out == "vessel_sealed_barrel"
	var s := _barrel_stage(k, n)
	var sc := BARREL_SIZE
	var col: Color = Items.def(recipe.out).color
	var board: Color = Items.def("board").get("color", col)
	var wax: Color = Items.def("wax").color
	var stood := _barrel_stood(s)
	# Boards still to saw (a sealed barrel keeps one for its lid), stacked.
	var boards := 6 if s == 0 else (3 if s == 1 else 0)
	if sealed and s < 9:
		boards += 1
	for i in boards:
		var at := BARREL_PILE + Vector3(-0.2 + 0.07 * (i % 2), 0.02 + 0.04 * i, 0)
		b.box(at * sc, Vector3(0.16, 0.035, 0.8) * sc, board * (0.94 + 0.06 * (i % 2)), Basis(Vector3.UP, 0.04 * (i % 3 - 1)), "wood")
	# Cut staves waiting to be stood, lying side by side.
	var cut := 0 if s == 0 else (floori(BARREL_STAVES / 2.0) if s == 1 else BARREL_STAVES)
	for i in cut - stood:
		var at := BARREL_PILE + Vector3(0.12 + 0.13 * (i % 4) - 0.2, 0.02 + 0.04 * floorf(i / 4.0), 0)
		b.box(at * sc, Vector3(0.12, 0.035, 0.86) * sc, col * (0.92 + 0.08 * (i % 2)), Basis(), "wood")
	# The staves stood in the ring, swelling at the middle, on their head.
	if stood >= BARREL_STAVES:
		b.cylinder(Vector3(0, 0.0, 0), Vector3(0, 0.05 * sc, 0), 0.25 * sc, 0.25 * sc, 14, col * 0.85, Color(-1, 0, 0), "wood")
	for i in stood:
		_barrel_stave(b, TAU * i / BARREL_STAVES, col * (0.92 + 0.08 * (i % 2)), sc)
	# The hoops: nailed round, or lying flat ready.
	var hooped := clampi(s - 6, 0, 2)
	for i in 2:
		if i < hooped:
			var h: float = BARREL_HOOPS[i]
			b.cylinder(Vector3(0, h, 0) * sc, Vector3(0, h + 0.035, 0) * sc, 0.3 * sc, 0.3 * sc, 14, BARREL_HOOP, Color(-1, 0, 0), "metal", false)
		else:
			var at := BARREL_SPARE + Vector3(0, 0.035 * (i - hooped), 0)
			b.cylinder(at * sc, (at + Vector3(0, 0.03, 0)) * sc, 0.3 * sc, 0.3 * sc, 14, BARREL_HOOP, Color(-1, 0, 0), "metal", false)
	if sealed and s >= 9:
		# The lid, sawn round, then fitted.
		var at := Vector3(0, 0.82, 0) if s >= 10 else BARREL_SPARE
		b.cylinder(at * sc, (at + Vector3(0, 0.05, 0)) * sc, 0.265 * sc, 0.265 * sc, 14, col * 0.9, col, "wood")
	# The seams waxed, the bottom then the top, from a lump that goes down.
	var waxed := clampi(s - (10 if sealed else 8), 0, 2)
	if waxed >= 1:
		b.cylinder(Vector3(0, 0.0, 0), Vector3(0, 0.03 * sc, 0), 0.285 * sc, 0.285 * sc, 14, wax, Color(-1, 0, 0), "organic", false)
	if waxed >= 2:
		b.cylinder(Vector3(0, 0.84 * sc, 0), Vector3(0, 0.875 * sc, 0), 0.29 * sc, 0.28 * sc, 14, wax, Color(-1, 0, 0), "organic", false)
	if waxed < 2 and s < (12 if sealed else 10):
		var lump := 1.0 - waxed * 0.45
		b.blob((BARREL_PILE + Vector3(0.05, 0.05, 0.55)) * sc, Vector3(0.08, 0.05, 0.07) * sc * lump, 2, 6, wax, _rng, 0.25, "organic")


static func _barrel_stave(b, a: float, col: Color, sc: float) -> void:
	## One stave stood at angle a: two flat lengths meeting at the bulge.
	var radial := Vector3(cos(a), 0, sin(a))
	var prof := [Vector2(0.25, 0.0), Vector2(0.31, 0.43), Vector2(0.25, 0.86)]
	for j in 2:
		var p0: Vector3 = radial * prof[j].x + Vector3(0, prof[j].y, 0)
		var p1: Vector3 = radial * prof[j + 1].x + Vector3(0, prof[j + 1].y, 0)
		var up := (p1 - p0).normalized()
		var t := up.cross(radial).normalized()
		var basis := Basis(t, up, t.cross(up))
		b.box((p0 + p1) * 0.5 * sc, Vector3(0.128, (p1 - p0).length() + 0.01, 0.04) * sc, col, basis, "wood")


func _barrel_target(s: int) -> Vector3:
	## Where a barrel's next step is marked: the boards to saw, the next
	## stave's place, the next hoop, the lid, then the seams.
	var sc := BARREL_SIZE
	var sealed: bool = recipe.out == "vessel_sealed_barrel"
	if s < 2:
		return (BARREL_PILE + Vector3(0, 0.3, 0)) * sc
	if s < 6:
		var a := TAU * _barrel_stood(s) / BARREL_STAVES
		return Vector3(cos(a) * 0.27, 0.9, sin(a) * 0.27) * sc
	if s < 8:
		return Vector3(0, BARREL_HOOPS[s - 6] + 0.02, 0.32) * sc
	if sealed and s == 8:
		return (BARREL_PILE + Vector3(0, 0.1, 0)) * sc
	if sealed and s == 9:
		return Vector3(0, 0.9, 0) * sc
	var waxed := s - (10 if sealed else 8)
	return (Vector3(0, 0.03, 0.3) if waxed <= 0 else Vector3(0, 0.88, 0.27)) * sc


static func _clamp_log(i: int) -> Vector2:
	## Where the i'th piece of firewood stands in the pit: three in the
	## middle, seven round them.
	if i < 3:
		var a := TAU * i / 3.0
		return Vector2(cos(a), sin(a)) * 0.13
	var b := TAU * (i - 3) / 7.0 + 0.4
	return Vector2(cos(b), sin(b)) * 0.36


static func _clamp_patch(i: int) -> Vector3:
	## Where the i'th patch of clay goes: round the bottom, then higher up,
	## then the top.
	if i < 6:
		var a := TAU * i / 6.0
		return Vector3(cos(a) * 0.5, 0.1, sin(a) * 0.5)
	if i < 11:
		var b := TAU * (i - 6) / 5.0 + 0.5
		return Vector3(cos(b) * 0.36, 0.3, sin(b) * 0.36)
	return Vector3(0, 0.44, 0)


func _cap(b, at: Vector3) -> void:
	## A carved wooden cap lying top down, its lip up.
	var col: Color = Items.def("wooden_cap").color
	b.cylinder(at, at + Vector3(0, 0.014, 0), 0.055, 0.055, 10, col, Color(-1, 0, 0), "wood")
	b.cylinder(at + Vector3(0, 0.014, 0), at + Vector3(0, 0.03, 0), 0.042, 0.042, 10, col.darkened(0.08), Color(-1, 0, 0), "wood")


func _pole_shoe(b, col: Color, from: Vector3, to: Vector3) -> void:
	## A metal pole shoe: a socket tapering to a point at `to`.
	b.cylinder(from, from.lerp(to, 0.15), 0.031, 0.031, 7, col.darkened(0.1), Color(-1, 0, 0), "metal")
	b.cylinder(from.lerp(to, 0.15), to, 0.03, 0.003, 7, col, Color(-1, 0, 0), "metal")


func _rod_hooks() -> Array:
	## The hooks drawn making or baiting a fishing rod: the rod's own (copper
	## on a copper rod, also when baiting it), or, swapping a copper hook on,
	## the chitin one coming off and then the copper one.
	var baiting: bool = recipe.get("bait", false) is String
	var hook := "copper_fishhook" if recipe.get("rod", recipe.out) == "fishing_rod_copper" else "chitin_hook"
	if not baiting and recipe.get("in", {}).has("fishing_rod"):
		return ["chitin_hook", hook]
	return [hook]


func _hook(b, id: String, at: Vector3) -> void:
	## A fishhook lying flat: chitin, or copper.
	var copper := id == "copper_fishhook"
	Assets.fish_hook(b, Items.def(id).color, Transform3D(Basis(), at), 0.7, "metal" if copper else "organic")


func _smelt_work(b, k: int, n: int) -> void:
	## Smelting ore in the furnace: the ore and charcoal heaped by it, then
	## loaded into its mouth (drawn in _inside, among glowing charcoal) and
	## the slag running out into the clay-lined tap pit in front,
	## glowing with the furnace's heat; raked out glowing, then broken up
	## for the drops of copper in it.
	var melt: Array = recipe.get("melt", [2, n - 2])
	var molten := Color(1.0, 0.55, 0.15)
	var slag := Color(0.2, 0.17, 0.15)
	var heat := 0.0
	if station and "heat" in station and "HOT" in station:
		heat = clampf(station.heat / station.HOT, 0.0, 1.0)
	var melted := clampf((k - melt[0]) / float(melt[1] - melt[0]), 0.0, 1.0)
	b.cylinder(Vector3(0, 0, 0), Vector3(0, 0.008, 0), 0.17, 0.17, 12, Items.def("clay").color.darkened(0.25), Color(-1, 0, 0), "clay")
	b.cylinder(Vector3(0, 0.008, 0), Vector3(0, 0.01, 0), 0.13, 0.13, 12, Color(0.16, 0.13, 0.11), Color(-1, 0, 0), "solid")
	if k == 0:
		var ore: Color = Items.def(recipe.in.keys()[0]).color
		for i in 9:
			b.blob(Vector3(0.26 + _rng.randf_range(-0.04, 0.04), 0.015, 0.12 + _rng.randf_range(-0.04, 0.04)), Vector3.ONE * 0.02, 1, 5, ore, _rng, 0.3, "stone")
		for i in 7:
			b.blob(Vector3(0.26 + _rng.randf_range(-0.04, 0.04), 0.015, -0.1 + _rng.randf_range(-0.04, 0.04)), Vector3(0.025, 0.018, 0.02), 1, 5, Items.def("charcoal").color, _rng, 0.35, "stone")
	if k >= 1:
		# Loaded in: ore among the charcoal in the furnace's mouth, glowing
		# with the heat, the ore going as it smelts; burnt low once raked.
		var inside := MeshBuilder.new()
		var smelting: bool = k < melt[1]
		_charcoal_heap(inside, heat * (1.0 if smelting else 0.4), 18 if smelting else 10)
		if smelting:
			var ore: Color = Items.def(recipe.in.keys()[0]).color
			for i in roundi(8 * (1.0 - melted)):
				var a := _rng.randf() * TAU
				var r := sqrt(_rng.randf()) * 0.2
				inside.blob(Vector3(cos(a) * r, 0.04, sin(a) * r), Vector3.ONE * 0.02, 1, 5, ore.lerp(molten, heat * 0.4), _rng, 0.3, "stone")
		_inside.mesh = inside.commit(Assets.materials)
		_inside.transform = _furnace_mouth()
	if k >= 1 and k < melt[1]:
		# Slag running out into the pit as the ore smelts.
		var pool := lerpf(0.02, 0.11, melted)
		b.cylinder(Vector3(0, 0.01, 0), Vector3(0, 0.016, 0), pool, pool * 0.9, 10, slag.lerp(molten, heat * 0.85), Color(-1, 0, 0), "metal")
		for i in roundi(melted * 5):
			var a := _rng.randf() * TAU
			b.blob(Vector3(cos(a), 0, sin(a)) * (pool + 0.01) + Vector3(0, 0.014, 0), Vector3.ONE * 0.012, 1, 4, slag.lerp(molten, heat * 0.6), _rng, 0.3, "metal")
	elif k >= melt[1]:
		var cool := clampf((k - melt[1]) / float(maxi(n - 1 - melt[1], 1)), 0.0, 1.0)
		var col := molten.lerp(slag, cool)
		if k < n - 1:
			# Raked out of the pit, still glowing.
			b.blob(Vector3(0, 0.025, 0.2), Vector3(0.11, 0.025, 0.09), 2, 7, col, _rng, 0.25, "metal")
		else:
			# Broken up, the drops of copper showing in it.
			for i in 5:
				var a := TAU * i / 5.0 + 0.3
				b.blob(Vector3(cos(a) * 0.08, 0.018, 0.2 + sin(a) * 0.06), Vector3(0.045, 0.018, 0.04), 2, 6, col, _rng, 0.3, "metal")
			for i in 6:
				b.blob(Vector3(_rng.randf_range(-0.07, 0.07), 0.03, 0.2 + _rng.randf_range(-0.05, 0.05)), Vector3.ONE * 0.012, 1, 4, Items.def("copper").color, _rng, 0.3, "metal")


static func _ring_stones(k: int, n: int) -> int:
	## River stones set in a furnace's ring after k of its n steps (the
	## first digs the hole).
	return 0 if k <= 1 else ceili(8.0 * (k - 1) / float(n - 1))


var _on_top: StandardMaterial3D

func _marker_on_top() -> StandardMaterial3D:
	if _on_top == null:
		_on_top = StandardMaterial3D.new()
		_on_top.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_on_top.no_depth_test = true
		_on_top.albedo_color = Color(1.0, 0.78, 0.3)
		_on_top.render_priority = 1
	return _on_top


func _on_anvil() -> bool:
	## Working at a dressed anvil (not shaping it): the work lies on its face.
	return station_kind == "anvil" and _station_ok() and station.has_method("cell_point") and not recipe.has("shape_anvil") and not recipe.is_empty()


func _place_on_anvil() -> void:
	## Moves the work up onto the anvil's face, clear of the whetstone's
	## corner, still facing you; grinding goes onto the seated whetstone,
	## along it.
	_work.rotation = Vector3.ZERO
	if _on_whetstone:
		# The drawn work rests on y 0.04 (its own stone's top): the seated
		# whetstone's top is 0.03 above the face.
		_work.position = to_local(station.to_global(station.SEAT + Vector3(0, station.ANVIL.y - 0.01, 0)))
		_work.basis = (global_basis.inverse() * station.global_basis).orthonormalized().scaled(_work.scale)
	else:
		_work.position = to_local(station.to_global(Vector3(-0.08, station.ANVIL.y, -0.04)))
		_work.basis = Basis().scaled(_work.scale)


func _furnace_mouth() -> Transform3D:
	## Where what goes into the furnace is drawn (spot-local): heaped in the
	## top of its shaft. Away from a furnace, beside the work.
	if station and station.has_method("heat_name") and "TOP" in station:
		return Transform3D(Basis(), to_local(station.to_global(Vector3(0, station.TOP, 0))))
	return Transform3D(Basis(), WORK + Vector3(0.35, 0.0, -0.3))


func _inside_mark(k: int) -> Vector3:
	## Where step k (as drawn: _drawn_steps) has its mark in the furnace's mouth (_furnace_mouth), or
	## INF when that step is done on the ground.
	if not recipe.has("melt") or recipe.get("at", "") != "furnace":
		return Vector3.INF
	var melt: Array = recipe.get("melt", [3, 8])
	if recipe.get("cast", false):
		if k == 1:
			return Vector3(0, 0.07, 0)  # bed the mould down in the charcoal
		if k >= 2 and k < melt[1]:
			return Vector3(0, Assets.MOULD_SIZE.y + 0.07, 0)  # blow on it
		return Vector3.INF
	return Vector3(0, 0.1, 0) if k < melt[1] else Vector3.INF  # load it, blow it


func _mark_local(k: int) -> Vector3:
	## Step k's mark, spot-local.
	var inside := _inside_mark(k)
	if inside.is_finite():
		return _furnace_mouth() * inside
	return _work.transform * _target(recipe.out, k)


func _charcoal_heap(b, glow: float, lumps: int, keep_clear := Vector2.ZERO) -> void:
	## The furnace's mouth heaped with charcoal, glowing with `glow` (0..1),
	## leaving `keep_clear` (half sizes, x and z) free in the middle.
	var char_col: Color = Items.def("charcoal").color
	var ember := char_col.lerp(Color(0.95, 0.35, 0.08), glow * 0.85)
	b.cylinder(Vector3(0, -0.005, 0), Vector3(0, 0.02, 0), 0.28, 0.26, 12, char_col.lerp(ember, 0.5), Color(-1, 0, 0), "stone")
	var placed := 0
	var tries := 0
	while placed < lumps and tries < lumps * 6:
		tries += 1
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf()) * 0.23
		var p := Vector2(cos(a), sin(a)) * r
		if absf(p.x) < keep_clear.x and absf(p.y) < keep_clear.y:
			continue
		b.blob(Vector3(p.x, 0.028, p.y), Vector3(0.03, 0.022, 0.026), 1, 5, ember if placed % 3 != 0 else char_col, _rng, 0.35, "stone")
		placed += 1


## Raised at the anvil but drawn their own way, step by step (with the
## hammer coming down on them all the same).
const ANVIL_OWN_WORK := ["flask", "copper_lantern", "iron_lantern", "soup_pot_copper"]


func _anvil_work_kind(out: String) -> String:
	## Metalwork at an anvil or meteorite (not shaping the anvil itself):
	## "grind" on its whetstone, "forge" with a hammer, "chip" at a meteorite.
	## Anything else is matched on what it makes.
	var at: String = recipe.get("at", "")
	if recipe.get("pocket", false):
		return "pocket"
	if recipe.has("shape_anvil") or not at in ["anvil", "meteorite"] or out in ANVIL_OWN_WORK:
		return out
	if at == "meteorite":
		return "chip"
	if recipe.get("hammer_wear", false) or recipe.get("tool_tag", "") == "hammer":
		return "forge"
	return "grind"


func _metal_piece(b, id: String, col: Color, xf: Transform3D) -> void:
	## A metal piece lying flat, shaped as the item it is or becomes: a head
	## or blade as its knapped outline, a bar, chisel or shoe as a bar, a saw
	## blade as its toothed strip, anything else a lump.
	var shape: String = Items.def(id).get("shape", "")
	var kind := Assets.metal_kind(id)
	if kind in ["axe", "knife", "spear", "chisel"]:
		# Its head alone, smooth metal (a knife's blade, an axe's head).
		Assets.metal_head(b, kind, col, xf * Transform3D(Basis(), Vector3(-0.08, 0.0, 0)), id.begins_with("rough_"))
		return
	if kind == "shoe":
		Assets.pole_shoe(b, col, xf)
		return
	if Assets.HEAD_SHAPES.has(shape):
		Assets.knapped(b, Items.knap_grid(Assets.HEAD_SHAPES[shape]), 0.034, 0.026, col, _rng, xf * Transform3D(Basis(), Vector3(0, 0.013, 0)), "metal")
		return
	match shape:
		"pencil_core":
			b.box(xf * Vector3(0, 0.011, 0), Vector3(0.2, 0.022, 0.026), col, xf.basis, "metal")
		"plank":
			b.box(xf * Vector3(0, 0.012, 0), Vector3(0.26, 0.024, 0.045), col, xf.basis, "metal")
		"metal_saw":
			Assets.saw_blade(b, col, xf)
		"metal_bar":
			b.box(xf * Vector3(0, 0.012, 0), Vector3(0.2, 0.024, 0.03), col, xf.basis, "metal")
		"saw_blade":
			Assets.saw_blade(b, col, xf, id.begins_with("rough_"))
		"shovel_blade":
			Assets.shovel_blade(b, col, xf, id.begins_with("rough_"))
		"hammer_head":
			b.box(xf * Vector3(0, 0.031, 0), Vector3(0.062, 0.062, 0.13), col, xf.basis, "metal")
		"needle":
			b.cylinder(xf * Vector3(-0.07, 0.004, 0), xf * Vector3(0.07, 0.004, 0), 0.003, 0.0008, 5, col, Color(-1, 0, 0), "metal")
			b.cylinder(xf * Vector3(-0.07, 0.004, 0.012), xf * Vector3(0.07, 0.004, 0.012), 0.003, 0.0008, 5, col, Color(-1, 0, 0), "metal")
		"striker":
			_striker(b, col, 1.0, xf)
		"nail":
			for i in 5:
				_nail(b, col, xf * Vector3(-0.04 + i * 0.02, 0.005, 0), xf.basis)
		_:
			if Items.def(id).has("head") or shape in ["axe", "mattock", "spear", "hammer", "blade"]:
				# A whole tool being sharpened: its head.
				var grid: String = {"axe": "axe_head", "mattock": "mattock_head", "spear": "spear_head"}.get(shape, "flint_blade")
				Assets.knapped(b, Items.knap_grid(grid), 0.034, 0.026, col, _rng, xf * Transform3D(Basis(), Vector3(0, 0.013, 0)), "metal")
			else:
				b.blob(xf * Vector3(0, 0.03, 0), Vector3(0.06, 0.03, 0.05), 2, 6, col, _rng, 0.3, "metal")


func _edge_piece(b, id: String, f: float, xf: Transform3D) -> void:
	## A tool on the whetstone: only its metal working end (a head, the
	## blade's teeth, a chisel's bit), dull at first and coming up bright.
	var def := Items.def(id)
	var metal: Color = def.get("head", def.get("color2", Color(0.60, 0.61, 0.63) if id.begins_with("iron_") else Color(0.80, 0.47, 0.24)))
	var col := metal.darkened(0.1).lerp(metal.lightened(0.4), f)
	match def.get("shape", ""):
		"metal_saw":
			# The saw's blade, its teeth along one side.
			Assets.saw_blade(b, col, xf)
		"shovel":
			# The shovel's blade, its edge.
			Assets.shovel_blade(b, col, xf)
		"pencil_core" when Assets.metal_kind(id) == "chisel":
			# The chisel's bit, bevelled to its edge.
			Assets.metal_head(b, "chisel", col, xf * Transform3D(Basis(), Vector3(-0.15, 0.0, 0)))
		_:
			_metal_piece(b, id, col, xf)


const STROKE_TIME := 0.7     # a stroke along the stone, and the tool turned for the next
const STROKE_DRAWN := 0.7    # the part of that spent on the stone

func _show_stroke(k: int, n: int, half: float, top: float) -> void:
	## The tool being sharpened, on a stone lying along x with its face at
	## `top`: after each click it is drawn along it (_pose_stroke), the edge
	## coming up bright.
	var b := MeshBuilder.new()
	_edge_piece(b, recipe.out, k / float(n), Transform3D.IDENTITY)
	_stroke.mesh = b.commit(Assets.materials)
	_stroke.visible = true
	_stroke_stone = Vector2(half, top)
	if k != _stroke_k:
		_stroke_k = k
		_stroke_t = 0.0 if k > 0 else 1.0
	if Game.dev.has("work-stroke"):
		_stroke_t = float(Game.dev["work-stroke"])  # --work-stroke=0.35 holds it there, for screenshots


func _edge_at(f: float) -> Dictionary:
	## The spot on the edge of the tool being sharpened (as _edge_piece draws
	## it) that is on the stone, from the heel (f 0) to the tip (1). `side` is
	## which side of the blade its edge runs along (z), or 0 when the edge is
	## across its end (+x); `tilt` how far its back is raised.
	var id: String = recipe.out
	var def := Items.def(id)
	if def.get("shape", "") == "metal_saw":
		return {"at": Vector3(lerpf(-0.09, 0.13, f), 0.003, 0.037), "side": 1, "tilt": 0.3}
	if def.get("shape", "") == "shovel":
		var z := lerpf(-0.04, 0.04, f)
		return {"at": Vector3(0.03 + 0.08 * sqrt(1.0 - pow(z / 0.066, 2.0)), 0.012, z), "side": 0, "tilt": 0.38}
	match Assets.metal_kind(id):
		"axe":
			var z := lerpf(-0.03, 0.03, f)
			return {"at": Vector3(0.05 + 0.078 * sqrt(1.0 - pow(z / 0.045, 2.0)), 0.01, z), "side": 0, "tilt": 0.38}
		"chisel":
			return {"at": Vector3(0.04, 0.011, lerpf(-0.004, 0.004, f)), "side": 0, "tilt": 0.42}
		"spear":
			var x := lerpf(0.02, 0.11, f)
			return {"at": Vector3(x, 0.019, -Assets._leaf_w((x + 0.04) / 0.17)), "side": -1, "tilt": 0.5}
	# A knife: straight from the heel, then sweeping up to the point.
	var kx := lerpf(-0.065, 0.065, f)
	return {"at": Vector3(kx, 0.004, -0.017 * sqrt(1.0 - pow(maxf(kx + 0.02, 0.0) / 0.11, 2.0))), "side": -1, "tilt": 0.3}


func _stroke_side() -> float:
	## Which side of the stone you kneel on (+1 or -1 along its z).
	return -1.0 if (_work.basis.inverse() * Vector3.BACK).z < 0.0 else 1.0


func _stroke_dir(i: int) -> float:
	## Which way along the stone stroke i goes, its edge leading. A blade
	## goes up the stone on one side and back down it on the other; an edge
	## across the end of a tool is always pushed away from its handle.
	return -_stroke_side() if int(_edge_at(0.0).side) == 0 else (1.0 if i % 2 == 0 else -1.0)


func _stroke_pose(i: int, s: float) -> Transform3D:
	## Where the tool is (relative to the stone) `s` of the way through stroke
	## i: its edge on the stone at a low angle, its back raised, moving along
	## the stone and from heel to tip at once.
	var edge := _edge_at(s)
	var dir := _stroke_dir(i)
	var near := _stroke_side()
	var ahead := Vector3(dir * cos(edge.tilt), -sin(edge.tilt), 0)  # the edge leads, pointing a little down
	var go := s
	var x: Vector3
	var z: Vector3
	if int(edge.side) == 0:
		# Pushed out and drawn back; the other face down for the second half.
		go = 1.0 - absf(1.0 - 2.0 * s)
		x = ahead
		z = Vector3(0, 0, dir if i < Items.recipe_steps(recipe) / 2 else -dir)
	else:
		# Across the stone, the handle end toward you.
		x = Vector3(0, 0, -near)
		z = ahead * float(edge.side)
	var basis := Basis(x, z.cross(x), z)
	var on := Vector3(dir * lerpf(-1.0, 1.0, go) * _stroke_stone.x, _stroke_stone.y + 0.001, 0)
	return Transform3D(basis, on - basis * (edge.at as Vector3))


func _pose_stroke() -> void:
	## Step k shows stroke k - 1 being made, then the tool turned and set
	## down ready for the next.
	var k := _stroke_k
	if k <= 0:
		_stroke.transform = _stroke_pose(0, 0.0)
	elif _stroke_t <= STROKE_DRAWN or k >= Items.recipe_steps(recipe):
		_stroke.transform = _stroke_pose(k - 1, smoothstep(0.0, STROKE_DRAWN, _stroke_t))
	else:
		var f := smoothstep(STROKE_DRAWN, 1.0, _stroke_t)
		_stroke.transform = _stroke_pose(k - 1, 1.0).interpolate_with(_stroke_pose(k, 0.0), f)
		_stroke.position.y += 0.05 * sin(f * PI)  # lifted clear to turn it


func _anvil_work(b, k: int, n: int) -> void:
	## Metalwork at the anvil or a meteorite, drawn where you kneel.
	var f := k / float(n)
	var src: String = recipe.in.keys()[0] if not recipe.get("in", {}).is_empty() else recipe.out
	var out_def := Items.def(recipe.out)
	var out_col: Color = out_def.get("head", out_def.get("color", Color(0.6, 0.6, 0.6)))
	var src_col: Color = Items.def(src).get("head", Items.def(src).get("color", out_col))
	match _anvil_work_kind(recipe.out):
		"grind":
			# Drawn back and forth along the wet whetstone, turned over for
			# the other side, the edge coming up bright.
			# (On the anvil's seated whetstone the stone is the anvil's own:
			# only the wet stripe and the grit are drawn on it.)
			var stone := Vector2(0.2, 0.09) if _on_whetstone else Vector2(0.4, 0.16)
			if not _on_whetstone:
				Assets.whetstone(b, _rng, Vector3(0.4, 0.04, 0.16))
			if k > 0:
				b.box(Vector3(0, 0.0405, 0), Vector3(stone.x - 0.03, 0.001, stone.y - 0.02), Color(0.3, 0.3, 0.29), Basis(), "stone")
			if recipe.has("sharpen_tool"):
				_show_stroke(k, n, stone.x * 0.5 - 0.02, 0.04)
			else:
				# For the last strokes it is turned end for end, the other side
				# of the edge to the stone (flipping it over put the blade down
				# inside the stone, out of sight).
				var slide := 0.05 * (1.0 if k % 2 == 1 else -1.0) if k > 0 else 0.0
				var basis := Basis(Vector3.UP, PI) if k >= n - 2 else Basis()
				_metal_piece(b, recipe.out, src_col.lerp(out_col.lightened(0.25), f), Transform3D(basis, Vector3(slide, 0.044, 0)))
			for i in k * 3:
				b.blob(Vector3(_rng.randf_range(-0.45, 0.45) * stone.x, 0.042, _rng.randf_range(-0.42, 0.42) * stone.y), Vector3(0.008, 0.003, 0.008), 1, 4, Color(0.36, 0.35, 0.33), _rng, 0.2, "stone")
		"pocket":
			# The open case set down on the ground, the slip in it face up and
			# wet: the tool's edge is drawn along the stone, never the case. A
			# grey slurry builds up on it and runs off round the case.
			b.box(Vector3(0, 0.012, 0), Vector3(0.13, 0.024, 0.045), Items.def("pocket_whetstone").color, Basis(), "wood")
			Assets.whetstone_slip(b, Items.def("whetstone_slip").color, Vector3(0, 0.023, 0))
			if k > 0:
				b.box(Vector3(0, 0.0323, 0), Vector3(0.1, 0.0006, 0.022), Color(0.36, 0.36, 0.35), Basis(), "stone")
			for i in k:
				b.blob(Vector3(_rng.randf_range(-0.048, 0.048), 0.0328, _rng.randf_range(-0.01, 0.01)), Vector3(0.004, 0.0008, 0.003), 1, 5, Color(0.5, 0.5, 0.48), _rng, 0.2, "stone")
				var a := _rng.randf() * TAU
				b.blob(Vector3(cos(a) * 0.08, 0.001, sin(a) * 0.036), Vector3(0.005, 0.001, 0.004), 1, 5, Color(0.42, 0.42, 0.4), _rng, 0.2, "stone")
			_show_stroke(k, n, 0.045, 0.0326)
		"forge" when recipe.out in ["iron_nail", "iron_striker", "rough_iron_needle"]:
			_small_iron_work(b, k, n, src_col, out_col)
		"forge":
			# Beaten out on the anvil's face with the copper (or iron)
			# hammer: the lump gives way to the shape, scale flaking off.
			var lump := 1.0 - f
			if lump > 0.05:
				b.blob(Vector3(0, 0.03 * lump, 0), Vector3(0.06, 0.03, 0.05) * maxf(lump, 0.2), 2, 6, src_col, _rng, 0.3, "metal")
			var grow := Transform3D(Basis().scaled(Vector3.ONE * lerpf(0.3, 1.0, f)), Vector3.ZERO)
			_metal_piece(b, recipe.out, src_col.lerp(out_col, f), grow)
			for i in mini(k * 2, 40):
				var a := _rng.randf() * TAU
				var d := _rng.randf_range(0.09, 0.16)
				b.blob(Vector3(cos(a) * d, 0.003, sin(a) * d), Vector3(0.008, 0.003, 0.006), 1, 4, Color(0.2, 0.18, 0.17), _rng, 0.3, "metal")
			_strike_with_hammer(0.03 + 0.02 * f)
		"chip":
			# Each blow knocks iron off the meteorite: the chips pile up.
			var col: Color = Items.def(recipe.out).get("color", Color(0.36, 0.28, 0.22))
			for i in k:
				var a := i * 2.4
				var d := 0.02 + 0.012 * sqrt(i)
				b.blob(Vector3(cos(a) * d, 0.012 + 0.004 * (i % 3), sin(a) * d), Vector3(0.018, 0.012, 0.015), 1, 5, col * _rng.randf_range(0.85, 1.1), _rng, 0.35, "metal")
			# The chisel held upright on the iron, the hammer coming down on it.
			var chisel := "iron_chisel" if Game.inventory.count("iron_chisel") > 0 or laid("iron_chisel") > 0 else "copper_chisel"
			var steel: Color = Items.def(chisel).get("color2", Color(0.45, 0.45, 0.48))
			var foot := 0.03 + 0.01 * sqrt(k)
			b.cylinder(Vector3(0, foot, 0), Vector3(0, foot + 0.025, 0), 0.002, 0.009, 6, steel.lightened(0.15), Color(-1, 0, 0), "metal")
			b.cylinder(Vector3(0, foot + 0.025, 0), Vector3(0, foot + CHISEL_LEN, 0), 0.009, 0.009, 6, steel, steel.darkened(0.2), "metal")
			_strike_with_hammer(foot + CHISEL_LEN)


func _nail(b, col: Color, at: Vector3, basis := Basis()) -> void:
	## One nail lying along z, its head toward the player.
	b.cylinder(at + basis * Vector3(0, 0, 0.035), at + basis * Vector3(0, 0, -0.035), 0.0035, 0.001, 5, col, Color(-1, 0, 0), "metal")
	b.cylinder(at + basis * Vector3(0, 0, 0.038), at + basis * Vector3(0, 0, 0.034), 0.008, 0.008, 6, col * 0.9, Color(-1, 0, 0), "metal")


func _striker(b, col: Color, bend: float, xf := Transform3D.IDENTITY) -> void:
	## The striker's bar, straight at bend 0, curled into its C at 1.
	var curl := 0.045 * bend
	var pts := [Vector3(-0.075 + 0.005 * bend, 0.012, curl), Vector3(-0.05, 0.012, -curl * 0.55), Vector3(0.05, 0.012, -curl * 0.55), Vector3(0.075 - 0.005 * bend, 0.012, curl)]
	for i in pts.size():
		pts[i] = xf * pts[i]
	b.tube(pts, [0.009, 0.011, 0.011, 0.009], 6, [col])


func _small_iron_work(b, k: int, n: int, src_col: Color, out_col: Color) -> void:
	## Small ironwork struck out cold: nails drawn off the bar one by one
	## and laid in a row, a striker's bar bent round into its C, a bar drawn
	## out and split into two needles. Scale flakes off round the work.
	var f := k / float(n)
	var col := src_col.lerp(out_col, f)
	match recipe.out:
		"iron_nail":
			# The bar wears down as the nails come off it.
			var made := floori(15.0 * k / float(n))
			var left := 1.0 - f
			if left > 0.02:
				b.box(Vector3(0.0, 0.012, -0.05), Vector3(0.2 * left, 0.022, 0.026), src_col, Basis(), "metal")
			for i in made:
				_nail(b, out_col, Vector3(-0.098 + i * 0.014, 0.004, 0.04))
		"iron_striker":
			_striker(b, col, f)
		"rough_iron_needle":
			# One short bar drawn out long and thin, then split in two.
			var long := lerpf(0.06, 0.14, f)
			var thick := lerpf(0.012, 0.003, f)
			if f < 0.5:
				b.box(Vector3(0, thick, 0), Vector3(long, thick * 2.0, thick * 2.0), col, Basis(), "metal")
			else:
				for z in [-0.008, 0.008]:
					b.cylinder(Vector3(-long * 0.5, thick, z), Vector3(long * 0.5, thick, z), thick, thick * 0.4, 5, col, Color(-1, 0, 0), "metal")
	for i in mini(k * 2, 30):
		var a := _rng.randf() * TAU
		var d := _rng.randf_range(0.09, 0.15)
		b.blob(Vector3(cos(a) * d, 0.003, sin(a) * d), Vector3(0.007, 0.003, 0.005), 1, 4, Color(0.2, 0.18, 0.17), _rng, 0.3, "metal")
	_strike_with_hammer(0.03)


func _lantern_work(b, k: int, n: int) -> void:
	## Two bars beaten out flat, the font raised, the hood raised beside it,
	## the bars (or the iron one's six) set round and the hood folded on top,
	## then the wick of string threaded through.
	var iron: bool = recipe.out == "iron_lantern"
	var col: Color = Items.def(recipe.out).get("color", COPPER)
	var bar: String = recipe.in.keys()[0]
	var s := floori(k * 8 / float(maxi(n, 1))) if k < n else 8
	var sides := 6 if iron else 10
	var skin := "solid" if iron else "metal"
	if s >= 7:
		Assets.lamp(b, col, false, iron)
		if s >= 8:
			var wick: Color = Items.def("string").color
			b.cylinder(Vector3(0, 0.08, 0), Vector3(0, 0.11, 0), 0.004, 0.003, 4, wick, Color(-1, 0, 0), "fiber")
		else:
			b.tube([Vector3(0.12, 0.004, 0.06), Vector3(0.16, 0.004, 0.02), Vector3(0.2, 0.004, 0.07)], [0.003, 0.003, 0.003], 4, [Items.def("string").color], "fiber")
		_strike_with_hammer(0.24)
		return
	# The bars still to beat, then the sheets they make.
	for i in 2:
		if s < i + 1:
			b.box(Vector3(-0.08 + i * 0.16, 0.012, 0.09), Vector3(0.1, 0.024, 0.03), Items.def(bar).color, Basis(), "metal")
		elif s < 3 + i * 2:
			b.cylinder(Vector3(-0.08 + i * 0.16, 0, 0.06), Vector3(-0.08 + i * 0.16, 0.005, 0.06), 0.075, 0.075, sides, col * 0.9, col, skin)
	if s >= 3:
		# The font, rising.
		var rise := clampf((s - 2) / 2.0, 0.3, 1.0)
		b.lathe([Vector2(0.0, 0.0), Vector2(0.07, 0.0), Vector2(0.08, 0.04 * rise), Vector2(0.03 + 0.05 * (1.0 - rise), 0.08 * rise), Vector2(0.0, 0.08 * rise)], sides, col, skin, Vector3(-0.08, 0, -0.03))
	if s >= 5:
		# The hood, lying upside down beside it.
		var rise := clampf((s - 4) / 2.0, 0.3, 1.0)
		b.lathe([Vector2(0.0, 0.0), Vector2(0.03 + 0.04 * (1.0 - rise), 0.0), Vector2(0.07, 0.045 * rise), Vector2(0.075, 0.05 * rise), Vector2(0.0, 0.05 * rise)], sides, col, skin, Vector3(0.1, 0, -0.03))
	_strike_with_hammer(0.09 if s < 5 else 0.06)


func _copper_pot_work(b, k: int, n: int) -> void:
	## Five bars beaten flat and riveted into one sheet, raised round and
	## round into a deep pot, the rim rolled over; then the tripod's three
	## boards pinned together and the cord tied to the pot's lugs.
	var col: Color = Items.def("soup_pot_copper").get("color", COPPER)
	var s := floori(k * 12 / float(maxi(n, 1))) if k < n else 12
	var sc := 1.1
	var flat := clampi(s, 0, 3)  # bars beaten flat so far (two at a time, then the last)
	var bars := 5 - mini(flat * 2, 5)
	for i in bars:
		b.box(Vector3(-0.2 + i * 0.1, 0.012, 0.16), Vector3(0.05, 0.024, 0.11), Items.def("copper_bar").color, Basis(), "metal")
	if s < 4:
		# The flat sheets, side by side, then riveted into one.
		for i in mini(flat * 2, 5):
			b.box(Vector3(-0.12 + i * 0.06, 0.003, -0.04), Vector3(0.062, 0.006, 0.2), col * (0.95 + 0.05 * (i % 2)), Basis(), "metal")
		_strike_with_hammer(0.03)
		return
	if s < 9:
		# Raised a little deeper each round.
		Assets.pot(b, col, sc, clampf((s - 3) / 5.0, 0.25, 0.9), Vector3(0, 0, -0.04), "metal")
		_strike_with_hammer(0.19 * sc * clampf((s - 3) / 5.0, 0.25, 0.9))
	else:
		Assets.pot(b, col, sc, 1.0, Vector3(0, 0, -0.04), "metal")
		if s < 10:
			_strike_with_hammer(0.21 * sc)
	# The tripod's boards, laid out, then pinned at the top; the cord.
	var board: Color = Items.def("board").color * 0.85
	for i in 3:
		var turn := 0.0 if s < 10 else (i - 1) * 0.12
		b.box(Vector3(0.36 + i * 0.07 - (0.0 if s < 10 else (i - 1) * 0.05), 0.012 + i * 0.024 * (1 if s >= 10 else 0), 0.0),
				Vector3(0.06, 0.02, 0.6), board * (0.95 + 0.04 * i), Basis(Vector3.UP, turn), "wood")
	if s >= 10:
		b.cylinder(Vector3(0.35, 0.05, -0.26), Vector3(0.57, 0.05, -0.26), 0.01, 0.01, 5, Assets.WOOD, Color(-1, 0, 0), "wood")
	if s >= 11:
		for x in [-1.0, 1.0]:
			b.blob(Vector3(x * 0.115 * sc, 0.17 * sc, -0.04), Vector3(0.015, 0.012, 0.014), 2, 5, col, null, 0.0, "metal")
		b.tube([Vector3(-0.115 * sc, 0.17 * sc, -0.04), Vector3(0.0, 0.26, -0.04), Vector3(0.115 * sc, 0.17 * sc, -0.04)], [0.004, 0.004, 0.004], 4, [Assets.CORD], "fiber")
	elif s >= 4:
		b.tube([Vector3(0.22, 0.004, 0.2), Vector3(0.28, 0.004, 0.16), Vector3(0.3, 0.004, 0.22)], [0.004, 0.004, 0.004], 4, [Assets.CORD], "fiber")


func _strike_with_hammer(top: float) -> void:
	## The copper (or iron) hammer comes down on the work on each click.
	var iron: bool = Game.inventory.count("iron_hammer") > 0 or laid("iron_hammer") > 0
	_hammer.mesh = Assets.mesh("item_iron_hammer" if iron else "item_copper_hammer")
	# The model lies on its cheek (faces sideways, along z): rolled a quarter
	# turn about the handle so a face comes down on the work.
	var roll := Basis(Vector3.RIGHT, PI * 0.5)
	_hammer.basis = roll
	var box: AABB = Transform3D(roll, Vector3.ZERO) * _hammer.mesh.get_aabb()
	var face := Vector3(box.end.x - 0.03, box.position.y, box.get_center().z)
	_hammer_at = Vector3(-face.x - 0.02, top - face.y, -face.z)
	_hammer.visible = true


func _metal_haft() -> bool:
	## A copper or iron head (or blade) bound to a stick by hand.
	if recipe.get("tier", "") != "hand" or not recipe.get("in", {}).has("stick"):
		return false
	for id in recipe.in:
		if (id.begins_with("copper_") or id.begins_with("iron_")) and (id.ends_with("_head") or id.ends_with("_blade")):
			return true
	return false


func _haft_layout() -> Dictionary:
	## Where a metal tool's binding runs (from, to, radius), laid out as the
	## finished tool is (Assets._item_mesh).
	match Items.def(recipe.out).get("shape", ""):
		"axe":
			return {"from": Vector3(0.17, 0.03, 0), "to": Vector3(0.22, 0.03, 0), "r": 0.026}
		"mattock":
			return {"from": Vector3(0.2, 0.03, 0), "to": Vector3(0.31, 0.03, 0), "r": 0.03}
		"spear":
			return {"from": Vector3(0.27, 0.026, 0), "to": Vector3(0.33, 0.026, 0), "r": 0.024}
		"hammer":
			return {"from": Vector3(0.1, 0.03, 0), "to": Vector3(0.16, 0.03, 0), "r": 0.026}
		"shovel":
			return {"from": Vector3(0.08, 0.024, 0), "to": Vector3(0.15, 0.022, 0), "r": 0.022}
		"metal_saw":  # the saw blade into its handle
			return {"from": Vector3(-0.04, 0.025, 0), "to": Vector3(0.04, 0.025, 0), "r": 0.026}
		_:  # a knife blade's tang into its handle
			return {"from": Vector3(-0.03, 0.022, 0), "to": Vector3(0.025, 0.022, 0), "r": 0.022}


func _haft_work(b, k: int, n: int) -> void:
	## Hafting a copper or iron tool: the head on its stick, laid out as the
	## finished tool, and a turn of string bound round with each click.
	var def := Items.def(recipe.out)
	var head: Color = def.get("head", Items.def("copper").color)
	var lay := _haft_layout()
	match def.get("shape", ""):
		"axe":
			Assets.metal_axe(b, _rng, head, false)
		"mattock":
			Assets.stick(b, _rng, Vector3(-0.32, 0.03, 0), Vector3(0.28, 0.03, 0), 0.022)
			Assets.knapped(b, Items.knap_grid("mattock_head"), 0.04, 0.034, head, _rng, Transform3D(Basis(), Vector3(0.27, 0.03, 0.0)))
		"spear":
			# The shaft (two sticks, joined further down) with the point at its end.
			Assets.stick(b, _rng, Vector3(-0.45, 0.026, 0), Vector3(0.32, 0.026, 0), 0.02)
			Assets.metal_head(b, "spear", head, Transform3D(Basis(), Vector3(0.3, 0.007, 0)))
		"hammer":
			Assets.stick(b, _rng, Vector3(-0.2, 0.03, 0), Vector3(0.235, 0.03, 0), 0.02)
			b.box(Vector3(0.2, 0.03, 0.0), Vector3(0.062, 0.062, 0.13), head, Basis(), "metal")
			for side in [-1.0, 1.0]:
				b.box(Vector3(0.2, 0.03, side * 0.072), Vector3(0.07, 0.07, 0.016), head * 0.92, Basis(), "metal")
		"metal_saw":
			# The toothed blade's tang laid in a short handle.
			Assets.metal_saw(b, _rng, head, false)
		"shovel":
			# The long handle in the blade's socket.
			Assets.shovel(b, _rng, head, false)
		_:
			# A knife: the blade's tang in a short handle.
			Assets.metal_knife(b, _rng, head, false)
	_wraps(b, lay.from, lay.to, lay.r, k, n, Items.def("string").color)
	if k < n:
		# The rest of the string, coiled by.
		b.cylinder(Vector3(0.0, 0.0, 0.14), Vector3(0.0, 0.012, 0.14), 0.04 * (1.0 - k / float(n) * 0.6), 0.04 * (1.0 - k / float(n) * 0.6), 9,
				Items.def("string").color, Color(-1, 0, 0), "fiber")


func _cast_work(b, k: int, n: int) -> void:
	## Casting copper at the furnace (recipes with "cast"): the fired mould
	## (its own hollow, Assets.mould_hollow) filled with grains on the ground,
	## then bedded in the charcoal heaped in the furnace's mouth (drawn in
	## _inside), which glows with the heat as the copper melts down into the
	## hollow; then raked out onto the ground glowing, left to cool and (the
	## last click) broken out.
	var mould: String = recipe.get("tools", {}).keys()[0] if not recipe.get("tools", {}).is_empty() else "mould_bar"
	var kind := Assets.mould_kind(mould)
	var melt: Array = recipe.get("melt", [n / 3, n - 2])
	var copper: Color = Items.def("copper").color
	var molten := Color(1.0, 0.62, 0.2)
	var heat := 0.0
	if station and "heat" in station and "HOT" in station:
		heat = clampf(station.heat / station.HOT, 0.0, 1.0)
	var top := Assets.MOULD_SIZE.y
	var melted := clampf((k - melt[0]) / float(melt[1] - melt[0]), 0.0, 1.0)
	var raked: bool = k >= melt[1]
	var inside := MeshBuilder.new()
	if k < 2:
		# On the ground: the mould, the grains laid by (then in its hollow),
		# and the charcoal waiting to go in.
		Assets.mould(b, Items.def(mould).color, kind)
		if k == 0:
			for i in 7:
				b.blob(Vector3(0.2 + _rng.randf_range(-0.03, 0.03), 0.008, 0.08 + _rng.randf_range(-0.03, 0.03)), Vector3.ONE * 0.011, 1, 4, copper, _rng, 0.3, "metal")
		else:
			_mould_grains(b, kind, 1.0, copper, Vector3.ZERO)
		b.blob(Vector3(0.2, 0.015, -0.1), Vector3(0.05, 0.02, 0.04), 2, 5, Items.def("charcoal").color, _rng, 0.35, "stone")
	elif not raked:
		# In the furnace: bedded in the charcoal, the grains melting into a pool.
		var bed := Vector3(0, 0.012, 0)
		_charcoal_heap(inside, heat, 22, Vector2(Assets.MOULD_SIZE.x, Assets.MOULD_SIZE.z) * 0.5)
		Assets.mould(inside, Items.def(mould).color, kind, 1.0, 1.0, bed)
		_mould_grains(inside, kind, 1.0 - melted, copper.lerp(molten, melted * heat), bed)
		Assets.mould_fill(inside, copper.lerp(molten, heat), kind, melted, bed)
		for i in 10:
			# Charcoal banked up round the mould's sides.
			var a := TAU * i / 10.0 + _rng.randf() * 0.2
			inside.blob(Vector3(cos(a) * Assets.MOULD_SIZE.x * 0.58, 0.045, sin(a) * Assets.MOULD_SIZE.z * 0.62), Vector3(0.028, 0.026, 0.024), 1, 5,
					Items.def("charcoal").color.lerp(Color(0.95, 0.35, 0.08), heat * 0.85 * float(i % 3 != 0)), _rng, 0.35, "stone")
	else:
		# Raked out onto the ground: glowing, then cooled to copper; the
		# charcoal left in the furnace dying down.
		Assets.mould(b, Items.def(mould).color, kind)
		Assets.mould_fill(b, molten.lerp(copper, clampf((k - melt[1]) / float(maxi(n - 1 - melt[1], 1)), 0.0, 1.0)), kind, 1.0)
		_charcoal_heap(inside, heat * 0.4, 12)
	_inside.mesh = inside.commit(Assets.materials) if not inside.is_empty() else null
	_inside.transform = _furnace_mouth()


func _mould_grains(b, kind: String, left: float, col: Color, at: Vector3) -> void:
	## Copper grains heaped in a mould's hollow, `left` (0..1) of them.
	var hollow: Array = Assets.mould_hollow(kind)
	for i in roundi(9 * left):
		var poly: Array = hollow[i % hollow.size() if hollow.size() < 9 else i * hollow.size() / 9]
		var p: Vector2 = poly[_rng.randi() % poly.size()].lerp(poly[0], 0.4)
		b.blob(at + Vector3(p.x, Assets.MOULD_SIZE.y + 0.006, p.y), Vector3.ONE * 0.011, 1, 4, col, _rng, 0.3, "metal")


func _target(out: String, k: int) -> Vector3:
	## Where the marker for step k sits, relative to the workpiece.
	if out == "whetstone":
		return Vector3(0.0, 0.14, 0.0)
	match _anvil_work_kind(out):
		"grind", "pocket" when recipe.has("sharpen_tool"):
			# The end of the stone the next stroke goes to.
			return Vector3(_stroke_dir(k) * _stroke_stone.x, _stroke_stone.y + 0.015, 0.0)
		"grind":
			return Vector3(0.0, 0.1, 0.0)
		"forge", "chip":
			return Vector3(0.0, 0.08, 0.06)
	if _metal_haft():
		# Where the next turn of string goes.
		var lay := _haft_layout()
		return lay.from.lerp(lay.to, (k + 0.5) / float(Items.recipe_steps(recipe))) + Vector3(0, lay.r + 0.01, 0)
	if recipe.get("cast", false):
		# The grains into the mould, the charcoal round it, then each breath
		# over the mould; then the mould to rake out and break open.
		var melt: Array = recipe.get("melt", [3, 8])
		if k == 1:
			return Vector3(0.2, 0.06, -0.1)
		if k >= melt[1]:
			return Vector3(0.1, Assets.MOULD_SIZE.y + 0.03, 0.06)
		return Vector3(0, Assets.MOULD_SIZE.y + 0.05, 0)
	match "dress" if recipe.get("dress", false) else out:
		"mattock":
			return Vector3(lerpf(0.2, 0.31, (k + 0.5) / 5.0), 0.03, 0.0)
		"wax":
			return Vector3(-0.1 + k * 0.06, 0.03, 0)
		"spear":
			return Vector3(lerpf(-0.04, 0.08, (k + 0.5) / 3.0), 0.026, 0) if k < 3 \
					else Vector3(lerpf(0.62, 0.7, (k - 2.5) / 3.0), 0.026, 0)
		"bow_drill":
			return [Vector3(-0.26, 0.02, 0), Vector3(0.26, 0.02, 0), Vector3(0.0, 0.015, 0.13)][mini(k, 2)]
		"campfire_kit":
			if k < 5:
				return Vector3(0, 0.03 + (k % 2) * 0.03, (k - 2) * 0.035)
			return Vector3(0, 0.1, 0) if k == 5 else Vector3(-0.1, 0.06, 0.16)
		"clay_pot":
			return Vector3(0, 0.19 * k / 5.0 + 0.01, 0.1)
		"bandage":
			return Vector3(-0.2 + k * 0.1, 0.02, 0.12)
		"stick":
			return Vector3(lerpf(-0.3, 0.3, (k + 1.0) / (Items.recipe_steps(recipe) + 1.0)) + 0.015 * k, 0.04, 0.0)
		"dress":
			# Along the body (heights and lengths set for a Hylonomus, fitted
			# to this animal's body), then the guts and the skin.
			var whole: Dictionary = Items.def(recipe.in.keys()[0])
			var animal: String = whole.get("animal", "")
			var fit := Vector3(Assets.prey_body(animal).x / 0.1, Assets.prey_top(animal) / 0.067, 1.0)
			return [Vector3(0.05, 0.07, 0.0), Vector3(-0.05, 0.07, 0.0), Vector3(0.0, 0.05, 0.04), Vector3(-0.15, 0.04, 0.0)][mini(k, 3)] \
					* fit * float(whole.get("body_scale", 1.0))
		"workbench":
			var hx: float = Assets.BENCH_SIZE.x * 0.5 - 0.08
			if k < 4:
				return Vector3(-hx if k % 2 == 0 else hx, 0.5, 0.32 if k < 2 else -0.34)
			if k == 4:
				return Vector3(-hx, 0.72, 0.3)
			return Vector3(0, Assets.BENCH_SIZE.y + 0.02, (k - 6) * 0.265)
		"clay_platter_unfired":
			var a := TAU * k / 5.0
			return Vector3(cos(a) * 0.17, 0.03, sin(a) * 0.17)
		"vessel_open_unfired", "vessel_sealed_unfired":
			if k < 5:
				var a := TAU * k / 5.0 + 0.3
				return Vector3(cos(a) * 0.26, Assets.VESSEL_H * (k + 1) / 5.0, -0.05 + sin(a) * 0.26)
			return Vector3(0.38, 0.05, 0.1)
		"fish_trap":
			if k < 3:
				var x: float = Assets.FISH_TRAP_HOOPS[k * 2]
				return Vector3(x, 0.24 + Assets.fish_trap_r(x), 0.0) * FISH_TRAP_SIZE
			return [Vector3(0.0, 0.48, 0.0), Vector3(-0.2, 0.24, 0.23), Vector3(0.42, 0.24, 0.0)][mini(k - 3, 2)] * FISH_TRAP_SIZE
		"snare":
			return [Vector3(0.4, 0.01, 0.0), Vector3(0.0, 0.035, 0.0), Vector3(0.28, 0.035, 0.0)][mini(k, 2)]
		"baitbox":
			# Saw the board, pin two sides, pin the other two, pack the meat.
			var hw := Assets.BAITBOX_W * 0.5
			return [Vector3(0.0, 0.05, 0.0), Vector3(0.0, Assets.BAITBOX_H, hw), Vector3(hw, Assets.BAITBOX_H, 0.0),
					Vector3(0.0, Assets.BAITBOX_H, 0.0)][mini(k, 3)]
		"compost_basket":
			var hw := Assets.COMPOST_W * 0.5 * 0.45
			if k < 2:
				return Vector3(-hw if k == 0 else hw, Assets.COMPOST_H * 0.45, hw)
			return Vector3(0.0, (0.08 + (k - 2) * 0.15) * 0.45, hw)
		"canteen":
			return [Vector3(0.0, 0.06, 0.2), Vector3(0.0, 0.22, -0.08), Vector3(0.0, 0.12, -0.04), Vector3(0.07, 0.12, -0.04),
					Vector3(0.0, 0.27, -0.08), Vector3(0.1, 0.3, -0.08)][mini(k, 5)]
		"copper_lantern", "iron_lantern":
			var s := floori(k * 8 / float(maxi(_drawn_steps().y, 1)))
			return [Vector3(-0.08, 0.04, 0.09), Vector3(0.08, 0.04, 0.09), Vector3(-0.08, 0.05, -0.03), Vector3(-0.08, 0.1, -0.03),
					Vector3(0.1, 0.05, -0.03), Vector3(0.1, 0.07, -0.03), Vector3(-0.08, 0.12, -0.03), Vector3(0, 0.14, 0)][mini(s, 7)]
		"soup_pot_copper":
			var s := floori(k * 12 / float(maxi(_drawn_steps().y, 1)))
			if s < 3:
				return Vector3(-0.15 + s * 0.15, 0.04, 0.16)
			if s == 3:
				return Vector3(0, 0.03, -0.04)
			if s < 10:
				return Vector3(0.1, 0.21 * 1.1 * clampf((s - 2) / 5.0, 0.3, 1.0), -0.04)
			if s == 10:
				return Vector3(0.43, 0.08, -0.26)
			return Vector3(0.0, 0.27, -0.04)
		"flask":
			return [Vector3(0.12, 0.03, 0.12), Vector3(-0.12, 0.03, 0.12), Vector3(-0.1, 0.04, -0.05), Vector3(0.1, 0.04, -0.05),
					Vector3(0.0, 0.18, -0.05), Vector3(0.0, 0.19, -0.05), Vector3(0.05, 0.1, -0.02), Vector3(0.0, 0.22, -0.05)][mini(k, 7)]
		"soup_pot_unfired":
			if k < 5:
				var a := TAU * k / 5.0 + 0.3
				return Vector3(cos(a) * 0.2, 0.36 * (k + 1) / 5.0, -0.05 + sin(a) * 0.2)
			return Vector3(-0.5 + (k - 5) * 0.5, 0.06, 0.29)
		"clay_bowl_unfired":
			var a := TAU * k / 4.0 + 0.4
			return Vector3(cos(a) * 0.125, 0.08 * (k + 1) / 4.0, sin(a) * 0.125)
		"tuyere_unfired":
			return [Vector3(0.05, 0.07, 0.14), Vector3(0.12, 0.08, 0), Vector3(0.21, 0.06, 0)][mini(k, 2)]
		"mould_axe_unfired", "mould_knife_unfired", "mould_spear_unfired", "mould_hammer_unfired", "mould_saw_unfired", "mould_shovel_unfired", "mould_bar_unfired", "mould_hook_unfired", "mould_beads_unfired", "mould_nail_unfired":
			# The clay, the kneaded lump, then along the hollow as it is cut.
			var hollow: Array = Assets.mould_hollow(Assets.mould_kind(recipe.out))
			if k < 2 or hollow.is_empty():
				return Vector3(0, 0.09, 0)
			var poly: Array = hollow[mini(k - 2, hollow.size() - 1)]
			var p: Vector2 = poly[0] * _mould_cut(k + 1, Items.recipe_steps(recipe))
			return Vector3(p.x, Assets.MOULD_SIZE.y + 0.03, p.y)
		"wooden_cap":
			# Where the next round is sawn off the board.
			return Vector3(-0.3 + 0.6 * (1.0 - k / float(Items.recipe_steps(recipe))), 0.04, 0.0)
		"copper_shod_pole", "iron_shod_pole":
			# The tip to pare, the shoe to fit, then where it is pinned.
			return [Vector3(0.48, 0.05, 0), Vector3(0.25, 0.05, 0.16), Vector3(0.44, 0.06, 0)][mini(k, 2)]
		"unrefined_copper":
			# The ore to load, the pit as the slag runs, then the slag to rake
			# out and break up.
			var melt: Array = recipe.get("melt", [2, 13])
			if k == 0:
				return Vector3(0.26, 0.06, 0.12)
			if k < melt[1]:
				return Vector3(0, 0.07, 0)
			return Vector3(0, 0.07, 0.2)
		"vessel_open_barrel", "vessel_sealed_barrel":
			return _barrel_target(_barrel_stage(k, _drawn_steps().y))
		"charcoal_clamp":
			# The middle of the pit to dig it, the next log's place, then the
			# next patch of clay.
			var n := Items.recipe_steps(recipe)
			if k == 0:
				return Vector3(0, 0.05, 0)
			var stood := _clamp_wood(k, n)
			if stood < 10:
				var p := _clamp_log(stood)
				return Vector3(p.x, 0.45, p.y)
			return _clamp_patch(_clamp_clay(k, n)) + Vector3(0, 0.1, 0)
		"blowpipe_unfired":
			# The cone to saw off, the butt end to push the pith out of, then
			# the clay to mould the tip from.
			return [Vector3(0.33, 0.06, 0), Vector3(-0.37, 0.06, 0), Vector3(0.3, 0.08, 0.14)][mini(k, 2)]
		"furnace":
			# The middle of the hole to dig it, then where the next stone goes.
			if k == 0:
				return Vector3(0, 0.05, 0)
			var a := TAU * mini(_ring_stones(k, Items.recipe_steps(recipe)), 7) / 8.0
			return Vector3(cos(a), 0, sin(a)) * 0.48 + Vector3(0, 0.12, 0)
		"copper_grains", "sifted_copper_ore":
			# On the rim of the pan, where you take hold of it.
			var a := 0.6 + k * 1.1
			return Vector3(cos(a) * 0.13, 0.08, sin(a) * 0.13)
		"washing_pan_unfired":
			# Round the rim of the pan as it is pressed out.
			var a := TAU * k / 4.0 + 0.4
			var sc := lerpf(0.7, 1.0, (k + 1) / 4.0)
			return Vector3(cos(a) * 0.125 * sc, 0.08 * maxf((k + 1) / 4.0, 0.15), sin(a) * 0.125 * sc)
		"spindle_whorl_unfired":
			return [Vector3(0, 0.06, 0), Vector3(0, 0.03, 0), Vector3(0, 0.025, 0)][mini(k, 2)]
		"rod_blank":
			return [Vector3(-0.15, 0.03, 0.02), Vector3(0.2, 0.03, -0.02), Vector3(-0.3, 0.03, 0), Vector3(0.45, 0.03, 0)][mini(k, 3)]
		"fishing_rod", "fishing_rod_copper":
			if recipe.get("in", {}).has("fishing_rod"):
				return [Vector3(-0.32, 0.03, 0.06), Vector3(-0.2, 0.03, 0.14)][mini(k, 1)]  # the old hook, then the new
			if recipe.get("bait", false) is String:
				return Vector3(-0.32, 0.03, 0.06)  # the hook
			return [Vector3(0.6, 0.03, 0), Vector3(0.1, 0.03, 0.01), Vector3(-0.3, 0.03, 0.03)][mini(k, 2)]
		"meat_bait":
			return Vector3(0, 0.07, 0)
		"spindle":
			return [Vector3(0.0, 0.03, 0), Vector3(0.05, 0.03, 0.12)][mini(k, 1)]
		"woodworking_tools":
			return [Vector3(-0.05, 0.02, -0.09), Vector3(0.1, 0.02, -0.09), Vector3(0.03, 0.02, 0.07),
					Vector3(0.125, 0.02, 0.07), Vector3(-0.11, 0.03, -0.06), Vector3(-0.07, 0.03, 0.07)][mini(k, 5)]
		"paper_wet":
			if k < 3:
				return Vector3(0.2, 0.08, 0.02) + [Vector3(0.03, 0, 0), Vector3(-0.03, 0, 0.03), Vector3(0, 0, -0.03)][k]
			return Vector3(-0.18, 0.04, 0)
		"pencil_core_unfired":
			return [Vector3(0, 0.05, 0), Vector3(0, 0.07, 0), Vector3(0.05, 0.03, 0)][mini(k, 2)]
		"ash_pencil":
			return [Vector3(0, 0.03, 0), Vector3(0, 0.03, 0.08), Vector3(0, 0.03, 0.03), Vector3(-0.07, 0.03, 0)][mini(k, 3)]
		"chart_map":
			if k == 0:
				return Vector3(0.15, 0.02, 0)
			return Assets.on_sheet(BLUEPRINT_AT, [Vector2(0.0, -0.14), Vector2(0.0, 0.14), Vector2(0.14, 0.08)][mini(k - 1, 2)]) + Vector3(0, 0.005, 0)
		"blueprint_softwood_house", "blueprint_dock", "blueprint_outpost", "blueprint_dock_house", "blueprint_hardwood_house":
			if k in recipe.get("sharpen", []):
				return Vector3(0.15, 0.02, 0)
			var g: int = k - recipe.get("sharpen", []).filter(func(s): return s < k).size()
			var seg: Array = Assets.blueprint_lines(g, out)[0]
			return Assets.on_sheet(BLUEPRINT_AT, (seg[0] + seg[1]) * 0.5) + Vector3(0, 0.005, 0)
		"papermaking_tools":
			if k < 4:
				return Vector3(-0.1, 0.03, 0) + [Vector3(-0.17, 0, -0.17), Vector3(0.17, 0, -0.17), Vector3(0.17, 0, 0.17), Vector3(-0.17, 0, 0.17)][k]
			return Vector3(-0.1, 0.03, (k - 4.5) * 0.12)
		"fiber_sack", "cloth_sack", "bedroll":
			return Vector3(-0.19, 0.02, -0.16 + k * 0.045)
		"pot_sealed":
			return [Vector3(0.0, 0.23, 0.0), Vector3(0.086, 0.19, 0.0), Vector3(-0.086, 0.19, 0.0)][mini(k, 2)]
		"mattress":
			var st := _stage(k, _drawn_steps().y, 8)
			if st < 3:
				return Vector3(-0.36 + 0.72 * (st + 1) / 3.0, 0.03, 0)
			if st < 6:
				return Vector3(0.3, 0.06, 0.3) if st == 3 else Vector3(0, 0.16, 0)
			return Vector3(0.0, 0.16, 0.11) if st == 6 else Vector3(0.24, 0.16, 0)
		"framed_pack":
			var st := _stage(k, _drawn_steps().y, 6)
			return [Vector3(0.42, 0.14, 0.0), Vector3(0.19, 0.25, -0.1), Vector3(0.19, 0.25, 0.14), Vector3(0, 0.27, -0.3),
					Vector3(-0.3, 0.06, 0.0), Vector3(0.3, 0.06, 0.0)][mini(st, 5)]
		"fire_striker":
			var st := _stage(k, _drawn_steps().y, 4)
			return Vector3(0.0, 0.05, 0.012) if st == 0 else Vector3(0.0, 0.05, -0.012)
		"suture_kit":
			var st := _stage(k, _drawn_steps().y, _suture_steps())
			return Vector3(0.06, 0.03, -0.03) if st == 0 else Vector3(0.0, 0.05, 0.0)
		"keycard_jr":
			return Vector3(-0.13, 0.004 * (Items.recipe_steps(recipe) - k), 0)
		"beam_segment":
			return Vector3(-0.15 + k * 0.3, 0.12, 0)
		"injector":
			return [Vector3(-0.1, 0.05, -0.05), Vector3(-0.1, 0.2, -0.05), Vector3(0.12, 0.06, -0.05)][mini(k, 2)]
		"smashed_native_copper", "stone_grit", "crushed_copper_ore":
			# On top of the lump, which shrinks as it is beaten.
			return Vector3(0, 0.08 * (1.0 - k / float(Items.recipe_steps(recipe)) * 0.7) * 1.6, 0)
	if _built_parts().has("parts"):
		return _parts_target(k)
	return Vector3(0, 0.05, 0)


func _wraps(b, from: Vector3, to: Vector3, r: float, done: int, total: int, col := Assets.CORD) -> void:
	## The first `done` of `total` turns of cord (or string) around a shaft.
	for i in done:
		var c := from.lerp(to, (i + 0.5) / total)
		var axis := (to - from).normalized() * 0.006
		b.cylinder(c - axis, c + axis, r, r, 6, col * (0.9 + 0.1 * (i % 2)), Color(-1, 0, 0), "fiber", false)


func _outline(b, pattern: Array, y: float) -> void:
	## The shape to leave, traced in amber on the stone.
	var c := KNAP_CELL
	var nb := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	for k in 25:
		if not pattern[k]:
			continue
		var x := k % 5
		var z := k / 5
		for i in 4:
			var ox: int = x + nb[i].x
			var oz: int = z + nb[i].y
			if ox >= 0 and ox < 5 and oz >= 0 and oz < 5 and pattern[oz * 5 + ox]:
				continue
			var mid := Vector3((x - 2 + nb[i].x * 0.5) * c, y, (z - 2 + nb[i].y * 0.5) * c)
			var size := Vector3(c + 0.004, 0.004, 0.004) if nb[i].y != 0 else Vector3(0.004, 0.004, c + 0.004)
			b.box(mid, size, Color(1.0, 0.75, 0.25), Basis(), "glow")


func _flake(k: int) -> void:
	## A chip of stone flying off the struck cell.
	var chip := MeshInstance3D.new()
	var mb := MeshBuilder.new()
	mb.tri(Vector3(-0.02, 0, -0.015), Vector3(0.02, 0, -0.01), Vector3(0, 0.004, 0.02), Assets.CHERT, "stone")
	mb.tri(Vector3(0, 0.004, 0.02), Vector3(0.02, 0, -0.01), Vector3(-0.02, 0, -0.015), Assets.CHERT * 0.8, "stone")
	chip.mesh = mb.commit(Assets.materials)
	add_child(chip)
	var from := to_local(cell_center(k))
	chip.position = from
	var out := Vector3(from.x - WORK.x, 0, from.z - WORK.z)
	out = out.normalized() if out.length() > 0.01 else Vector3(_rng.randf_range(-1, 1), 0, -1).normalized()
	var tw := chip.create_tween()
	tw.set_parallel(true)
	tw.tween_property(chip, "position", from + out * 0.25 + Vector3(0, -0.06, 0), 0.35)
	tw.tween_property(chip, "rotation", Vector3(_rng.randf() * 6.0, _rng.randf() * 6.0, 0), 0.35)
	tw.chain().tween_callback(chip.queue_free).set_delay(1.5)
