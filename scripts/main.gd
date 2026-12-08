extends Control
## Folding: plan a cardboard or paper thing on a flat sheet. Draw cut lines
## and fold lines (each fold with how far it folds), see it folded up in 3D,
## and the flat view is the pattern to cut and fold. Everything is built here
## in code: the bar along the top, the flat view and the folded view side by
## side (or one at a time), the panel for the picked line, and the menu.

const Pattern = preload("res://scripts/pattern.gd")
const FlatView = preload("res://scripts/flat_view.gd")
const FoldView = preload("res://scripts/fold_view.gd")
const Update = preload("res://scripts/update.gd")
const Examples = preload("res://scripts/examples.gd")

const BAR := 64.0
const CURRENT := "user://current.json"
const DESIGNS := "user://designs/"
const PRESETS := [["A4", 21.0, 29.7], ["Letter", 21.6, 27.9], ["Origami", 15.0, 15.0], ["Card 50x35", 50.0, 35.0]]
const QUICK := [["M180", -180.0], ["M90", -90.0], ["Flat", 0.0], ["V90", 90.0], ["V180", 180.0]]

var pat = Pattern.new()
var flat
var fold
var design := "Tray"
var view := "both"  # both, flat, 3d
var undo: Array = []
var redo: Array = []
var _edit_key := ""  # the last change, so dragging a slider is one undo
var _touches := {}  # finger -> position
var _touch_in := ""  # the view the touch started in
var _pinch_d := 0.0
var _pinch_c := Vector2.ZERO
var _playing := false
var _toast_left := 0.0
var _zoom := 1.0  # dev: the 3D view this much closer

# the bar, the line panel, the fold controls, the menu
var _tools := {}
var _grid_btn: Button
var _mirror_btn: Button
var _view_btn: Button
var _update_btn: Button
var _line_panel: PanelContainer
var _kind_btns := {}
var _angle_lbl: Label
var _angle: HSlider
var _angle_row: Control
var _fold_bar: PanelContainer
var _fold_amount: HSlider
var _menu: PanelContainer
var _name_edit: LineEdit
var _saved_list: VBoxContainer
var _w_spin: SpinBox
var _h_spin: SpinBox
var _stuff_btns := {}
var _mm_spin: SpinBox
var _step_lbl: Label
var _update_menu_btn: Button
var _toast: Label

# updates (phones): checking GitHub for a newer release, downloading it
var update_state := ""  # "", checking, latest, new, downloading, ready, failed, download_failed
var update_tag := ""
var update_url := ""
var update_page := ""
var update_asked := false
var http: HTTPRequest
var download: HTTPRequest


func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = _theme()
	flat = FlatView.new()
	flat.pat = pat
	add_child(flat)
	fold = FoldView.new()
	fold.pat = pat
	add_child(fold)
	flat.changed.connect(_changed)
	flat.picked.connect(_picked)
	_build_bar()
	_build_line_panel()
	_build_fold_bar()
	_build_menu()
	_toast = Label.new()
	_toast.add_theme_color_override("font_color", Color.WHITE)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_toast)
	if not _load_current():
		_example("Tray")
	_args()
	get_viewport().size_changed.connect(_layout)
	_layout()
	flat.fit()
	_after()
	fold.pinch(_zoom)
	if FileAccess.file_exists(Update.APK):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Update.APK))
	if OS.get_name() == "Android":
		_check_update()


## Dev args (after --): --view flat|3d|both --example Tray --pick N --mode cut --fold 0.5 --menu
func _args() -> void:
	var a := OS.get_cmdline_user_args()
	for i in a.size() - 1:
		match a[i]:
			"--view":
				view = a[i + 1]
			"--example":
				_example(a[i + 1])
			"--pick":
				flat.picked_line = int(a[i + 1])
				_picked()
			"--mode":
				_set_mode(a[i + 1])
			"--fold":
				fold.t = float(a[i + 1])
				_fold_amount.set_value_no_signal(fold.t)
			"--yaw":
				fold.yaw = float(a[i + 1])
			"--pitch":
				fold.pitch = float(a[i + 1])
			"--zoom":
				_zoom = float(a[i + 1])
			"--mm":
				pat.stuff = "card"
				pat.card_mm = float(a[i + 1])
	if "--menu" in a:
		_open_menu()


