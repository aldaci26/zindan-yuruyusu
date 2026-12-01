extends Control
## Çanta, karakter, satıcı ve ganimet pencereleri + eşya ipuçları + imleçte taşınan eşya.

const Items = preload("res://items.gd")
const Inv = preload("res://inv.gd")
const Glyph = preload("res://glyph.gd")
const Parts = preload("res://ui_parts.gd")
const Dwarf = preload("res://dwarf.gd")
const WowAssets = preload("res://wow_asset_runtime.gd")
const GOLD := Color("f2c75c")

## Çanta / ekipman kutusu
class ItemSlot extends Control:
	signal clicked(kind: String, key, button: int)
	signal hovered(kind: String, key, on: bool)
	const Glyph = preload("res://glyph.gd")
	const Items = preload("res://items.gd")
	var kind := "bag"
	var key = 0
	var item := {}
	var count := 0
	var ghost := ""
	var dim := false
	var bad := false
	var hot := false
	var interactive := true

	func _init(sz: float = 42.0) -> void:
		custom_minimum_size = Vector2(sz, sz)
		size = Vector2(sz, sz)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
			clicked.emit(kind, key, ev.button_index)
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			hot = true
			queue_redraw()
			hovered.emit(kind, key, true)
		elif what == NOTIFICATION_MOUSE_EXIT:
			hot = false
			queue_redraw()
			hovered.emit(kind, key, false)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var outer := Color("d0b16a") if hot else Color("75603b")
		draw_rect(r, Color("090806"))
		draw_rect(r.grow(-1), Color("403321") if hot else Color("211a12"))
		var inner := r.grow(-4)
		draw_rect(inner, Color("090a0d"))
		if item.is_empty():
			if ghost != "":
				Glyph.slot_ghost(self, ghost, inner.grow(-2))
			draw_rect(r.grow(-1), outer, false, 1.5)
			return
		Glyph.item(self, item, inner)
		if bad:
			draw_rect(inner, Color(0.8, 0.1, 0.1, 0.35))
		if dim:
			draw_rect(inner, Color(0, 0, 0, 0.6))
		var rc: Color = Items.RARITY_COL[item["rar"]]
		var border := rc if item["rar"] > 1 else Color("88744c")
		draw_rect(r.grow(-1), border, false, 2.0)
		if hot:
			draw_rect(r.grow(-2), Color(1.0, 0.9, 0.55, 0.8), false, 1.0)
		if count > 1:
			var f := ThemeDB.fallback_font
			draw_string_outline(f, Vector2(0, size.y - 4), str(count), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 3, 13, 4, Color(0, 0, 0, 0.95))
			draw_string(f, Vector2(0, size.y - 4), str(count), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 3, 13, Color.WHITE)

