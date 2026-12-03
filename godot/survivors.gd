extends Node3D
## Mermi Cehennemi: bağımsız "bullet heaven" modu (Vampire Survivors esintili).
## Ana kampanyadan tamamen ayrı; kendi kamerası, girişi, arenası ve
## ilerlemesi var. main.gd yalnızca başlatıp/bitiriyor, geri kalan her şey
## burada. Harita/arena tasarımı sonradan değişecek; şimdilik basit,
## sınırlı bir dairesel arena kullanılıyor.

const Dwarf = preload("res://dwarf.gd")
const TouchJoystick = preload("res://touch_joystick.gd")

var on_exit: Callable = Callable()
var shared_world_env: WorldEnvironment = null  ## main.gd'nin WorldEnvironment'ı; varsa onu yeniden kullanırız.

const ARENA_R := 46.0
# Web (GLES Compatibility) render yolu, bir sahnedeki toplam MeshInstance3D/çizim
# sayısı belli bir eşiği aştığında render pipeline'ını tamamen bozuyor (bkz.
# "oyun grafikleri gözükmüyor" hatası, commit 90ae03e). Düşmanlar süresiz
# artabildiğinden (öldürme oranı düşerse), uzun koşularda (seviye ~10+) bu
# eşiği yeniden aşıp grafiklerin kaybolmasına yol açıyordu. Eş zamanlı canlı
# düşman/altın/zümrüt sayısını sabit bir tavanla sınırlıyoruz.
const MAX_ENEMIES := 45
const MAX_PICKUPS := 160  # gems + coins toplamı

## Düşman türlerinin temel istatistikleri. "bat" (yarasa), erken/orta oyunda
## sürü baskısı için hızlı ama çok zayıf bir düşman; wolf/boar/bear eskisi
## gibi zamanla güçlenen "ana" düşmanlar. Artık tek bir "tier" yerine, zamana
## göre ağırlıklandırılmış bir karışım halinde (_enemy_tier()) birlikte
## doğuyorlar — hem daha çeşitli hem de zorluk eğrisi daha pürüzsüz.
const ENEMY_STATS := {
	"bat": {"hp": 4.0, "dmg": 1.6, "spd": 4.7},
	"wolf": {"hp": 10.0, "dmg": 4.0, "spd": 3.6},
	"boar": {"hp": 16.0, "dmg": 6.0, "spd": 3.0},
	"bear": {"hp": 34.0, "dmg": 10.0, "spd": 2.6},
}

const CHAR_DEFS := {
	"savasci": {"name": "Savaşçı Grum", "desc": "Can: Yüksek · Başlangıç: Dönen Balta", "hp": 140.0, "spd": 5.6, "dmg": 1.0, "weapon": "axe", "skin": {"metal": Color("8a6a3a"), "cloth": Color("7a2020")}},
	"izci": {"name": "İzci Fenna", "desc": "Hız: Yüksek · Başlangıç: Rün Cıvatası", "hp": 100.0, "spd": 6.8, "dmg": 1.0, "weapon": "bolt", "skin": {"metal": Color("3a6a4a"), "cloth": Color("2a5a3a")}},
	"buyucu": {"name": "Büyücü Odrin", "desc": "Büyü Gücü: Yüksek · Başlangıç: Toprak Patlaması", "hp": 90.0, "spd": 5.2, "dmg": 1.3, "weapon": "nova", "skin": {"metal": Color("4a3a7a"), "cloth": Color("3a2a6a")}},
	"avci": {"name": "Okçu Lira", "desc": "Menzil: Yüksek · Başlangıç: Ok Yağmuru", "hp": 95.0, "spd": 6.2, "dmg": 1.05, "weapon": "rain", "skin": {"metal": Color("6a5a2a"), "cloth": Color("3a4a2a")}},
	"sovalye": {"name": "Şövalye Borin", "desc": "Yakın Dövüş: Yüksek · Başlangıç: Fırtına Kırbacı", "hp": 160.0, "spd": 5.0, "dmg": 1.1, "weapon": "whip", "skin": {"metal": Color("9a9aaa"), "cloth": Color("2a3a6a")}},
	"golge": {"name": "Gölge Kira", "desc": "Dayanıklılık: Orta · Başlangıç: Kara Nefes (aura)", "hp": 110.0, "spd": 6.0, "dmg": 1.0, "weapon": "aura", "skin": {"metal": Color("3a3a4a"), "cloth": Color("1a1a2a")}},
}

const WEAPON_DEFS := {
	"axe": {"name": "Dönen Balta", "desc": "Etrafında dönen baltalar, temas edeni keser."},
	"bolt": {"name": "Rün Cıvatası", "desc": "En yakın düşmana otomatik mermi fırlatır."},
	"nova": {"name": "Toprak Patlaması", "desc": "Periyodik olarak çevrene alan hasarı verir."},
	"rain": {"name": "Ok Yağmuru", "desc": "Yakındaki düşmanların üstüne oklar yağdırır."},
	"whip": {"name": "Fırtına Kırbacı", "desc": "Önüne doğru geniş bir yay şeklinde vurur."},
	"aura": {"name": "Kara Nefes", "desc": "Çevrende sürekli alan hasarı veren karanlık bir hale."},
}
const WEAPON_MAX := 8

const PASSIVE_DEFS := {
	"power": {"name": "Güç Taşı", "desc": "Hasar +%10"},
	"boots": {"name": "Hızlı Çizme", "desc": "Hız +%8"},
	"heart": {"name": "Dayanıklılık Kalbi", "desc": "Azami can +20"},
	"magnet": {"name": "Mıknatıs Taşı", "desc": "Toplama yarıçapı +%25"},
	"clock": {"name": "Zaman Kumu", "desc": "Tecrübe kazancı +%15"},
}
const PASSIVE_MAX := 5

## Bir silah WEAPON_MAX seviyesine ve eşleşen pasif de PASSIVE_MAX seviyesine
## ulaştığında, silah otomatik olarak çok daha güçlü "evrimleşmiş" bir forma
## dönüşür (Vampire Survivors'daki silah evrimi gibi). Evrimleşen silah aynı
## ateşleme fonksiyonunu kullanır ama _evo_bonus() ile belirgin biçimde
## güçlendirilir ve adı/rengi değişir.
const EVOLUTION_DEFS := {
	"axe": {"needs": "power", "name": "Kahraman Baltası", "desc": "Daha büyük, daha fazla ve sersemleten baltalar."},
	"bolt": {"needs": "magnet", "name": "Rün Yıldırımı", "desc": "Çarptığı düşmandan sıçrayan zincirleme yıldırım."},
	"nova": {"needs": "heart", "name": "Toprak Çöküşü", "desc": "Çok daha geniş alan, isabet edenleri sersemletir."},
	"rain": {"needs": "clock", "name": "Yıldız Yağmuru", "desc": "Çok daha fazla ok, çok daha geniş alan."},
	"whip": {"needs": "boots", "name": "Kasırga Kırbacı", "desc": "Artık her iki yöne de vurur, çok daha geniş yay."},
	"aura": {"needs": "magnet", "name": "Ölüm Fısıltısı", "desc": "Çok daha geniş ve çok daha güçlü karanlık hale."},
}

var state := "charselect"  # charselect, play, levelup, gameover, paused, shop, chest
var char_id := ""
var P := {}
var weapons := {}   # id -> level
var passives := {}  # id -> level
var w_t := {}       # id -> sonraki ateşleme zamanlayıcısı
var evolved := {}   # id -> true (silah evrimleşti mi)

var player: Node3D
var walk_ph := 0.0
var cam: Camera3D
var ground: MeshInstance3D

var enemies: Array = []
var gems: Array = []
var bolts: Array = []   # uçan mermiler: {node, x, z, vx, vz, dmg, pierce, life}
var fx_list: Array = [] # geçici görsel efektler: {node, life, max_life, kind}
var coins: Array = []   # altın parçaları: {node, x, z, val}
var chests: Array = []  # hazine sandıkları: {node, x, z}

var t := 0.0
var spawn_t := 0.0
var kills := 0
var lvl := 1
var xp := 0.0
var xp_next := 8.0
var gold_run := 0  ## bu koşuda toplanan altın (henüz kalıcı stoka eklenmedi)
var chest_t := 0.0
var fired_events: Dictionary = {}  ## t eşiklerinde bir kez tetiklenen olaylar