func _theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 20
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("3a3f47")
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	th.set_stylebox("normal", "Button", sb)
	var hov := sb.duplicate()
	hov.bg_color = Color("4a505a")
	th.set_stylebox("hover", "Button", hov)
	var prs := sb.duplicate()
	prs.bg_color = Color("c49a6c")
	th.set_stylebox("pressed", "Button", prs)
	th.set_stylebox("hover_pressed", "Button", prs)
	th.set_color("font_pressed_color", "Button", Color("1d1a17"))
	th.set_color("font_hover_pressed_color", "Button", Color("1d1a17"))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	var pan := StyleBoxFlat.new()
	pan.bg_color = Color(0.13, 0.14, 0.16, 0.94)
	pan.set_corner_radius_all(10)
	pan.set_content_margin_all(10)
	th.set_stylebox("panel", "PanelContainer", pan)
	th.set_constant("separation", "HBoxContainer", 6)
	th.set_constant("separation", "VBoxContainer", 8)
	th.set_icon("grabber", "HSlider", _knob(26, Color("e8e2d6")))
	th.set_icon("grabber_highlight", "HSlider", _knob(26, Color.WHITE))
	var track := StyleBoxFlat.new()
	track.bg_color = Color("555b66")
	track.set_corner_radius_all(3)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	th.set_stylebox("slider", "HSlider", track)
	return th


