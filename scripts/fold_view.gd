extends SubViewportContainer
## The sheet folded up, in 3D. Drag to turn round it, pinch or wheel to zoom.

const CARD := Color("b98a58")
const CARD_BACK := Color("d6b78e")
const PAPER := Color("f4f1ea")
const PAPER_BACK := Color("dcd7cc")
const OFF_DIM := 0.7
const GAP := 0.03  # cm between faces folded onto each other (a little thickness)

var pat
var t := 1.0  # how far folded
var picked_line := -1
var clash := {}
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
	var paper: bool = pat.stuff == "paper"
	var front := PAPER if paper else CARD
	var back := PAPER_BACK if paper else CARD_BACK
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	var ln := []  # [a, b, colour]
	for i in pat.faces.size():
		var f: Dictionary = pat.faces[i]
		if f.piece != pat.main_piece and pat.pieces[f.piece].size() == 1:
			continue  # an offcut with no folds in it
		var tf: Transform3D = r.tf[i]
		var up: Vector3 = (tf.basis * Vector3.UP).normalized()
		var lift: Vector3 = -up * GAP * float(r.depth[i])
		var dim := 1.0 if f.piece == pat.main_piece else OFF_DIM
		var p3 := []
		for p in f.poly:
			var v: Vector3 = tf * Vector3(p.x, 0, p.y) + lift
			p3.append(v)
			if f.piece == pat.main_piece:
				lo = lo.min(v)
				hi = hi.max(v)
		for side in 2:
			var nrm := up if side == 0 else -up
			st.set_color((front if side == 0 else back) * Color(dim, dim, dim))
			st.set_normal(nrm)
			for k in range(0, f.tris.size(), 3):
				var order := [0, 1, 2] if side == 0 else [0, 2, 1]
				for o in order:
					st.add_vertex(p3[f.tris[k + o]])
		# the edges round the face
		var n: int = f.poly.size()
		for k in n:
			var a: Vector2 = f.poly[k]
			var b: Vector2 = f.poly[(k + 1) % n]
			var col := _edge_col(a, b)
			if col.a > 0.0:
				ln.append([p3[k], p3[(k + 1) % n], col, up])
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
			for s in [1.0, -1.0]:
				var o: Vector3 = l[3] * 0.02 * s * maxf(1.0, dist / 60.0)
				im.surface_set_color(l[2])
				im.surface_add_vertex(l[0] + o)
				im.surface_set_color(l[2])
				im.surface_add_vertex(l[1] + o)
		im.surface_end()
	_lines.mesh = im
	if not _framed and lo.x < INF:
		_framed = true
		target = (lo + hi) * 0.5
		dist = maxf((hi - lo).length() * 2.2, 5.0)
	_place()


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
		return Color(1.0, 0.86, 0.2)
	if clash.has(i):
		return Color(1, 0.15, 0.1)
	var l: Dictionary = pat.lines[i]
	if l.kind == "cut":
		return Color(0.2, 0.15, 0.1)
	return Color(0.35, 0.27, 0.18, 0.9)