## ---------- Kalıcı meta ilerleme (koşular arası altın + mağaza) ----------
const META_PATH := "user://cehennem_meta.json"
const SHOP_DEFS := {
	"m_power": {"name": "Güç Eğitimi", "desc": "Hasar +%4 / seviye", "max": 8, "cost0": 40},
	"m_heart": {"name": "Demirkazan Zırhı", "desc": "Azami can +8 / seviye", "max": 8, "cost0": 40},
	"m_boots": {"name": "Dağ Çizmeleri", "desc": "Hız +%3 / seviye", "max": 8, "cost0": 35},
	"m_magnet": {"name": "Cüce Mıknatısı", "desc": "Toplama yarıçapı +%10 / seviye", "max": 6, "cost0": 30},
	"m_clock": {"name": "Eski Kum Saati", "desc": "Tecrübe kazancı +%6 / seviye", "max": 6, "cost0": 35},
	"m_luck": {"name": "Cüce Şansı", "desc": "Altın kazancı +%12 / seviye", "max": 8, "cost0": 30},
}
var meta_gold := 0
var meta_lv := {}  # SHOP_DEFS id -> seviye

## Vampire Survivors'daki gibi belirli dakikalarda özel olaylar: mini-boss
## dalgası + ekranda uyarı. Her değer bir kez tetiklenir (fired_events).
const MINIBOSS_TIMES := [75.0, 180.0, 300.0, 450.0, 630.0]

var ui: CanvasLayer
var hp_bar: ProgressBar
var hp_lbl: Label
var xp_bar: ProgressBar
var lvl_lbl: Label
var timer_lbl: Label
var kills_lbl: Label
var gold_lbl: Label
var event_lbl: Label
var levelup_box: Control
var gameover_box: Control
var charselect_box: Control
var shop_box: Control
var chest_box: Control
var gold_total_lbl: Label
var weapon_row: HFlowContainer
var move_stick
var mobile_controls := false

func _ready() -> void:
	_load_meta()
	_build_arena()
	_build_camera()
	_build_ui()

func _exit_tree() -> void:
	pass

## ---------- Kalıcı meta ilerleme (koşular arası) ----------

func _load_meta() -> void:
	meta_gold = 0
	meta_lv = {}
	if not FileAccess.file_exists(META_PATH):
		return
	var f := FileAccess.open(META_PATH, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		meta_gold = int(parsed.get("gold", 0))
		var lv = parsed.get("lv", {})
		if lv is Dictionary:
			meta_lv = lv

func _save_meta() -> void:
	var f := FileAccess.open(META_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"gold": meta_gold, "lv": meta_lv}))
	f.close()

func _meta_cost(id: String, lv: int) -> int:
	var base: int = int(SHOP_DEFS[id]["cost0"])
	return base + base * lv * lv / 2

func _meta_apply_to_P() -> void:
	var dm := float(P.get("dmg_mult", 1.0))
	var sm := float(P.get("spd_mult", 1.0))
	var pr := float(P.get("pickup_r", 3.2))
	var xm := float(P.get("xp_mult", 1.0))
	var hp_bonus := 0.0
	dm += 0.04 * int(meta_lv.get("m_power", 0))
	sm += 0.03 * int(meta_lv.get("m_boots", 0))
	hp_bonus += 8.0 * int(meta_lv.get("m_heart", 0))
	pr *= (1.0 + 0.10 * int(meta_lv.get("m_magnet", 0)))
	xm += 0.06 * int(meta_lv.get("m_clock", 0))
	P["dmg_mult"] = dm
	P["spd_mult"] = sm
	P["pickup_r"] = pr
	P["xp_mult"] = xm
	P["maxhp"] = float(P["maxhp"]) + hp_bonus
	P["hp"] = float(P["hp"]) + hp_bonus
	P["gold_mult"] = 1.0 + 0.12 * int(meta_lv.get("m_luck", 0))

## ---------- Kurulum ----------

func _build_arena() -> void:
	var gm := PlaneMesh.new()
	gm.size = Vector2(ARENA_R * 2.6, ARENA_R * 2.6)
	ground = MeshInstance3D.new()
	ground.mesh = gm
	ground.material_override = Dwarf.mat(Color.html("3a4a30"), 0.0, 0.95)
	add_child(ground)
	for i in 28:
		var a := float(i) / 28.0 * TAU
		var r := ARENA_R + 1.5
		var rock := Dwarf.box(self, Vector3(1.6 + randf() * 1.2, 1.2 + randf() * 1.6, 1.6), Dwarf.mat(Color.html("55504a"), 0.0, 0.95), Vector3(cos(a) * r, 0.5, sin(a) * r))
		rock.rotation.y = randf() * TAU
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.html("1a2420")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.html("3a4a40")
	env.ambient_light_energy = 0.9
	# İkinci bir WorldEnvironment eklemek yerine (aynı anda iki tane varsa hangisinin
	# geçerli olacağı belirsizleşiyor ve kampanyanın parlak gökyüzü/ton eşlemesi bu
	# arenayı eziyordu — ekranda yalnızca boş bir gökyüzü gradyanı görünüyordu),
	# main.gd'nin tek WorldEnvironment düğümünü burada yeniden kullanıyoruz.
	if shared_world_env != null:
		shared_world_env.environment = env
	else:
		var amb := WorldEnvironment.new()
		amb.environment = env
		add_child(amb)

func _build_camera() -> void:
	cam = Camera3D.new()
	cam.position = Vector3(0, 26, 15)
	cam.rotation_degrees = Vector3(-62, 0, 0)
	cam.fov = 50.0
	add_child(cam)
	cam.current = true

func _label(txt: String, size: int, col: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 3)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	return l

func _btn(txt: String, size: int = 20) -> Button:
	var b := Button.new()
	b.text = txt
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(minf(260.0, get_viewport().get_visible_rect().size.x - 36.0), 0)
	return b

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	var top := Control.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.position = Vector2(0, 10)
	top.size = Vector2(0, 60)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(top)
	mobile_controls = DisplayServer.is_touchscreen_available() or get_viewport().get_visible_rect().size.x < 900.0
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_TOP_LEFT)
	vb.position = Vector2(12 if mobile_controls else 60, 10)
	vb.size = Vector2(minf(420.0, get_viewport().get_visible_rect().size.x - 24.0) if mobile_controls else 420.0, 70)
	ui.add_child(vb)
	var hrow := HBoxContainer.new()
	hp_bar = ProgressBar.new()
	hp_bar.custom_minimum_size = Vector2(minf(300.0, get_viewport().get_visible_rect().size.x - 120.0) if mobile_controls else 300.0, 18)
	hp_bar.max_value = 100.0
	hp_bar.show_percentage = false
	hrow.add_child(hp_bar)
	hp_lbl = _label("", 14)
	hrow.add_child(hp_lbl)
	vb.add_child(hrow)
	xp_bar = ProgressBar.new()
	xp_bar.custom_minimum_size = Vector2(minf(300.0, get_viewport().get_visible_rect().size.x - 120.0) if mobile_controls else 300.0, 10)
	xp_bar.max_value = 100.0
	xp_bar.show_percentage = false
	vb.add_child(xp_bar)
	var hrow2 := HBoxContainer.new()
	lvl_lbl = _label("Sv.1", 16, Color("ffd23a"))
	hrow2.add_child(lvl_lbl)
	hrow2.add_theme_constant_override("separation", 16)
	kills_lbl = _label("0 öldürme", 16, Color("d9e2e8"))
	hrow2.add_child(kills_lbl)
	gold_lbl = _label("0 altın", 16, Color("ffd23a"))
	hrow2.add_child(gold_lbl)
	vb.add_child(hrow2)
	timer_lbl = _label("00:00", 30, Color.WHITE)
	timer_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	timer_lbl.position = Vector2(-40, 12)
	ui.add_child(timer_lbl)
	event_lbl = _label("", 22, Color("ff8a3a"))
	event_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	event_lbl.position = Vector2(-160, 46)
	event_lbl.visible = false
	event_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	event_lbl.custom_minimum_size = Vector2(320, 0)
	ui.add_child(event_lbl)
	weapon_row = HFlowContainer.new()
	weapon_row.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	weapon_row.position = Vector2(-220 if mobile_controls else -260, 82 if mobile_controls else 14)
	weapon_row.custom_minimum_size = Vector2(210 if mobile_controls else 250, 0)
	weapon_row.size = Vector2(210 if mobile_controls else 250, 0)
	weapon_row.alignment = FlowContainer.ALIGNMENT_END
	weapon_row.scale = Vector2.ONE * (0.72 if mobile_controls else 1.0)
	weapon_row.add_theme_constant_override("h_separation", 6)
	weapon_row.add_theme_constant_override("v_separation", 6)
	ui.add_child(weapon_row)
	if mobile_controls:
		move_stick = TouchJoystick.new()
		move_stick.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		move_stick.offset_left = 12
		move_stick.offset_top = -132
		move_stick.offset_right = 132
		move_stick.offset_bottom = -12
		ui.add_child(move_stick)
		var exit_btn := Button.new()
		exit_btn.text = "MENÜ"
		exit_btn.add_theme_font_size_override("font_size", 13)
		exit_btn.custom_minimum_size = Vector2(76, 48)
		exit_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		exit_btn.offset_left = -88
		exit_btn.offset_top = 12
		exit_btn.offset_right = -12
		exit_btn.offset_bottom = 60
		exit_btn.pressed.connect(_exit_run)
		ui.add_child(exit_btn)
	_build_charselect()
	_build_levelup()
	_build_gameover()
	_build_shop()
	_build_chest_popup()

