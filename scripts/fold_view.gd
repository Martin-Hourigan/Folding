extends SubViewportContainer
## The sheet folded up, in 3D. Drag to turn round it, pinch or wheel to zoom.

const CARD := Color("b98a58")
const CARD_BACK := Color("d6b78e")
const PAPER := Color("f4f1ea")
const PAPER_BACK := Color("dcd7cc")
const CARD_EDGE := Color("8a6a45")
const PAPER_EDGE := Color("c9c3b6")
const OFF_DIM := 0.7
const PICK := Color(1.0, 0.86, 0.2)
const RED := Color(0.95, 0.2, 0.15)

var pat
var t := 1.0  # how far folded
var picked_line := -1
var clash := {}
var strain := {}
var stopped := {}  # line -> how far it gets before it bumps (degrees)
var steps := 0
var line_steps := {}  # line -> the step it's folded in (1, 2, ...)
var yaw := 0.6
var pitch := 0.75
var dist := 60.0
var target := Vector3.ZERO
var _vp: SubViewport
var _cam: Camera3D
var _faces: MeshInstance3D
var _lines: MeshInstance3D
var _framed := false


func _ready() -> void:
	stretch = true
	mouse_filter = MOUSE_FILTER_IGNORE
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2b2f36")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.62, 0.66)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-1.0, 0.5, 0.0)
	sun.light_energy = 0.75
	_vp.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(0.9, 2.6, 0.0)
	fill.light_energy = 0.3
	_vp.add_child(fill)
	_cam = Camera3D.new()
	_cam.fov = 40.0
	_cam.far = 4000.0
	_vp.add_child(_cam)
	_faces = MeshInstance3D.new()
	_vp.add_child(_faces)
	_lines = MeshInstance3D.new()
	_vp.add_child(_lines)


func turn(rel: Vector2) -> void:
	yaw -= rel.x * 0.008
	pitch = clampf(pitch + rel.y * 0.008, -1.5, 1.5)
	_place()


func pinch(k: float) -> void:
	dist = clampf(dist / k, 2.0, 2000.0)
	_place()


## Look at the whole thing again.
func frame() -> void:
	_framed = false
	rebuild()


func _place() -> void:
	var dir := Vector3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
	_cam.position = target + dir * dist
	_cam.look_at(target, Vector3.UP if absf(pitch) < 1.49 else Vector3.FORWARD)


