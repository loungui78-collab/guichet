extends Node3D
# GUICHET 3D, version enrichie (Godot 4.x). Même protocole WebSocket que la version 2D :
# bridge.py reste inchangé. Scène : un seul nœud racine Node3D avec ce script.
#
# Commandes :
#   clic gauche      choisir un habitant (sa pensée s'affiche)
#   clic droit + glisser   tourner la caméra
#   molette          zoom
#   ZQSD / WASD / flèches  déplacer la vue
#   F  suivre l'habitant choisi     V  rotation automatique
#   C  afficher/masquer les conversations     G  qualité graphique (haute / légère)

const URL := "ws://localhost:8765"
const N := 20
const RESERVE_MAX := 50000.0
const ECHELLE := 0.05            # 1 pixel de l'ancienne version 2D = 0,05 unité 3D
const CAISSE_Z := -14.0
const AGENCE_Z := -4.0
const AG_X := {"bourg": 200.0, "marche": 576.0, "zone_artisanale": 952.0}
const AG_NOM := {"bourg": "Bourg", "marche": "Marché", "zone_artisanale": "Zone artisanale"}
const PROFILS := ["Boulangère", "Retraité", "Entrepreneur", "Commerçant"]
const PRENOMS := ["Fatima", "Youssef", "Khadija", "Omar", "Aïcha", "Hassan", "Samira", "Mehdi",
	"Nadia", "Karim", "Laila", "Rachid", "Salma", "Amine", "Houda", "Saïd", "Imane", "Driss", "Zineb", "Anas"]

var CORPS_COL := [Color(0.9, 0.55, 0.2), Color(0.5, 0.5, 0.75), Color(0.2, 0.7, 0.8), Color(0.45, 0.65, 0.35)]
var PEAU_COL := [Color(0.96, 0.8, 0.65), Color(0.8, 0.6, 0.45), Color(0.6, 0.42, 0.3), Color(0.9, 0.72, 0.55)]


class Citoyen:
	var idx := 0
	var pos := Vector2.ZERO
	var cible := Vector2.ZERO
	var etat := "flane"
	var pause := 0.0
	var marche := false
	var a_retire := false
	var va_parler := false
	var phase := 0.0
	var humeur := 0.2
	var bulle := ""
	var bulle_t := 0.0
	var conv := ""
	var conv_t := 0.0
	var conv_caisse := false
	var propos := ""
	var decision = null
	var ag := "marche"
	var file_t := 0.0
	var angle := 0.0
	var swing := 0.0
	var racine: Node3D
	var buste: Node3D
	var tete_mat: StandardMaterial3D
	var piece: MeshInstance3D
	var etiq_conv: Label3D
	var etiq_bulle: Label3D
	var jambe_g: Node3D
	var jambe_d: Node3D
	var bras_g: Node3D
	var bras_d: Node3D

	func reset(r: RandomNumberGenerator, i: int):
		idx = i
		pos = Vector2(r.randf_range(60, 1090), r.randf_range(445, 620))
		cible = pos
		etat = "flane"
		pause = 0.0
		marche = false
		a_retire = false
		va_parler = false
		phase = r.randf_range(0.0, 6.28)
		humeur = 0.2
		bulle = ""
		bulle_t = 0.0
		conv = ""
		conv_t = 0.0
		conv_caisse = false
		propos = ""
		decision = null
		ag = "marche"
		file_t = 0.0


class Graphique extends Control:
	var valeurs: Array = []
	var courant := 0

	func _draw():
		var mx := 1
		for v in valeurs:
			mx = maxi(mx, int(v))
		for k in range(valeurs.size()):
			var h: float = 56.0 * float(valeurs[k]) / float(mx)
			var col := Color(1.0, 0.45, 0.35) if k == courant else Color(0.95, 0.8, 0.3)
			draw_rect(Rect2(k * 11.0, 62.0 - h, 9, h), col)


var ws := WebSocketPeer.new()
var rng := RandomNumberGenerator.new()
var essai := 0.0
var tps := 0.0
var dt := 0.016
var cle_run := ""
var temps := 0
var reserves := RESERVE_MAX
var pan := 0.0
var shake := 0.0
var effondre := false
var gens: Array[Citoyen] = []
var queues := {}
var pieces: Array = []
var par_jour: Array = []
var nb_retraits := 0
var nb_messages := 0
var selection := -1
var une_source := ""
var une_texte := ""
var une_biais := ""
var une_t := 0.0
var fil: Array = []
var fil_visible := true
var suivre := false
var orbite_auto := false
var qualite_haute := true

# 3D
var cam: Camera3D
var cible_cam := Vector3(0, 2.0, -1.0)
var cible_lisse := Vector3(0, 2.0, -1.0)
var yaw := 0.0
var pitch := 0.42
var dist := 34.0
var env: Environment
var ciel: ProceduralSkyMaterial
var soleil: DirectionalLight3D
var sol_mat: StandardMaterial3D
var place_mat: StandardMaterial3D
var eau_mat: StandardMaterial3D
var nuage_mat: StandardMaterial3D
var mat_lampe: StandardMaterial3D
var mat_fen: StandardMaterial3D
var lampes_lumieres: Array[OmniLight3D] = []
var couches: Array[MeshInstance3D] = []
var bandeau: Node3D
var fermes: Array[Node3D] = []
var drapeau_mat: StandardMaterial3D
var jets: Array[MeshInstance3D] = []
var fontaine_noeud: Node3D
var pluie: GPUParticles3D
var anneau: MeshInstance3D
var cache_mat := {}
var teintables: Array[StandardMaterial3D] = []
var nuages: Array[Node3D] = []
var oiseaux: Array = []
var pales: Node3D
var aiguille_g: MeshInstance3D

# HUD
var hud_etat: Label
var hud_stats: Label
var hud_reserves: Label
var barre_reserves: ColorRect
var hud_pensee: Label
var hud_presse_fond: Panel
var hud_presse_entete: ColorRect
var hud_presse_titre: Label
var hud_presse_texte: Label
var hud_fil_fond: Panel
var hud_fil: RichTextLabel
var graphique: Graphique


# ---------------------------------------------------------------- utilitaires

func w(p: Vector2, y := 0.0) -> Vector3:
	return Vector3((p.x - 576.0) * ECHELLE, y, (p.y - 420.0) * ECHELLE)