func _panel_bg(c: Control) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.93)
	sb.border_color = Color("c9a24a")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(18)
	if c is PanelContainer:
		c.add_theme_stylebox_override("panel", sb)

## ---------- Karakter seçimi ----------

func _build_charselect() -> void:
	charselect_box = Control.new()
	charselect_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(charselect_box)
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.03, 0.04, 0.78)
	charselect_box.add_child(shade)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	charselect_box.add_child(scroll)
	var center := CenterContainer.new()
	center.custom_minimum_size = Vector2(get_viewport().get_visible_rect().size.x, 0)
	scroll.add_child(center)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 14)
	center.add_child(vb)
	var t1 := _label("MERMİ CEHENNEMİ", 44, Color("ff6a4a"))
	t1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t1)
	var t2 := _label("Bir kahraman seç — sonsuz dalgalara karşı hayatta kal.", 18, Color("d5e1ea"))
	t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t2)
	gold_total_lbl = _label("Altın: %d" % meta_gold, 18, Color("ffd23a"))
	gold_total_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(gold_total_lbl)
	var shop_btn := _btn("MAĞAZA", 16)
	shop_btn.pressed.connect(func(): _open_shop())
	vb.add_child(shop_btn)
	var narrow: bool = get_viewport().get_visible_rect().size.x < 700.0
	var grid := GridContainer.new()
	grid.columns = 1 if narrow else (2 if get_viewport().get_visible_rect().size.x < 1000.0 else 3)
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	vb.add_child(grid)
	for id in CHAR_DEFS:
		var cd: Dictionary = CHAR_DEFS[id]
		var card := PanelContainer.new()
		_panel_bg(card)
		var cv := VBoxContainer.new()
		cv.custom_minimum_size = Vector2(minf(220.0, get_viewport().get_visible_rect().size.x - 40.0), 0)
		card.add_child(cv)
		var nm := _label(String(cd["name"]), 18, Color("ffd23a"))
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(nm)
		var ds := _label(String(cd["desc"]), 13, Color("c7d0d8"))
		ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ds.autowrap_mode = TextServer.AUTOWRAP_WORD
		cv.add_child(ds)
		var pb := _btn("SEÇ", 16)
		pb.pressed.connect(func(): _choose_char(id))
		cv.add_child(pb)
		grid.add_child(card)
	var back := _btn("Ana Menüye Dön", 14)
	back.pressed.connect(func(): _exit_run())
	vb.add_child(back)

func _choose_char(id: String) -> void:
	char_id = id
	var cd: Dictionary = CHAR_DEFS[id]
	P = {"x": 0.0, "z": 0.0, "yaw": 0.0, "hp": float(cd["hp"]), "maxhp": float(cd["hp"]), "spd": float(cd["spd"]), "dmg": float(cd["dmg"]),
		"dmg_mult": 1.0, "spd_mult": 1.0, "pickup_r": 3.2, "xp_mult": 1.0, "armor": 0.0, "gold_mult": 1.0}
	weapons = {String(cd["weapon"]): 1}
	passives = {}
	w_t = {}
	evolved = {}
	gold_run = 0
	chest_t = 90.0
	fired_events = {}
	_meta_apply_to_P()
	P["hp"] = P["maxhp"]
	player = Dwarf.make_dwarf(cd.get("skin", {}))
	add_child(player)
	charselect_box.visible = false
	state = "play"
	if is_instance_valid(move_stick):
		move_stick.visible = true
	_update_weapon_icons()
	_update_top_ui()

## ---------- Mağaza (kalıcı yükseltmeler, altınla) ----------

func _build_shop() -> void:
	shop_box = Control.new()
	shop_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	shop_box.visible = false
	ui.add_child(shop_box)

func _open_shop() -> void:
	charselect_box.visible = false
	_rebuild_shop()
	shop_box.visible = true

func _rebuild_shop() -> void:
	for c in shop_box.get_children():
		c.queue_free()
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.03, 0.04, 0.85)
	shop_box.add_child(shade)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	shop_box.add_child(scroll)
	var center := CenterContainer.new()
	center.custom_minimum_size = Vector2(get_viewport().get_visible_rect().size.x, 0)
	scroll.add_child(center)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	center.add_child(vb)
	vb.add_child(_label("MAĞAZA", 34, Color("ffd23a")))
	vb.add_child(_label("Altın: %d" % meta_gold, 18, Color("d5e1ea")))
	var narrow: bool = get_viewport().get_visible_rect().size.x < 700.0
	var grid := GridContainer.new()
	grid.columns = 1 if narrow else 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	vb.add_child(grid)
	for id in SHOP_DEFS:
		var sd: Dictionary = SHOP_DEFS[id]
		var lv: int = int(meta_lv.get(id, 0))
		var mx: int = int(sd["max"])
		var card := PanelContainer.new()
		_panel_bg(card)
		var cv := VBoxContainer.new()
		cv.custom_minimum_size = Vector2(minf(260.0, get_viewport().get_visible_rect().size.x - 40.0), 0)
		card.add_child(cv)
		cv.add_child(_label("%s  (Sv.%d/%d)" % [String(sd["name"]), lv, mx], 16, Color("ffd23a")))
		cv.add_child(_label(String(sd["desc"]), 13, Color("c7d0d8")))
		if lv >= mx:
			cv.add_child(_label("AZAMİ SEVİYE", 13, Color("93d4a0")))
		else:
			var cost := _meta_cost(id, lv)
			var pb := _btn("%d altın — Yükselt" % cost, 14)
			pb.disabled = meta_gold < cost
			pb.pressed.connect(func(): _buy_meta(id))
			cv.add_child(pb)
		grid.add_child(card)
	var back := _btn("Geri", 16)
	back.pressed.connect(func():
		shop_box.visible = false
		charselect_box.visible = true
		gold_total_lbl.text = "Altın: %d" % meta_gold)
	vb.add_child(back)

func _buy_meta(id: String) -> void:
	var lv: int = int(meta_lv.get(id, 0))
	var mx: int = int(SHOP_DEFS[id]["max"])
	if lv >= mx:
		return
	var cost := _meta_cost(id, lv)
	if meta_gold < cost:
		return
	meta_gold -= cost
	meta_lv[id] = lv + 1
	_save_meta()
	_rebuild_shop()

## ---------- Hazine sandığı ----------

func _build_chest_popup() -> void:
	chest_box = Control.new()
	chest_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	chest_box.visible = false
	ui.add_child(chest_box)

func _spawn_chest(x: float, z: float) -> void:
	var g := Node3D.new()
	add_child(g)
	g.position = Vector3(x, 0.0, z)
	var body := Dwarf.box(g, Vector3(0.9, 0.6, 0.6), Dwarf.mat(Color.html("8a5a2a"), 0.1, 0.6), Vector3(0, 0.3, 0))
	var lid := Dwarf.box(g, Vector3(0.95, 0.2, 0.65), Dwarf.mat(Color.html("c9a24a"), 0.3, 0.4), Vector3(0, 0.62, 0))
	chests.append({"node": g, "x": x, "z": z})

