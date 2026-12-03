extends RefCounted
## Kodla çizilen modeller: cüce, kurt, yaban domuzu, ayı. Dış dosya yok.

const TexScript = preload("res://tex.gd")
static var _grain: ImageTexture
# mat() eskiden her çağrıda yeni bir StandardMaterial3D üretiyordu; dünyada
# yüzlerce yaratık/NPC olduğunda bu, Web (GLES Compatibility) derleyicisinin
# kaldırabileceğinden çok daha fazla benzersiz materyal/shader varyantı
# oluşturuyor ve bir noktadan sonra render pipeline'ı tamamen bozuluyordu
# (bkz. "oyun grafikleri gözükmüyor" hatası). Aynı parametrelerle çağrılan
# mat() artık aynı materyali paylaşıyor.
static var _mat_cache: Dictionary = {}

static func mat(c: Color, metal: float = 0.05, rough: float = 0.8, emit_c: Color = Color.BLACK, emit_e: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%f|%f|%s|%f" % [c.to_html(true), metal, rough, emit_c.to_html(true), emit_e]
	var cached = _mat_cache.get(key)
	if cached != null:
		return cached
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if emit_e <= 0.0:
		# el boyaması hissi: ince lekeli doku, nesne uzayında üç yönlü
		if _grain == null:
			_grain = TexScript.grain()
		m.albedo_texture = _grain
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(1.4, 1.4, 1.4)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	m.metallic = metal
	m.roughness = rough
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = emit_c
		m.emission_energy_multiplier = emit_e
	_mat_cache[key] = m
	return m

static func _add(parent: Node, mesh: Mesh, m: Material, pos: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Bu parçalar (kafa, kol, bacak vb.) kendi yerel AABB'leri küçük olduğu için
	# Godot'un früstum culling'i uzaktan bakınca tüm yaratığı (örn. murloc,
	# şaman) erken gizleyebiliyordu. Kenar payını artırarak bunu önlüyoruz.
	mi.extra_cull_margin = 10.0
	parent.add_child(mi)
	return mi

# box/sph/cyl/torus eskiden her çağrıda yepyeni bir Mesh kaynağı (BoxMesh,
# SphereMesh, ...) üretiyordu. Her cüce/yaratık onlarca parçadan oluştuğu
# için dünyada yüzlerce tane olduğunda bu, Web (GLES Compatibility)
# derleyicisinin kaldırabileceğinden çok daha fazla benzersiz GPU
# arabelleği (her Mesh kaynağı kendi vertex/index buffer'ını alır) demek
# oluyor ve bir noktadan sonra render pipeline'ı tamamen bozuluyordu (bkz.
# "oyun grafikleri gözükmüyor" hatası). Aynı boyutlarla çağrılan şekiller
# artık aynı Mesh kaynağını paylaşıyor (mat() ile aynı yöntem).
static var _mesh_cache: Dictionary = {}
# _collapse() her çağrıda SurfaceTool ile YENİ, paylaşılmayan bir ArrayMesh
# üretir. Kurt/domuz/ayı gibi "kind" bazında hep aynı görünen yaratıklar
# Mermi Cehennemi'nde yüzlerce/binlerce kez doğup ölüyor; her doğumda bu
# benzersiz mesh'i yeniden üretmek GPU tamponlarının hızla çoğalmasına ve
# bir süre sonra (seviye ~10+) Web (GLES Compatibility) render yolunun
# sessizce bozulup grafiklerin kaybolmasına yol açıyordu. Aynı "kind" için
# birleştirilmiş mesh'i bir kere üretip önbelleğe alıp paylaşıyoruz.
static var _collapsed_mesh_cache: Dictionary = {}
# _collapsed_mesh_cache sayesinde birleştirilmiş ArrayMesh paylaşılıyor, ama
# her doğumda yine de gövdeyi oluşturan 6-10 geçici parça (box/sph/cone)
# düğümü baştan yaratılıp eklenip _collapse_node() içinde hemen silinip
# (queue_free) yerine birleştirilmiş tek/birkaç parça konuyordu — tamamen
# gereksiz Node3D/MeshInstance3D oluşturma+yok etme trafiği. Kurt/domuz/ayı
# gibi uzun koşularda yüzlerce/binlerce kez doğan yaratıklar için, "kind"
# bazında birleştirilmiş SONUÇ parça listesini de ayrıca önbelleğe alıp,
# önbellek doluysa gövdeyi hiç kurmadan doğrudan son MeshInstance3D'leri
# oluşturuyoruz (bacaklar hâlâ ayrı kalıp animasyon için normal şekilde
# kuruluyor).
static var _body_cache: Dictionary = {}

## cache_key için önbellekte hazır birleştirilmiş gövde parçaları varsa onları
## doğrudan g'ye ekleyip true döner; yoksa false döner (çağıran, gövdeyi
## normal şekilde kurup _collapse() çağırmalı).
static func build_cached_body(g: Node3D, cache_key: String) -> bool:
	var pieces = _body_cache.get(cache_key)
	if pieces == null:
		return false
	for p in pieces:
		var mi := MeshInstance3D.new()
		mi.mesh = p["mesh"]
		mi.material_override = p["material"]
		mi.cast_shadow = p["cast_shadow"]
		mi.layers = p["layers"]
		mi.extra_cull_margin = p["extra_cull_margin"]
		g.add_child(mi)
	return true

static func box(parent: Node, size: Vector3, m: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var key := "box|%s" % [size]
	var b = _mesh_cache.get(key)
	if b == null:
		b = BoxMesh.new()
		b.size = size
		_mesh_cache[key] = b
	return _add(parent, b, m, pos)

static func sph(parent: Node, r: float, m: Material, pos: Vector3 = Vector3.ZERO, sc: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var key := "sph|%f" % [r]
	var s = _mesh_cache.get(key)
	if s == null:
		s = SphereMesh.new()
		s.radius = r
		s.height = r * 2.0
		s.radial_segments = 14
		s.rings = 8
		_mesh_cache[key] = s
	var n := _add(parent, s, m, pos)
	n.scale = sc
	return n

static func cyl(parent: Node, rt: float, rb: float, h: float, m: Material, pos: Vector3 = Vector3.ZERO, seg: int = 12) -> MeshInstance3D:
	var key := "cyl|%f|%f|%f|%d" % [rt, rb, h, seg]
	var c = _mesh_cache.get(key)
	if c == null:
		c = CylinderMesh.new()
		c.top_radius = rt
		c.bottom_radius = rb
		c.height = h
		c.radial_segments = seg
		c.rings = 1
		_mesh_cache[key] = c
	return _add(parent, c, m, pos)

static func cone(parent: Node, r: float, h: float, m: Material, pos: Vector3 = Vector3.ZERO, seg: int = 8) -> MeshInstance3D:
	return cyl(parent, 0.0, r, h, m, pos, seg)

static func torus(parent: Node, ring_r: float, tube: float, m: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var key := "torus|%f|%f" % [ring_r, tube]
	var t = _mesh_cache.get(key)
	if t == null:
		t = TorusMesh.new()
		t.inner_radius = ring_r - tube
		t.outer_radius = ring_r + tube
		t.rings = 20
		t.ring_segments = 8
		_mesh_cache[key] = t
	return _add(parent, t, m, pos)

static func pivot(parent: Node, pos: Vector3) -> Node3D:
	var p := Node3D.new()
	p.position = pos
	parent.add_child(p)
	return p

# box/sph/cyl/torus için benzersiz Mesh önbelleği tek başına yetmedi:
# Web (GLES Compatibility) render yolunun, sahnedeki toplam MeshInstance3D /
# çizim komutu SAYISI için sabit (~1000 civarı) bir üst sınırı var gibi
# görünüyor; bu sınır aşılınca TÜM 3D render sessizce bozuluyor (konsol
# hatası yok). Her yaratık düzinelerce ayrı MeshInstance3D'den kurulduğu
# için (kafa, gövde, omuz, kol/bacak parçaları...) dünyada birden fazla
# yaratık/NPC olduğunda bu sınır çabucak aşılıyordu.
# _collapse(), bir yaratık tamamen kurulduktan SONRA (tüm pozisyon/rotasyon/
# ölçek ayarları bitince) çağrılır: aynı ebeveyne bağlı, aynı materyale ve
# gölge ayarına sahip kardeş MeshInstance3D'leri TEK bir birleşik mesh'te
# toplar. Animasyon pivotları (bacak/kol/kafa/silah) birer Node3D olduğu
# için dokunulmaz; sadece onların altındaki düz mesh parçaları birleşir.
# Tek materyal grubu bazlı birleştirme (~1000'lik sınıra karşı) yetersiz
# kaldı: bir cücede bile 6-7 farklı renk (ten, çelik, mavi, altın, deri,
# sakal, koyu) kullanıldığından, aynı ebeveyn altında birleştirme sonrası
# yine de parça başına ~6-7 MeshInstance3D kalıyordu ve onlarca yaratıkla
# toplam yine sınırı aşıyordu. Bu yüzden _collapse() artık FARKLI
# materyallere sahip kardeşleri de TEK bir mesh'te birleştiriyor: her
# vertex'e kendi orijinal materyalinin düz rengini (vertex color) basıp,
# paylaşılan tek bir "vertex_color_use_as_albedo" materyali kullanıyor.
# Emisyonlu parçalar (parlayan gözler vb.) rengi kaybetmemek için ayrı
# tutuluyor ve eski (materyale göre) birleştirme yöntemiyle işleniyor.
static var _vc_mat_cache: Dictionary = {}

static func _vc_shared_material(rough: float, metal: float, use_grain: bool) -> StandardMaterial3D:
	var key := "vc|%f|%f|%s" % [rough, metal, use_grain]
	var cached = _vc_mat_cache.get(key)
	if cached != null:
		return cached
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.metallic = metal
	m.roughness = rough
	if use_grain:
		if _grain == null:
			_grain = TexScript.grain()
		m.albedo_texture = _grain
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(1.4, 1.4, 1.4)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_vc_mat_cache[key] = m
	return m

static func _collapse(root: Node3D, cache_key: String = "") -> void:
	_collapse_node(root, cache_key, true)

static func _is_emissive(mi: MeshInstance3D) -> bool:
	return mi.material_override != null and mi.material_override is StandardMaterial3D and mi.material_override.emission_enabled

## is_root: yalnızca en dıştaki çağrı (gövdenin kendisi) true olur; iç içe
## konteynerler (örn. bacak pivotları) false ile çağrılır. build_cached_body()
## sonucu her zaman doğrudan g'nin (gövdenin) çocuğu olarak ekleneceği için,
## _body_cache'e yalnızca kök seviyede birleştirilen parçalar kaydedilir —
## bir alt konteynerden gelen parça kaydedilseydi, o parçanın vertex'leri o
## konteynerin yerel uzayında olurdu ve doğrudan g'ye eklenince yanlış yerde
## görünürdü.
static func _collapse_node(n: Node, cache_key: String = "", is_root: bool = false) -> void:
	for c in n.get_children():
		if c is Node3D and not (c is MeshInstance3D):
			_collapse_node(c, cache_key, false)
	var mat_groups: Dictionary = {}
	var mat_order: Array = []
	var vc_items: Array = []
	for c in n.get_children():
		if c is MeshInstance3D:
			var mi: MeshInstance3D = c
			if mi.mesh == null or not mi.visible:
				continue
			# İskeletli (skinned/animasyonlu) mesh'lere dokunma: birleştirme
			# kemik ağırlıklarını kaybeder ve animasyonu bozar. (Not:
			# MeshInstance3D.skeleton varsayılan olarak ".." döner, bu yüzden
			# gerçek gösterge atanmış bir Skin kaynağıdır.)
			if mi.skin != null:
				continue
			# Oyun kodu bu düğümü doğrudan tutup kare başına değiştiriyorsa
			# (örn. alev titreşimi), birleştirmeye dahil etme.
			if mi.has_meta("no_collapse"):
				continue
			if _is_emissive(mi):
				var mat_id := mi.material_override.get_instance_id() if mi.material_override else 0
				var key := "%d|%d|%d" % [mat_id, mi.cast_shadow, mi.layers]
				if not mat_groups.has(key):
					mat_groups[key] = []
					mat_order.append(key)
				mat_groups[key].append(mi)
			else:
				vc_items.append(mi)
	# Emisyonlu parçalar: eski, materyal-korumalı birleştirme.
	for key in mat_order:
		var items: Array = mat_groups[key]
		if items.size() < 2:
			continue
		var full_key: String = (cache_key + "#e#" + key) if cache_key != "" else ""
		var merged: ArrayMesh = _collapsed_mesh_cache.get(full_key) if full_key != "" else null
		if merged == null:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for mi in items:
				var mesh: Mesh = mi.mesh
				for si in mesh.get_surface_count():
					st.append_from(mesh, si, mi.transform)
			merged = st.commit()
			if full_key != "":
				_collapsed_mesh_cache[full_key] = merged
		var ref_mi: MeshInstance3D = items[0]
		var new_mi := MeshInstance3D.new()
		new_mi.mesh = merged
		new_mi.material_override = ref_mi.material_override
		new_mi.cast_shadow = ref_mi.cast_shadow
		new_mi.layers = ref_mi.layers
		new_mi.extra_cull_margin = ref_mi.extra_cull_margin
		n.add_child(new_mi)
		for mi in items:
			n.remove_child(mi)
			mi.queue_free()
		if is_root and cache_key != "":
			if not _body_cache.has(cache_key):
				_body_cache[cache_key] = []
			_body_cache[cache_key].append({"mesh": new_mi.mesh, "material": new_mi.material_override, "cast_shadow": new_mi.cast_shadow, "layers": new_mi.layers, "extra_cull_margin": new_mi.extra_cull_margin})
	# Emisyonsuz parçalar: cast_shadow/layers/doku-var-mı'ya göre grupla,
	# farklı materyaller olsa bile tek mesh'te birleştir (vertex color).
	var vc_groups: Dictionary = {}
	var vc_order: Array = []
	for mi in vc_items:
		var mat: Material = mi.material_override
		var has_tex := mat != null and mat is StandardMaterial3D and mat.albedo_texture != null
		var key := "%d|%d|%s" % [mi.cast_shadow, mi.layers, has_tex]
		if not vc_groups.has(key):
			vc_groups[key] = []
			vc_order.append(key)
		vc_groups[key].append(mi)
	for key in vc_order:
		var items: Array = vc_groups[key]
		if items.size() < 2:
			# Tek parça: birleştirmeye gerek yok, olduğu gibi bırak.
			continue
		var full_key: String = (cache_key + "#v#" + key) if cache_key != "" else ""
		var cached_entry = _collapsed_mesh_cache.get(full_key) if full_key != "" else null
		var merged: ArrayMesh
		var rr: float
		var rm: float
		var has_tex: bool
		if cached_entry != null:
			merged = cached_entry["mesh"]
			rr = cached_entry["rr"]
			rm = cached_entry["rm"]
			has_tex = cached_entry["has_tex"]
		else:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var avg_rough := 0.0
			var avg_metal := 0.0
			has_tex = false
			for mi in items:
				var mesh: Mesh = mi.mesh
				var mat: Material = mi.material_override
				var col := Color.WHITE
				var rough := 0.8
				var metal := 0.05
				if mat != null and mat is StandardMaterial3D:
					col = mat.albedo_color
					rough = mat.roughness
					metal = mat.metallic
					if mat.albedo_texture != null:
						has_tex = true
				avg_rough += rough
				avg_metal += metal
				var xform: Transform3D = mi.transform
				var nbasis := xform.basis.inverse().transposed()
				for si in mesh.get_surface_count():
					var arrays := mesh.surface_get_arrays(si)
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					var norms = arrays[Mesh.ARRAY_NORMAL]
					var uvs = arrays[Mesh.ARRAY_TEX_UV]
					var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
					st.set_color(col)
					for ii in idx.size():
						var vi: int = idx[ii]
						if norms != null:
							st.set_normal((nbasis * norms[vi]).normalized())
						if uvs != null:
							st.set_uv(uvs[vi])
						st.set_color(col)
						st.add_vertex(xform * verts[vi])
			merged = st.commit()
			rr = roundf((avg_rough / items.size()) * 5.0) / 5.0
			rm = roundf((avg_metal / items.size()) * 5.0) / 5.0
			if full_key != "":
				_collapsed_mesh_cache[full_key] = {"mesh": merged, "rr": rr, "rm": rm, "has_tex": has_tex}
		var ref_mi: MeshInstance3D = items[0]
		var new_mi := MeshInstance3D.new()
		new_mi.mesh = merged
		new_mi.material_override = _vc_shared_material(rr, rm, has_tex)
		new_mi.cast_shadow = ref_mi.cast_shadow
		new_mi.layers = ref_mi.layers
		new_mi.extra_cull_margin = ref_mi.extra_cull_margin
		n.add_child(new_mi)
		for mi in items:
			n.remove_child(mi)
			mi.queue_free()
		if is_root and cache_key != "":
			if not _body_cache.has(cache_key):
				_body_cache[cache_key] = []
			_body_cache[cache_key].append({"mesh": new_mi.mesh, "material": new_mi.material_override, "cast_shadow": new_mi.cast_shadow, "layers": new_mi.layers, "extra_cull_margin": new_mi.extra_cull_margin})
	if is_root and cache_key != "" and _body_cache.has(cache_key):
		# Birleştirilemeyen (tekil kalan) bir parça varsa kök düğümün çocuk
		# sayısı kaydedilen parça sayısıyla eşleşmez — bu durumda hızlı yoldan
		# güvenle yeniden üretilemeyeceği için önbellek girdisini iptal ediyoruz,
		# böylece bu "kind" için her zaman normal (yavaş ama doğru) yol kullanılır.
		if n.get_child_count() != (_body_cache[cache_key] as Array).size():
			_body_cache.erase(cache_key)
## Cüce savaşçı. o: skin, metal, cloth, beard (Color), helm (bool), prop ("axe", "hammer", "spear", "none")
static func make_dwarf(o: Dictionary = {}) -> Node3D:
	var g := Node3D.new()
	var rig := {}
	var skin = mat(o.get("skin", Color.html("e3a985")), 0.0, 0.8)
	var steel = mat(o.get("metal", Color.html("8196b0")), 0.6, 0.4)
	var blue = mat(o.get("cloth", Color.html("2a4fa3")), 0.0, 0.85)
	var gold = mat(Color.html("e0b040"), 0.8, 0.28)
	var leather = mat(Color.html("6a4325"), 0.0, 0.9)
	var beard = mat(o.get("beard", Color.html("c4561f")), 0.0, 0.9)
	var dark = mat(Color.html("16181c"), 0.0, 0.6)
	# bacaklar
	rig["legL"] = pivot(g, Vector3(-0.24, 0.62, 0))
	rig["legR"] = pivot(g, Vector3(0.24, 0.62, 0))
	for l in [rig["legL"], rig["legR"]]:
		box(l, Vector3(0.34, 0.4, 0.38), blue, Vector3(0, -0.2, 0))
		box(l, Vector3(0.4, 0.34, 0.52), leather, Vector3(0, -0.46, 0.05))
		box(l, Vector3(0.44, 0.08, 0.44), gold, Vector3(0, -0.3, 0))
	# gövde
	box(g, Vector3(0.95, 0.72, 0.62), steel, Vector3(0, 0.98, 0))
	box(g, Vector3(1.0, 0.14, 0.66), leather, Vector3(0, 0.66, 0))
	box(g, Vector3(0.2, 0.16, 0.06), gold, Vector3(0, 0.66, 0.34))
	box(g, Vector3(0.5, 0.62, 0.05), blue, Vector3(0, 0.96, 0.33))
	box(g, Vector3(0.1, 0.62, 0.06), gold, Vector3(0, 0.96, 0.34))
	box(g, Vector3(0.9, 0.2, 0.58), blue, Vector3(0, 0.55, 0))
	# omuzluklar: ayrı referanslar, böylece takılan ekipman varsayılan parçaları gizleyebilir.
	var shoulder_nodes: Array = []
	for s in [-1.0, 1.0]:
		shoulder_nodes.append(sph(g, 0.34, steel, Vector3(s * 0.62, 1.3, 0), Vector3(1, 0.8, 1)))
		shoulder_nodes.append(torus(g, 0.3, 0.05, gold, Vector3(s * 0.62, 1.22, 0)))
		var sp := cone(g, 0.1, 0.32, gold, Vector3(s * 0.72, 1.56, 0), 5)
		sp.rotation.z = -s * 0.4
		shoulder_nodes.append(sp)
	rig["shoulder"] = shoulder_nodes
	# kafa
	var head := pivot(g, Vector3(0, 1.62, 0))
	rig["head"] = head
	sph(head, 0.29, skin)
	sph(head, 0.1, mat(Color.html("d8906c")), Vector3(0, -0.02, 0.29))
	for s in [-1.0, 1.0]:
		var eye := sph(head, 0.035, dark, Vector3(s * 0.11, 0.06, 0.26))
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var brow := box(head, Vector3(0.15, 0.04, 0.06), beard, Vector3(s * 0.11, 0.12, 0.26))
		brow.rotation.z = -s * 0.25
		var must := cone(head, 0.07, 0.34, beard, Vector3(s * 0.14, -0.1, 0.27), 5)
		must.rotation.z = s * 1.3
	var helm_nodes: Array = []
	var hm := SphereMesh.new()
	hm.radius = 0.34
	hm.height = 0.34
	hm.is_hemisphere = true
	hm.radial_segments = 14
	hm.rings = 6
	helm_nodes.append(_add(head, hm, steel, Vector3(0, 0.02, 0)))
	helm_nodes.append(torus(head, 0.33, 0.04, gold, Vector3(0, 0.08, 0)))
	helm_nodes.append(box(head, Vector3(0.07, 0.2, 0.05), steel, Vector3(0, 0.08, 0.31)))
	for s in [-1.0, 1.0]:
		var horn := cone(head, 0.08, 0.5, mat(Color.html("eadfc8"), 0.0, 0.7), Vector3(s * 0.34, 0.24, 0), 6)
		horn.rotation.z = -s * 0.9
		helm_nodes.append(horn)
	# sakal ve örgüler
	var bd := cone(head, 0.3, 0.78, beard, Vector3(0, -0.42, 0.14), 8)
	bd.rotation.x = PI
	bd.scale = Vector3(1, 1, 0.8)
	for s in [-1.0, 1.0]:
		var br := cone(head, 0.06, 0.55, beard, Vector3(s * 0.14, -0.62, 0.28), 5)
		br.rotation.x = PI
		sph(head, 0.05, gold, Vector3(s * 0.14, -0.84, 0.28))
	# kollar
	rig["armR"] = pivot(g, Vector3(0.62, 1.28, 0))
	rig["armL"] = pivot(g, Vector3(-0.62, 1.28, 0))
	for a in [rig["armR"], rig["armL"]]:
		box(a, Vector3(0.26, 0.6, 0.28), steel, Vector3(0, -0.3, 0))
		box(a, Vector3(0.3, 0.24, 0.3), leather, Vector3(0, -0.68, 0))
		box(a, Vector3(0.31, 0.1, 0.33), gold, Vector3(0, -0.5, 0))
	# balta
	var axe := pivot(rig["armR"], Vector3(0, -0.68, 0.05))
	cyl(axe, 0.05, 0.06, 1.5, leather, Vector3(0, 0.35, 0), 6)
	box(axe, Vector3(0.06, 0.55, 0.5), steel, Vector3(0, 0.95, 0.3))
	box(axe, Vector3(0.06, 0.5, 0.45), steel, Vector3(0, 0.95, -0.3))
	cone(axe, 0.07, 0.25, gold, Vector3(0, 1.18, 0), 5)
	axe.rotation.x = PI / 2.2
	rig["axe"] = axe
	# kalkan
	var sh := pivot(rig["armL"], Vector3(-0.22, -0.55, 0.12))
	var disk := cyl(sh, 0.5, 0.5, 0.1, blue, Vector3.ZERO, 20)
	disk.rotation.z = PI / 2
	var rim := torus(sh, 0.5, 0.05, gold)
	rim.rotation.z = PI / 2
	sph(sh, 0.15, gold, Vector3(-0.08, 0, 0))
	rig["shield"] = sh
	rig["armL"].rotation.x = -0.3
	# seçenekler
	if o.get("helm", true) == false:
		for n in helm_nodes:
			n.visible = false
	rig["helm"] = helm_nodes
	var prop: String = o.get("prop", "axe")
	if prop != "axe":
		axe.visible = false
		sh.visible = false
		var pr := pivot(rig["armR"], Vector3(0, -0.68, 0.05))
		if prop == "hammer":
			cyl(pr, 0.05, 0.06, 1.0, leather, Vector3(0, 0.3, 0), 6)
			box(pr, Vector3(0.3, 0.3, 0.5), mat(Color.html("55606c"), 0.6, 0.4), Vector3(0, 0.85, 0))
			pr.rotation.x = PI / 2.2
		elif prop == "spear":
			cyl(pr, 0.035, 0.045, 2.6, leather, Vector3(0, 0.6, 0), 6)
			cone(pr, 0.1, 0.4, steel, Vector3(0, 2.0, 0), 5)
			pr.rotation.x = 0.05
		rig["prop"] = pr
	g.scale = Vector3(1.12, 1.0, 1.05)
	g.set_meta("rig", rig)
	var gear_sockets := {
		"head": head,
		"neck": pivot(g, Vector3(0, 1.48, 0.31)),
		"ring1": pivot(rig["armR"], Vector3(0, -0.68, 0.18)),
		"ring2": pivot(rig["armL"], Vector3(0, -0.68, 0.18)),
		"trinket1": pivot(g, Vector3(-0.22, 0.68, 0.39)),
		"trinket2": pivot(g, Vector3(0.22, 0.68, 0.39)),
		"mainhand": pivot(rig["armR"], Vector3(0, -0.68, 0.05)),
		"offhand": pivot(rig["armL"], Vector3(-0.22, -0.55, 0.12)),
		"chest": pivot(g, Vector3(0, 0.98, 0.35)),
		"shoulder": pivot(g, Vector3(0, 1.3, 0)),
		"back": pivot(g, Vector3(0, 1.1, -0.36)),
		"wrist": [
			pivot(rig["armR"], Vector3(0, -0.5, 0)),
			pivot(rig["armL"], Vector3(0, -0.5, 0)),
		],
		"hands": [
			pivot(rig["armR"], Vector3(0, -0.68, 0.05)),
			pivot(rig["armL"], Vector3(0, -0.68, 0.05)),
		],
		"waist": pivot(g, Vector3(0, 0.68, 0.34)),
		"legs": pivot(g, Vector3(0, 0.45, 0)),
		"feet": pivot(g, Vector3(0, 0.18, 0)),
	}
	g.set_meta("gear_sockets", gear_sockets)
	_collapse(g)
	return g

static func _legs(g: Node3D, defs: Array, leg_size: Vector3, m: Material) -> Array:
	var legs: Array = []
	for d in defs:
		var l := pivot(g, Vector3(d[0], d[2], d[1]))
		box(l, leg_size, m, Vector3(0, -leg_size.y * 0.5, 0))
		legs.append(l)
	return legs

static func make_wolf() -> Node3D:
	var g := Node3D.new()
	var dk = mat(Color.html("4b5058"), 0.0, 0.95)
	if not build_cached_body(g, "wolf"):
		var fur = mat(Color.html("7d838c"), 0.0, 0.95)
		var lt = mat(Color.html("cfd5db"), 0.0, 0.95)
		var eye = mat(Color.html("ffd23a"), 0.0, 0.5, Color.html("ffa000"), 1.5)
		box(g, Vector3(0.55, 0.55, 1.2), fur, Vector3(0, 0.75, 0))
		box(g, Vector3(0.62, 0.6, 0.5), lt, Vector3(0, 0.8, 0.45))
		box(g, Vector3(0.42, 0.4, 0.45), fur, Vector3(0, 0.95, 0.85))
		box(g, Vector3(0.22, 0.2, 0.32), dk, Vector3(0, 0.88, 1.16))
		for s in [-1.0, 1.0]:
			cone(g, 0.09, 0.22, dk, Vector3(s * 0.14, 1.22, 0.78), 4)
			sph(g, 0.04, eye, Vector3(s * 0.12, 1.0, 1.06))
		var tail := cone(g, 0.14, 0.7, dk, Vector3(0, 0.85, -0.85), 5)
		tail.rotation.x = -2.2
		_collapse(g, "wolf")
	g.set_meta("legs", _legs(g, [[-0.2, 0.45, 0.5], [0.2, 0.45, 0.5], [-0.2, -0.45, 0.5], [0.2, -0.45, 0.5]], Vector3(0.15, 0.5, 0.17), dk))
	return g

static func make_boar() -> Node3D:
	var g := Node3D.new()
	var dk = mat(Color.html("3b281b"), 0.0, 0.95)
	if not build_cached_body(g, "boar"):
		var fur = mat(Color.html("6b4a33"), 0.0, 0.95)
		var tusk = mat(Color.html("f0e6cf"), 0.0, 0.6)
		box(g, Vector3(0.8, 0.75, 1.3), fur, Vector3(0, 0.8, 0))
		box(g, Vector3(0.7, 0.4, 0.6), dk, Vector3(0, 1.25, 0.25))
		box(g, Vector3(0.6, 0.55, 0.55), fur, Vector3(0, 0.8, 0.95))
		box(g, Vector3(0.35, 0.28, 0.3), mat(Color.html("b98a7a"), 0.0, 0.9), Vector3(0, 0.7, 1.32))
		for s in [-1.0, 1.0]:
			var t := cone(g, 0.05, 0.38, tusk, Vector3(s * 0.2, 0.62, 1.34), 5)
			t.rotation.x = -0.9
			t.rotation.z = s * 0.3
			cone(g, 0.1, 0.22, dk, Vector3(s * 0.2, 1.12, 0.85), 4)
		_collapse(g, "boar")
	g.set_meta("legs", _legs(g, [[-0.28, 0.5, 0.45], [0.28, 0.5, 0.45], [-0.28, -0.5, 0.45], [0.28, -0.5, 0.45]], Vector3(0.2, 0.45, 0.2), dk))
	return g

static func make_bear(o: Dictionary = {}) -> Node3D:
	var g := Node3D.new()
	var fur_c: Color = o.get("fur", Color.html("5a3b24"))
	var dk_c: Color = o.get("dk", Color.html("3a2415"))
	var lt_c: Color = o.get("lt", Color.html("9a6d46"))
	var dk = mat(dk_c, 0.0, 0.95)
	var cache_key := "bear:%s:%s:%s" % [fur_c.to_html(false), dk_c.to_html(false), lt_c.to_html(false)]
	if not build_cached_body(g, cache_key):
		var fur = mat(fur_c, 0.0, 0.95)
		var lt = mat(lt_c, 0.0, 0.95)
		box(g, Vector3(1.1, 1.0, 1.6), fur, Vector3(0, 1.1, 0))
		box(g, Vector3(0.95, 0.5, 0.7), fur, Vector3(0, 1.7, 0.4))
		box(g, Vector3(0.75, 0.65, 0.7), fur, Vector3(0, 1.35, 1.15))
		box(g, Vector3(0.4, 0.3, 0.4), lt, Vector3(0, 1.2, 1.55))
		box(g, Vector3(0.14, 0.1, 0.08), dk, Vector3(0, 1.3, 1.76))
		for s in [-1.0, 1.0]:
			sph(g, 0.15, dk, Vector3(s * 0.3, 1.72, 1.0))
		_collapse(g, cache_key)
	g.set_meta("legs", _legs(g, [[-0.4, 0.6, 0.65], [0.4, 0.6, 0.65], [-0.4, -0.6, 0.65], [0.4, -0.6, 0.65]], Vector3(0.3, 0.65, 0.32), dk))
	return g

## Yarasa: küçük, hızlı, zayıf bir sürü düşmanı. Bacak yerine iki kanat
## pivotu var; survivors.gd'deki yürüme animasyon kodu bu pivotları ters
## yönde döndürerek kanat çırpma hissi veriyor (ekstra kod gerekmiyor).
static func make_bat() -> Node3D:
	var g := Node3D.new()
	var mem = mat(Color.html("2a1f2e"), 0.0, 0.85)
	if not build_cached_body(g, "bat"):
		var fur = mat(Color.html("4a3a52"), 0.0, 0.9)
		var eye = mat(Color.html("ff3a3a"), 0.0, 0.5, Color.html("ff2020"), 2.0)
		sph(g, 0.22, fur, Vector3(0, 0.9, 0))
		sph(g, 0.1, fur, Vector3(0, 0.95, 0.2))
		for s in [-1.0, 1.0]:
			cone(g, 0.05, 0.16, fur, Vector3(s * 0.1, 1.1, 0.12), 4)
			sph(g, 0.03, eye, Vector3(s * 0.08, 0.95, 0.38))
		_collapse(g, "bat")
	var wingL := pivot(g, Vector3(-0.18, 0.92, 0))
	var wingR := pivot(g, Vector3(0.18, 0.92, 0))
	box(wingL, Vector3(0.55, 0.04, 0.3), mem, Vector3(-0.26, 0, 0))
	box(wingR, Vector3(0.55, 0.04, 0.3), mem, Vector3(0.26, 0, 0))
	g.set_meta("legs", [wingL, wingR])
	return g

# ---------- boss ve yeni düşman modelleri ----------
static func _biped_legs(g: Node3D, x: float, y: float, size: Vector3, m: Material) -> Array:
	var l := pivot(g, Vector3(-x, y, 0))
	var r := pivot(g, Vector3(x, y, 0))
	box(l, size, m, Vector3(0, -size.y * 0.5, 0))
	box(r, size, m, Vector3(0, -size.y * 0.5, 0))
	return [l, r, r, l]

static func _fake_legs(g: Node3D) -> Array:
	var p := pivot(g, Vector3.ZERO)
	return [p, p, p, p]

## Trogg: kambur, gri-mavi derili, sopalı. ice: buz kristalleri (Grik'nir)
static func make_trogg(ice: bool = false) -> Node3D:
	var g := Node3D.new()
	var skin = mat(Color.html("7f8a96") if ice else Color.html("8a7f6a"), 0.0, 0.9)
	var dk = mat(Color.html("4a525c") if ice else Color.html("5a5040"), 0.0, 0.9)
	var wood = mat(Color.html("5a3b24"), 0.0, 0.9)
	var eye = mat(Color.html("ffe060"), 0.0, 0.5, Color.html("ffc020"), 1.5)
	var crys = mat(Color.html("9fe4ff"), 0.0, 0.3, Color.html("60c8ff"), 1.6)
	box(g, Vector3(0.9, 0.9, 0.6), skin, Vector3(0, 1.15, 0))
	box(g, Vector3(0.8, 0.5, 0.55), skin, Vector3(0, 1.7, 0.18))
	box(g, Vector3(0.55, 0.45, 0.5), skin, Vector3(0, 1.85, 0.5))
	box(g, Vector3(0.4, 0.14, 0.12), dk, Vector3(0, 1.72, 0.76))
	for sd in [-1.0, 1.0]:
		sph(g, 0.05, eye, Vector3(sd * 0.14, 1.98, 0.76))
		box(g, Vector3(0.28, 0.9, 0.3), skin, Vector3(sd * 0.6, 1.1, 0.1))
		if ice:
			cone(g, 0.1, 0.5, crys, Vector3(sd * 0.5, 1.9, -0.1), 5)
	var bone := mat(Color.html("e8dcc0"), 0.0, 0.8)
	var fur := mat(Color.html("6a5a44"), 0.0, 0.95)
	box(g, Vector3(1.0, 0.34, 0.66), fur, Vector3(0, 0.78, 0))
	box(g, Vector3(0.9, 0.12, 0.64), dk, Vector3(0, 0.96, 0))
	for sd in [-1.0, 1.0]:
		cone(g, 0.06, 0.28, bone, Vector3(sd * 0.17, 1.62, 0.78), 5).rotation.x = -0.6
		sph(g, 0.14, fur, Vector3(sd * 0.55, 1.62, 0.0))
	for k in 5:
		cone(g, 0.12, 0.34, fur, Vector3(0, 1.9 - k * 0.0, -0.1 - k * 0.1), 4).rotation.x = -0.9 - k * 0.05
	var arm := pivot(g, Vector3(0.62, 1.5, 0.1))
	cyl(arm, 0.06, 0.1, 1.3, wood, Vector3(0, -0.4, 0.4), 6).rotation.x = 1.2
	sph(arm, 0.2, dk, Vector3(0, -0.6, 0.95))
	for k in 3:
		cone(arm, 0.04, 0.2, bone, Vector3(0.12 - k * 0.12, -0.6, 1.12), 4).rotation.x = 1.2
	g.set_meta("legs", _biped_legs(g, 0.25, 0.8, Vector3(0.3, 0.8, 0.34), dk))
	_collapse(g)
	return g

static func make_ogre() -> Node3D:
	var g := Node3D.new()
	var skin = mat(Color.html("a07a58"), 0.0, 0.9)
	var dk = mat(Color.html("5a3a24"), 0.0, 0.9)
	var cloth = mat(Color.html("6a3a2a"), 0.0, 0.95)
	var eye = mat(Color.html("ffcf40"), 0.0, 0.5, Color.html("ff9000"), 1.2)
	var wood = mat(Color.html("4a3020"), 0.0, 0.9)
	var iron = mat(Color.html("55606c"), 0.6, 0.4)
	box(g, Vector3(1.5, 1.5, 0.95), skin, Vector3(0, 1.7, 0))
	box(g, Vector3(1.55, 0.5, 1.0), cloth, Vector3(0, 1.05, 0))
	box(g, Vector3(0.7, 0.65, 0.65), skin, Vector3(0, 2.75, 0.1))
	box(g, Vector3(0.5, 0.16, 0.12), dk, Vector3(0, 2.62, 0.45))
	var tusk := mat(Color.html("efe6cc"), 0.0, 0.7)
	box(g, Vector3(1.6, 0.16, 1.04), dk, Vector3(0, 1.3, 0))
	box(g, Vector3(0.24, 0.24, 0.06), mat(Color.html("d0a840"), 0.7, 0.3), Vector3(0, 1.3, 0.54))
	for k in 5:
		box(g, Vector3(0.12, 0.12, 0.08), tusk, Vector3(-0.2 + k * 0.1, 2.5, 0.43))
	for sd in [-1.0, 1.0]:
		cone(g, 0.07, 0.4, tusk, Vector3(sd * 0.2, 2.65, 0.45), 5).rotation.x = -0.5
		cone(g, 0.12, 0.5, iron, Vector3(sd * 0.95, 2.78, 0), 5)
		sph(g, 0.06, eye, Vector3(sd * 0.18, 2.88, 0.43))
		sph(g, 0.34, skin, Vector3(sd * 0.95, 2.35, 0), Vector3(1, 0.9, 1))
		box(g, Vector3(0.38, 1.3, 0.42), skin, Vector3(sd * 1.05, 1.6, 0.1))
	var arm := pivot(g, Vector3(1.05, 2.1, 0.1))
	cyl(arm, 0.1, 0.18, 1.8, wood, Vector3(0, -0.2, 0.7), 6).rotation.x = 1.1
	box(arm, Vector3(0.5, 0.5, 0.5), iron, Vector3(0, -0.8, 1.45))
	g.set_meta("legs", _biped_legs(g, 0.42, 1.0, Vector3(0.5, 1.0, 0.5), dk))
	_collapse(g)
	return g

## Gnoll: kamburlu, tüylü. big: Hogger
static func make_gnoll(big: bool = false) -> Node3D:
	var g := Node3D.new()
	var fur = mat(Color.html("9a6a3a") if big else Color.html("8a7050"), 0.0, 0.95)
	var dk = mat(Color.html("4a3220"), 0.0, 0.95)
	var lt = mat(Color.html("c8a878"), 0.0, 0.95)
	var eye = mat(Color.html("ff5030"), 0.0, 0.5, Color.html("ff2000"), 1.5)
	var cloth = mat(Color.html("7a2a2a") if not big else Color.html("3a5a8a"), 0.0, 0.95)
	var iron = mat(Color.html("8a919c"), 0.6, 0.4)
	box(g, Vector3(0.7, 0.8, 0.5), fur, Vector3(0, 1.1, 0))
	box(g, Vector3(0.72, 0.3, 0.52), cloth, Vector3(0, 0.75, 0))
	box(g, Vector3(0.55, 0.45, 0.5), fur, Vector3(0, 1.65, 0.25))
	box(g, Vector3(0.28, 0.24, 0.4), lt, Vector3(0, 1.55, 0.65))
	box(g, Vector3(0.1, 0.08, 0.08), dk, Vector3(0, 1.58, 0.86))
	var tooth := mat(Color.html("f0e8d4"), 0.0, 0.7)
	for k in 4:
		box(g, Vector3(0.03, 0.07, 0.03), tooth, Vector3(-0.09 + k * 0.06, 1.44, 0.8))
	for k in 5:
		cone(g, 0.08, 0.35, dk, Vector3(0, 1.95 - k * 0.12, 0.0 - k * 0.07), 4).rotation.x = -0.4 - k * 0.15
	box(g, Vector3(0.74, 0.08, 0.54), iron, Vector3(0, 0.95, 0))
	for sd in [-1.0, 1.0]:
		sph(g, 0.04, eye, Vector3(sd * 0.14, 1.78, 0.5))
		cone(g, 0.1, 0.3, dk, Vector3(sd * 0.2, 2.0, 0.15), 4)
		box(g, Vector3(0.2, 0.75, 0.22), fur, Vector3(sd * 0.48, 1.05, 0.1))
	var arm := pivot(g, Vector3(0.5, 1.4, 0.1))
	box(arm, Vector3(0.1, 0.9, 0.18), iron, Vector3(0, -0.5, 0.55)).rotation.x = 1.1
	g.set_meta("legs", _biped_legs(g, 0.2, 0.75, Vector3(0.24, 0.75, 0.28), dk))
	_collapse(g)
	return g

## Alev Oğlu: ateşli küçük yaratık
static func make_ember() -> Node3D:
	var g := Node3D.new()
	var core = mat(Color.html("ffb030"), 0.0, 0.5, Color.html("ff7010"), 3.0)
	var shell = mat(Color.html("3a1a10"), 0.0, 0.9)
	sph(g, 0.5, core, Vector3(0, 1.0, 0), Vector3(1, 1.2, 1))
	cone(g, 0.3, 0.8, core, Vector3(0, 1.9, 0), 6)
	for sd in [-1.0, 1.0]:
		box(g, Vector3(0.25, 0.7, 0.25), shell, Vector3(sd * 0.5, 0.9, 0))
	var light := OmniLight3D.new()
	light.light_color = Color("ff8030")
	light.omni_range = 5.0
	light.light_energy = 1.2
	light.position = Vector3(0, 1.0, 0)
	g.add_child(light)
	g.set_meta("legs", _biped_legs(g, 0.2, 0.6, Vector3(0.28, 0.6, 0.28), shell))
	_collapse(g)
	return g

## Ragnaros: lavdan yükselen dev gövde, çekiç
static func make_ragnaros() -> Node3D:
	var g := Node3D.new()
	var rock = mat(Color.html("2a1a14"), 0.0, 0.9)
	var fire = mat(Color.html("ff7a1f"), 0.0, 0.5, Color.html("ff5a00"), 3.2)
	var hot = mat(Color.html("ffd060"), 0.0, 0.4, Color.html("ffb020"), 4.0)
	cyl(g, 2.6, 3.0, 3.0, rock, Vector3(0, 1.0, 0), 16)
	cyl(g, 2.2, 2.6, 1.0, fire, Vector3(0, 2.4, 0), 16)
	box(g, Vector3(3.8, 3.0, 2.2), rock, Vector3(0, 4.4, 0))
	box(g, Vector3(2.2, 2.2, 0.2), fire, Vector3(0, 4.4, 1.1))
	sph(g, 1.2, rock, Vector3(0, 6.4, 0.2), Vector3(1, 1.0, 1))
	for sd in [-1.0, 1.0]:
		sph(g, 0.22, hot, Vector3(sd * 0.45, 6.5, 1.15))
		sph(g, 1.0, rock, Vector3(sd * 2.4, 5.6, 0), Vector3(1, 0.8, 1))
		box(g, Vector3(0.9, 3.4, 0.9), rock, Vector3(sd * 2.7, 3.8, 0.3))
		cone(g, 0.3, 1.4, fire, Vector3(sd * 0.7, 7.5, 0), 5)
	cone(g, 0.5, 2.0, hot, Vector3(0, 7.7, 0), 5)
	var arm := pivot(g, Vector3(2.7, 5.4, 0.3))
	cyl(arm, 0.18, 0.2, 4.0, rock, Vector3(0, 0.6, 1.0), 6).rotation.x = 0.5
	box(arm, Vector3(1.6, 1.4, 1.6), fire, Vector3(0, 2.4, 2.0))
	var light := OmniLight3D.new()
	light.light_color = Color("ff7a30")
	light.omni_range = 26.0
	light.light_energy = 3.5
	light.position = Vector3(0, 5.0, 2.0)
	g.add_child(light)
	g.set_meta("legs", _fake_legs(g))
	_collapse(g)
	return g


## Murloc: balık yüzlü, iri gözlü, yüzgeçli. shaman: mor tenli, asalı
static func make_murloc(shaman: bool = false) -> Node3D:
	var g := Node3D.new()
	var skin = mat(Color.html("5a6fa8") if shaman else Color.html("4f9aa8"), 0.0, 0.7)
	var belly = mat(Color.html("d8d4a8"), 0.0, 0.8)
	var fin = mat(Color.html("a05aa8") if shaman else Color.html("e0a040"), 0.0, 0.7)
	var eye = mat(Color.html("ffe060"), 0.0, 0.4, Color.html("ffd030"), 0.8)
	var dk = mat(Color.html("20282e"), 0.0, 0.8)
	box(g, Vector3(0.5, 0.62, 0.34), skin, Vector3(0, 0.98, 0))
	box(g, Vector3(0.36, 0.45, 0.06), belly, Vector3(0, 0.98, 0.18))
	sph(g, 0.3, skin, Vector3(0, 1.52, 0.05), Vector3(1.0, 0.9, 1.1))
	box(g, Vector3(0.34, 0.14, 0.2), skin, Vector3(0, 1.4, 0.34))
	box(g, Vector3(0.3, 0.04, 0.12), dk, Vector3(0, 1.38, 0.42))
	for s in [-1.0, 1.0]:
		sph(g, 0.1, eye, Vector3(s * 0.22, 1.62, 0.2))
		sph(g, 0.04, dk, Vector3(s * 0.23, 1.62, 0.29))
		var arm := box(g, Vector3(0.14, 0.5, 0.14), skin, Vector3(s * 0.34, 0.95, 0.05))
		arm.rotation.z = s * 0.2
		var f := cone(g, 0.09, 0.4, fin, Vector3(s * 0.16, 1.9, -0.05), 4)
		f.rotation.z = s * 0.4
	var fb := cone(g, 0.18, 0.5, fin, Vector3(0, 1.65, -0.3), 4)
	fb.rotation.x = -0.9
	var tl := cone(g, 0.12, 0.45, fin, Vector3(0, 0.62, -0.32), 4)
	tl.rotation.x = -2.0
	if shaman:
		cyl(g, 0.04, 0.04, 1.7, mat(Color.html("5a3a20"), 0.0, 0.9), Vector3(0.5, 0.95, 0.3), 6)
		sph(g, 0.14, mat(Color.html("b070ff"), 0.0, 0.4, Color.html("9a50ff"), 3.0), Vector3(0.5, 1.9, 0.3))
	else:
		var sp := cyl(g, 0.035, 0.035, 1.6, mat(Color.html("6a4a2a"), 0.0, 0.9), Vector3(0.5, 0.95, 0.3), 6)
		sp.rotation.x = 0.0
		cone(g, 0.07, 0.3, mat(Color.html("c8d0d8"), 0.7, 0.4), Vector3(0.5, 1.9, 0.3), 5)
	g.set_meta("legs", _biped_legs(g, 0.13, 0.7, Vector3(0.16, 0.7, 0.2), skin))
	_collapse(g)
	return g

## Timsah: uzun gövdeli, sivri burunlu bataklık yaratığı
static func make_croc(big: bool = false) -> Node3D:
	var g := Node3D.new()
	var hide_c = mat(Color.html("6a5a2a") if big else Color.html("4f6e3a"), 0.0, 0.9)
	var dk = mat(Color.html("3a4a28") if not big else Color.html("463a1c"), 0.0, 0.9)
	var belly = mat(Color.html("c8c08a"), 0.0, 0.9)
	var eye = mat(Color.html("ffcf3a"), 0.0, 0.5, Color.html("ff9a00"), 1.2)
	var tooth = mat(Color.html("f4f0dc"), 0.0, 0.6)
	box(g, Vector3(0.85, 0.5, 1.9), hide_c, Vector3(0, 0.55, 0))
	box(g, Vector3(0.6, 0.12, 1.5), belly, Vector3(0, 0.3, 0.1))
	box(g, Vector3(0.62, 0.34, 0.9), hide_c, Vector3(0, 0.62, 1.2))
	box(g, Vector3(0.44, 0.2, 0.9), hide_c, Vector3(0, 0.55, 1.85))
	box(g, Vector3(0.4, 0.1, 0.85), belly, Vector3(0, 0.4, 1.85))
	for s in [-1.0, 1.0]:
		sph(g, 0.09, eye, Vector3(s * 0.2, 0.86, 1.3))
		for k in 3:
			cone(g, 0.025, 0.1, tooth, Vector3(s * 0.19, 0.46, 1.6 + k * 0.28), 4).rotation.x = PI
	for k in 6:
		var sc_ := cone(g, 0.09, 0.2, dk, Vector3(0, 0.86, 0.7 - k * 0.32), 4)
		sc_.scale = Vector3(1, 1, 1.2)
	var t1 := box(g, Vector3(0.5, 0.32, 1.0), hide_c, Vector3(0, 0.5, -1.35))
	t1.rotation.x = 0.1
	var t2 := cone(g, 0.22, 1.1, hide_c, Vector3(0, 0.45, -2.2), 5)
	t2.rotation.x = -PI / 2.0 - 0.1
	g.set_meta("legs", _legs(g, [[-0.5, 0.65, 0.4], [0.5, 0.65, 0.4], [-0.5, -0.65, 0.4], [0.5, -0.65, 0.4]], Vector3(0.2, 0.4, 0.26), dk))
	_collapse(g)
	return g

## Taş Golem: yontulmamış granit bloklardan, parlayan göz ve çatlaklı dev
static func make_golem(big: bool = false) -> Node3D:
	var g := Node3D.new()
	var rock = mat(Color.html("5a5660") if not big else Color.html("4a4650"), 0.0, 0.95)
	var rock2 = mat(Color.html("6e6a74"), 0.0, 0.95)
	var dk = mat(Color.html("34303a"), 0.0, 0.95)
	var glow = mat(Color.html("ff8a2a"), 0.0, 0.5, Color.html("ff6a10"), 2.6)
	box(g, Vector3(1.3, 1.3, 0.9), rock, Vector3(0, 1.75, 0))
	box(g, Vector3(0.7, 0.9, 0.5), glow, Vector3(0, 1.7, 0.4)).scale = Vector3(1, 1, 0.12)
	box(g, Vector3(1.6, 0.5, 1.0), rock2, Vector3(0, 2.5, 0))
	box(g, Vector3(0.6, 0.5, 0.55), rock, Vector3(0, 2.95, 0.1))
	for s in [-1.0, 1.0]:
		sph(g, 0.07, glow, Vector3(s * 0.15, 3.0, 0.4))
		box(g, Vector3(0.5, 1.2, 0.55), rock2, Vector3(s * 1.05, 1.9, 0.05))
		box(g, Vector3(0.6, 0.55, 0.65), dk, Vector3(s * 1.05, 1.15, 0.1))
		var sp := cone(g, 0.18, 0.6, dk, Vector3(s * 0.6, 2.9, -0.2), 4)
		sp.rotation.z = -s * 0.4
	g.set_meta("legs", _biped_legs(g, 0.4, 1.1, Vector3(0.55, 1.1, 0.6), dk))
	_collapse(g)
	return g

## Mağara Örümceği: yassı gövde, sekiz bacak
static func make_spider() -> Node3D:
	var g := Node3D.new()
	var body = mat(Color.html("2a2430"), 0.0, 0.8)
	var mark = mat(Color.html("8a2a3a"), 0.0, 0.6)
	var eye = mat(Color.html("ff3a3a"), 0.0, 0.4, Color.html("ff2020"), 2.2)
	var fang = mat(Color.html("d8d0c0"), 0.0, 0.6)
	sph(g, 0.5, body, Vector3(0, 0.55, -0.45), Vector3(1, 0.85, 1.3))
	sph(g, 0.3, mark, Vector3(0, 0.78, -0.55), Vector3(1.2, 0.5, 1.2))
	sph(g, 0.3, body, Vector3(0, 0.5, 0.35))
	for s in [-1.0, 1.0]:
		for k in 2:
			sph(g, 0.05, eye, Vector3(s * (0.09 + k * 0.08), 0.62 + k * 0.05, 0.6))
		cone(g, 0.04, 0.2, fang, Vector3(s * 0.1, 0.3, 0.62), 4).rotation.x = PI
	var defs: Array = []
	for k in 4:
		var zz := 0.4 - k * 0.38
		defs.append([-0.4, zz, 0.55])
		defs.append([0.4, zz, 0.55])
	var legs: Array = []
	for d in defs:
		var l := pivot(g, Vector3(d[0], d[2], d[1]))
		var side := -1.0 if d[0] < 0.0 else 1.0
		var up := box(l, Vector3(0.7, 0.07, 0.07), body, Vector3(side * 0.35, 0.05, 0))
		up.rotation.z = side * 0.35
		var lo := box(l, Vector3(0.07, 0.55, 0.07), body, Vector3(side * 0.78, -0.2, 0))
		lo.rotation.z = side * 0.15
		legs.append(l)
	g.set_meta("legs", [legs[0], legs[3], legs[4], legs[7]])
	_collapse(g)
	return g

## Bataklık Canavarı: yosun kaplı, kambur taş-çamur dev
static func make_bogbeast() -> Node3D:
	var g := Node3D.new()
	var mud = mat(Color.html("5a5a3a"), 0.0, 0.95)
	var moss = mat(Color.html("4f7a34"), 0.0, 0.95)
	var dk = mat(Color.html("3a3a26"), 0.0, 0.95)
	var eye = mat(Color.html("c8ff60"), 0.0, 0.4, Color.html("a0ff30"), 2.5)
	box(g, Vector3(1.1, 1.2, 0.8), mud, Vector3(0, 1.6, 0))
	box(g, Vector3(1.3, 0.4, 0.9), moss, Vector3(0, 2.25, -0.05))
	sph(g, 0.34, mud, Vector3(0, 2.45, 0.35), Vector3(1.0, 0.9, 1.0))
	for s in [-1.0, 1.0]:
		sph(g, 0.07, eye, Vector3(s * 0.14, 2.5, 0.64))
		box(g, Vector3(0.38, 1.1, 0.4), mud, Vector3(s * 0.8, 1.7, 0.1))
		sph(g, 0.3, moss, Vector3(s * 0.8, 2.25, 0.05))
		box(g, Vector3(0.4, 0.4, 0.45), dk, Vector3(s * 0.8, 1.05, 0.2))
	for k in 5:
		var tu := cone(g, 0.16, 0.5, moss, Vector3(-0.4 + k * 0.2, 2.5, -0.35), 5)
		tu.rotation.x = -0.3
	g.set_meta("legs", _biped_legs(g, 0.3, 1.05, Vector3(0.4, 1.05, 0.45), dk))
	_collapse(g)
	return g

## Kar Elementali: buzdan yontulmuş, parlayan çekirdekli
static func make_frost() -> Node3D:
	var g := Node3D.new()
	var ice = mat(Color.html("a8d8f0"), 0.1, 0.25, Color.html("5ab0ff"), 0.6)
	var core = mat(Color.html("e8faff"), 0.0, 0.3, Color.html("9ae0ff"), 3.0)
	sph(g, 0.45, ice, Vector3(0, 1.0, 0), Vector3(1, 1.3, 1))
	sph(g, 0.22, core, Vector3(0, 1.05, 0.1))
	cone(g, 0.22, 0.7, ice, Vector3(0, 1.95, 0), 5)
	for sd in [-1.0, 1.0]:
		var sh := cone(g, 0.18, 0.6, ice, Vector3(sd * 0.55, 1.35, 0), 5)
		sh.rotation.z = -sd * 0.5
		box(g, Vector3(0.22, 0.7, 0.22), ice, Vector3(sd * 0.55, 0.8, 0))
	var light := OmniLight3D.new()
	light.light_color = Color("80c8ff")
	light.omni_range = 5.0
	light.light_energy = 0.9
	light.position = Vector3(0, 1.0, 0)
	g.add_child(light)
	g.set_meta("legs", _biped_legs(g, 0.2, 0.6, Vector3(0.26, 0.6, 0.26), ice))
	_collapse(g)
	return g

## İskelet: kemik renkli, paslı kılıçlı
static func make_skeleton() -> Node3D:
	var g := make_dwarf({"skin": Color("d8d2bc"), "metal": Color("8a8478"), "cloth": Color("5a5448"), "beard": Color("d8d2bc"), "helm": false, "prop": "axe"})
	var eye = mat(Color.html("60ff90"), 0.0, 0.4, Color.html("40ff80"), 2.5)
	for sd in [-1.0, 1.0]:
		sph(g, 0.04, eye, Vector3(sd * 0.1, 1.62, 0.2))
	_collapse(g)
	return g