func _knob(d: int, col: Color) -> Texture2D:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	for y in d:
		for x in d:
			var r := Vector2(x + 0.5 - d * 0.5, y + 0.5 - d * 0.5).length()
			img.set_pixel(x, y, Color(col, clampf(d * 0.5 - r, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


func _btn(text: String, on_press: Callable, toggle := false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.custom_minimum_size = Vector2(56, 52)
	b.focus_mode = FOCUS_NONE
	b.pressed.connect(on_press)
	return b


# ── Building the screen ────────────────────────────────────────────────────────

func _build_bar() -> void:
	var bar := HBoxContainer.new()
	bar.name = "Bar"
	bar.position = Vector2(6, 6)
	add_child(bar)
	var group := ButtonGroup.new()
	for m in [["fold", "Fold"], ["cut", "Cut"], ["pick", "Select"], ["base", "Base"]]:
		var b := _btn(m[1], _set_mode.bind(m[0]), true)
		b.button_group = group
		_tools[m[0]] = b
		bar.add_child(b)
	_tools["fold"].button_pressed = true
	bar.add_child(VSeparator.new())
	bar.add_child(_btn("Undo", _undo))
	bar.add_child(_btn("Redo", _redo))
	bar.add_child(VSeparator.new())
	_grid_btn = _btn("Grid", func(): flat.grid = _grid_btn.button_pressed; flat.queue_redraw(), true)
	_grid_btn.button_pressed = true
	bar.add_child(_grid_btn)
	_mirror_btn = _btn("Mirror", _set_mirror, true)
	bar.add_child(_mirror_btn)
	_view_btn = _btn("Both", _next_view)
	_view_btn.custom_minimum_size.x = 84
	bar.add_child(_view_btn)
	bar.add_child(_btn("Fit", func(): flat.fit(); fold.frame(); flat.queue_redraw()))
	_update_btn = _btn("Update", _update_tap)
	_update_btn.visible = false
	bar.add_child(_update_btn)
	bar.add_child(_btn("Menu", _open_menu))


func _build_line_panel() -> void:
	_line_panel = PanelContainer.new()
	add_child(_line_panel)
	var col := VBoxContainer.new()
	_line_panel.add_child(col)
	var row := HBoxContainer.new()
	col.add_child(row)
	var group := ButtonGroup.new()
	for k in [["fold", "Fold"], ["cut", "Cut"]]:
		var b := _btn(k[1], _set_kind.bind(k[0]), true)
		b.button_group = group
		_kind_btns[k[0]] = b
		row.add_child(b)
	_angle_lbl = Label.new()
	_angle_lbl.size_flags_horizontal = SIZE_EXPAND_FILL
	_angle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_angle_lbl)
	row.add_child(_btn("Flip", func(): _set_angle(-pat.lines[flat.picked_line].angle, "flip")))
	row.add_child(_btn("Delete", _delete_line))
	var arow := VBoxContainer.new()
	_angle_row = arow
	col.add_child(arow)
	_angle = HSlider.new()
	_angle.min_value = -180
	_angle.max_value = 180
	_angle.step = 1
	_angle.custom_minimum_size = Vector2(0, 40)
	_angle.focus_mode = FOCUS_NONE
	_angle.value_changed.connect(func(v): _set_angle(v, "slide"))
	arow.add_child(_angle)
	var q := HBoxContainer.new()
	arow.add_child(q)
	for s in QUICK:
		var b := _btn(s[0], _set_angle.bind(s[1], "quick"))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		q.add_child(b)
	var srow := HBoxContainer.new()
	arow.add_child(srow)
	srow.add_child(_btn("Sooner", _move_step.bind(-1)))
	_step_lbl = Label.new()
	_step_lbl.size_flags_horizontal = SIZE_EXPAND_FILL
	_step_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	srow.add_child(_step_lbl)
	srow.add_child(_btn("Later", _move_step.bind(1)))
	_line_panel.visible = false


func _build_fold_bar() -> void:
	_fold_bar = PanelContainer.new()
	add_child(_fold_bar)
	var row := HBoxContainer.new()
	_fold_bar.add_child(row)
	row.add_child(_btn("Play", _play))
	var lbl := Label.new()
	lbl.text = "Flat"
	row.add_child(lbl)
	_fold_amount = HSlider.new()
	_fold_amount.min_value = 0.0
	_fold_amount.max_value = 1.0
	_fold_amount.step = 0.001
	_fold_amount.value = 1.0
	_fold_amount.size_flags_horizontal = SIZE_EXPAND_FILL
	_fold_amount.size_flags_vertical = SIZE_SHRINK_CENTER
	_fold_amount.custom_minimum_size = Vector2(0, 40)
	_fold_amount.focus_mode = FOCUS_NONE
	_fold_amount.value_changed.connect(func(v): _playing = false; fold.t = v; fold.rebuild())
	row.add_child(_fold_amount)
	var lbl2 := Label.new()
	lbl2.text = "Folded"
	row.add_child(lbl2)


func _build_menu() -> void:
	_menu = PanelContainer.new()
	_menu.visible = false
	add_child(_menu)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_menu.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(col)
	var top := HBoxContainer.new()
	col.add_child(top)
	var title := Label.new()
	title.text = "Folding  v" + Update.current()
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(_btn("Close", func(): _menu.visible = false))
	# saving
	var row := HBoxContainer.new()
	col.add_child(row)
	_name_edit = LineEdit.new()
	_name_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	_name_edit.placeholder_text = "name"
	row.add_child(_name_edit)
	row.add_child(_btn("Save", _save_as))
	row.add_child(_btn("Export pattern", _export))
	_saved_list = VBoxContainer.new()
	col.add_child(_saved_list)
	col.add_child(HSeparator.new())
	# a new sheet
	var ns := HBoxContainer.new()
	col.add_child(ns)
	var l := Label.new()
	l.text = "New sheet (cm)"
	ns.add_child(l)
	_w_spin = _spin(30.0)
	ns.add_child(_w_spin)
	var x := Label.new()
	x.text = "x"
	ns.add_child(x)
	_h_spin = _spin(20.0)
	ns.add_child(_h_spin)
	ns.add_child(_btn("New", func(): _new_sheet(_w_spin.value, _h_spin.value)))
	var pr := HBoxContainer.new()
	col.add_child(pr)
	for p in PRESETS:
		pr.add_child(_btn(p[0], func(): _w_spin.value = p[1]; _h_spin.value = p[2]))
	var st := HBoxContainer.new()
	col.add_child(st)
	var group := ButtonGroup.new()
	for s in [["card", "Cardboard"], ["paper", "Paper (0.1 mm)"]]:
		var b := _btn(s[1], _set_stuff.bind(s[0]), true)
		b.button_group = group
		_stuff_btns[s[0]] = b
		st.add_child(b)
		if s[0] == "card":
			_mm_spin = SpinBox.new()
			_mm_spin.min_value = 0.2
			_mm_spin.max_value = 20.0
			_mm_spin.step = 0.1
			_mm_spin.suffix = "mm"
			_mm_spin.custom_minimum_size = Vector2(130, 0)
			_mm_spin.value_changed.connect(_set_mm)
			st.add_child(_mm_spin)
	col.add_child(HSeparator.new())
	var ex := HBoxContainer.new()
	col.add_child(ex)
	var el := Label.new()
	el.text = "Examples"
	ex.add_child(el)
	for e in Examples.NAMES:
		ex.add_child(_btn(e, func(): _example(e); _menu.visible = false))
	_update_menu_btn = _btn("Check for updates", _update_tap)
	col.add_child(_update_menu_btn)


func _spin(v: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = 1.0
	s.max_value = 500.0
	s.step = 0.1
	s.value = v
	s.custom_minimum_size = Vector2(120, 0)
	return s


func _layout() -> void:
	var sz := get_viewport_rect().size
	size = sz
	var area := Rect2(0, BAR + 6, sz.x, sz.y - BAR - 6)
	var fr := area
	var vr := area
	match view:
		"both":
			fr.size.x = floorf(sz.x * 0.5)
			vr.position.x = fr.size.x
			vr.size.x = sz.x - fr.size.x
		"flat":
			vr = Rect2()
		"3d":
			fr = Rect2()
	flat.visible = fr.size.x > 0.0
	fold.visible = vr.size.x > 0.0
	flat.position = fr.position
	flat.size = fr.size
	fold.position = vr.position
	fold.size = vr.size
	_view_btn.text = {"both": "Both", "flat": "Flat", "3d": "3D"}[view]
	_line_panel.visible = flat.visible and flat.picked_line >= 0
	_line_panel.reset_size()
	var lw := minf(fr.size.x - 16.0, 620.0)
	_line_panel.size.x = lw
	_line_panel.position = Vector2(fr.position.x + (fr.size.x - lw) * 0.5, fr.end.y - _line_panel.get_combined_minimum_size().y - 8.0)
	_fold_bar.visible = fold.visible
	var bw := minf(vr.size.x - 16.0, 560.0)
	_fold_bar.size = Vector2(bw, 0)
	_fold_bar.position = Vector2(vr.position.x + (vr.size.x - bw) * 0.5, vr.end.y - _fold_bar.get_combined_minimum_size().y - 8.0)
	var mw := minf(sz.x - 24.0, 760.0)
	_menu.size = Vector2(mw, minf(sz.y - 24.0, 640.0))
	_menu.position = (sz - _menu.size) * 0.5
	_toast.position = Vector2(0, sz.y - 120)
	_toast.size = Vector2(sz.x, 40)
	flat.queue_redraw()


func _next_view() -> void:
	view = {"both": "flat", "flat": "3d", "3d": "both"}[view]
	_layout()
	flat.fit.call_deferred()
	flat.queue_redraw.call_deferred()


func _process(delta: float) -> void:
	if _playing:
		fold.t = minf(fold.t + delta / (1.2 * maxf(1.0, fold.steps)), 1.0)
		_fold_amount.set_value_no_signal(fold.t)
		fold.rebuild()
		if fold.t >= 1.0:
			_playing = false
	if _toast_left > 0.0:
		_toast_left -= delta
		_toast.modulate.a = clampf(_toast_left, 0.0, 1.0)
	if update_state == "downloading":
		_show_update()


func _play() -> void:
	fold.t = 0.0
	_playing = true


func say(text: String) -> void:
	_toast.text = text
	_toast_left = 3.0


# ── Input: fingers and the mouse go to the view they start in ──────────────────

func _unhandled_input(e: InputEvent) -> void:
	if _menu.visible:
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
			if _touches.size() == 1:
				_touch_in = _view_at(e.position)
				if _touch_in == "flat":
					flat.press(e.position - flat.position)
			elif _touches.size() == 2:
				if _touch_in == "flat":
					flat.cancel()
				_pinch_start()
		else:
			var was := _touches.size()
			_touches.erase(e.index)
			if was == 1 and _touch_in == "flat":
				flat.release()
				_after_maybe()
			if _touches.size() == 1:
				_pinch_start()
	elif e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _touches.size() == 1:
			if _touch_in == "flat":
				flat.drag(e.position - flat.position, e.relative)
				if flat._end >= 0:
					fold.rebuild()
			elif _touch_in == "3d":
				fold.turn(e.relative)
		elif _touches.size() == 2 and e.index in _touches:
			var ps: Array = _touches.values()
			var d: float = ps[0].distance_to(ps[1])
			var c: Vector2 = (ps[0] + ps[1]) * 0.5
			var k := d / maxf(_pinch_d, 1.0)
			if _touch_in == "flat":
				flat.pinch(c - flat.position, k, c - _pinch_c)
			elif _touch_in == "3d":
				fold.pinch(k)
			_pinch_d = d
			_pinch_c = c
	elif e is InputEventMouseButton and e.pressed:
		var k := 1.0
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			k = 1.12
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			k = 1.0 / 1.12
		if k != 1.0:
			match _view_at(e.position):
				"flat":
					flat.pinch(e.position - flat.position, k)
				"3d":
					fold.pinch(k)
	elif e is InputEventMouseMotion and e.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
		match _view_at(e.position):
			"flat":
				flat.pinch(e.position - flat.position, 1.0, e.relative)
			"3d":
				fold.turn(e.relative)
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.ctrl_pressed and e.keycode == KEY_Z:
			_redo() if e.shift_pressed else _undo()
		elif e.ctrl_pressed and e.keycode == KEY_Y:
			_redo()
		elif e.keycode == KEY_DELETE or e.keycode == KEY_BACKSPACE:
			_delete_line()


func _pinch_start() -> void:
	var ps: Array = _touches.values()
	if ps.size() >= 2:
		_pinch_d = ps[0].distance_to(ps[1])
		_pinch_c = (ps[0] + ps[1]) * 0.5


func _view_at(p: Vector2) -> String:
	for c in [_line_panel, _fold_bar]:
		if c.visible and c.get_global_rect().has_point(p):
			return ""  # on a panel over the view: its buttons have it
	if flat.visible and Rect2(flat.position, flat.size).has_point(p):
		return "flat"
	if fold.visible and Rect2(fold.position, fold.size).has_point(p):
		return "3d"
	return ""


# ── Changes ────────────────────────────────────────────────────────────────────

func _set_mode(m: String) -> void:
	flat.mode = m
	if _tools.has(m):
		_tools[m].button_pressed = true
	flat.queue_redraw()


## Something changed the sheet; before is how it was.
func _changed(before: Dictionary, key := "") -> void:
	if key == "" or key != _edit_key:
		undo.append(before)
		if undo.size() > 200:
			undo.pop_front()
		redo.clear()
	_edit_key = key
	_after()


func _after_maybe() -> void:
	_after()


## Show the sheet as it is now, everywhere, and keep it.
func _after() -> void:
	if flat.picked_line >= pat.lines.size():
		flat.picked_line = -1
	fold.picked_line = flat.picked_line
	fold.rebuild()
	flat.clash = fold.clash.merged(fold.strain)
	flat.steps = fold.line_steps
	flat.queue_redraw()
	_refresh_line_panel()
	_stuff_btns[pat.stuff].button_pressed = true
	_mm_spin.set_value_no_signal(pat.card_mm)
	_mirror_btn.set_pressed_no_signal(pat.mirror)
	_save_current()


func _picked() -> void:
	_edit_key = ""
	fold.picked_line = flat.picked_line
	fold.rebuild()
	_refresh_line_panel()
	_layout()


func _refresh_line_panel() -> void:
	var i: int = flat.picked_line
	_line_panel.visible = flat.visible and i >= 0
	if i < 0:
		return
	var l: Dictionary = pat.lines[i]
	_kind_btns[l.kind].button_pressed = true
	_angle_row.visible = l.kind == "fold"
	_angle.set_value_no_signal(l.angle)
	var a := roundi(l.angle)
	if l.kind == "cut":
		_angle_lbl.text = "Cut  %.1f cm" % l.a.distance_to(l.b)
	elif a == 0:
		_angle_lbl.text = "Crease, flat"
	else:
		_angle_lbl.text = "%s %d°" % ["Valley" if a > 0 else "Mountain", absi(a)]
	if pat.loose.has(i) and l.kind == "fold":
		_angle_lbl.text += "  (folds nothing)"
	elif fold.strain.has(i):
		_angle_lbl.text += "  (too thick)"
	elif fold.stopped.has(i):
		_angle_lbl.text += "  (stops at %d°)" % roundi(absf(fold.stopped[i]))
	elif fold.clash.has(i):
		_angle_lbl.text += "  (doesn't meet)"
	_step_lbl.text = "Fold %d of %d" % [fold.line_steps.get(i, 0), fold.steps] if fold.line_steps.has(i) else "Not folded"


func _set_kind(k: String) -> void:
	var i: int = flat.picked_line
	if i < 0 or pat.lines[i].kind == k:
		return
	var before: Dictionary = pat.to_dict()
	for j in _pair(i):
		pat.lines[j].kind = k
		if k == "fold" and pat.lines[j].angle == 0.0:
			pat.lines[j].angle = 90.0
	pat.build()
	_changed(before)
	_layout()


func _set_angle(v: float, how: String) -> void:
	var i: int = flat.picked_line
	if i < 0 or pat.lines[i].angle == v:
		return
	var before: Dictionary = pat.to_dict()
	for j in _pair(i):
		pat.lines[j].angle = clampf(v, -180.0, 180.0)
	_changed(before, "angle %d" % i if how == "slide" else "")


## Fold the picked line sooner or later: it swaps places with the fold made
## just before (or after) it.
func _move_step(by: int) -> void:
	var i: int = flat.picked_line
	if i < 0:
		return
	var mine := int(pat.lines[i].step)
	var others := []
	for l in pat.lines:
		if l.kind == "fold" and int(l.step) != mine and not int(l.step) in others:
			others.append(int(l.step))
	others.sort()
	var to := -1
	for o in others:
		if (by < 0 and o < mine) or (by > 0 and o > mine and to < 0):
			to = o
	if to < 0:
		return
	var before: Dictionary = pat.to_dict()
	for l in pat.lines:
		if int(l.step) == to:
			l.step = mine
	for j in _pair(i):
		pat.lines[j].step = to
	_changed(before)


func _delete_line() -> void:
	var i: int = flat.picked_line
	if i < 0:
		return
	var before: Dictionary = pat.to_dict()
	var gone := _pair(i)
	gone.sort()
	gone.reverse()
	for j in gone:
		pat.lines.remove_at(j)
	pat.build()
	flat.picked_line = -1
	_changed(before)
	_picked()


## Line i and its mirror twin (if it has one).
func _pair(i: int) -> Array:
	var t: int = pat.twin_of(i)
	return [i] if t < 0 else [i, t]


func _set_mirror() -> void:
	var before: Dictionary = pat.to_dict()
	pat.mirror = _mirror_btn.button_pressed
	_changed(before)


func _undo() -> void:
	if undo.is_empty():
		return
	redo.append(pat.to_dict())
	pat.from_dict(undo.pop_back())
	_edit_key = ""
	_after()
	flat.queue_redraw()


func _redo() -> void:
	if redo.is_empty():
		return
	undo.append(pat.to_dict())
	pat.from_dict(redo.pop_back())
	_edit_key = ""
	_after()


func _set_stuff(s: String) -> void:
	if pat.stuff == s:
		return
	var before: Dictionary = pat.to_dict()
	pat.stuff = s
	_changed(before)


func _set_mm(v: float) -> void:
	if is_equal_approx(pat.card_mm, v):
		return
	var before: Dictionary = pat.to_dict()
	pat.card_mm = v
	pat.stuff = "card"
	_changed(before, "mm")


func _new_sheet(w: float, h: float) -> void:
	var before: Dictionary = pat.to_dict()
	pat.from_dict({"w": w, "h": h, "stuff": pat.stuff, "card_mm": pat.card_mm, "lines": []})
	design = "Design"
	_name_edit.text = ""
	flat.picked_line = -1
	_changed(before)
	_menu.visible = false
	_fresh_view()


func _fresh_view() -> void:
	flat.fit()
	fold.frame()
	_picked()


# ── Examples ───────────────────────────────────────────────────────────────────

func _example(e: String) -> void:
	var before: Dictionary = pat.to_dict()
	pat.from_dict(Examples.make(e))
	design = e
	if _name_edit != null:
		_name_edit.text = e
	flat.picked_line = -1
	undo.append(before)
	redo.clear()
	if is_inside_tree() and flat.size.x > 0.0:
		_after()
		_fresh_view()


# ── Saving ─────────────────────────────────────────────────────────────────────

func _save_current() -> void:
	var f := FileAccess.open(CURRENT, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"name": design, "pattern": pat.to_dict()}))


func _load_current() -> bool:
	if not FileAccess.file_exists(CURRENT):
		return false
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(CURRENT))
	if typeof(d) != TYPE_DICTIONARY or not d.has("pattern"):
		return false
	design = str(d.get("name", "Design"))
	pat.from_dict(d.pattern)
	_name_edit.text = design
	return true


func _open_menu() -> void:
	_menu.visible = true
	_name_edit.text = design
	_w_spin.value = pat.w
	_h_spin.value = pat.h
	for c in _saved_list.get_children():
		c.queue_free()
	DirAccess.make_dir_recursive_absolute(DESIGNS)
	var names := Array(DirAccess.get_files_at(DESIGNS)).filter(func(n): return n.ends_with(".json"))
	names.sort()
	for n in names:
		var nm: String = n.get_basename()
		var row := HBoxContainer.new()
		var b := _btn(nm, _load_design.bind(nm))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(b)
		row.add_child(_btn("X", _delete_design.bind(nm)))
		_saved_list.add_child(row)
	_show_update()


func _clean_name() -> String:
	var n := _name_edit.text.strip_edges().validate_filename()
	return n if n != "" else "Design"


func _save_as() -> void:
	design = _clean_name()
	DirAccess.make_dir_recursive_absolute(DESIGNS)
	var f := FileAccess.open(DESIGNS + design + ".json", FileAccess.WRITE)
	if f == null:
		say("Couldn't save")
		return
	f.store_string(JSON.stringify(pat.to_dict()))
	f.close()
	_save_current()
	say("Saved " + design)
	_open_menu()


func _load_design(n: String) -> void:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(DESIGNS + n + ".json"))
	if typeof(d) != TYPE_DICTIONARY:
		say("Couldn't open " + n)
		return
	var before: Dictionary = pat.to_dict()
	pat.from_dict(d)
	design = n
	flat.picked_line = -1
	_changed(before)
	_menu.visible = false
	_fresh_view()