func _update_chests(dt: float) -> void:
	if state != "play":
		return
	var i := chests.size() - 1
	while i >= 0:
		var c: Dictionary = chests[i]
		if not is_instance_valid(c["node"]):
			chests.remove_at(i)
			i -= 1
			continue
		var d: float = Vector2(c["x"] - float(P["x"]), c["z"] - float(P["z"])).length()
		if d < 1.3:
			c["node"].queue_free()
			chests.remove_at(i)
			_open_chest()
			return
		i -= 1

func _open_chest() -> void:
	state = "chest"
	if is_instance_valid(move_stick):
		move_stick.visible = false
	var chest_gold: int = int((18.0 + randf() * 14.0) * float(P.get("gold_mult", 1.0)))
	gold_run += chest_gold
	for c in chest_box.get_children():
		c.queue_free()
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.03, 0.04, 0.8)
	chest_box.add_child(shade)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_CENTER)
	vb.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vb.grow_vertical = Control.GROW_DIRECTION_BOTH
	vb.add_theme_constant_override("separation", 14)
	chest_box.add_child(vb)
	vb.add_child(_label("HAZİNE SANDIĞI!", 30, Color("ffd23a")))
	vb.add_child(_label("+%d altın" % chest_gold, 18, Color("ffd23a")))
	var hb: BoxContainer = VBoxContainer.new() if get_viewport().get_visible_rect().size.x < 700.0 else HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10 if get_viewport().get_visible_rect().size.x < 700.0 else 18)
	vb.add_child(hb)
	var opts := _roll_levelup_options()
	for opt in opts:
		var card := PanelContainer.new()
		_panel_bg(card)
		var cv := VBoxContainer.new()
		cv.custom_minimum_size = Vector2(minf(220.0, get_viewport().get_visible_rect().size.x - 40.0), 0)
		card.add_child(cv)
		cv.add_child(_label(String(opt["name"]), 16, Color("ffd23a")))
		cv.add_child(_label(String(opt["sub"]), 12, Color("93d4a0")))
		var ds := _label(String(opt["desc"]), 12, Color("c7d0d8"))
		ds.autowrap_mode = TextServer.AUTOWRAP_WORD
		cv.add_child(ds)
		var pb := _btn("SEÇ", 14)
		pb.pressed.connect(func(): _pick_chest_reward(opt))
		cv.add_child(pb)
		hb.add_child(card)
	if opts.is_empty():
		var only_gold := _btn("Devam Et", 16)
		only_gold.pressed.connect(func(): _close_chest_popup())
		vb.add_child(only_gold)
	chest_box.visible = true

func _pick_chest_reward(opt: Dictionary) -> void:
	if opt["kind"] == "w":
		weapons[opt["id"]] = int(weapons.get(opt["id"], 0)) + 1
		_check_evolution(String(opt["id"]))
	else:
		passives[opt["id"]] = int(passives.get(opt["id"], 0)) + 1
		_apply_passives()
		_check_evolution_all()
	_update_weapon_icons()
	_close_chest_popup()

func _close_chest_popup() -> void:
	chest_box.visible = false
	state = "play"
	if is_instance_valid(move_stick):
		move_stick.visible = true

## ---------- Silah evrimi ----------

func _check_evolution_all() -> void:
	for wid in weapons:
		_check_evolution(wid)

func _check_evolution(wid: String) -> void:
	if evolved.get(wid, false):
		return
	if not EVOLUTION_DEFS.has(wid):
		return
	if int(weapons.get(wid, 0)) < WEAPON_MAX:
		return
	var needs := String(EVOLUTION_DEFS[wid]["needs"])
	if int(passives.get(needs, 0)) < PASSIVE_MAX:
		return
	evolved[wid] = true
	_show_event_banner("%s EVRİMLEŞTİ!" % String(EVOLUTION_DEFS[wid]["name"]))

func _evo_bonus(wid: String) -> float:
	return 1.8 if evolved.get(wid, false) else 1.0

## ---------- Seviye atlama ----------

func _build_levelup() -> void:
	levelup_box = Control.new()
	levelup_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	levelup_box.visible = false
	ui.add_child(levelup_box)

func _rebuild_levelup_cards() -> void:
	for c in levelup_box.get_children():
		c.queue_free()
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.03, 0.04, 0.78)
	levelup_box.add_child(shade)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_CENTER)
	vb.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vb.grow_vertical = Control.GROW_DIRECTION_BOTH
	vb.add_theme_constant_override("separation", 14)
	levelup_box.add_child(vb)
	vb.add_child(_label("SEVİYE ATLADIN!", 30, Color("ffd23a")))
	var hb: BoxContainer = VBoxContainer.new() if get_viewport().get_visible_rect().size.x < 700.0 else HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10 if get_viewport().get_visible_rect().size.x < 700.0 else 18)
	vb.add_child(hb)
	for opt in _roll_levelup_options():
		var card := PanelContainer.new()
		_panel_bg(card)
		var cv := VBoxContainer.new()
		cv.custom_minimum_size = Vector2(minf(230.0, get_viewport().get_visible_rect().size.x - 40.0), 0)
		card.add_child(cv)
		cv.add_child(_label(String(opt["name"]), 17, Color("ffd23a")))
		cv.add_child(_label(String(opt["sub"]), 13, Color("93d4a0")))
		var ds := _label(String(opt["desc"]), 13, Color("c7d0d8"))
		ds.autowrap_mode = TextServer.AUTOWRAP_WORD
		cv.add_child(ds)
		var pb := _btn("SEÇ", 15)
		pb.pressed.connect(func(): _pick_levelup(opt))
		cv.add_child(pb)
		hb.add_child(card)

func _roll_levelup_options() -> Array:
	var pool: Array = []
	for wid in WEAPON_DEFS:
		var wl: int = int(weapons.get(wid, 0))
		if wl == 0:
			pool.append({"kind": "w", "id": wid, "name": String(WEAPON_DEFS[wid]["name"]), "sub": "Yeni Silah", "desc": String(WEAPON_DEFS[wid]["desc"])})
		elif wl < WEAPON_MAX:
			pool.append({"kind": "w", "id": wid, "name": String(WEAPON_DEFS[wid]["name"]), "sub": "Seviye %d -> %d" % [wl, wl + 1], "desc": String(WEAPON_DEFS[wid]["desc"])})
	for pid in PASSIVE_DEFS:
		var pl: int = int(passives.get(pid, 0))
		if pl == 0:
			pool.append({"kind": "p", "id": pid, "name": String(PASSIVE_DEFS[pid]["name"]), "sub": "Yeni Eşya", "desc": String(PASSIVE_DEFS[pid]["desc"])})
		elif pl < PASSIVE_MAX:
			pool.append({"kind": "p", "id": pid, "name": String(PASSIVE_DEFS[pid]["name"]), "sub": "Seviye %d -> %d" % [pl, pl + 1], "desc": String(PASSIVE_DEFS[pid]["desc"])})
	pool.shuffle()
	return pool.slice(0, mini(3, pool.size()))

func _pick_levelup(opt: Dictionary) -> void:
	if opt["kind"] == "w":
		weapons[opt["id"]] = int(weapons.get(opt["id"], 0)) + 1
		_check_evolution(String(opt["id"]))
	else:
		passives[opt["id"]] = int(passives.get(opt["id"], 0)) + 1
		_apply_passives()
		_check_evolution_all()
	levelup_box.visible = false
	state = "play"
	if is_instance_valid(move_stick):
		move_stick.visible = true
	_update_weapon_icons()

func _apply_passives() -> void:
	var dm := 1.0
	var sm := 1.0
	var pr := 3.2
	var xm := 1.0
	var hp_bonus := 0.0
	for pid in passives:
		var lv: int = int(passives[pid])
		match pid:
			"power": dm += 0.10 * lv
			"boots": sm += 0.08 * lv
			"heart": hp_bonus += 20.0 * lv
			"magnet": pr *= (1.0 + 0.25 * lv)
			"clock": xm += 0.15 * lv
	var old_bonus: float = float(P.get("_hpbonus", 0.0))
	P["dmg_mult"] = dm
	P["spd_mult"] = sm
	P["pickup_r"] = pr
	P["xp_mult"] = xm
	P["_hpbonus"] = hp_bonus
	P["maxhp"] = float(CHAR_DEFS[char_id]["hp"]) + hp_bonus
	P["hp"] = minf(P["maxhp"], P["hp"] + (hp_bonus - old_bonus))