func mat_u(couleur: Color, emission := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = couleur
	m.roughness = 0.85
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = couleur
		m.emission_energy_multiplier = emission
	return m


func mat(couleur: Color, emission := 0.0) -> StandardMaterial3D:
	var cle := "%s|%s" % [couleur.to_html(true), str(emission)]
	if cache_mat.has(cle):
		return cache_mat[cle]
	var m := mat_u(couleur, emission)
	cache_mat[cle] = m
	return m


func mat_tex(tex: Texture2D, echelle: Vector2, rugosite := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.uv1_scale = Vector3(echelle.x, echelle.y, 1.0)
	m.roughness = rugosite
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func boite(parent: Node, taille: Vector3, pos: Vector3, couleur: Color, emission := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = taille
	m.mesh = b
	m.material_override = mat(couleur, emission)
	m.position = pos
	parent.add_child(m)
	return m


func cylindre(parent: Node, rayon: float, haut: float, pos: Vector3, couleur: Color, emission := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = rayon
	c.bottom_radius = rayon
	c.height = haut
	c.radial_segments = 24
	c.rings = 1
	m.mesh = c
	m.material_override = mat(couleur, emission)
	m.position = pos
	parent.add_child(m)
	return m


func cone(parent: Node, rayon: float, haut: float, pos: Vector3, couleur: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = rayon
	c.height = haut
	c.radial_segments = 20
	c.rings = 1
	m.mesh = c
	m.material_override = mat(couleur)
	m.position = pos
	parent.add_child(m)
	return m


func sphere(parent: Node, rayon: float, pos: Vector3, couleur: Color, emission := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = rayon
	s.height = rayon * 2.0
	s.radial_segments = 20
	s.rings = 10
	m.mesh = s
	m.material_override = mat(couleur, emission)
	m.position = pos
	parent.add_child(m)
	return m


func prisme(parent: Node, taille: Vector3, pos: Vector3, couleur: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var p := PrismMesh.new()
	p.size = taille
	m.mesh = p
	m.material_override = mat(couleur)
	m.position = pos
	parent.add_child(m)
	return m


func etiquette3d(parent: Node3D, pos: Vector3, taille: int, pixel: float) -> Label3D:
	var l := Label3D.new()
	l.position = pos
	l.font_size = taille
	l.pixel_size = pixel
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.9)
	parent.add_child(l)
	return l


func route(a: Vector3, b: Vector3, largeur := 2.0):
	var d := b - a
	var longueur := Vector2(d.x, d.z).length()
	var r := boite(self, Vector3(largeur, 0.08, longueur), (a + b) / 2.0, Color(0.8, 0.72, 0.55))
	r.rotation.y = atan2(d.x, d.z)


func multi(mesh: Mesh, trs: Array, cols: Array, ombre := true) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = trs.size()
	for i in range(trs.size()):
		mm.set_instance_transform(i, trs[i])
		mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.85
	mi.material_override = m
	teintables.append(m)
	if not ombre:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func trf(pos: Vector3, echelle: Vector3, angle := 0.0) -> Transform3D:
	var b := Basis(Vector3.UP, angle).scaled(echelle)
	return Transform3D(b, pos)


# ---------------------------------------------------------------- textures

func tex_herbe() -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	for y in range(256):
		for x in range(256):
			var g := 0.78 + 0.22 * rng.randf()
			if (floori(x / 64.0) + floori(y / 64.0)) % 2 == 0:
				g *= 0.95
			if rng.randf() < 0.01:
				g *= 1.2
			img.set_pixel(x, y, Color(0.45 * g, 0.74 * g, 0.34 * g))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func tex_pave() -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	for y in range(256):
		var rang := floori(y / 32.0)
		for x in range(256):
			var xx := (x + (32 if rang % 2 == 1 else 0)) % 64
			var yy := y % 32
			var g := 0.88 + 0.12 * rng.randf()
			if xx < 2 or yy < 2:
				g *= 0.72
			img.set_pixel(x, y, Color(0.88 * g, 0.8 * g, 0.64 * g))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func tex_eau() -> ImageTexture:
	var img := Image.create(128, 128, true, Image.FORMAT_RGB8)
	for y in range(128):
		for x in range(128):
			var v := 0.5 + 0.25 * sin(x * 0.18 + sin(y * 0.11) * 2.0) + 0.15 * sin(y * 0.35 + x * 0.05)
			img.set_pixel(x, y, Color(0.25 + 0.3 * v, 0.5 + 0.3 * v, 0.7 + 0.25 * v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- construction

func _ready():
	rng.seed = 7
	var fen := get_window()
	fen.content_scale_size = Vector2i(1152, 648)
	fen.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	fen.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	get_viewport().msaa_3d = Viewport.MSAA_4X
	RenderingServer.directional_shadow_atlas_set_size(4096, true)
	construire_decor()
	construire_village()
	construire_foret()
	construire_caisse()
	for k in AG_X:
		construire_agence(str(k))
	construire_fontaine()
	construire_mobilier()
	construire_arbres_et_lampes()
	construire_ciel_vivant()
	construire_pluie()
	for i in range(N):
		gens.append(construire_citoyen(i))
	construire_hud()
	reinit()
	placer_camera()
	ws.connect_to_url(URL)


func construire_decor():
	env = Environment.new()
	ciel = ProceduralSkyMaterial.new()
	ciel.sun_angle_max = 30.0
	var sky := Sky.new()
	sky.sky_material = ciel
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.1
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_density = 0.0015
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.06
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.15
	env.adjustment_contrast = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	soleil = DirectionalLight3D.new()
	soleil.rotation_degrees = Vector3(-48, -32, 0)
	soleil.shadow_enabled = true
	soleil.shadow_blur = 1.4
	soleil.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	soleil.directional_shadow_max_distance = 110.0
	add_child(soleil)

	cam = Camera3D.new()
	cam.fov = 58.0
	cam.far = 500.0
	add_child(cam)
	cam.current = true

	# sol (herbe texturée) et place pavée
	var sol := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	sol.mesh = pm
	sol_mat = mat_tex(tex_herbe(), Vector2(130, 130), 1.0)
	sol.material_override = sol_mat
	add_child(sol)
	var place := MeshInstance3D.new()
	var pp := PlaneMesh.new()
	pp.size = Vector2(66, 15)
	place.mesh = pp
	place_mat = mat_tex(tex_pave(), Vector2(17, 4), 0.8)
	place.material_override = place_mat
	place.position = Vector3(0, 0.03, 4.5)
	add_child(place)
	boite(self, Vector3(67, 0.18, 0.4), Vector3(0, 0.06, 12.2), Color(0.7, 0.68, 0.64))
	boite(self, Vector3(67, 0.18, 0.4), Vector3(0, 0.06, -3.0), Color(0.7, 0.68, 0.64))
	route(Vector3(0, 0.05, CAISSE_Z + 5.0), Vector3(0, 0.05, -2.0), 3.0)
	for k in AG_X:
		var x := (float(AG_X[k]) - 576.0) * ECHELLE
		route(Vector3(0, 0.05, CAISSE_Z + 5.0), Vector3(x, 0.05, -2.0), 2.0)
	route(Vector3(0, 0.05, -40.0), Vector3(0, 0.05, -19.0), 3.0)

	# rivière et pont
	var eau := MeshInstance3D.new()
	var ep := PlaneMesh.new()
	ep.size = Vector2(400, 12)
	eau.mesh = ep
	eau_mat = mat_tex(tex_eau(), Vector2(60, 2), 0.15)
	eau_mat.albedo_color = Color(0.75, 0.9, 1.0, 0.88)
	eau_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	eau_mat.metallic = 0.25
	eau.material_override = eau_mat
	eau.position = Vector3(0, 0.06, -40.0)
	eau.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(eau)
	boite(self, Vector3(400, 0.5, 1.2), Vector3(0, 0.1, -33.6), Color(0.55, 0.5, 0.45))
	boite(self, Vector3(400, 0.5, 1.2), Vector3(0, 0.1, -46.4), Color(0.55, 0.5, 0.45))
	boite(self, Vector3(4.0, 0.5, 15.0), Vector3(0, 0.75, -40.0), Color(0.75, 0.72, 0.68))
	for sx in [-1.85, 1.85]:
		boite(self, Vector3(0.3, 0.9, 15.0), Vector3(sx, 1.4, -40.0), Color(0.68, 0.65, 0.6))

	# montagnes enneigées et collines
	for k in range(9):
		var x := -120.0 + k * 30.0
		var h := 24.0 + 12.0 * fposmod(k * 1.7, 2.0)
		var mont := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = h * 0.9
		cm.height = h
		cm.radial_segments = 16
		cm.rings = 1
		mont.mesh = cm
		mont.material_override = mat(Color(0.48, 0.56, 0.7))
		mont.position = Vector3(x, h / 2.0 - 1.0, -105.0)
		add_child(mont)
		var cap := MeshInstance3D.new()
		var cc := CylinderMesh.new()
		cc.top_radius = 0.0
		cc.bottom_radius = h * 0.9 * 0.3 * 1.03
		cc.height = h * 0.3
		cc.radial_segments = 16
		cc.rings = 1
		cap.mesh = cc
		cap.material_override = mat(Color(0.96, 0.98, 1.0))
		cap.position = Vector3(x, h - 1.0 - h * 0.15, -105.0)
		add_child(cap)
	var teintes := [Color(0.35, 0.6, 0.3), Color(0.4, 0.66, 0.32), Color(0.3, 0.55, 0.34), Color(0.45, 0.68, 0.38)]
	for k in range(14):
		var r := rng.randf_range(14.0, 30.0)
		var h := sphere(self, 1.0, Vector3(-130.0 + k * 20.0 + rng.randf_range(-6, 6), 0.0, rng.randf_range(-80.0, -58.0)), teintes[k % 4])
		h.scale = Vector3(r, r * 0.3, r * 0.8)

	# anneau de sélection
	anneau = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.85
	tm.outer_radius = 1.0
	anneau.mesh = tm
	anneau.material_override = mat_u(Color.WHITE, 2.0)
	anneau.visible = false
	add_child(anneau)


func maison(pos: Vector3, larg: float, prof: float, haut: float, mur: Color, toit: Color, yaw: float, detail := true):
	var m := Node3D.new()
	m.position = pos
	m.rotation.y = yaw
	add_child(m)
	boite(m, Vector3(larg, haut, prof), Vector3(0, haut / 2.0, 0), mur)
	boite(m, Vector3(larg + 0.2, 0.35, prof + 0.2), Vector3(0, 0.17, 0), Color(0.6, 0.58, 0.55))
	var hr := haut * 0.6
	prisme(m, Vector3(larg + 0.9, hr, prof + 0.9), Vector3(0, haut + hr / 2.0, 0), toit)
	boite(m, Vector3(0.9, 1.7, 0.12), Vector3(0, 0.85, prof / 2.0 + 0.03), Color(0.36, 0.22, 0.14))
	for sx in [-larg * 0.3, larg * 0.3]:
		var f := boite(m, Vector3(1.0, 1.0, 0.1), Vector3(sx, haut * 0.62, prof / 2.0 + 0.03), Color.WHITE)
		f.material_override = mat_fen
		if detail:
			boite(m, Vector3(0.3, 1.0, 0.12), Vector3(sx - 0.7, haut * 0.62, prof / 2.0 + 0.04), Color(0.3, 0.45, 0.4))
			boite(m, Vector3(0.3, 1.0, 0.12), Vector3(sx + 0.7, haut * 0.62, prof / 2.0 + 0.04), Color(0.3, 0.45, 0.4))
			boite(m, Vector3(1.1, 0.25, 0.3), Vector3(sx, haut * 0.62 - 0.65, prof / 2.0 + 0.12), Color(0.45, 0.3, 0.2))
	if detail:
		boite(m, Vector3(1.4, 0.12, 0.5), Vector3(0, 1.8, prof / 2.0 + 0.2), toit)
		boite(m, Vector3(0.6, 1.6, 0.6), Vector3(larg * 0.28, haut + hr * 0.55, -prof * 0.15), Color(0.5, 0.3, 0.25))


func construire_village():
	mat_fen = mat_u(Color(0.62, 0.82, 0.95))
	var r2 := RandomNumberGenerator.new()
	r2.seed = 21
	var murs := [Color(0.94, 0.86, 0.7), Color(0.95, 0.78, 0.6), Color(0.85, 0.9, 0.95), Color(0.96, 0.9, 0.75), Color(0.9, 0.7, 0.65), Color(0.8, 0.88, 0.78)]
	var toits := [Color(0.55, 0.28, 0.2), Color(0.35, 0.4, 0.55), Color(0.6, 0.32, 0.25), Color(0.3, 0.45, 0.35)]
	for rang in range(2):
		for k in range(3):
			for cote in [-1.0, 1.0]:
				var x: float = cote * (36.0 + k * 11.0 + r2.randf_range(-1.5, 1.5))
				var z := -5.0 - rang * 15.0 + r2.randf_range(-1.5, 1.5)
				maison(Vector3(x, 0.0, z), r2.randf_range(5.5, 7.5), r2.randf_range(4.5, 6.0), r2.randf_range(3.2, 4.4),
					murs[r2.randi() % murs.size()], toits[r2.randi() % toits.size()], r2.randf_range(-0.12, 0.12))
	# petit hameau au fond, de part et d'autre du pont
	for k in range(4):
		for cote in [-1.0, 1.0]:
			var x: float = cote * (10.0 + k * 10.0)
			maison(Vector3(x, 0.0, -29.0 + r2.randf_range(-1.0, 1.0)), r2.randf_range(4.5, 6.0), 4.0, r2.randf_range(2.8, 3.6),
				murs[r2.randi() % murs.size()], toits[r2.randi() % toits.size()], r2.randf_range(-0.1, 0.1), false)
	# moulin
	var mo := Node3D.new()
	mo.position = Vector3(-52.0, 0.0, -30.0)
	add_child(mo)
	var corps := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.4
	cm.bottom_radius = 2.4
	cm.height = 9.0
	cm.radial_segments = 20
	corps.mesh = cm
	corps.material_override = mat(Color(0.95, 0.92, 0.86))
	corps.position = Vector3(0, 4.5, 0)
	mo.add_child(corps)
	cone(mo, 1.9, 2.4, Vector3(0, 10.2, 0), Color(0.6, 0.25, 0.2))
	boite(mo, Vector3(1.0, 1.8, 0.1), Vector3(0, 0.9, 2.35), Color(0.36, 0.22, 0.14))
	pales = Node3D.new()
	pales.position = Vector3(0, 8.4, 2.1)
	mo.add_child(pales)
	for k in range(4):
		var bras := Node3D.new()
		bras.rotation.z = k * PI / 2.0
		pales.add_child(bras)
		boite(bras, Vector3(0.25, 7.0, 0.1), Vector3(0, 3.8, 0), Color(0.45, 0.3, 0.2))
		boite(bras, Vector3(1.3, 4.5, 0.05), Vector3(0.75, 4.6, 0.05), Color(0.97, 0.95, 0.9))
	sphere(pales, 0.35, Vector3.ZERO, Color(0.35, 0.22, 0.15))


func construire_foret():
	var r3 := RandomNumberGenerator.new()
	r3.seed = 11
	var tr_trones: Array = []
	var tr_cimes: Array = []
	var col_cimes: Array = []
	var tr_pins: Array = []
	var col_pins: Array = []
	var tr_troncs_pins: Array = []
	var essais := 0
	while tr_trones.size() + int(tr_pins.size() * 0.5) < 110 and essais < 800:
		essais += 1
		var x := r3.randf_range(-150.0, 150.0)
		var z := r3.randf_range(-78.0, 16.0)
		if z > -2.0 and absf(x) < 44.0:
			continue
		if absf(x) < 30.0 and z > -30.0:
			continue
		if z > -30.0 and z < 2.0 and absf(x) > 32.0 and absf(x) < 85.0:
			continue
		if absf(z + 40.0) < 8.0:
			continue
		var s := r3.randf_range(0.9, 2.0)
		if r3.randf() < 0.4:
			var cp := Color(0.12, 0.38, 0.24).lerp(Color(0.2, 0.5, 0.3), r3.randf())
			tr_troncs_pins.append(trf(Vector3(x, 0.9 * s, z), Vector3(s, s, s)))
			tr_pins.append(trf(Vector3(x, 2.6 * s, z), Vector3(s, s, s)))
			col_pins.append(cp)
			tr_pins.append(trf(Vector3(x, 4.0 * s, z), Vector3(s * 0.72, s * 0.8, s * 0.72)))
			col_pins.append(cp.lightened(0.08))
		else:
			tr_trones.append(trf(Vector3(x, 0.9 * s, z), Vector3(s, s, s)))
			var palette := [Color(0.22, 0.52, 0.28), Color(0.28, 0.6, 0.3), Color(0.35, 0.62, 0.25), Color(0.8, 0.55, 0.2), Color(0.75, 0.3, 0.25)]
			var choix: int = 0 if r3.randf() < 0.7 else r3.randi_range(0, 4)
			tr_cimes.append(trf(Vector3(x, 3.0 * s, z), Vector3(s, s * 1.1, s)))
			col_cimes.append(palette[choix])
	var mt := CylinderMesh.new()
	mt.top_radius = 0.2
	mt.bottom_radius = 0.3
	mt.height = 1.8
	mt.radial_segments = 8
	mt.rings = 1
	var cols_t: Array = []
	for i in range(tr_trones.size()):
		cols_t.append(Color(0.4, 0.27, 0.15))
	multi(mt, tr_trones, cols_t)
	var mc := SphereMesh.new()
	mc.radius = 1.4
	mc.height = 2.8
	mc.radial_segments = 12
	mc.rings = 6
	multi(mc, tr_cimes, col_cimes)
	var mp := CylinderMesh.new()
	mp.top_radius = 0.0
	mp.bottom_radius = 1.5
	mp.height = 2.6
	mp.radial_segments = 10
	mp.rings = 1
	multi(mp, tr_pins, col_pins)
	var cols_tp: Array = []
	for i in range(tr_troncs_pins.size()):
		cols_tp.append(Color(0.35, 0.24, 0.14))
	multi(mt, tr_troncs_pins, cols_tp)


func construire_caisse():
	var c := Node3D.new()
	c.position = Vector3(0, 0, CAISSE_Z)
	add_child(c)
	boite(c, Vector3(19, 0.5, 11), Vector3(0, 0.25, 0.3), Color(0.72, 0.72, 0.76))
	boite(c, Vector3(17, 0.4, 10), Vector3(0, 0.7, 0.3), Color(0.8, 0.8, 0.84))
	boite(c, Vector3(12, 0.3, 1.4), Vector3(0, 0.15, 6.2), Color(0.75, 0.75, 0.79))
	boite(c, Vector3(10, 0.3, 1.0), Vector3(0, 0.45, 5.4), Color(0.78, 0.78, 0.82))
	boite(c, Vector3(14, 6, 7), Vector3(0, 3.9, 0), Color(0.92, 0.88, 0.78))
	for cote in [-1.0, 1.0]:
		boite(c, Vector3(5.0, 4.2, 6.0), Vector3(cote * 9.8, 2.8, -0.2), Color(0.9, 0.85, 0.74))
		prisme(c, Vector3(5.6, 1.6, 6.6), Vector3(cote * 9.8, 5.7, -0.2), Color(0.6, 0.3, 0.25))
		for fz in [-1.5, 1.5]:
			var f := boite(c, Vector3(0.9, 1.5, 0.1), Vector3(cote * 9.8 + fz, 3.0, 2.85), Color.WHITE)
			f.material_override = mat_fen
	for x in [-6.0, -4.2, 4.2, 6.0]:
		cylindre(c, 0.45, 6.0, Vector3(x, 3.9, 3.9), Color(0.98, 0.96, 0.92))
		boite(c, Vector3(1.1, 0.25, 1.1), Vector3(x, 0.95, 3.9), Color(0.9, 0.88, 0.84))
		boite(c, Vector3(1.1, 0.25, 1.1), Vector3(x, 6.95, 3.9), Color(0.9, 0.88, 0.84))
	prisme(c, Vector3(15.5, 2.8, 8.4), Vector3(0, 8.4, 0), Color(0.78, 0.34, 0.3))
	var enseigne := Label3D.new()
	enseigne.text = "CAISSE"
	enseigne.font_size = 120
	enseigne.pixel_size = 0.01
	enseigne.outline_size = 16
	enseigne.position = Vector3(0, 7.55, 4.4)
	c.add_child(enseigne)
	# horloge
	var cad := cylindre(c, 0.95, 0.15, Vector3(0, 9.0, 4.25), Color(0.98, 0.97, 0.92))
	cad.rotation.x = PI / 2.0
	boite(c, Vector3(0.09, 0.6, 0.05), Vector3(0, 9.15, 4.35), Color(0.1, 0.1, 0.12))
	aiguille_g = boite(c, Vector3(0.07, 0.8, 0.05), Vector3(0, 9.0, 4.37), Color(0.1, 0.1, 0.12))
	cylindre(c, 0.05, 1.8, Vector3(0, 10.8, 0), Color(0.3, 0.3, 0.3))
	drapeau_mat = mat_u(Color(0.2, 0.45, 0.85))
	var drap := boite(c, Vector3(1.6, 0.9, 0.05), Vector3(0.85, 11.2, 0), Color.WHITE)
	drap.material_override = drapeau_mat
	# coffre : fond sombre + 10 couches d'or
	boite(c, Vector3(5, 4, 0.2), Vector3(0, 2.9, 3.55), Color(0.1, 0.09, 0.12))
	for k in range(10):
		var col := Color(1.0, 0.82, 0.15) if k % 2 == 0 else Color(0.95, 0.7, 0.1)
		couches.append(boite(c, Vector3(4.4, 0.3, 0.1), Vector3(0, 1.1 + k * 0.36, 3.7), col, 0.3))
	# bandeau de faillite
	bandeau = Node3D.new()
	bandeau.visible = false
	c.add_child(bandeau)
	boite(bandeau, Vector3(13, 1.6, 0.15), Vector3(0, 3.0, 4.5), Color(0.8, 0.1, 0.1))
	var lf := Label3D.new()
	lf.text = "FERMÉE : FAILLITE"
	lf.font_size = 100
	lf.pixel_size = 0.009
	lf.outline_size = 14
	lf.position = Vector3(0, 3.0, 4.62)
	bandeau.add_child(lf)


func construire_agence(k: String):
	var x := (float(AG_X[k]) - 576.0) * ECHELLE
	var a := Node3D.new()
	a.position = Vector3(x, 0, AGENCE_Z)
	add_child(a)
	boite(a, Vector3(8, 3.2, 4), Vector3(0, 1.6, 0), Color(0.94, 0.86, 0.7))
	boite(a, Vector3(8.3, 0.4, 4.3), Vector3(0, 0.2, 0), Color(0.6, 0.58, 0.55))
	prisme(a, Vector3(8.8, 1.8, 4.6), Vector3(0, 4.1, 0), Color(0.55, 0.28, 0.2))
	boite(a, Vector3(1.4, 2.2, 0.1), Vector3(0, 1.1, 2.02), Color(0.33, 0.2, 0.13))
	for sx in [-2.6, 2.6]:
		var f := boite(a, Vector3(1.4, 1.1, 0.1), Vector3(sx, 1.7, 2.02), Color.WHITE)
		f.material_override = mat_fen
		boite(a, Vector3(1.6, 0.25, 0.4), Vector3(sx, 1.0, 2.2), Color(0.45, 0.3, 0.2))
		for fl in range(4):
			var fcs := [Color(0.95, 0.3, 0.35), Color(1.0, 0.85, 0.2), Color(0.95, 0.5, 0.8), Color(1, 1, 1)]
			var fc: Color = fcs[fl]
			sphere(a, 0.12, Vector3(sx - 0.5 + fl * 0.33, 1.2, 2.25), fc)
	boite(a, Vector3(5.6, 0.9, 0.12), Vector3(0, 2.7, 2.03), Color(0.4, 0.26, 0.15))
	# auvent rayé
	for s in range(8):
		var col := Color(0.85, 0.25, 0.25) if s % 2 == 0 else Color(0.97, 0.95, 0.9)
		var rayure := boite(a, Vector3(0.9, 0.08, 1.3), Vector3(-3.15 + s * 0.9, 2.45, 2.65), col)
		rayure.rotation.x = 0.28
	var nom := Label3D.new()
	nom.text = str(AG_NOM[k])
	nom.font_size = 64
	nom.pixel_size = 0.009
	nom.outline_size = 10
	nom.position = Vector3(0, 2.85, 2.12)
	a.add_child(nom)
	var ferme := Node3D.new()
	ferme.visible = false
	a.add_child(ferme)
	var voile := boite(ferme, Vector3(8.2, 3.3, 4.2), Vector3(0, 1.65, 0), Color.WHITE)
	var vm := mat_u(Color(0.15, 0.15, 0.18, 0.75))
	vm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	voile.material_override = vm
	var lfe := Label3D.new()
	lfe.text = "FERMÉ"
	lfe.font_size = 100
	lfe.pixel_size = 0.009
	lfe.outline_size = 12
	lfe.modulate = Color(1, 0.4, 0.4)
	lfe.position = Vector3(0, 1.3, 2.4)
	ferme.add_child(lfe)
	fermes.append(ferme)


func construire_fontaine():
	var centre := w(Vector2(576, 505))
	fontaine_noeud = Node3D.new()
	fontaine_noeud.position = centre
	add_child(fontaine_noeud)
	cylindre(fontaine_noeud, 2.9, 0.55, Vector3(0, 0.27, 0), Color(0.72, 0.7, 0.68))
	cylindre(fontaine_noeud, 2.5, 0.58, Vector3(0, 0.28, 0), Color(0.4, 0.68, 0.85))
	cylindre(fontaine_noeud, 0.25, 1.8, Vector3(0, 1.0, 0), Color(0.78, 0.76, 0.72))
	cylindre(fontaine_noeud, 1.2, 0.2, Vector3(0, 1.8, 0), Color(0.75, 0.73, 0.7))
	cylindre(fontaine_noeud, 1.0, 0.22, Vector3(0, 1.82, 0), Color(0.45, 0.7, 0.88))
	for k in range(8):
		jets.append(sphere(fontaine_noeud, 0.09, Vector3.ZERO, Color(0.7, 0.88, 1.0), 0.6))
	# parterre de fleurs autour de la fontaine et le long de la clôture
	var trs: Array = []
	var cols: Array = []
	var palette := [Color(0.95, 0.25, 0.3), Color(1.0, 0.85, 0.2), Color(0.95, 0.5, 0.8), Color(1, 1, 1), Color(0.6, 0.4, 0.9), Color(1.0, 0.6, 0.2)]
	for k in range(120):
		var ang := rng.randf() * TAU
		var ray := rng.randf_range(3.2, 4.3)
		trs.append(trf(centre + Vector3(cos(ang) * ray, 0.15, sin(ang) * ray), Vector3.ONE * rng.randf_range(0.8, 1.4)))
		cols.append(palette[rng.randi() % palette.size()])
	for k in range(110):
		var x := rng.randf_range(-31.0, 31.0)
		trs.append(trf(Vector3(x, 0.15, 12.5 + rng.randf_range(-0.2, 0.2)), Vector3.ONE * rng.randf_range(0.8, 1.4)))
		cols.append(palette[rng.randi() % palette.size()])
	var fm := SphereMesh.new()
	fm.radius = 0.14
	fm.height = 0.28
	fm.radial_segments = 6
	fm.rings = 3
	multi(fm, trs, cols, false)


func banc(pos: Vector3, yaw: float):
	var b := Node3D.new()
	b.position = pos
	b.rotation.y = yaw
	add_child(b)
	boite(b, Vector3(1.8, 0.12, 0.55), Vector3(0, 0.5, 0), Color(0.55, 0.36, 0.2))
	boite(b, Vector3(1.8, 0.5, 0.08), Vector3(0, 0.85, 0.25), Color(0.55, 0.36, 0.2))
	for sx in [-0.75, 0.75]:
		boite(b, Vector3(0.1, 0.5, 0.5), Vector3(sx, 0.25, 0), Color(0.2, 0.2, 0.24))


func etal(pos: Vector3, yaw: float, tente: Color):
	var e := Node3D.new()
	e.position = pos
	e.rotation.y = yaw
	add_child(e)
	boite(e, Vector3(2.6, 0.9, 1.0), Vector3(0, 0.45, 0), Color(0.6, 0.42, 0.25))
	for sx in [-1.25, 1.25]:
		for sz in [-0.45, 0.45]:
			cylindre(e, 0.05, 2.3, Vector3(sx, 1.15, sz), Color(0.5, 0.35, 0.2))
	for s in range(6):
		var col := tente if s % 2 == 0 else Color(0.97, 0.95, 0.9)
		var r := boite(e, Vector3(0.45, 0.07, 1.5), Vector3(-1.12 + s * 0.45, 2.35, 0.1), col)
		r.rotation.x = 0.2
	var fruits := [Color(0.9, 0.2, 0.2), Color(1.0, 0.6, 0.1), Color(0.4, 0.7, 0.2), Color(1.0, 0.85, 0.2)]
	for k in range(10):
		sphere(e, 0.13, Vector3(-1.0 + k * 0.22, 1.0, rng.randf_range(-0.25, 0.25)), fruits[k % 4])


func construire_mobilier():
	# clôture blanche au premier plan
	var trs: Array = []
	var cols: Array = []
	for k in range(67):
		trs.append(trf(Vector3(-33.0 + k * 1.0, 0.5, 13.3), Vector3.ONE))
		cols.append(Color(0.96, 0.95, 0.92))
	var pm := BoxMesh.new()
	pm.size = Vector3(0.14, 1.0, 0.14)
	multi(pm, trs, cols)
	boite(self, Vector3(67, 0.08, 0.06), Vector3(0, 0.85, 13.3), Color(0.96, 0.95, 0.92))
	boite(self, Vector3(67, 0.08, 0.06), Vector3(0, 0.5, 13.3), Color(0.96, 0.95, 0.92))
	# bancs
	for x in [-22.0, -12.0, 12.0, 22.0]:
		banc(Vector3(x, 0.0, 11.4), PI)
	# marché : étals sur les côtés de la place
	var tentes := [Color(0.85, 0.25, 0.25), Color(0.2, 0.55, 0.7), Color(0.9, 0.6, 0.15)]
	for k in range(3):
		etal(Vector3(-30.0, 0.0, 1.0 + k * 4.2), PI / 2.0, tentes[k])
		etal(Vector3(30.0, 0.0, 1.0 + k * 4.2), -PI / 2.0, tentes[(k + 1) % 3])


func construire_arbres_et_lampes():
	for x in [-26.8, -10.8, 11.2, 26.7]:
		cylindre(self, 0.28, 2.0, Vector3(x, 1.0, -6.5), Color(0.4, 0.27, 0.15))
		sphere(self, 1.6, Vector3(x, 3.2, -6.5), Color(0.22, 0.52, 0.28))
		sphere(self, 1.05, Vector3(x - 0.9, 2.5, -6.5), Color(0.25, 0.58, 0.3))
		sphere(self, 1.05, Vector3(x + 0.9, 2.5, -6.5), Color(0.25, 0.58, 0.3))
	mat_lampe = mat_u(Color(1.0, 0.95, 0.7), 0.6)
	for x in [-24.0, -14.0, -5.0, 5.0, 14.0, 24.0]:
		cylindre(self, 0.09, 3.8, Vector3(x, 1.9, 11.0), Color(0.2, 0.2, 0.25))
		cylindre(self, 0.22, 0.3, Vector3(x, 0.15, 11.0), Color(0.25, 0.25, 0.3))
		var l := sphere(self, 0.32, Vector3(x, 3.95, 11.0), Color.WHITE)
		l.material_override = mat_lampe
		var o := OmniLight3D.new()
		o.position = Vector3(x, 3.7, 11.0)
		o.omni_range = 10.0
		o.light_energy = 0.0
		o.light_color = Color(1.0, 0.9, 0.6)
		add_child(o)
		lampes_lumieres.append(o)


func construire_ciel_vivant():
	nuage_mat = mat_u(Color.WHITE)
	nuage_mat.roughness = 1.0
	for k in range(10):
		var n := Node3D.new()
		n.position = Vector3(rng.randf_range(-140, 140), rng.randf_range(30, 52), rng.randf_range(-120, -55))
		add_child(n)
		var s := rng.randf_range(0.8, 1.6)
		for j in range(5):
			var b := sphere(n, 1.0, Vector3(j * 4.0 - 8.0, rng.randf_range(-0.8, 1.2), rng.randf_range(-1.5, 1.5)), Color.WHITE)
			b.material_override = nuage_mat
			b.scale = Vector3(rng.randf_range(4.0, 6.0), rng.randf_range(2.0, 3.0), rng.randf_range(3.0, 4.5))
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.scale = Vector3(s, s, s)
		nuages.append(n)
	for k in range(7):
		var o := Node3D.new()
		add_child(o)
		var corps := sphere(o, 0.22, Vector3.ZERO, Color(0.15, 0.15, 0.18))
		corps.scale = Vector3(1.0, 0.7, 1.9)
		var ailes: Array = []
		for cote in [-1.0, 1.0]:
			var piv := Node3D.new()
			o.add_child(piv)
			boite(piv, Vector3(0.9, 0.04, 0.35), Vector3(cote * 0.45, 0.0, 0.0), Color(0.15, 0.15, 0.18))
			ailes.append(piv)
		oiseaux.append({"n": o, "ailes": ailes, "ang": rng.randf() * TAU, "ray": rng.randf_range(14.0, 30.0),
			"haut": rng.randf_range(10.0, 20.0), "vit": rng.randf_range(0.15, 0.3), "ph": rng.randf() * 6.0})


func construire_pluie():
	pluie = GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(45, 0.5, 30)
	pm.direction = Vector3(0.1, -1.0, 0.0)
	pm.spread = 2.0
	pm.initial_velocity_min = 20.0
	pm.initial_velocity_max = 26.0
	pm.gravity = Vector3(0, -10, 0)
	pluie.process_material = pm
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.7, 0.025)
	var mp := StandardMaterial3D.new()
	mp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mp.albedo_color = Color(0.75, 0.82, 0.95, 0.6)
	mp.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.material = mp
	pluie.draw_pass_1 = bm
	pluie.amount = 3000
	pluie.lifetime = 1.1
	pluie.position = Vector3(0, 24, 4)
	pluie.visibility_aabb = AABB(Vector3(-50, -30, -35), Vector3(100, 40, 70))
	pluie.emitting = false
	add_child(pluie)


func etiquette_bulle(parent: Node3D, y: float) -> Label3D:
	var l := etiquette3d(parent, Vector3(0, y, 0), 56, 0.0055)
	l.no_depth_test = true
	l.width = 760.0
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.visible = false
	return l


func membre(parent: Node3D, x: float, y: float, longueur: float, rayon: float, couleur: Color) -> Node3D:
	var p := Node3D.new()
	p.position = Vector3(x, y, 0)
	parent.add_child(p)
	var m := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = rayon
	cm.height = longueur
	cm.radial_segments = 12
	cm.rings = 4
	m.mesh = cm
	m.material_override = mat(couleur)
	m.position = Vector3(0, -longueur / 2.0 + rayon * 0.6, 0)
	p.add_child(m)
	return p


func construire_citoyen(i: int) -> Citoyen:
	var c := Citoyen.new()
	c.idx = i
	var prof := i % 4
	var vet: Color = CORPS_COL[prof]
	var pantalon := Color(0.2, 0.22, 0.32)
	var r := Node3D.new()
	add_child(r)
	c.racine = r
	var buste := Node3D.new()
	r.add_child(buste)
	c.buste = buste
	var corps := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.33
	cm.height = 1.1
	cm.radial_segments = 16
	cm.rings = 6
	corps.mesh = cm
	corps.material_override = mat(vet)
	corps.position = Vector3(0, 1.0, 0)
	buste.add_child(corps)
	c.jambe_g = membre(buste, -0.15, 0.62, 0.66, 0.12, pantalon)
	c.jambe_d = membre(buste, 0.15, 0.62, 0.66, 0.12, pantalon)
	c.bras_g = membre(buste, -0.43, 1.4, 0.66, 0.09, vet)
	c.bras_d = membre(buste, 0.43, 1.4, 0.66, 0.09, vet)
	c.tete_mat = mat_u(PEAU_COL[(i >> 2) % 4])
	var tete := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.28
	sm.height = 0.56
	sm.radial_segments = 20
	sm.rings = 10
	tete.mesh = sm
	tete.material_override = c.tete_mat
	tete.position = Vector3(0, 1.82, 0)
	buste.add_child(tete)
	for sx in [-0.1, 0.1]:
		sphere(buste, 0.045, Vector3(sx, 1.86, -0.24), Color(0.08, 0.08, 0.08))
	var cheveux := sphere(buste, 0.29, Vector3(0, 1.93, 0.03), Color(0.15, 0.1, 0.08))
	cheveux.scale = Vector3(1.0, 0.65, 1.0)
	if prof == 0:
		cylindre(buste, 0.2, 0.3, Vector3(0, 2.2, 0), Color.WHITE)
		sphere(buste, 0.25, Vector3(0, 2.42, 0), Color.WHITE)
	elif prof == 1:
		cheveux.material_override = mat(Color(0.8, 0.8, 0.82))
		cylindre(buste, 0.31, 0.08, Vector3(0, 2.1, 0), Color(0.3, 0.3, 0.35))
		cylindre(buste, 0.03, 1.3, Vector3(0.55, 0.65, -0.1), Color(0.45, 0.3, 0.18))
	elif prof == 2:
		boite(buste, Vector3(0.09, 0.5, 0.04), Vector3(0, 1.25, -0.33), Color(0.8, 0.15, 0.2))
		boite(buste, Vector3(0.34, 0.24, 0.12), Vector3(-0.55, 0.6, -0.05), Color(0.35, 0.22, 0.14))
	else:
		boite(buste, Vector3(0.52, 0.6, 0.05), Vector3(0, 0.95, -0.33), Color(0.97, 0.97, 0.95))
		cylindre(buste, 0.27, 0.1, Vector3(0, 2.1, 0), Color(0.2, 0.5, 0.3))
	c.piece = sphere(buste, 0.18, Vector3(0.5, 1.15, -0.1), Color(1.0, 0.82, 0.1), 0.8)
	c.piece.visible = false
	var nom := etiquette3d(r, Vector3(0, 2.55, 0), 56, 0.0065)
	nom.text = PRENOMS[i % PRENOMS.size()]
	nom.modulate = Color(1, 1, 1, 0.92)
	c.etiq_conv = etiquette_bulle(r, 3.5)
	c.etiq_bulle = etiquette_bulle(r, 2.95)
	return c


func label(parent: Node, pos: Vector2, taille: int, largeur: float) -> Label:
	var l := Label.new()
	l.position = pos
	l.custom_minimum_size = Vector2(largeur, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", taille)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	parent.add_child(l)
	return l


func fond(parent: Node, r: Rect2, couleur := Color(0.04, 0.06, 0.1, 0.62)) -> Panel:
	var p := Panel.new()
	p.position = r.position
	p.size = r.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = couleur
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(1)
	sb.border_color = Color(1, 1, 1, 0.18)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


func rect(parent: Node, r: Rect2, couleur: Color) -> ColorRect:
	var f := ColorRect.new()
	f.position = r.position
	f.size = r.size
	f.color = couleur
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(f)
	return f


func construire_hud():
	var cl := CanvasLayer.new()
	add_child(cl)
	var titre := label(cl, Vector2(22, 8), 26, 600)
	titre.text = "GUICHET : un monde vivant"
	hud_etat = label(cl, Vector2(22, 42), 14, 700)

	var f1 := fond(cl, Rect2(14, 70, 400, 150))
	hud_pensee = label(f1, Vector2(10, 8), 13, 380)

	hud_presse_fond = fond(cl, Rect2(14, 228, 400, 92), Color(0.98, 0.96, 0.9, 0.96))
	hud_presse_entete = rect(hud_presse_fond, Rect2(1, 1, 398, 22), Color(0.85, 0.35, 0.2))
	hud_presse_titre = label(hud_presse_entete, Vector2(8, 1), 13, 384)
	hud_presse_texte = label(hud_presse_fond, Vector2(8, 28), 12, 384)
	hud_presse_texte.add_theme_color_override("font_color", Color(0.1, 0.1, 0.12))
	hud_presse_texte.add_theme_constant_override("outline_size", 0)
	hud_presse_fond.visible = false

	var f2 := fond(cl, Rect2(906, 12, 236, 106))
	hud_stats = label(f2, Vector2(10, 6), 13, 216)
	graphique = Graphique.new()
	graphique.position = Vector2(10, 32)
	graphique.size = Vector2(220, 64)
	graphique.mouse_filter = Control.MOUSE_FILTER_IGNORE
	f2.add_child(graphique)

	var f3 := fond(cl, Rect2(906, 124, 236, 46))
	hud_reserves = label(f3, Vector2(10, 4), 13, 216)
	rect(f3, Rect2(10, 30, 216, 10), Color(0.15, 0.15, 0.18, 0.9))
	barre_reserves = rect(f3, Rect2(10, 30, 216, 10), Color(1.0, 0.82, 0.15))

	hud_fil_fond = fond(cl, Rect2(736, 380, 400, 232), Color(0.02, 0.03, 0.06, 0.7))
	var tf := label(hud_fil_fond, Vector2(10, 4), 13, 380)
	tf.text = "Conversations · [C] masquer"
	tf.add_theme_color_override("font_color", Color(1, 0.9, 0.5))
	hud_fil = RichTextLabel.new()
	hud_fil.position = Vector2(8, 28)
	hud_fil.size = Vector2(384, 198)
	hud_fil.bbcode_enabled = true
	hud_fil.scroll_following = true
	hud_fil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_fil.add_theme_font_size_override("normal_font_size", 12)
	hud_fil_fond.add_child(hud_fil)

	var aide := label(cl, Vector2(14, 624), 12, 1120)
	aide.text = "Clic gauche : habitant · Clic droit + glisser : tourner · Molette : zoom · ZQSD/flèches : déplacer · F : suivre · V : rotation auto · C : conversations · G : qualité"
	aide.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))


# ---------------------------------------------------------------- état du monde

func reinit():
	for i in range(gens.size()):
		gens[i].reset(rng, i)
	queues = {"bourg": [], "marche": [], "zone_artisanale": []}
	for p in pieces:
		p["n"].queue_free()
	pieces.clear()
	par_jour = []
	for k in range(20):
		par_jour.append(0)
	graphique.valeurs = par_jour
	nb_retraits = 0
	nb_messages = 0
	selection = -1
	reserves = RESERVE_MAX
	effondre = false
	temps = 0
	une_t = 0.0
	fil.clear()
	hud_fil.clear()


func idx_de(nom: String) -> int:
	return int(nom.replace("llm", "").replace("d", ""))


func _process(delta):
	dt = delta
	tps += delta
	une_t -= delta
	ws.poll()
	var etat_ws := ws.get_ready_state()
	if etat_ws == WebSocketPeer.STATE_OPEN:
		while ws.get_available_packet_count() > 0:
			traiter(ws.get_packet().get_string_from_utf8())
	elif etat_ws == WebSocketPeer.STATE_CLOSED:
		essai += delta
		if essai > 2.0:
			essai = 0.0
			ws.connect_to_url(URL)
	var cible_pan := 1.0 - clampf(reserves / RESERVE_MAX, 0.0, 1.0)
	pan = lerpf(pan, cible_pan, delta * 1.5)
	if shake > 0.0:
		shake -= delta
		var s := clampf(shake, 0.0, 1.0)
		cam.h_offset = rng.randf_range(-1.0, 1.0) * 0.5 * s
		cam.v_offset = rng.randf_range(-1.0, 1.0) * 0.5 * s
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
	bouger(delta)
	maj_camera(delta)
	maj_citoyens()
	maj_decor()
	maj_hud()


func maj_camera(delta):
	var av := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var dr := Vector3(cos(yaw), 0.0, -sin(yaw))
	var mv := Vector3.ZERO
	if Input.is_key_pressed(KEY_Z) or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		mv += av
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		mv -= av
	if Input.is_key_pressed(KEY_Q) or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		mv -= dr
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		mv += dr
	if mv != Vector3.ZERO:
		suivre = false
		cible_cam += mv.normalized() * delta * (dist * 0.6)
		cible_cam.x = clampf(cible_cam.x, -70.0, 70.0)
		cible_cam.z = clampf(cible_cam.z, -45.0, 30.0)
	if suivre and selection >= 0:
		cible_cam = gens[selection].racine.position + Vector3(0, 1.5, 0)
	if orbite_auto:
		yaw += delta * 0.12
	cible_lisse = cible_lisse.lerp(cible_cam, clampf(delta * 5.0, 0.0, 1.0))
	placer_camera()


func bouger(delta):
	for c in gens:
		c.bulle_t -= delta
		c.conv_t -= delta
		var v := 80.0
		var libre := true
		if c.etat == "file" and c.pos.distance_to(c.cible) < 4.0:
			c.file_t -= delta
			if c.file_t <= 0.0:
				queues[c.ag].erase(c.idx)
				c.etat = "flane"
				c.pause = 0.0
		if c.etat == "flane":
			v = 120.0 if c.va_parler else 36.0
			if c.pause > 0.0:
				c.pause -= delta
				libre = false
			elif c.pos.distance_to(c.cible) < 4.0:
				c.va_parler = false
				c.pause = rng.randf_range(1.0, 3.5)
				c.cible = Vector2(rng.randf_range(60, 1090), rng.randf_range(445, 620))
				libre = false
		var d: Vector2 = c.cible - c.pos
		if libre and d.length() > 3.0:
			c.pos += d.normalized() * minf(v * delta, d.length())
			c.marche = true
		else:
			c.marche = false
	var restantes: Array = []
	for p in pieces:
		p["p"] += delta * 1.3
		if p["p"] >= 1.0:
			p["n"].queue_free()
		else:
			restantes.append(p)
	pieces = restantes


func traiter(txt: String):
	var e = JSON.parse_string(txt)
	if typeof(e) != TYPE_DICTIONARY:
		return
	var cle := "%s | run %d" % [str(e.get("config", "")), int(e.get("run_id", 0))]
	if cle != cle_run:
		cle_run = cle
		reinit()
	temps = int(e.get("temps_sim", 0))
	var topic := str(e.get("topic", ""))
	if topic == "etat_caisse":
		reserves = float(e["reserves"])
		if reserves <= 0.0 and not effondre:
			effondre = true
			shake = 1.4
	elif topic == "retraits":
		retrait(e)
	elif topic == "presse":
		une_source = str(e["source"])
		une_texte = str(e["texte"])
		une_biais = str(e["biais"])
		une_t = 12.0
	elif topic == "messages":
		message(e)
	elif topic == "decisions":
		var i := idx_de(str(e["agent"]))
		if i >= 0 and i < N:
			var c := gens[i]
			c.decision = e
			c.humeur = float(e["croyance_chute"])
			var verbe := "Je retire !" if e["action"] == "retirer" else "Je garde."
			c.bulle = "%s (%d %%)" % [verbe, int(c.humeur * 100)]
			c.bulle_t = 3.5


func message(e):
	var i := idx_de(str(e["emetteur"]))
	var j := idx_de(str(e["destinataire"]))
	if i < 0 or i >= N or j < 0 or j >= N:
		return
	var a := gens[i]
	var b := gens[j]
	var t_txt := str(e["texte"])
	a.propos = t_txt
	if t_txt.length() > 90:
		t_txt = t_txt.substr(0, 89) + "…"
	a.conv = t_txt
	a.conv_t = 5.0
	a.conv_caisse = bool(e.get("parle_de_la_caisse", false))
	nb_messages += 1
	fil.append({"de": PRENOMS[i % PRENOMS.size()], "vers": PRENOMS[j % PRENOMS.size()],
		"texte": str(e["texte"]), "caisse": bool(e.get("parle_de_la_caisse", false)),
		"jour": int(e.get("temps_sim", 0))})
	if fil.size() > 40:
		fil.pop_front()
	maj_fil()
	if a.etat == "flane":
		a.cible = b.pos + Vector2(-30, 4)
		a.pause = 0.0
		a.va_parler = true
	if b.etat == "flane":
		b.pause = 6.0


func retrait(e):
	var i := idx_de(str(e["agent"]))
	if i < 0 or i >= N:
		return
	var ag := str(e["agence"])
	if not queues.has(ag):
		ag = "marche"
	var j: int = queues[ag].size()
	queues[ag].append(i)
	var c := gens[i]
	reserves = maxf(0.0, reserves - float(e.get("montant", 0.0)))
	var x: float = AG_X[ag]
	c.etat = "file"
	c.a_retire = true
	c.ag = ag
	c.file_t = 5.0
	c.va_parler = false
	c.cible = Vector2(x + (-16.0 if j % 2 == 0 else 16.0), 428.0 + (j >> 1) * 20.0)
	var coin := sphere(self, 0.25, Vector3(0, 2.8, CAISSE_Z + 3.6), Color(1.0, 0.82, 0.1), 1.0)
	pieces.append({"p": 0.0, "a": Vector3(0, 2.8, CAISSE_Z + 3.6), "b": w(c.cible, 2.2), "n": coin})
	nb_retraits += 1
	var t := clampi(temps, 0, par_jour.size() - 1)
	par_jour[t] += 1


func maj_fil():
	hud_fil.clear()
	for m in fil:
		var col := "#ffbf66" if m["caisse"] else "#cce6ff"
		hud_fil.append_text("[color=%s]%s à %s · jour %d[/color]\n%s\n" % [
			col, m["de"], m["vers"], m["jour"], str(m["texte"]).replace("[", "[lb]")])


# ---------------------------------------------------------------- rendu 3D

func placer_camera():
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	cam.position = cible_lisse + dir * dist
	cam.look_at(cible_lisse, Vector3.UP)


func maj_citoyens():
	for c in gens:
		var bob := 0.0
		if c.marche:
			bob = absf(sin(tps * 11.0 + c.phase)) * 0.1
		var base := w(c.pos, 0.06)
		if effondre and c.etat == "file":
			base.x += sin(tps * 25.0 + c.phase) * 0.06
		c.racine.position = base
		c.buste.position.y = bob
		if c.marche:
			var d := c.cible - c.pos
			if d.length() > 0.01:
				c.angle = lerp_angle(c.angle, atan2(-d.x, -d.y), 0.2)
		c.racine.rotation.y = c.angle
		# animation des membres
		var sw := 0.0
		if c.marche:
			sw = sin(tps * 10.0 + c.phase) * 0.7
		c.swing = lerpf(c.swing, sw, 0.3)
		c.jambe_g.rotation.x = c.swing
		c.jambe_d.rotation.x = -c.swing
		var bras_en_l_air := (c.bulle_t > 0.0 and c.bulle.begins_with("Je retire")) or (effondre and c.etat == "file")
		var cb_g := -c.swing * 0.8
		var cb_d := c.swing * 0.8
		if bras_en_l_air:
			cb_g = -2.6 + sin(tps * 8.0 + c.phase) * 0.3
			cb_d = -2.6 + sin(tps * 8.0 + c.phase + 1.0) * 0.3
		elif c.conv_t > 0.0:
			cb_d = -1.0 + sin(tps * 6.0 + c.phase) * 0.25
		c.bras_g.rotation.x = lerpf(c.bras_g.rotation.x, cb_g, 0.25)
		c.bras_d.rotation.x = lerpf(c.bras_d.rotation.x, cb_d, 0.25)
		var inquiet := effondre or c.humeur > 0.6
		var peau: Color = PEAU_COL[(c.idx >> 2) % 4]
		c.tete_mat.albedo_color = peau.lerp(Color(0.95, 0.35, 0.3), 0.45) if inquiet else peau
		c.piece.visible = c.a_retire
		# bulle de conversation
		c.etiq_conv.visible = c.conv_t > 0.0
		if c.conv_t > 0.0:
			if c.etiq_conv.text != c.conv:
				c.etiq_conv.text = c.conv
			var a1 := clampf(c.conv_t, 0.0, 1.0)
			var col1 := Color(1.0, 0.8, 0.45, a1) if c.conv_caisse else Color(1.0, 1.0, 0.85, a1)
			c.etiq_conv.modulate = col1
			c.etiq_conv.outline_modulate = Color(0, 0, 0, a1 * 0.9)
		# bulle de décision
		c.etiq_bulle.visible = c.bulle_t > 0.0
		if c.bulle_t > 0.0:
			if c.etiq_bulle.text != c.bulle:
				c.etiq_bulle.text = c.bulle
			var a2 := clampf(c.bulle_t, 0.0, 1.0)
			var col2 := Color(1.0, 0.55, 0.5, a2) if c.bulle.begins_with("Je retire") else Color(0.7, 0.9, 1.0, a2)
			c.etiq_bulle.modulate = col2
			c.etiq_bulle.outline_modulate = Color(0, 0, 0, a2 * 0.9)
	anneau.visible = selection >= 0
	if selection >= 0:
		anneau.position = gens[selection].racine.position + Vector3(0, 0.1, 0)
		var pulse := 1.0 + 0.12 * sin(tps * 5.0)
		anneau.scale = Vector3(pulse, 1.0, pulse)


func maj_decor():
	var ton := Color.WHITE.lerp(Color(0.78, 0.58, 0.58), pan)
	sol_mat.albedo_color = ton
	place_mat.albedo_color = ton
	for m in teintables:
		m.albedo_color = ton
	ciel.sky_top_color = Color(0.22, 0.48, 0.88).lerp(Color(0.22, 0.05, 0.09), pan)
	ciel.sky_horizon_color = Color(0.72, 0.87, 0.98).lerp(Color(0.9, 0.4, 0.25), pan)
	ciel.ground_horizon_color = ciel.sky_horizon_color
	ciel.ground_bottom_color = Color(0.3, 0.3, 0.3).lerp(Color(0.15, 0.08, 0.08), pan)
	soleil.light_energy = lerpf(1.25, 0.4, pan)
	soleil.light_color = Color(1, 0.97, 0.9).lerp(Color(1, 0.55, 0.4), pan)
	env.fog_light_color = ciel.sky_horizon_color
	env.fog_density = lerpf(0.0015, 0.007, pan)
	# lampadaires et fenêtres : la nuit tombe avec la panique
	var nuit := clampf((pan - 0.3) * 2.5, 0.0, 1.0)
	mat_lampe.emission_energy_multiplier = 0.6 + 3.0 * nuit
	for o in lampes_lumieres:
		o.light_energy = nuit * 2.0
	mat_fen.emission_enabled = nuit > 0.02
	mat_fen.emission = Color(1.0, 0.8, 0.4)
	mat_fen.emission_energy_multiplier = 2.2 * nuit
	# coffre et état de faillite
	var p := clampf(reserves / RESERVE_MAX, 0.0, 1.0)
	var n_couches := int(ceil(p * 10.0))
	for k in range(couches.size()):
		couches[k].visible = k < n_couches
	bandeau.visible = effondre
	for f in fermes:
		f.visible = effondre
	drapeau_mat.albedo_color = Color(0.12, 0.12, 0.12) if effondre else Color(0.2, 0.45, 0.85)
	pluie.emitting = effondre
	aiguille_g.rotation.z = -tps * 0.3
	# fontaine
	for k in range(jets.size()):
		jets[k].visible = not effondre
		var ph := fposmod(tps * 0.9 + k * 0.125, 1.0)
		var ang := k * 0.785
		jets[k].position = Vector3(cos(ang) * ph * 1.1, 2.1 + sin(ph * PI) * 1.3 - ph * 1.2, sin(ang) * ph * 1.1)
	# eau, moulin, nuages, oiseaux
	eau_mat.uv1_offset.x = tps * 0.01
	pales.rotation.z = tps * 0.5
	nuage_mat.albedo_color = Color.WHITE.lerp(Color(0.35, 0.28, 0.3), pan)
	for n in nuages:
		n.position.x += dt * 1.5
		if n.position.x > 150.0:
			n.position.x = -150.0
	for o in oiseaux:
		o["ang"] += dt * o["vit"]
		var nd: Node3D = o["n"]
		var ray: float = o["ray"]
		var a: float = o["ang"]
		nd.visible = not effondre
		nd.position = Vector3(cos(a) * ray, o["haut"] + sin(a * 3.0) * 1.0, -8.0 + sin(a) * ray * 0.6)
		nd.rotation.y = -a + PI
		var bat := sin(tps * 12.0 + float(o["ph"])) * 0.7
		o["ailes"][0].rotation.z = bat
		o["ailes"][1].rotation.z = -bat
	# pièces en vol
	for q in pieces:
		var t: float = q["p"]
		var a: Vector3 = q["a"]
		var b: Vector3 = q["b"]
		q["n"].position = a.lerp(b, t) + Vector3(0, sin(t * PI) * 3.5, 0)


func maj_hud():
	var lien := "connecté" if ws.get_ready_state() == WebSocketPeer.STATE_OPEN else "déconnecté (lance bridge.py)"
	var run_txt := cle_run if cle_run != "" else "en attente d'événements"
	hud_etat.text = "%s · jour %d · %s" % [run_txt, temps, lien]
	hud_stats.text = "Retraits : %d · Conversations : %d" % [nb_retraits, nb_messages]
	graphique.courant = temps
	graphique.queue_redraw()
	var p := clampf(reserves / RESERVE_MAX, 0.0, 1.0)
	hud_reserves.text = "Réserves : %d (%d %%)" % [int(reserves), int(p * 100)]
	barre_reserves.size.x = 216.0 * p
	barre_reserves.color = Color(1.0, 0.82, 0.15).lerp(Color(0.9, 0.2, 0.2), 1.0 - p)
	hud_fil_fond.visible = fil_visible

	var texte := "Clique sur un habitant pour lire sa pensée."
	if selection >= 0:
		var c := gens[selection]
		var nom: String = PRENOMS[selection % PRENOMS.size()]
		texte = "%s · %s" % [nom, PROFILS[selection % 4]]
		if c.decision != null:
			var d: Dictionary = c.decision
			texte += "\njour %d · croyance de chute %.2f · anticipation des autres %.2f\naction : %s\n« %s »" % [
				int(d["temps_sim"]), float(d["croyance_chute"]), float(d["anticipation_autres"]),
				d["action"], d["justification"]]
		else:
			texte += "\n(pas encore de décision)"
		if c.propos != "":
			texte += "\nDernier propos : « %s »" % c.propos
	hud_pensee.text = texte

	hud_presse_fond.visible = une_t > 0.0
	if une_t > 0.0:
		hud_presse_fond.modulate.a = clampf(une_t, 0.0, 1.0)
		var col := Color(0.85, 0.35, 0.2)
		if une_biais == "rassurant":
			col = Color(0.25, 0.6, 0.4)
		elif une_biais == "rumeur":
			col = Color(0.85, 0.6, 0.15)
		hud_presse_entete.color = col
		hud_presse_titre.text = "%s  [%s]" % [une_source, une_biais]
		hud_presse_texte.text = une_texte


# ---------------------------------------------------------------- entrées

func _input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C:
			fil_visible = not fil_visible
		elif event.keycode == KEY_F:
			suivre = not suivre and selection >= 0
		elif event.keycode == KEY_V:
			orbite_auto = not orbite_auto
		elif event.keycode == KEY_G:
			qualite_haute = not qualite_haute
			get_viewport().msaa_3d = Viewport.MSAA_4X if qualite_haute else Viewport.MSAA_DISABLED
			soleil.shadow_enabled = qualite_haute


func _unhandled_input(event):
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			selection = -1
			var best := 45.0
			var souris: Vector2 = event.position
			for c in gens:
				var pt := c.racine.global_position + Vector3(0, 1.0, 0)
				if cam.is_position_behind(pt):
					continue
				var d: float = souris.distance_to(cam.unproject_position(pt))
				if d < best:
					best = d
					selection = c.idx
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist = clampf(dist - 2.0, 8.0, 80.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist = clampf(dist + 2.0, 8.0, 80.0)
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		yaw -= event.relative.x * 0.005
		pitch = clampf(pitch + event.relative.y * 0.005, 0.1, 1.4)