## Satıcı / ganimet satırı
class Row extends Control:
	signal clicked(idx: int, button: int)
	signal hovered(idx: int, on: bool)
	const Glyph = preload("res://glyph.gd")
	const Items = preload("res://items.gd")
	var idx := 0
	var item := {}
	var title := ""
	var tcol := Color.WHITE
	var price := -1
	var price_red := false
	var count := 1
	var hot := false
	var coin := false

	func _init() -> void:
		custom_minimum_size = Vector2(300, 40)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
			clicked.emit(idx, ev.button_index)
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			hot = true
			queue_redraw()
			hovered.emit(idx, true)
		elif what == NOTIFICATION_MOUSE_EXIT:
			hot = false
			queue_redraw()
			hovered.emit(idx, false)

	func _money(x_right: float, y: float, c: int, red: bool) -> void:
		var f := ThemeDB.fallback_font
		var parts: Array = []
		var g := c / 10000
		var s := (c / 100) % 100
		var k := c % 100
		if g > 0:
			parts.append([str(g), Color("ffd100")])
		if s > 0 or g > 0:
			parts.append([str(s), Color("c9c9d0")])
		parts.append([str(k), Color("c97a3a")])
		var x := x_right
		for i in range(parts.size() - 1, -1, -1):
			var col: Color = Color("ff4040") if red else parts[i][1]
			var w := f.get_string_size(parts[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			x -= w
			draw_string_outline(f, Vector2(x, y), parts[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 3, Color(0, 0, 0, 0.9))
			draw_string(f, Vector2(x, y), parts[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
			x -= 4.0
			draw_circle(Vector2(x - 3, y - 5), 4.0, parts[i][1].darkened(0.1))
			x -= 12.0

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.16, 0.13, 0.08, 0.9) if hot else Color(0.07, 0.06, 0.05, 0.75))
		draw_rect(r, Color(0.5, 0.4, 0.2, 0.8), false, 1.0)
		var ir := Rect2(4, 3, 34, 34)
		if coin:
			draw_circle(ir.get_center(), 12.0, Color("e6b440"))
			draw_arc(ir.get_center(), 12.0, 0, TAU, 24, Color("8a5a10"), 2.0)
		elif not item.is_empty():
			Glyph.item(self, item, ir)
			draw_rect(ir, Items.RARITY_COL[item["rar"]] if item["rar"] > 1 else Color(0.45, 0.4, 0.3), false, 2.0)
			if count > 1:
				var f2 := ThemeDB.fallback_font
				draw_string_outline(f2, Vector2(4, 36), str(count), HORIZONTAL_ALIGNMENT_RIGHT, 32, 12, 3, Color.BLACK)
				draw_string(f2, Vector2(4, 36), str(count), HORIZONTAL_ALIGNMENT_RIGHT, 32, 12, Color.WHITE)
		var f := ThemeDB.fallback_font
		draw_string_outline(f, Vector2(46, 25), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 150, 14, 3, Color(0, 0, 0, 0.9))
		draw_string(f, Vector2(46, 25), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 150, 14, tcol)
		if price >= 0:
			_money(size.x - 8, 25, price, price_red)

var game
var bag_win: Panel
var char_win: Panel
var vend_win: Panel
var loot_win: Panel
var bag_slots: Array = []
var bag_filter := "all"
var bag_filter_buttons: Array = []
var bag_search_input: LineEdit
var bag_count_lbl: Label
var eq_slots := {}
var eq_slot_labels := {}
var set_lbl: RichTextLabel
var money_lbl: RichTextLabel
var stats_l: RichTextLabel
var stats_r: RichTextLabel
var char_portrait
var char_preview_container: SubViewportContainer
var char_preview_viewport: SubViewport
var char_preview_model: Node3D
var char_name: Label
var vend_title: Label
var vend_list: VBoxContainer
var vend_money: RichTextLabel
var vend_actions: Array = []
var disenchant_btn: Button
var vend_tab_btns: Array = []
var loot_title: Label
var loot_list: VBoxContainer
var loot_all_btn: Button
var tip: PanelContainer
var tip_lbl: RichTextLabel
var tip2: PanelContainer
var tip2_lbl: RichTextLabel
var cursor

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_bag()
	_build_char()
	_build_vendor()
	_build_loot()
	_build_tips()
	cursor = ItemSlot.new(40.0)
	cursor.interactive = false
	cursor.z_index = 100
	cursor.visible = false
	add_child(cursor)

func _process(dt: float) -> void:
	if cursor.visible:
		cursor.position = get_viewport().get_mouse_position() - Vector2(20, 20)
	if char_preview_model != null and is_instance_valid(char_preview_model) and char_win != null and char_win.visible:
		char_preview_model.rotation.y += dt * 0.18

# ---------- yardımcılar ----------
func _style(bg: Color = Color(0.06, 0.05, 0.04, 0.96)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = Color("8a6a30")
	s.set_border_width_all(3)
	s.set_corner_radius_all(6)
	return s

func _label(t: String, sz: int = 14, col: Color = Color("e9eef2")) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _rich(w: float, h: float) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_active = false
	r.fit_content = false
	r.custom_minimum_size = Vector2(w, h)
	r.size = Vector2(w, h)
	r.add_theme_font_size_override("normal_font_size", 14)
	r.add_theme_font_size_override("bold_font_size", 14)
	r.add_theme_color_override("default_color", Color("e9eef2"))
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

func _window(title: String, name: String) -> Panel:
	var p := Panel.new()
	p.add_theme_stylebox_override("panel", _style())
	p.visible = false
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(p)
	var t := _label(title, 16, GOLD)
	t.position = Vector2(14, 6)
	t.name = "title"
	p.add_child(t)
	var x := Button.new()
	x.text = "X"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(24, 22)
	x.size = Vector2(24, 22)
	x.anchor_left = 1.0
	x.anchor_right = 1.0
	x.offset_left = -30
	x.offset_right = -6
	x.offset_top = 5
	x.offset_bottom = 27
	x.pressed.connect(func(): game.ui_close(name))
	p.add_child(x)
	return p

func _slot(kind: String, key, sz: float, parent: Control, pos: Vector2) -> ItemSlot:
	var s := ItemSlot.new(sz)
	s.kind = kind
	s.key = key
	s.position = pos
	s.clicked.connect(_on_slot_click)
	s.hovered.connect(_on_slot_hover)
	parent.add_child(s)
	return s

# ---------- pencereler ----------
func _build_bag() -> void:
	bag_win = _window("Çanta", "bag")
	bag_win.anchor_left = 1.0
	bag_win.anchor_right = 1.0
	bag_win.anchor_top = 1.0
	bag_win.anchor_bottom = 1.0
	bag_win.offset_left = -262
	bag_win.offset_right = -14
	bag_win.offset_top = -520
	bag_win.offset_bottom = -112
	var filters := [
		{"id": "all", "text": "Tümü"},
		{"id": "gear", "text": "Ekipman"},
		{"id": "use", "text": "Tüketim"},
		{"id": "mat", "text": "Malzeme"}
	]
	for i in filters.size():
		var b := Button.new()
		b.text = filters[i]["text"]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.position = Vector2(10 + i * 57, 34)
		b.size = Vector2(55, 25)
		b.add_theme_font_size_override("font_size", 10)
		b.pressed.connect(_set_bag_filter.bind(str(filters[i]["id"])))
		bag_win.add_child(b)
		bag_filter_buttons.append(b)
	bag_search_input = LineEdit.new()
	bag_search_input.placeholder_text = "Eşya ara..."
	bag_search_input.position = Vector2(12, 65)
	bag_search_input.size = Vector2(154, 25)
	bag_search_input.add_theme_font_size_override("font_size", 12)
	bag_search_input.text_changed.connect(_on_bag_search_changed)
	bag_win.add_child(bag_search_input)
	var sort_btn := Button.new()
	sort_btn.text = "Düzenle"
	sort_btn.position = Vector2(172, 65)
	sort_btn.size = Vector2(64, 25)
	sort_btn.focus_mode = Control.FOCUS_NONE
	sort_btn.add_theme_font_size_override("font_size", 11)
	sort_btn.tooltip_text = "Eşyaları tür, nadirlik ve ada göre sırala"
	sort_btn.pressed.connect(_sort_bag)
	bag_win.add_child(sort_btn)
	for i in Inv.BAG_SIZE:
		bag_slots.append(_slot("bag", i, 42.0, bag_win, Vector2(12 + (i % 5) * 45, 101 + (i / 5) * 45)))
	bag_count_lbl = _label("", 11, Color("b9ad96"))
	bag_count_lbl.position = Vector2(12, 375)
	bag_count_lbl.size = Vector2(150, 18)
	bag_win.add_child(bag_count_lbl)
	disenchant_btn = Button.new()
	disenchant_btn.text = "Parçala"
	disenchant_btn.toggle_mode = true
	disenchant_btn.focus_mode = Control.FOCUS_NONE
	disenchant_btn.position = Vector2(166, 372)
	disenchant_btn.size = Vector2(70, 22)
	disenchant_btn.add_theme_font_size_override("font_size", 11)
	disenchant_btn.tooltip_text = "Açıkken Demirkazan'da bir ekipmana sağ tıkla: yeşil ve üzeri eşya büyülü toza dönüşür"
	disenchant_btn.toggled.connect(func(on): game.disenchant_mode = on)
	bag_win.add_child(disenchant_btn)
	money_lbl = _rich(220, 24)
	money_lbl.position = Vector2(12, 397)
	bag_win.add_child(money_lbl)

func _set_bag_filter(kind: String) -> void:
	bag_filter = kind
	for i in bag_filter_buttons.size():
		var b := bag_filter_buttons[i] as Button
		b.button_pressed = ["all", "gear", "use", "mat"][i] == bag_filter
	refresh()

func _on_bag_search_changed(_value: String) -> void:
	refresh()

func _bag_matches(it: Dictionary) -> bool:
	if it.is_empty():
		return true
	var slot: String = str(it.get("slot", ""))
	var icon: String = str(it.get("icon", ""))
	match bag_filter:
		"gear":
			if slot == "":
				return false
		"use":
			if slot != "" or (it.get("heal", 0.0) <= 0.0 and icon != "potion"):
				return false
		"mat":
			if slot != "" or icon not in ["ore", "bar", "pelt", "claw"]:
				return false
	var query := bag_search_input.text.strip_edges().to_lower() if bag_search_input != null else ""
	return query == "" or str(it.get("name", "")).to_lower().contains(query)

func _sort_bag() -> void:
	if game == null or game.held != null:
		return
	game.inv.sort_bag()
	refresh()

func _build_char() -> void:
	char_win = _window("Karakter", "char")
	char_win.position = Vector2(14, 96)
	char_win.size = Vector2(430, 550)
	var left := ["head", "neck", "shoulder", "back", "chest", "wrist"]
	var right := ["hands", "waist", "legs", "feet", "ring1", "ring2"]
	var left_names := ["Baş", "Boyun", "Omuz", "Sırt", "Göğüs", "Bilek"]
	var right_names := ["Eller", "Bel", "Bacak", "Ayak", "Yüzük", "Yüzük"]
	for i in 6:
		var y := 42 + i * 44
		eq_slots[left[i]] = _slot("eq", left[i], 40.0, char_win, Vector2(12, y))
		var ll := _label(left_names[i], 10, Color("c6b58f"))
		ll.position = Vector2(56, y + 12)
		ll.size = Vector2(70, 16)
		char_win.add_child(ll)
		eq_slot_labels[left[i]] = ll
		eq_slots[right[i]] = _slot("eq", right[i], 40.0, char_win, Vector2(378, y))
		var rl := _label(right_names[i], 10, Color("c6b58f"))
		rl.position = Vector2(298, y + 12)
		rl.size = Vector2(76, 16)
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		char_win.add_child(rl)
		eq_slot_labels[right[i]] = rl
	var bottom := ["trinket1", "mainhand", "offhand", "trinket2"]
	var bottom_names := ["Mücevher", "Ana el", "Yan el", "Mücevher"]
	for i in 4:
		var x := 98 + i * 58
		eq_slots[bottom[i]] = _slot("eq", bottom[i], 40.0, char_win, Vector2(x, 316))
		var bl := _label(bottom_names[i], 9, Color("c6b58f"))
		bl.position = Vector2(x - 8, 357)
		bl.size = Vector2(56, 14)
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		char_win.add_child(bl)
		eq_slot_labels[bottom[i]] = bl
	for k in eq_slots:
		eq_slots[k].ghost = k
	var preview_frame := Panel.new()
	preview_frame.position = Vector2(136, 42)
	preview_frame.size = Vector2(158, 158)
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color("11100e")
	frame_style.border_color = Color("9b7839")
	frame_style.set_border_width_all(2)
	preview_frame.add_theme_stylebox_override("panel", frame_style)
	char_win.add_child(preview_frame)
	char_preview_container = SubViewportContainer.new()
	char_preview_container.position = Vector2(140, 46)
	char_preview_container.size = Vector2(150, 150)
	char_preview_container.stretch = true
	char_preview_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	char_win.add_child(char_preview_container)
	char_preview_viewport = SubViewport.new()
	char_preview_viewport.size = Vector2i(300, 300)
	char_preview_viewport.transparent_bg = true
	char_preview_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	char_preview_container.add_child(char_preview_viewport)
	var preview_world := Node3D.new()
	char_preview_viewport.add_child(preview_world)
	var preview_environment := WorldEnvironment.new()
	var preview_env := Environment.new()
	preview_env.background_mode = Environment.BG_COLOR
	preview_env.background_color = Color(0.035, 0.03, 0.025, 0.0)
	preview_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	preview_env.ambient_light_color = Color("b7a88c")
	preview_env.ambient_light_energy = 0.65
	preview_environment.environment = preview_env
	preview_world.add_child(preview_environment)
	var platform := MeshInstance3D.new()
	var platform_mesh := CylinderMesh.new()
	platform_mesh.top_radius = 0.78
	platform_mesh.bottom_radius = 0.78
	platform_mesh.height = 0.08
	platform.mesh = platform_mesh
	var platform_material := StandardMaterial3D.new()
	platform_material.albedo_color = Color("30271d")
	platform_material.metallic = 0.45
	platform_material.roughness = 0.5
	platform.material_override = platform_material
	platform.position.y = -0.06
	preview_world.add_child(platform)
	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-38, -28, 0)
	key_light.light_energy = 1.15
	key_light.shadow_enabled = false
	preview_world.add_child(key_light)
	var fill_light := OmniLight3D.new()
	fill_light.position = Vector3(1.4, 1.7, 2.2)
	fill_light.light_color = Color("a9c8ff")
	fill_light.light_energy = 0.55
	fill_light.omni_range = 5.0
	fill_light.shadow_enabled = false
	preview_world.add_child(fill_light)
	var preview_camera := Camera3D.new()
	preview_camera.position = Vector3(0, 1.15, 3.8)
	preview_camera.fov = 34.0
	preview_camera.current = true
	preview_world.add_child(preview_camera)
	preview_camera.look_at(Vector3(0, 0.95, 0), Vector3.UP)
	char_preview_model = Dwarf.make_dwarf()
	char_preview_model.position = Vector3.ZERO
	char_preview_model.rotation.y = 0.28
	char_preview_model.scale = Vector3.ONE * 0.88
	preview_world.add_child(char_preview_model)
	char_portrait = Parts.Portrait.new()
	char_portrait.kind = "dwarf"
	char_portrait.size = Vector2(150, 150)
	char_portrait.position = Vector2(140, 46)
	char_portrait.visible = false
	char_win.add_child(char_portrait)
	char_name = _label("", 14, Color("ffd100"))
	char_name.position = Vector2(0, 270)
	char_name.size = Vector2(430, 20)
	char_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	char_win.add_child(char_name)
	stats_l = _rich(190, 78)
	stats_l.position = Vector2(18, 382)
	char_win.add_child(stats_l)
	stats_r = _rich(194, 78)
	stats_r.position = Vector2(218, 382)
	char_win.add_child(stats_r)
	set_lbl = _rich(394, 68)
	set_lbl.position = Vector2(18, 466)
	char_win.add_child(set_lbl)

func _build_vendor() -> void:
	vend_win = _window("Satıcı", "vendor")
	vend_win.position = Vector2(14, 96)
	vend_win.size = Vector2(336, 512)
	vend_title = vend_win.get_node("title")
	for i in 2:
		var b := Button.new()
		b.text = "Satın al" if i == 0 else "Geri alım"
		b.focus_mode = Control.FOCUS_NONE
		b.position = Vector2(14 + i * 100, 34)
		b.size = Vector2(94, 26)
		b.pressed.connect(func(): game.ui_vendor_tab(i))
		vend_win.add_child(b)
		vend_tab_btns.append(b)
	var sc := ScrollContainer.new()
	sc.position = Vector2(12, 66)
	sc.size = Vector2(312, 370)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vend_win.add_child(sc)
	vend_list = VBoxContainer.new()
	vend_list.add_theme_constant_override("separation", 3)
	sc.add_child(vend_list)
	vend_money = _rich(300, 24)
	vend_money.position = Vector2(14, 440)
	vend_win.add_child(vend_money)
	for i in 3:
		var ab := Button.new()
		ab.focus_mode = Control.FOCUS_NONE
		ab.position = Vector2(12 + i * 104, 472)
		ab.size = Vector2(100, 26)
		ab.add_theme_font_size_override("font_size", 11)
		ab.pressed.connect(func(): game.ui_vendor_action(i))
		vend_win.add_child(ab)
		vend_actions.append(ab)

func _build_loot() -> void:
	loot_win = _window("Ganimet", "loot")
	loot_win.position = Vector2(400, 150)
	loot_win.size = Vector2(324, 60)
	loot_title = loot_win.get_node("title")
	loot_list = VBoxContainer.new()
	loot_list.position = Vector2(10, 34)
	loot_list.add_theme_constant_override("separation", 3)
	loot_win.add_child(loot_list)
	loot_all_btn = Button.new()
	loot_all_btn.text = "Hepsini al"
	loot_all_btn.focus_mode = Control.FOCUS_NONE
	loot_all_btn.size = Vector2(304, 26)
	loot_all_btn.add_theme_font_size_override("font_size", 12)
	loot_all_btn.pressed.connect(func(): game.take_all_loot())
	loot_win.add_child(loot_all_btn)

func _build_tips() -> void:
	for i in 2:
		var p := PanelContainer.new()
		var sb := _style(Color(0.02, 0.03, 0.07, 0.97))
		sb.border_color = Color("5a6a8a")
		sb.set_border_width_all(2)
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		p.add_theme_stylebox_override("panel", sb)
		p.visible = false
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.z_index = 90
		add_child(p)
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.scroll_active = false
		r.autowrap_mode = TextServer.AUTOWRAP_OFF
		r.custom_minimum_size = Vector2(210, 0)
		r.add_theme_font_size_override("normal_font_size", 14)
		r.add_theme_font_size_override("bold_font_size", 16)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(r)
		if i == 0:
			tip = p
			tip_lbl = r
		else:
			tip2 = p
			tip2_lbl = r

# ---------- ipucu ----------
func show_tip(it: Dictionary, at: Vector2, compare: Dictionary = {}) -> void:
	if it.is_empty():
		return
	tip_lbl.text = Items.tip_bb(it, game.P["lvl"], game.inv.eq)
	tip.visible = true
	tip.reset_size()
	if not compare.is_empty():
		tip2_lbl.text = "[color=#9aa7b4]Şu an takılı[/color]\n" + Items.tip_bb(compare, game.P["lvl"], game.inv.eq)
		tip2.visible = true
		tip2.reset_size()
	else:
		tip2.visible = false
	await get_tree().process_frame
	if not tip.visible:
		return
	var vs := get_viewport_rect().size
	var tw := tip.size.x
	var x := at.x + 16
	var total := tw + (tip2.size.x + 6 if tip2.visible else 0.0)
	if x + total > vs.x - 6:
		x = at.x - 16 - total
	var y := clampf(at.y - 10, 6, vs.y - maxf(tip.size.y, tip2.size.y if tip2.visible else 0.0) - 6)
	tip.position = Vector2(maxf(6, x), y)
	if tip2.visible:
		tip2.position = Vector2(tip.position.x + tw + 6, y)

func hide_tip() -> void:
	tip.visible = false
	tip2.visible = false

# ---------- olaylar ----------
func _on_slot_click(kind: String, key, button: int) -> void:
	hide_tip()
	game.ui_slot_click(kind, key, button)

func _on_slot_hover(kind: String, key, on: bool) -> void:
	if not on:
		hide_tip()
		return
	var it := {}
	var cmp := {}
	if kind == "bag":
		var e = game.inv.bag[key]
		if e != null:
			it = Items.get_item(e["id"])
			if Items.is_equip(it):
				var ts: String = game.inv.target_slot(it)
				var eqid: String = game.inv.eq[ts]
				if eqid != "":
					cmp = Items.get_item(eqid)
	else:
		var id: String = game.inv.eq[key]
		if id != "":
			it = Items.get_item(id)
	if not it.is_empty():
		show_tip(it, get_viewport().get_mouse_position(), cmp)

# ---------- yenileme ----------
func refresh() -> void:
	var inv = game.inv
	if char_preview_model != null and is_instance_valid(char_preview_model):
		WowAssets.refresh_equipment(char_preview_model, inv.eq)
	var lvl: int = game.P["lvl"]
	var held = game.held
	var occupied := 0
	for i in inv.bag.size():
		var s: ItemSlot = bag_slots[i]
		var e = inv.bag[i]
		s.item = {} if e == null else Items.get_item(e["id"])
		s.count = 0 if e == null else e["n"]
		s.dim = held != null and held["from"] == "bag" and held["i"] == i
		s.bad = not s.item.is_empty() and Items.is_equip(s.item) and lvl < s.item["req"]
		s.visible = _bag_matches(s.item)
		if e != null:
			occupied += 1
		s.queue_redraw()
	if bag_count_lbl != null:
		bag_count_lbl.text = "Dolu yuva: %d / %d    Boş: %d" % [occupied, inv.bag.size(), inv.free_slots()]
	for i in bag_filter_buttons.size():
		(bag_filter_buttons[i] as Button).button_pressed = ["all", "gear", "use", "mat"][i] == bag_filter
	for k in eq_slots:
		var s2: ItemSlot = eq_slots[k]
		var id: String = inv.eq[k]
		s2.item = {} if id == "" else Items.get_item(id)
		s2.count = 0
		s2.dim = held != null and held["from"] == "eq" and held["slot"] == k
		s2.bad = false
		s2.queue_redraw()
	money_lbl.text = Items.money_bb(inv.money)
	vend_money.text = "Paran: " + Items.money_bb(inv.money)
	var G: Dictionary = game.G
	char_name.text = "Seviye %d Cüce Savaşçı" % lvl
	char_portrait.lvl = lvl
	char_portrait.queue_redraw()
	var gk := "[color=#ffd100]%s[/color]  %d [color=#1eff00]%s[/color]\n"
	var bs: int = game.base_str()
	var ba: int = game.base_agi()
	var bst: int = game.base_sta()
	stats_l.text = (gk % ["Güç", bs + G["str"], "(+%d)" % G["str"] if G["str"] > 0 else ""]
		+ gk % ["Çeviklik", ba + G["agi"], "(+%d)" % G["agi"] if G["agi"] > 0 else ""]
		+ gk % ["Dayanıklılık", bst + G["sta"], "(+%d)" % G["sta"] if G["sta"] > 0 else ""]
		+ "[color=#ffd100]Zırh[/color]  %d" % G["armor"])
	stats_r.text = ("[color=#ffd100]Saldırı Gücü[/color]  %d\n" % roundi(game.atk() * 2.0)
		+ "[color=#ffd100]Hasar[/color]  %d-%d\n" % [roundi(G["wmin"]), roundi(G["wmax"])]
		+ "[color=#ffd100]Hız[/color]  %.2f\n" % G["wspd"]
		+ "[color=#ffd100]Kritik[/color]  %.1f%%" % (game.crit_chance() * 100.0))
	var set_text := "[color=#ffd100]Zırh takımları[/color]\n"
	for set_id in Items.SETS:
		var sd: Dictionary = Items.SETS[set_id]
		var have := Items.set_count(set_id, inv.eq)
		var color := "#9be8a8" if have > 0 else "#77736a"
		set_text += "[color=%s]%s  %d/%d[/color]" % [color, sd["name"], have, sd["pieces"].size()]
		for bonus in sd["bonus"]:
			if have >= int(bonus["n"]):
				set_text += "  [color=#1eff00][x] %s[/color]" % bonus["txt"]
		set_text += "\n"
	set_lbl.text = set_text
	cursor.visible = held != null
	if held != null:
		var hid := ""
		if held["from"] == "bag":
			var he = inv.bag[held["i"]]
			hid = "" if he == null else he["id"]
		else:
			hid = inv.eq[held["slot"]]
		cursor.item = {} if hid == "" else Items.get_item(hid)
		cursor.queue_redraw()
	refresh_vendor()
	refresh_loot()

func _row(idx: int, it: Dictionary, title: String, price: int, n: int, red: bool, tcol: Color) -> Row:
	var r := Row.new()
	r.idx = idx
	r.item = it
	r.title = title
	r.price = price
	r.count = n
	r.price_red = red
	r.tcol = tcol
	return r

func refresh_vendor() -> void:
	if not vend_win.visible:
		return
	for c in vend_list.get_children():
		vend_list.remove_child(c)
		c.queue_free()
	var npc = game.vendor_npc
	if npc == null:
		return
	vend_title.text = npc["name"]
	for i in 2:
		(vend_tab_btns[i] as Button).disabled = (i == game.vendor_tab)
	var lvl: int = game.P["lvl"]
	var is_bank: bool = npc["role"] == "bank"
	(vend_tab_btns[0] as Button).text = "Banka" if is_bank else "Satın al"
	(vend_tab_btns[1] as Button).text = "Çantam" if is_bank else "Geri alım"
	vend_title.text = "%s (%d/%d)" % [npc["name"], game.inv.bank.size(), game.inv.bank_size] if is_bank else npc["name"]
	var bank_cost: int = game.inv.bank_expand_cost()
	var labels: Array = ["Genişlet", "Düzenle", "Malzemeleri koy"] if is_bank else ["Çerçöpü sat", "", ""]
	for ai in 3:
		var ab2 := vend_actions[ai] as Button
		ab2.text = labels[ai]
		ab2.visible = labels[ai] != ""
		ab2.tooltip_text = ""
	if is_bank:
		(vend_actions[0] as Button).text = "Genişlet" if bank_cost < 0 else "Genişlet (%s)" % Items.money_plain(bank_cost)
		(vend_actions[0] as Button).disabled = bank_cost < 0
		(vend_actions[0] as Button).tooltip_text = "+%d yuva" % Inv.BANK_STEP
	if is_bank:
		var src: Array = []
		if game.vendor_tab == 0:
			src = game.inv.bank
		else:
			for bi in game.inv.bag.size():
				if game.inv.bag[bi] != null:
					src.append({"id": game.inv.bag[bi]["id"], "n": game.inv.bag[bi]["n"], "bi": bi})
		for i in src.size():
			var itb := Items.get_item(src[i]["id"])
			var rb := _row(src[i].get("bi", i), itb, itb["name"], -1, src[i]["n"], false, Items.RARITY_COL[itb["rar"]])
			rb.clicked.connect(func(idx, b): game.ui_vendor_click(idx, b))
			rb.hovered.connect(func(idx, on): _row_hover(itb, on))
			vend_list.add_child(rb)
		if src.is_empty():
			vend_list.add_child(_label("Burada eşya yok.", 13, Color("9aa7b4")))
		return
	if game.vendor_tab == 0:
		var list: Array = game.VENDORS[npc["id"]]
		for i in list.size():
			var it := Items.get_item(list[i])
			var cost := Items.buy_price(it)
			var tc: Color = Items.RARITY_COL[it["rar"]]
			if Items.is_equip(it) and lvl < it["req"]:
				tc = Color("ff4040")
			var r := _row(i, it, it["name"], cost, 1, game.inv.money < cost, tc)
			r.custom_minimum_size = Vector2(300, 40)
			r.clicked.connect(func(idx, b): game.ui_vendor_click(idx, b))
			r.hovered.connect(func(idx, on): _row_hover(it, on))
			vend_list.add_child(r)
	else:
		var bb: Array = game.inv.buyback
		for i in bb.size():
			var it2 := Items.get_item(bb[i]["id"])
			var r2 := _row(i, it2, it2["name"], bb[i]["price"], bb[i]["n"], game.inv.money < bb[i]["price"], Items.RARITY_COL[it2["rar"]])
			r2.clicked.connect(func(idx, b): game.ui_vendor_click(idx, b))
			r2.hovered.connect(func(idx, on): _row_hover(it2, on))
			vend_list.add_child(r2)
		if bb.is_empty():
			vend_list.add_child(_label("Sattığın eşyalar burada görünür.", 13, Color("9aa7b4")))

func refresh_loot() -> void:
	if not loot_win.visible:
		return
	for c in loot_list.get_children():
		loot_list.remove_child(c)
		c.queue_free()
	var m = game.loot_mob
	if m == null:
		return
	loot_title.text = m.nm
	var rows := 0
	if m.loot_money > 0:
		var r := _row(-1, {}, "", m.loot_money, 1, false, Color.WHITE)
		r.coin = true
		r.price = m.loot_money
		r.title = "Para"
		r.clicked.connect(func(idx, b): game.ui_loot_click(idx))
		loot_list.add_child(r)
		rows += 1
	for i in m.loot.size():
		var it := Items.get_item(m.loot[i]["id"])
		var r2 := _row(i, it, it["name"], -1, m.loot[i]["n"], false, Items.RARITY_COL[it["rar"]])
		r2.clicked.connect(func(idx, b): game.ui_loot_click(idx))
		r2.hovered.connect(func(idx, on): _row_hover(it, on))
		loot_list.add_child(r2)
		rows += 1
	loot_all_btn.position = Vector2(10, 38 + rows * 43)
	loot_all_btn.visible = rows > 0
	loot_win.size = Vector2(324, 44 + rows * 43 + (32 if rows > 0 else 0))

func _row_hover(it: Dictionary, on: bool) -> void:
	if on:
		var cmp := {}
		if Items.is_equip(it):
			var ts: String = game.inv.target_slot(it)
			var eqid: String = game.inv.eq[ts]
			if eqid != "":
				cmp = Items.get_item(eqid)
		show_tip(it, get_viewport().get_mouse_position(), cmp)
	else:
		hide_tip()