## ---------- Oyun sonu ----------

func _build_gameover() -> void:
	gameover_box = Control.new()
	gameover_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	gameover_box.visible = false
	ui.add_child(gameover_box)

func _show_gameover() -> void:
	# Koşu bittiğinde toplanan altın kalıcı stoka eklenir (TEKRAR DENE bile
	# seçilse altın kaybolmaz — VS'deki gibi).
	var earned_gold := gold_run
	if gold_run > 0:
		meta_gold += gold_run
		gold_run = 0
		_save_meta()
	for c in gameover_box.get_children():
		c.queue_free()
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.02, 0.03, 0.85)
	gameover_box.add_child(shade)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_CENTER)
	vb.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vb.grow_vertical = Control.GROW_DIRECTION_BOTH
	vb.add_theme_constant_override("separation", 12)
	gameover_box.add_child(vb)
	vb.add_child(_label("DÜŞTÜN", 40, Color("ff5a4a")))
	var mm := int(t) / 60
	var ss := int(t) % 60
	vb.add_child(_label("Süre: %02d:%02d" % [mm, ss], 20, Color.WHITE))
	vb.add_child(_label("Seviye: %d" % lvl, 20, Color.WHITE))
	vb.add_child(_label("Öldürme: %d" % kills, 20, Color.WHITE))
	vb.add_child(_label("Kazanılan Altın: %d  (Toplam: %d)" % [earned_gold, meta_gold], 18, Color("ffd23a")))
	var again := _btn("TEKRAR DENE", 18)
	again.pressed.connect(func(): _restart_run())
	vb.add_child(again)
	var back := _btn("ANA MENÜYE DÖN", 18)
	back.pressed.connect(func(): _exit_run())
	vb.add_child(back)
	gameover_box.visible = true
	state = "gameover"
	if is_instance_valid(move_stick):
		move_stick.visible = false

func _restart_run() -> void:
	if _aura_fx != null and is_instance_valid(_aura_fx):
		_aura_fx.queue_free()
	_aura_fx = null
	_aura_r = -1.0
	for nd in _axe_nodes:
		if is_instance_valid(nd):
			nd.queue_free()
	_axe_nodes.clear()
	for e in enemies:
		if is_instance_valid(e["node"]):
			e["node"].queue_free()
	enemies.clear()
	for g in gems:
		if is_instance_valid(g["node"]):
			g["node"].queue_free()
	gems.clear()
	for b in bolts:
		if is_instance_valid(b["node"]):
			b["node"].queue_free()
	bolts.clear()
	for f in fx_list:
		if is_instance_valid(f["node"]):
			f["node"].queue_free()
	fx_list.clear()
	for c in coins:
		if is_instance_valid(c["node"]):
			c["node"].queue_free()
	coins.clear()
	for c in chests:
		if is_instance_valid(c["node"]):
			c["node"].queue_free()
	chests.clear()
	if player != null and is_instance_valid(player):
		player.queue_free()
	t = 0.0
	spawn_t = 0.0
	kills = 0
	lvl = 1
	xp = 0.0
	xp_next = 8.0
	gameover_box.visible = false
	_choose_char(char_id)

func _exit_run() -> void:
	# Koşuda toplanan altın kalıcı stoka eklensin (oyun bitmeden menüye
	# dönülse bile) — VS'deki gibi, toplanan altın asla kaybolmaz.
	if gold_run > 0:
		meta_gold += gold_run
		gold_run = 0
		_save_meta()
	if on_exit.is_valid():
		on_exit.call()

## ---------- Ana döngü ----------

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if state == "play":
		_tick_play(dt)
	_update_cam()

func _update_cam() -> void:
	if player == null:
		return
	var target := Vector3(P["x"], 26, P["z"] + 15.0)
	cam.position = cam.position.lerp(target, 0.12)

func _tick_play(dt: float) -> void:
	t += dt
	_move_player(dt)
	_fire_weapons(dt)
	_update_bolts(dt)
	_update_enemies(dt)
	_update_gems(dt)
	_update_coins(dt)
	_update_chests(dt)
	_update_fx(dt)
	_spawn_wave(dt)
	_tick_chest_timer(dt)
	_tick_events()
	_update_event_banner(dt)
	_update_top_ui()
	if state != "play":
		return
	if int(t) != int(t - dt):
		timer_lbl.text = "%02d:%02d" % [int(t) / 60, int(t) % 60]

func _tick_chest_timer(dt: float) -> void:
	chest_t -= dt
	if chest_t <= 0.0:
		chest_t = 75.0 + randf() * 30.0
		var a := randf() * TAU
		var r := 6.0 + randf() * 8.0
		var cx: float = float(P["x"]) + cos(a) * r
		var cz: float = float(P["z"]) + sin(a) * r
		var d := Vector2(cx, cz).length()
		if d > ARENA_R - 2.0:
			var nrm := Vector2(cx, cz).normalized()
			cx = nrm.x * (ARENA_R - 2.0)
			cz = nrm.y * (ARENA_R - 2.0)
		_spawn_chest(cx, cz)

## Vampire Survivors'daki "curse"/mini-boss anları gibi: belirli dakikalarda
## ekranda uyarı belirir ve güçlü bir düşman dalgası doğar.
func _tick_events() -> void:
	for mt in MINIBOSS_TIMES:
		if t >= mt and not fired_events.has(mt):
			fired_events[mt] = true
			_trigger_miniboss_wave()

func _trigger_miniboss_wave() -> void:
	var names := ["İhtiyar Kurt Reisi", "Zırhlı Domuz Şefi", "Kabus Ayısı"]
	_show_event_banner("%s beliriyor!" % names[randi() % names.size()])
	var kind := _boss_tier()
	for i in 6:
		_spawn_enemy()
	_spawn_boss(kind)

## Mini-boss her zaman "ana" türlerden biri (wolf/boar/bear) olur; yarasa
## çok zayıf bir sürü düşmanı olduğu için boss olarak uygun değil.
func _boss_tier() -> String:
	if t > 240.0:
		return "bear"
	if t > 100.0:
		return "boar"
	return "wolf"

func _spawn_boss(kind: String) -> void:
	var a := randf() * TAU
	var r := ARENA_R * 1.05
	var x: float = float(P["x"]) + cos(a) * r
	var z: float = float(P["z"]) + sin(a) * r
	var node: Node3D
	match kind:
		"boar": node = Dwarf.make_boar()
		"bear": node = Dwarf.make_bear()
		_: node = Dwarf.make_wolf()
	node.scale = Vector3.ONE * 1.6
	add_child(node)
	var hp_scale: float = 1.0 + t * 0.03
	var st: Dictionary = ENEMY_STATS[kind]
	enemies.append({"node": node, "x": x, "z": z, "hp": float(st["hp"]) * hp_scale * 7.0, "maxhp": float(st["hp"]) * hp_scale * 7.0,
		"dmg": float(st["dmg"]) * 1.6, "spd": float(st["spd"]) * 0.85, "hit_cd": 0.0, "walk_ph": randf() * TAU, "legs": node.get_meta("legs", []),
		"boss": true, "gold": 40 + int(t / 10.0)})

var _event_ft := 0.0
func _show_event_banner(txt: String) -> void:
	event_lbl.text = txt
	event_lbl.visible = true
	_event_ft = 4.0

func _update_event_banner(dt: float) -> void:
	if _event_ft > 0.0:
		_event_ft -= dt
		if _event_ft <= 0.0:
			event_lbl.visible = false

