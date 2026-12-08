extends SceneTree
## Headless checks: godot --headless --path . --script res://tests/checks.gd

const Pattern = preload("res://scripts/pattern.gd")
const Examples = preload("res://scripts/examples.gd")

var errors := 0


func _init() -> void:
	_plain()
	_one_fold()
	_valley_lifts()
	_cut_apart()
	_hole()
	_slit_and_poke()
	_tray()
	_clash()
	_saving()
	_thick_fold_over()
	_thick_wall()
	_halved()
	_too_thick()
	_examples()
	_bump()
	_mirror()
	print("errors: %d" % errors)
	quit(1 if errors else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		errors += 1
		print("FAIL: " + what)


func _pat(lines: Array, w := 30.0, h := 20.0, mm := 0.0) -> Object:
	var p = Pattern.new()
	p.w = w
	p.h = h
	p.card_mm = mm
	for l in lines:
		p.lines.append({"a": l[0], "b": l[1], "kind": l[2], "angle": float(l[3]) if l.size() > 3 else 0.0, "step": p.lines.size() + 1})
	p.build()
	return p


func _area(p) -> float:
	var a := 0.0
	for f in p.faces:
		a += f.area
	return a


func _plain() -> void:
	var p = _pat([])
	check(p.faces.size() == 1, "a plain sheet is one face")
	check(is_equal_approx(_area(p), 600.0), "plain sheet area")
	check(p.faces[0].tris.size() == 6, "plain sheet two triangles")


func _one_fold() -> void:
	var p = _pat([[Vector2(10, 0), Vector2(10, 20), "fold", 90]])
	check(p.faces.size() == 2, "a fold across makes two faces")
	check(p.hinges.size() == 1, "one hinge")
	check(p.pieces.size() == 1, "still one piece")
	check(is_equal_approx(_area(p), 600.0), "fold keeps area")
	# a line drawn past the sheet is cut to it
	var q = _pat([[Vector2(-5, 10), Vector2(40, 10), "cut"]])
	check(q.faces.size() == 2 and q.pieces.size() == 2, "a cut across makes two pieces")


func _valley_lifts() -> void:
	for dir in [[Vector2(10, 0), Vector2(10, 20)], [Vector2(10, 20), Vector2(10, 0)]]:  # no thickness
		var p = _pat([[dir[0], dir[1], "fold", 90]])
		p.base = Vector2(20, 10)
		p.build()
		var r: Dictionary = p.fold(1.0)
		var small: int = 0 if p.faces[0].area < p.faces[1].area else 1
		var c: Vector2 = p.faces[small].centre
		var up: Vector3 = r.tf[small] * Vector3(c.x, 0, c.y)
		check(up.y > 4.9 and absf(up.x - 10.0) < 0.01, "valley 90 stands the flap up (%s)" % up)
		p.lines[0].angle = -90.0
		r = p.fold(1.0)
		var down: Vector3 = r.tf[small] * Vector3(c.x, 0, c.y)
		check(down.y < -4.9, "mountain 90 sends it down")
		r = p.fold(0.0)
		check((r.tf[small] * Vector3(c.x, 0, c.y)).distance_to(Vector3(c.x, 0, c.y)) < 0.001, "fold 0 is flat")


func _cut_apart() -> void:
	# two cuts cross: four pieces
	var p = _pat([[Vector2(15, 0), Vector2(15, 20), "cut"], [Vector2(0, 10), Vector2(30, 10), "cut"]])
	check(p.faces.size() == 4 and p.pieces.size() == 4, "cross cuts make four pieces")
	# a fold and a cut crossing: the fold still joins on both halves
	var q = _pat([[Vector2(15, 0), Vector2(15, 20), "fold", 90], [Vector2(0, 10), Vector2(30, 10), "cut"]])
	check(q.faces.size() == 4 and q.pieces.size() == 2 and q.hinges.size() == 2, "fold across a cut")


func _hole() -> void:
	var p = _pat([
		[Vector2(10, 5), Vector2(20, 5), "cut"], [Vector2(20, 5), Vector2(20, 15), "cut"],
		[Vector2(20, 15), Vector2(10, 15), "cut"], [Vector2(10, 15), Vector2(10, 5), "cut"]])
	check(p.faces.size() == 2, "a hole: the sheet and what's cut out (%d)" % p.faces.size())
	check(is_equal_approx(_area(p), 600.0), "hole areas add up (%f)" % _area(p))
	var tri := 0.0
	for f in p.faces:
		for k in range(0, f.tris.size(), 3):
			tri += absf((f.poly[f.tris[k + 1]] - f.poly[f.tris[k]]).cross(f.poly[f.tris[k + 2]] - f.poly[f.tris[k]])) * 0.5
	check(absf(tri - 600.0) < 0.01, "hole triangles cover the sheet once (%f)" % tri)
	check(p.pieces.size() == 2, "the hole's inside is its own piece")
	check(p.face_at(Vector2(15, 10)) != p.face_at(Vector2(5, 10)), "inside the hole is another face")


func _slit_and_poke() -> void:
	# a slit in the middle and a fold that stops halfway
	var p = _pat([[Vector2(10, 10), Vector2(20, 10), "cut"], [Vector2(5, 0), Vector2(5, 8), "fold", 90]])
	check(p.faces.size() == 1 and p.pieces.size() == 1, "a slit and a short fold leave one face")
	check(p.loose.has(1), "a fold that stops halfway folds nothing")
	var tri := 0.0
	var f: Dictionary = p.faces[0]
	for k in range(0, f.tris.size(), 3):
		tri += absf((f.poly[f.tris[k + 1]] - f.poly[f.tris[k]]).cross(f.poly[f.tris[k + 2]] - f.poly[f.tris[k]])) * 0.5
	check(absf(tri - 600.0) < 0.01, "slit sheet triangles cover it (%f)" % tri)
	# a slit with a fold from it to the edge: the flap between folds
	var q = _pat([[Vector2(10, 10), Vector2(20, 10), "cut"], [Vector2(10, 10), Vector2(10, 0), "cut"], [Vector2(20, 10), Vector2(20, 0), "fold", 90]])
	check(q.faces.size() == 2 and q.hinges.size() == 1, "a flap cut on two sides folds on the third")


func _tray() -> void:
	var p = _pat(tray(), 30.0, 20.0, 3.0)
	check(p.pieces.size() == 1, "tray is one piece")
	check(p.faces.size() == 9, "tray faces (%d)" % p.faces.size())
	var r: Dictionary = p.fold(1.0)
	check(r.clash.is_empty(), "tray folds without clashes %s" % r.clash)
	check(r.strain.is_empty(), "3 mm card is thin enough for the tray")
	var top := -INF
	for i in p.faces.size():
		var c: Vector2 = p.faces[i].centre
		top = maxf(top, (r.tf[i] * Vector3(c.x, 0, c.y)).y)
	check(top > 2.0, "tray walls stand up")


static func tray() -> Array:
	return [
		[Vector2(5, 5), Vector2(25, 5), "fold", 90], [Vector2(5, 15), Vector2(25, 15), "fold", 90],
		[Vector2(5, 5), Vector2(5, 15), "fold", 90], [Vector2(25, 5), Vector2(25, 15), "fold", 90],
		[Vector2(5, 0), Vector2(5, 5), "cut"], [Vector2(25, 0), Vector2(25, 5), "cut"],
		[Vector2(5, 15), Vector2(5, 20), "cut"], [Vector2(25, 15), Vector2(25, 20), "cut"],
		[Vector2(0, 5), Vector2(5, 5), "fold", 90], [Vector2(25, 5), Vector2(30, 5), "fold", 90],
		[Vector2(0, 15), Vector2(5, 15), "fold", 90], [Vector2(25, 15), Vector2(30, 15), "fold", 90]]


func _clash() -> void:
	# four folds meeting in the middle, all valley 90: can't be done flat-sheet rigid
	var p = _pat([[Vector2(15, 0), Vector2(15, 10), "fold", 90], [Vector2(15, 10), Vector2(15, 20), "fold", 90],
		[Vector2(0, 10), Vector2(15, 10), "fold", 90], [Vector2(15, 10), Vector2(30, 10), "fold", 90]])
	check(p.faces.size() == 4, "four faces round a point")
	check(not p.fold(1.0).clash.is_empty(), "folds that can't all be done clash")
	# folding in half one way then the other: a line of 180 and the cross line 0
	p.lines[2].angle = 0.0
	p.lines[3].angle = 0.0
	check(p.fold(1.0).clash.is_empty(), "one straight fold doesn't clash")


func _saving() -> void:
	var p = _pat(tray())
	p.base = Vector2(15, 10)
	var q = Pattern.new()
	q.from_dict(JSON.parse_string(JSON.stringify(p.to_dict())))
	check(q.lines.size() == p.lines.size() and q.faces.size() == p.faces.size() and q.root == p.root, "save and load")


## The middle of face f's sheet, folded, at flat point c.
func _at(p, r: Dictionary, f: int, c: Vector2) -> Vector3:
	return r.tf[f] * Vector3(c.x, 0, c.y)


func _thick_fold_over() -> void:
	# folded over flat, the flap lies one thickness on top
	for mm in [3.0, 0.5]:
		var p = _pat([[Vector2(10, 0), Vector2(10, 20), "fold", 180]], 30.0, 20.0, mm)
		p.base = Vector2(20, 10)
		p.build()
		var r: Dictionary = p.fold(1.0)
		var f: int = p.face_at(Vector2(5, 10))
		var top := _at(p, r, f, Vector2(5, 10))
		check(absf(top.y - mm / 10.0) < 0.001, "folded over, %s mm card sits one thickness up (%f)" % [mm, top.y])
		# the bend takes its length from the flap: the far edge ends short of where it was
		var edge := _at(p, r, f, Vector2(0, 10))
		# half the bend's length comes off each side of the fold: the flap's edge lands back where it would
		check(absf(edge.x - 20.0) < 0.01, "the bend keeps the length (%f)" % edge.x)


func _thick_wall() -> void:
	# a wall stood up on 3 mm card: its middle rises from the bend's top
	var p = _pat([[Vector2(10, 0), Vector2(10, 20), "fold", 90]], 30.0, 20.0, 3.0)
	p.base = Vector2(20, 10)
	p.build()
	var r: Dictionary = p.fold(1.0)
	var f: int = p.face_at(Vector2(5, 10))
	var top := _at(p, r, f, Vector2(0, 10))
	var rad := 0.15
	var s := rad * PI / 4.0
	check(absf(top.y - (rad + 10.0 - s)) < 0.01, "a wall's top is its length less the bend (%f)" % top.y)
	check(absf(top.x - (10.0 + s - rad)) < 0.01, "the wall stands just past the fold (%f)" % top.x)


func _halved() -> void:
	var p = Pattern.new()
	p.from_dict(Examples.make("Halved x3"))
	var r: Dictionary = p.fold(1.0)
	check(r.clash.is_empty(), "halved three times: no clashes %s" % r.clash)
	check(r.strain.is_empty(), "paper halves three times %s" % r.strain)
	var th: float = p.thickness()
	var hs := []
	for i in p.faces.size():
		var c: Vector2 = p.faces[i].centre
		hs.append(snappedf(_at(p, r, i, c).y / th, 0.01))
	hs.sort()
	check(p.faces.size() == 8, "eight layers")
	var ok := true
	for i in hs.size():
		if absf(hs[i] - i) > 0.2:
			ok = false
	check(ok, "the eight layers stack one on another %s" % [hs])
	var nest: Dictionary = r.nest
	var most := 0
	for k in nest.values():
		most = maxi(most, k)
	check(most == 3, "the last fold wraps round three layers inside it (%d)" % most)


func _too_thick() -> void:
	# a strip 3 mm wide can't be folded over in 1 cm card
	var p = _pat([[Vector2(0.3, 0), Vector2(0.3, 20), "fold", 180]], 30.0, 20.0, 10.0)
	check(not p.fold(1.0).strain.is_empty(), "too thick to fold a thin strip over")
	# the same strip at a right angle in thin card is fine
	p.card_mm = 0.5
	p.lines[0].angle = 90.0
	check(p.fold(1.0).strain.is_empty(), "thin card folds a thin strip")
	# a square halved three times in 1 cm card: the last bend round three layers needs more than there is
	var q = Pattern.new()
	var d: Dictionary = Examples.make("Halved x3")
	d.stuff = "card"
	d.card_mm = 10.0
	q.from_dict(d)
	check(not q.fold(1.0).strain.is_empty(), "thick card can't be halved three times")
	d.card_mm = 2.0
	q.from_dict(d)
	check(q.fold(1.0).strain.is_empty(), "2 mm card can (%s)" % q.fold(1.0).strain)


func _examples() -> void:
	for e in Examples.NAMES:
		var p = Pattern.new()
		p.from_dict(Examples.make(e))
		var r: Dictionary = p.fold(1.0)
		check(r.clash.is_empty() and r.strain.is_empty(), "example %s folds (%s %s)" % [e, r.clash, r.strain])
		check(r.stopped.is_empty(), "example %s folds all the way (%s)" % [e, r.stopped])


func _bump() -> void:
	# a strip folded into a triangle: two valley folds asked for 180 stop when
	# the end meets the start (120 each)
	for mm in [0.0, 3.0]:
		var p = _pat([[Vector2(10, 0), Vector2(10, 10), "fold", 180], [Vector2(20, 0), Vector2(20, 10), "fold", 180]], 30.0, 10.0, mm)
		for l in p.lines:
			l.step = 1
		p.base = Vector2(5, 5)
		p.build()
		var r: Dictionary = p.fold(1.0)
		check(r.stopped.size() == 2, "triangle folds stop (%s mm)" % mm)
		for a in r.stopped.values():
			check(a > 105.0 and a < 135.0, "triangle stops near 120 (%s at %s mm)" % [a, mm])
	# one fold over that has room goes all the way
	var q = _pat([[Vector2(10, 0), Vector2(10, 10), "fold", 180]], 30.0, 10.0, 3.0)
	check(q.fold(1.0).stopped.is_empty(), "a fold over with room isn't stopped")


func _mirror() -> void:
	var p = _pat([])
	p.mirror = true
	p.add_line({"a": Vector2(5, 0), "b": Vector2(5, 20), "kind": "fold", "angle": 90.0, "step": 1})
	check(p.lines.size() == 2 and p.lines[1].a.is_equal_approx(Vector2(25, 0)), "mirror adds the twin")
	check(p.twin_of(0) == 1 and p.twin_of(1) == 0, "twins know each other")
	p.add_line({"a": Vector2(0, 10), "b": Vector2(30, 10), "kind": "cut", "angle": 0.0, "step": 2})
	check(p.lines.size() == 3 and p.twin_of(2) == -1, "a line that is its own mirror has no twin")
	var q = Pattern.new()
	q.from_dict(p.to_dict())
	check(q.mirror and q.twin_of(1) == 0, "mirror saves")