func rebuild() -> void:
	if pat == null or _vp == null:
		return
	var r: Dictionary = pat.fold(t)
	clash = r.clash
	strain = r.strain
	stopped = r.stopped
	steps = r.steps
	line_steps = {}
	for h in r.step:
		var l: int = pat.hinges[h].line
		line_steps[l] = mini(line_steps.get(l, 999), r.step[h] + 1)
	var paper: bool = pat.stuff == "paper"
	var front := PAPER if paper else CARD
	var back := PAPER_BACK if paper else CARD_BACK
	var side := PAPER_EDGE if paper else CARD_EDGE
	var th: float = pat.thickness()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	var ln := []  # [a, b, colour]
	# what each face loses to the bends along its folds
	var strips := []
	for i in pat.faces.size():
		strips.append([])
	for b in r.bends:
		if b.s > 0.004:
			var m: Vector2 = b.n * b.s
			var strip := PackedVector2Array([b.a - m, b.b - m, b.b + m, b.a + m])
			strips[b.p].append(strip)
			strips[b.c].append(strip)
	for i in pat.faces.size():
		if not pat.shown(i):
			continue
		var f: Dictionary = pat.faces[i]
		var tf: Transform3D = r.tf[i]
		var up: Vector3 = (tf.basis * Vector3.UP).normalized()
		var dim := 1.0 if f.piece == pat.main_piece else OFF_DIM
		for poly in _trimmed(f.poly, strips[i]):
			var tris := Geometry2D.triangulate_polygon(poly)
			if tris.is_empty():
				continue
			var top := []
			var bot := []
			for p in poly:
				top.append(tf * Vector3(p.x, th * 0.5, p.y))
				bot.append(tf * Vector3(p.x, -th * 0.5, p.y))
				if f.piece == pat.main_piece:
					lo = lo.min(top[-1])
					hi = hi.max(top[-1])
			for k in range(0, tris.size(), 3):
				_tri(st, top[tris[k]], top[tris[k + 1]], top[tris[k + 2]], up, front * Color(dim, dim, dim))
				_tri(st, bot[tris[k]], bot[tris[k + 1]], bot[tris[k + 2]], -up, back * Color(dim, dim, dim))
			# the edges show the sheet's thickness
			var wind := 1.0 if pat._area(poly) > 0.0 else -1.0
			var n: int = poly.size()
			for k in n:
				var k2 := (k + 1) % n
				var d: Vector2 = (poly[k2] - poly[k]) * wind
				var out: Vector3 = (tf.basis * Vector3(d.y, 0, -d.x)).normalized()
				_quad(st, top[k], top[k2], bot[k2], bot[k], out, side * Color(dim, dim, dim))
				var col := _edge_col(poly[k], poly[k2])
				if col.a > 0.0:
					var o := up * 0.004
					ln.append([top[k] + o, top[k2] + o, col])
					ln.append([bot[k] - o, bot[k2] - o, col])
	# the bends
	for bi in r.bends.size():
		var b: Dictionary = r.bends[bi]
		if b.ang < 0.001 or not pat.shown(b.p):
			continue
		var line: int = pat.hinges[bi].line
		var tint := Color.WHITE
		if line == picked_line:
			tint = PICK
		elif clash.has(line) or strain.has(line):
			tint = RED
		var tf: Transform3D = r.tf[b.p]
		var ri: float = b.r - th * 0.5
		var ro: float = b.r + th * 0.5
		var inner := front if b.sigma > 0.0 else back
		var outer := back if b.sigma > 0.0 else front
		var steps_n := maxi(2, ceili(rad_to_deg(b.ang) / 7.5))
		var along := tf.basis * Vector3(b.b.x - b.a.x, 0, b.b.y - b.a.y).normalized()
		for k in steps_n:
			var f0: float = b.ang * k / steps_n
			var f1: float = b.ang * (k + 1) / steps_n
			var pts := {}
			for e in [0, 1]:
				var end: Vector2 = b.a if e == 0 else b.b
				for ph in [0, 1]:
					for rr in [0, 1]:
						pts[Vector3i(e, ph, rr)] = tf * pat.bend_point(b, end, f0 if ph == 0 else f1, ri if rr == 0 else ro)
			var centre: Vector3 = tf * pat.bend_point(b, b.a, (f0 + f1) * 0.5, 0.0)
			var radial: Vector3 = ((pts[Vector3i(0, 0, 1)] + pts[Vector3i(0, 1, 1)]) * 0.5 - centre).normalized()
			_quad(st, pts[Vector3i(0, 0, 1)], pts[Vector3i(1, 0, 1)], pts[Vector3i(1, 1, 1)], pts[Vector3i(0, 1, 1)], radial, outer * tint)
			_quad(st, pts[Vector3i(0, 0, 0)], pts[Vector3i(1, 0, 0)], pts[Vector3i(1, 1, 0)], pts[Vector3i(0, 1, 0)], -radial, inner * tint)
			_quad(st, pts[Vector3i(0, 0, 0)], pts[Vector3i(0, 0, 1)], pts[Vector3i(0, 1, 1)], pts[Vector3i(0, 1, 0)], -along, side * tint)
			_quad(st, pts[Vector3i(1, 0, 0)], pts[Vector3i(1, 0, 1)], pts[Vector3i(1, 1, 1)], pts[Vector3i(1, 1, 0)], along, side * tint)
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, mat)
	_faces.mesh = mesh
	var im := ImmediateMesh.new()
	if not ln.is_empty():
		var lm := StandardMaterial3D.new()
		lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lm.vertex_color_use_as_albedo = true
		im.surface_begin(Mesh.PRIMITIVE_LINES, lm)
		for l in ln:
			im.surface_set_color(l[2])
			im.surface_add_vertex(l[0])
			im.surface_set_color(l[2])
			im.surface_add_vertex(l[1])
		im.surface_end()
	_lines.mesh = im
	if not _framed and lo.x < INF:
		_framed = true
		target = (lo + hi) * 0.5
		dist = maxf((hi - lo).length() * 2.2, 5.0)
	_place()


## A face with the strips its bends take cut away (the whole face if that
## goes wrong).
func _trimmed(poly: PackedVector2Array, strips: Array) -> Array:
	var polys := [poly]
	for s in strips:
		var next := []
		for p in polys:
			var cut := Geometry2D.clip_polygons(p, s)
			var holes := cut.filter(func(c): return Geometry2D.is_polygon_clockwise(c) != Geometry2D.is_polygon_clockwise(p))
			if not holes.is_empty():
				return [poly]
			next.append_array(cut)
		polys = next
	return polys


## A triangle facing nrm (the corners turned round if they face the other way).
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, nrm: Vector3, col: Color) -> void:
	if (b - a).cross(c - a).dot(nrm) > 0.0:
		var x := b
		b = c
		c = x
	st.set_color(col)
	st.set_normal(nrm)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, nrm: Vector3, col: Color) -> void:
	_tri(st, a, b, c, nrm, col)
	_tri(st, a, c, d, nrm, col)


## The colour of a face's edge from a to b: the line it lies on (none for the
## invisible joins round a hole).
func _edge_col(a: Vector2, b: Vector2) -> Color:
	var m := (a + b) * 0.5
	if m.x < 0.01 or m.y < 0.01 or m.x > pat.w - 0.01 or m.y > pat.h - 0.01:
		return Color(0.2, 0.15, 0.1)
	var i: int = pat.line_at(m, 0.01)
	if i < 0:
		return Color(0, 0, 0, 0)
	if i == picked_line:
		return PICK
	if clash.has(i) or strain.has(i):
		return RED
	var l: Dictionary = pat.lines[i]
	if l.kind == "cut":
		return Color(0.2, 0.15, 0.1)
	return Color(0.35, 0.27, 0.18, 0.9)