func _move_player(dt: float) -> void:
	var ix := 0.0
	var iz := 0.0
	if is_instance_valid(move_stick) and move_stick.visible:
		ix += move_stick.vector.x
		iz += move_stick.vector.y
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		ix -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		ix += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		iz -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		iz += 1.0
	var v := Vector2(ix, iz)
	var moving := v.length() > 0.01
	if moving:
		v = v.normalized()
		var sp: float = float(P["spd"]) * float(P["spd_mult"])
		P["x"] += v.x * sp * dt
		P["z"] += v.y * sp * dt
		var d := Vector2(P["x"], P["z"]).length()
		if d > ARENA_R:
			var nrm := Vector2(P["x"], P["z"]).normalized()
			P["x"] = nrm.x * ARENA_R
			P["z"] = nrm.y * ARENA_R
		P["yaw"] = atan2(v.x, v.y)  ## Node3D.rotation.y=θ için local +Z world'de (sin θ, cos θ)'ya denk gelir; +PI eklemek modeli ters (geriye bakar) yapıyordu
		walk_ph += dt * sp * 0.9
	player.position = Vector3(P["x"], 0.0, P["z"])
	player.rotation.y = P["yaw"]
	var rig: Dictionary = player.get_meta("rig", {})
	if rig.has("legL") and rig.has("legR"):
		var sw := sin(walk_ph) * (0.7 if moving else 0.0)
		rig["legL"].rotation.x = sw
		rig["legR"].rotation.x = -sw

## ---------- Düşman dalgaları ----------

## Vampire Survivors'daki gibi düşman türleri zamanla sertçe değişmek yerine
## birlikte, ağırlıklandırılmış şekilde karışık doğuyor: yarasalar erken
# oyunda baskın sürü düşmanı, kurtlar her zaman mevcut, domuzlar ~80sn'den
## sonra, ayılar ~200sn'den sonra karışıma katılıp giderek ağırlık kazanıyor.
## Böylece hem tür çeşitliliği artıyor hem de zorluk eğrisi keskin
## sıçramalar yerine pürüzsüzce yükseliyor.
func _enemy_tier() -> String:
	var w := {
		"bat": clampf(38.0 - t * 0.25, 4.0, 38.0),
		"wolf": 35.0,
		"boar": clampf((t - 80.0) * 0.6, 0.0, 40.0),
		"bear": clampf((t - 200.0) * 0.5, 0.0, 35.0),
	}
	var total := 0.0
	for k in w:
		total += w[k]
	var r := randf() * total
	for k in w:
		r -= w[k]
		if r <= 0.0:
			return k
	return "wolf"

func _spawn_wave(dt: float) -> void:
	spawn_t -= dt
	if spawn_t > 0.0:
		return
	var rate: float = maxf(0.18, 0.95 - t * 0.012)
	spawn_t = rate
	var n: int = mini(8, 1 + int(t / 45.0))
	for i in n:
		if enemies.size() >= MAX_ENEMIES:
			break
		_spawn_enemy()

func _spawn_enemy() -> void:
	if enemies.size() >= MAX_ENEMIES:
		return
	var a := randf() * TAU
	var r := ARENA_R * 1.05
	var x: float = float(P["x"]) + cos(a) * r
	var z: float = float(P["z"]) + sin(a) * r
	var kind := _enemy_tier()
	var node: Node3D
	match kind:
		"boar": node = Dwarf.make_boar()
		"bear": node = Dwarf.make_bear()
		"bat": node = Dwarf.make_bat()
		_: node = Dwarf.make_wolf()
	add_child(node)
	var hp_scale: float = 1.0 + t * 0.03
	var st: Dictionary = ENEMY_STATS[kind]
	enemies.append({"node": node, "x": x, "z": z, "hp": float(st["hp"]) * hp_scale, "maxhp": float(st["hp"]) * hp_scale,
		"dmg": float(st["dmg"]), "spd": float(st["spd"]), "hit_cd": 0.0, "walk_ph": randf() * TAU, "legs": node.get_meta("legs", [])})

func _update_enemies(dt: float) -> void:
	var i := enemies.size() - 1
	while i >= 0:
		var e: Dictionary = enemies[i]
		if not is_instance_valid(e["node"]):
			enemies.remove_at(i)
			i -= 1
			continue
		if e.get("dead", false):
			var gx: float = e["x"]
			var gz: float = e["z"]
			e["node"].queue_free()
			_spawn_gem(gx, gz, 2.0 + randf() * 2.0)
			if e.get("boss", false):
				_spawn_coin(gx, gz, int(e.get("gold", 30)))
			elif randf() < 0.28:
				_spawn_coin(gx + randf_range(-0.4, 0.4), gz + randf_range(-0.4, 0.4), 1 + randi() % 3)
			kills += 1
			enemies.remove_at(i)
			i -= 1
			continue
		var dx: float = P["x"] - e["x"]
		var dz: float = P["z"] - e["z"]
		var d: float = Vector2(dx, dz).length()
		if d > 0.01:
			var sp: float = e["spd"]
			e["x"] += dx / d * sp * dt
			e["z"] += dz / d * sp * dt
		e["node"].position = Vector3(e["x"], 0.0, e["z"])
		e["node"].rotation.y = atan2(dx, dz)  ## oyuncuyla aynı düzeltme: +PI düşmanları da ters yürütüyordu
		var legs: Array = e["legs"]
		if legs.size() >= 2:
			e["walk_ph"] += dt * e["spd"] * 1.1
			var sw := sin(e["walk_ph"]) * 0.7
			legs[0].rotation.x = sw
			legs[1].rotation.x = -sw
		e["hit_cd"] = maxf(0.0, e["hit_cd"] - dt)
		if d < 1.0 and e["hit_cd"] <= 0.0:
			e["hit_cd"] = 0.6
			_damage_player(e["dmg"])
		enemies[i] = e
		i -= 1

func _damage_player(v: float) -> void:
	P["hp"] -= maxf(1.0, v - float(P.get("armor", 0.0)))
	if P["hp"] <= 0.0 and state == "play":
		P["hp"] = 0.0
		_show_gameover()

## ---------- Silahlar ----------

func _fire_weapons(dt: float) -> void:
	for wid in weapons:
		var lv: int = int(weapons[wid])
		var tleft: float = float(w_t.get(wid, 0.0)) - dt
		if wid == "axe":
			_tick_axe(lv, dt)
			continue
		if wid == "aura":
			_tick_aura(lv, dt)
			continue
		if tleft > 0.0:
			w_t[wid] = tleft
			continue
		match wid:
			"bolt":
				w_t[wid] = maxf(0.22, 0.85 - lv * 0.09)
				_fire_bolt(lv)
			"nova":
				w_t[wid] = maxf(0.9, 2.0 - lv * 0.18)
				_fire_nova(lv)
			"rain":
				w_t[wid] = maxf(0.8, 1.9 - lv * 0.16)
				_fire_rain(lv)
			"whip":
				w_t[wid] = maxf(0.4, 1.1 - lv * 0.09)
				_fire_whip(lv)

var axe_ph := 0.0
## _axe_nodes: dönen baltaların kalıcı görsel düğümleri. Eskiden "axe" silahı
## hasar veriyordu ama ekranda HİÇBİR görseli yoktu (yalnızca matematiksel
## bir mesafe kontrolüydü) — şimdi oyuncunun etrafında gerçekten dönen,
## kendi ekseni etrafında da çevrilen küçük balta modelleri var. Düğümler
## sayı değiştiğinde (seviye atlama/evrim) yeniden kuruluyor, aksi halde her
## karede yalnızca konumları güncelleniyor.
var _axe_nodes: Array = []
func _tick_axe(lv: int, dt: float) -> void:
	axe_ph += dt * 2.6
	var evo: bool = evolved.get("axe", false)
	var n: int = 1 + lv + (2 if evo else 0)
	var r := 2.4 * (1.2 if evo else 1.0)
	var dmg: float = 7.0 * float(P["dmg_mult"]) * (1.0 + 0.25 * lv) * _evo_bonus("axe")
	if _axe_nodes.size() != n:
		for nd in _axe_nodes:
			if is_instance_valid(nd):
				nd.queue_free()
		_axe_nodes.clear()
		var head_mat := Dwarf.mat(Color.html("c9d4de"), 0.7, 0.3, Color.html("8fd0ff"), 1.8) if evo else Dwarf.mat(Color.html("aab4c0"), 0.6, 0.35)
		var handle_mat := Dwarf.mat(Color.html("5a3b24"), 0.0, 0.9)
		for k in n:
			var ax_node := Node3D.new()
			add_child(ax_node)
			Dwarf.cyl(ax_node, 0.03, 0.03, 0.5, handle_mat, Vector3.ZERO, 6)
			Dwarf.box(ax_node, Vector3(0.05, 0.38, 0.3), head_mat, Vector3(0, 0.2, 0))
			Dwarf.box(ax_node, Vector3(0.05, 0.38, 0.3), head_mat, Vector3(0, -0.2, 0))
			_axe_nodes.append(ax_node)
	for k in n:
		var ang := axe_ph + TAU * float(k) / float(n)
		var ax: float = float(P["x"]) + cos(ang) * r
		var az: float = float(P["z"]) + sin(ang) * r
		var nd: Node3D = _axe_nodes[k]
		nd.position = Vector3(ax, 1.0, az)
		nd.rotation.y = ang
		nd.rotation.z = axe_ph * 4.0
		for e in enemies:
			if Vector2(e["x"] - ax, e["z"] - az).length() < 0.9:
				_hit_enemy(e, dmg * dt * 2.5)