func _delete_design(n: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DESIGNS + n + ".json"))
	_open_menu()


## The flat pattern at full size as an SVG, to print, cut and fold.
func _export() -> void:
	design = _clean_name()
	var dir := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	var path := dir.path_join("Folding").path_join(design + ".svg")
	if dir == "" or DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK or not _write_svg(path):
		path = ProjectSettings.globalize_path(DESIGNS + design + ".svg")
		DirAccess.make_dir_recursive_absolute(DESIGNS)
		if not _write_svg(path):
			say("Couldn't export")
			return
	say("Exported to " + path)


func _write_svg(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(svg())
	f.close()
	return true


## The pattern as SVG text, in millimetres: cuts solid, valley folds dashed,
## mountain folds dash-dot, each fold with its angle.
func svg() -> String:
	var mm := func(v: float) -> String: return "%.2f" % (v * 10.0)
	var s := '<svg xmlns="http://www.w3.org/2000/svg" width="%smm" height="%smm" viewBox="0 0 %s %s">\n' % [mm.call(pat.w), mm.call(pat.h), mm.call(pat.w), mm.call(pat.h)]
	s += '<rect x="0" y="0" width="%s" height="%s" fill="none" stroke="#000" stroke-width="0.3"/>\n' % [mm.call(pat.w), mm.call(pat.h)]
	for i in pat.lines.size():
		var l: Dictionary = pat.lines[i]
		var style := 'stroke="#000" stroke-width="0.4"'
		if l.kind == "fold":
			style = 'stroke="#1f5fbf" stroke-width="0.3" stroke-dasharray="4 3"' if l.angle >= 0.0 else 'stroke="#d9731a" stroke-width="0.3" stroke-dasharray="5 2 1 2"'
		s += '<line x1="%s" y1="%s" x2="%s" y2="%s" %s/>\n' % [mm.call(l.a.x), mm.call(l.a.y), mm.call(l.b.x), mm.call(l.b.y), style]
		if l.kind == "fold":
			var m: Vector2 = (l.a + l.b) * 0.5
			s += '<text x="%s" y="%s" font-size="3" font-family="sans-serif" fill="#555">%s %d°</text>\n' % [mm.call(m.x + 0.2), mm.call(m.y - 0.2), "V" if l.angle >= 0.0 else "M", absi(roundi(l.angle))]
	return s + "</svg>\n"


# ── Updates (phones) ───────────────────────────────────────────────────────────

func _check_update() -> void:
	if http == null:
		http = HTTPRequest.new()
		add_child(http)
		http.request_completed.connect(_on_release)
	update_state = "checking"
	_show_update()
	if http.request(Update.API, ["User-Agent: Folding", "Accept: application/vnd.github+json"]) != OK:
		update_state = "failed"
		_show_update()


func _on_release(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var rel := {}
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		rel = Update.read_release(body.get_string_from_utf8())
	if rel.is_empty():
		update_state = "failed"
		_show_update()
		return
	update_tag = rel.tag
	update_url = rel.url
	update_page = rel.page
	update_state = "new" if Update.newer(update_tag, Update.current()) else "latest"
	if update_state == "latest" and update_asked:
		say("No new version")
	update_asked = false
	_show_update()


func _download_update() -> void:
	if download == null:
		download = HTTPRequest.new()
		download.use_threads = true
		download.download_file = Update.APK
		add_child(download)
		download.request_completed.connect(_on_downloaded)
	update_state = "downloading"
	if download.request(update_url, ["User-Agent: Folding"]) != OK:
		update_state = "download_failed"
	_show_update()


func _on_downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not FileAccess.file_exists(Update.APK):
		update_state = "download_failed"
		_show_update()
		return
	update_state = "ready"
	_show_update()
	Update.install()


func _show_update() -> void:
	var t := "Check for updates"
	match update_state:
		"checking":
			t = "Checking..."
		"new":
			t = "Update to " + update_tag
		"downloading":
			var size := download.get_body_size()
			t = "Downloading %d%%" % (100 * download.get_downloaded_bytes() / size) if size > 0 else "Downloading..."
		"ready":
			t = "Install " + update_tag
		"download_failed":
			t = "Failed. Retry"
	_update_menu_btn.text = t
	_update_btn.visible = update_state in ["new", "downloading", "ready", "download_failed"]
	_update_btn.text = t


func _update_tap() -> void:
	match update_state:
		"new", "download_failed":
			if OS.get_name() == "Android":
				_download_update()
			else:
				OS.shell_open(update_page)
		"ready":
			Update.install()
		"checking", "downloading":
			pass
		_:
			update_asked = true
			_check_update()