func _nearest_enemy_to(x: float, z: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := 1e9
	for e in enemies:
		var d: float = Vector2(e["x"] - x, e["z"] - z).length()
		if d < bd:
			bd = d
			best = e
	return best

func _fire_bolt(lv: int) -> void:
	var target: Dictionary = _nearest_enemy_to(P["x"], P["z"])
	if target.is_empty():
		return
	var dx: float = target["x"] - P["x"]
	var dz: float = target["z"] - P["z"]
	var d: float = Vector2(dx, dz).length()
	if d < 0.01:
		return
	var evo: bool = evolved.get("bolt", false)
	var node := Dwarf.sph(self, 0.18, Dwarf.mat(Color.html("8a3aff"), 0.0, 0.3, Color.html("9a50ff"), 2.4), Vector3(P["x"], 1.0, P["z"]))
	bolts.append({"node": node, "x": P["x"], "z": P["z"], "vx": dx / d * 11.0, "vz": dz / d * 11.0,
		"dmg": 9.0 * float(P["dmg_mult"]) * (1.0 + 0.3 * lv) * _evo_bonus("bolt"), "pierce": 1 + lv / 2, "life": 2.2, "chain": 3 if evo else 0})

func _update_bolts(dt: float) -> void:
	var i := bolts.size() - 1
	while i >= 0:
		var b: Dictionary = bolts[i]
		b["x"] += b["vx"] * dt
		b["z"] += b["vz"] * dt
		b["life"] -= dt
		if is_instance_valid(b["node"]):
			b["node"].position = Vector3(b["x"], 1.0, b["z"])
		var hit := false
		for e in enemies:
			if Vector2(e["x"] - b["x"], e["z"] - b["z"]).length() < 0.7:
				_hit_enemy(e, b["dmg"])
				b["pierce"] -= 1
				hit = true
				var chain: int = int(b.get("chain", 0))
				if chain > 0:
					_chain_lightning(e["x"], e["z"], b["dmg"] * 0.7, chain, [e])
				break
		if b["life"] <= 0.0 or (hit and b["pierce"] <= 0):
			if is_instance_valid(b["node"]):
				b["node"].queue_free()
			bolts.remove_at(i)
			i -= 1
			continue
		bolts[i] = b
		i -= 1

func _chain_lightning(x: float, z: float, dmg: float, hops: int, already: Array) -> void:
	if hops <= 0 or dmg <= 0.1:
		return
	var best: Dictionary = {}
	var bd := 1e9
	for e in enemies:
		if already.has(e):
			continue
		var d: float = Vector2(e["x"] - x, e["z"] - z).length()
		if d < 4.0 and d < bd:
			bd = d
			best = e
	if best.is_empty():
		return
	_hit_enemy(best, dmg)
	var bolt_fx := Dwarf.cyl(self, 0.05, 0.05, bd, Dwarf.mat(Color.html("8a3aff"), 0.0, 0.3, Color.html("c090ff"), 2.0), Vector3((x + best["x"]) * 0.5, 1.0, (z + best["z"]) * 0.5))
	bolt_fx.look_at_from_position(Vector3((x + best["x"]) * 0.5, 1.0, (z + best["z"]) * 0.5), Vector3(best["x"], 1.0, best["z"]), Vector3.UP)
	bolt_fx.rotate_object_local(Vector3.RIGHT, PI / 2.0)
	fx_list.append({"node": bolt_fx, "life": 0.12, "max_life": 0.12, "kind": "chain"})
	var next_already: Array = already.duplicate()
	next_already.append(best)
	_chain_lightning(best["x"], best["z"], dmg * 0.75, hops - 1, next_already)

func _fire_nova(lv: int) -> void:
	var evo: bool = evolved.get("nova", false)
	var r := (3.0 + 0.4 * lv) * (1.5 if evo else 1.0)
	var dmg: float = 10.0 * float(P["dmg_mult"]) * (1.0 + 0.3 * lv) * _evo_bonus("nova")
	for e in enemies:
		if Vector2(e["x"] - P["x"], e["z"] - P["z"]).length() < r:
			_hit_enemy(e, dmg)
			if evo:
				e["hit_cd"] = maxf(float(e.get("hit_cd", 0.0)), 1.0)  ## sersemlet: bir süre vuramaz
	var ring := Dwarf.cyl(self, r, r, 0.08, Dwarf.mat(Color.html("ff8a3a"), 0.0, 0.4, Color.html("ff6a1a"), 2.0), Vector3(P["x"], 0.08, P["z"]))
	fx_list.append({"node": ring, "life": 0.3, "max_life": 0.3, "kind": "nova"})

func _fire_rain(lv: int) -> void:
	var evo: bool = evolved.get("rain", false)
	var n: int = mini(3 + lv + (4 if evo else 0), enemies.size())
	var pool := enemies.duplicate()
	pool.sort_custom(func(a, b): return Vector2(a["x"] - P["x"], a["z"] - P["z"]).length() < Vector2(b["x"] - P["x"], b["z"] - P["z"]).length())
	var dmg: float = 8.0 * float(P["dmg_mult"]) * (1.0 + 0.3 * lv) * _evo_bonus("rain")
	for k in n:
		var e: Dictionary = pool[k]
		_hit_enemy(e, dmg)
		var mark := Dwarf.cone(self, 0.3, 0.6, Dwarf.mat(Color.html("ffd23a"), 0.0, 0.3, Color.html("ffd23a"), 1.6), Vector3(e["x"], 1.6, e["z"]))
		mark.rotation.x = PI
		fx_list.append({"node": mark, "life": 0.25, "max_life": 0.25, "kind": "rain"})

## ---------- Fırtına Kırbacı (whip): önüne doğru geniş yay ----------
func _fire_whip(lv: int) -> void:
	var evo: bool = evolved.get("whip", false)
	var r := 3.4 + 0.2 * lv
	var half_arc := deg_to_rad(55.0 + 6.0 * lv)
	var dmg: float = 9.0 * float(P["dmg_mult"]) * (1.0 + 0.25 * lv) * _evo_bonus("whip")
	var dirs: Array = [float(P["yaw"])]
	if evo:
		dirs.append(float(P["yaw"]) + PI)  ## evrimleşince arkaya da vurur
	for dir_yaw in dirs:
		# Düz tek bir beyaz kutu yerine, yayı yelpaze gibi taklit eden birkaç
		# ince, fırtına temasına uygun mavi-beyaz "kırbaç" dilimi; her biri
		# ayrı açıda durup kavisli bir vuruş izlenimi veriyor.
		var fx := Node3D.new()
		fx.position = Vector3(P["x"], 0.12, P["z"])
		fx.rotation.y = dir_yaw
		add_child(fx)
		var slice_n := 3
		for s in slice_n:
			var k: float = (float(s) / float(slice_n - 1)) - 0.5  # -0.5..0.5
			var pivot_n := Node3D.new()
			pivot_n.rotation.y = k * half_arc * 1.6
			fx.add_child(pivot_n)
			Dwarf.box(pivot_n, Vector3(0.2, 0.07, r * 0.9), Dwarf.mat(Color.html("bfe8ff"), 0.5, 0.2, Color.html("7ad0ff"), 2.0), Vector3(0, 0, r * 0.45))
		fx_list.append({"node": fx, "life": 0.2, "max_life": 0.2, "kind": "whip"})
		for e in enemies:
			var dx: float = e["x"] - float(P["x"])
			var dz: float = e["z"] - float(P["z"])
			var d := Vector2(dx, dz).length()
			if d > r or d < 0.01:
				continue
			var ang := atan2(dx, dz)
			var diff := wrapf(ang - dir_yaw, -PI, PI)
			if absf(diff) < half_arc:
				_hit_enemy(e, dmg)

## ---------- Kara Nefes (aura): sürekli, periyodik alan hasarı ----------
var _aura_t := 0.0
var _aura_fx: MeshInstance3D = null
var _aura_r := -1.0
func _tick_aura(lv: int, dt: float) -> void:
	var evo: bool = evolved.get("aura", false)
	var r := (2.0 + 0.25 * lv) * (1.5 if evo else 1.0)
	if _aura_fx == null or not is_instance_valid(_aura_fx) or not is_equal_approx(r, _aura_r):
		if _aura_fx != null and is_instance_valid(_aura_fx):
			_aura_fx.queue_free()
		_aura_r = r
		# Düz, dolu bir disk yerine ince parlayan bir halka: "kara nefes" hissini
		# daha çok veriyor ve yere yapışmış mor leke gibi görünmüyor.
		_aura_fx = Dwarf.torus(self, r, 0.09 + 0.02 * lv, Dwarf.mat(Color.html("2a0a4a"), 0.0, 0.3, Color.html("b05aff"), 1.8), Vector3(P["x"], 0.06, P["z"]))
	_aura_fx.position = Vector3(float(P["x"]), 0.06, float(P["z"]))
	_aura_t -= dt
	if _aura_t > 0.0:
		return
	_aura_t = 0.35
	var dmg: float = 3.2 * float(P["dmg_mult"]) * (1.0 + 0.3 * lv) * _evo_bonus("aura")
	for e in enemies:
		if Vector2(e["x"] - float(P["x"]), e["z"] - float(P["z"])).length() < r:
			_hit_enemy(e, dmg)

func _update_fx(dt: float) -> void:
	var i := fx_list.size() - 1
	while i >= 0:
		var f: Dictionary = fx_list[i]
		f["life"] -= dt
		if f["life"] <= 0.0:
			if is_instance_valid(f["node"]):
				f["node"].queue_free()
			fx_list.remove_at(i)
			i -= 1
			continue
		if is_instance_valid(f["node"]) and f["kind"] == "nova":
			var k: float = 1.0 - f["life"] / f["max_life"]
			f["node"].scale = Vector3.ONE * (1.0 + k * 0.4)
		elif is_instance_valid(f["node"]) and f["kind"] == "whip":
			# Hızlı bir "vuruş" izlenimi: büyüyüp sönerek kayboluyor.
			var k2: float = f["life"] / f["max_life"]
			f["node"].scale = Vector3.ONE * (0.75 + 0.5 * k2)
		fx_list[i] = f
		i -= 1

## Düşmanı doğrudan dizi'den silmek yerine "dead" olarak işaretliyoruz; asıl
## silme/ganimet işlemi _update_enemies() içinde, tek ve güvenli bir geriye
## doğru döngüde yapılıyor. Böylece silahların kendi for-each döngüleri
## (_tick_axe, _update_bolts, _fire_nova, _fire_rain) enemies dizisini
## iterasyon sırasında değiştirmiş olmuyor.
func _hit_enemy(e: Dictionary, dmg: float) -> void:
	if e.get("dead", false):
		return
	e["hp"] -= dmg
	if e["hp"] <= 0.0:
		e["dead"] = true

func _trim_pickups() -> void:
	# Uzun koşularda toplanmadan biriken zümrüt/altın sayısı da sahne çizim
	# sayısını artırıp Web'de grafiklerin kaybolmasına katkı yapabiliyor;
	# en eskisini silerek toplamı sabit bir tavanda tutuyoruz.
	while gems.size() + coins.size() >= MAX_PICKUPS:
		if gems.size() >= coins.size() and gems.size() > 0:
			var g: Dictionary = gems[0]
			if is_instance_valid(g["node"]):
				g["node"].queue_free()
			gems.remove_at(0)
		elif coins.size() > 0:
			var c: Dictionary = coins[0]
			if is_instance_valid(c["node"]):
				c["node"].queue_free()
			coins.remove_at(0)
		else:
			break

func _spawn_gem(x: float, z: float, val: float) -> void:
	_trim_pickups()
	var node := Dwarf.sph(self, 0.14, Dwarf.mat(Color.html("4af0a0"), 0.0, 0.3, Color.html("30ffa0"), 2.2), Vector3(x, 0.5, z))
	gems.append({"node": node, "x": x, "z": z, "val": val})

func _update_gems(dt: float) -> void:
	var i := gems.size() - 1
	while i >= 0:
		var g: Dictionary = gems[i]
		var d: float = Vector2(g["x"] - P["x"], g["z"] - P["z"]).length()
		if d < float(P["pickup_r"]):
			var pull := 1.0 if d < 0.6 else minf(1.0, dt * 9.0)
			g["x"] = lerpf(g["x"], P["x"], pull)
			g["z"] = lerpf(g["z"], P["z"], pull)
			if is_instance_valid(g["node"]):
				g["node"].position = Vector3(g["x"], 0.5, g["z"])
			if d < 0.45:
				_gain_xp(g["val"])
				if is_instance_valid(g["node"]):
					g["node"].queue_free()
				gems.remove_at(i)
				i -= 1
				continue
		gems[i] = g
		i -= 1

func _gain_xp(v: float) -> void:
	xp += v * float(P["xp_mult"])
	while xp >= xp_next:
		xp -= xp_next
		lvl += 1
		xp_next = 8.0 * pow(1.16, lvl - 1)
		state = "levelup"
		if is_instance_valid(move_stick):
			move_stick.visible = false
		_rebuild_levelup_cards()
		levelup_box.visible = true

func _spawn_coin(x: float, z: float, val: int) -> void:
	_trim_pickups()
	var node := Dwarf.sph(self, 0.12, Dwarf.mat(Color.html("ffd23a"), 0.6, 0.3, Color.html("ffcf3a"), 1.2), Vector3(x, 0.4, z))
	coins.append({"node": node, "x": x, "z": z, "val": val})

func _update_coins(dt: float) -> void:
	var i := coins.size() - 1
	while i >= 0:
		var c: Dictionary = coins[i]
		var d: float = Vector2(c["x"] - float(P["x"]), c["z"] - float(P["z"])).length()
		if d < float(P["pickup_r"]):
			var pull := 1.0 if d < 0.6 else minf(1.0, dt * 9.0)
			c["x"] = lerpf(c["x"], P["x"], pull)
			c["z"] = lerpf(c["z"], P["z"], pull)
			if is_instance_valid(c["node"]):
				c["node"].position = Vector3(c["x"], 0.4, c["z"])
			if d < 0.45:
				gold_run += int(round(float(c["val"]) * float(P.get("gold_mult", 1.0))))
				if is_instance_valid(c["node"]):
					c["node"].queue_free()
				coins.remove_at(i)
				i -= 1
				continue
		coins[i] = c
		i -= 1

func _update_top_ui() -> void:
	hp_bar.max_value = P["maxhp"]
	hp_bar.value = P["hp"]
	hp_lbl.text = "%d / %d" % [maxi(0, roundi(P["hp"])), int(P["maxhp"])]
	xp_bar.max_value = xp_next
	xp_bar.value = xp
	lvl_lbl.text = "Sv.%d" % lvl
	kills_lbl.text = "%d öldürme" % kills
	gold_lbl.text = "%d altın" % gold_run

func _update_weapon_icons() -> void:
	for c in weapon_row.get_children():
		c.queue_free()
	for wid in weapons:
		var chip := PanelContainer.new()
		_panel_bg(chip)
		chip.custom_minimum_size = Vector2(0, 0)
		var is_evo: bool = evolved.get(wid, false)
		var wname: String = String(EVOLUTION_DEFS[wid]["name"]) if is_evo else String(WEAPON_DEFS[wid]["name"])
		var lvtxt: String = "MAX" if is_evo else "Lv%d" % int(weapons[wid])
		var l := _label("%s %s" % [wname, lvtxt], 12, Color("ff8ad8") if is_evo else Color("ffd23a"))
		chip.add_child(l)
		weapon_row.add_child(chip)
	for pid in passives:
		var chip2 := PanelContainer.new()
		_panel_bg(chip2)
		var l2 := _label("%s Lv%d" % [String(PASSIVE_DEFS[pid]["name"]), int(passives[pid])], 12, Color("93d4a0"))
		chip2.add_child(l2)
		weapon_row.add_child(chip2)

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_ESCAPE:
		if state == "play":
			_exit_run()
