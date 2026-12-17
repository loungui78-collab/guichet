extends Node2D

const URL := "ws://localhost:8765"
const N := 20
const RESERVE_MAX := 50000.0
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


var ws := WebSocketPeer.new()
var rng := RandomNumberGenerator.new()
var essai := 0.0
var tps := 0.0
var cle_run := ""
var temps := 0
var reserves := RESERVE_MAX
var pan := 0.0
var shake := 0.0
var effondre := false
var gens: Array = []
var queues := {}
var pieces: Array = []
var par_jour: Array = []
var nb_retraits := 0
var nb_messages := 0
var selection := -1
var collines := PackedVector2Array()
var une_source := ""
var une_texte := ""
var une_biais := ""
var une_t := 0.0
var fil: Array = []
var fil_visible := true


func _ready():
	rng.seed = 7
	var pts := PackedVector2Array()
	for x in range(0, 1153, 24):
		pts.append(Vector2(x, 292.0 - 26.0 * sin(x * 0.011) - 12.0 * sin(x * 0.037)))
	pts.append(Vector2(1152, 345))
	pts.append(Vector2(0, 345))
	collines = pts
	reinit()
	ws.connect_to_url(URL)


func reinit():
	gens.clear()
	for i in range(N):
		var c := Citoyen.new()
		c.idx = i
		c.pos = Vector2(rng.randf_range(60, 1090), rng.randf_range(445, 620))
		c.cible = c.pos
		c.phase = rng.randf_range(0.0, 6.28)
		gens.append(c)
	queues = {"bourg": [], "marche": [], "zone_artisanale": []}
	pieces.clear()
	par_jour = []
	for k in range(20):
		par_jour.append(0)
	nb_retraits = 0
	nb_messages = 0
	selection = -1
	reserves = RESERVE_MAX
	effondre = false
	temps = 0
	une_t = 0.0
	fil.clear()


func idx_de(nom: String) -> int:
	return int(nom.replace("llm", "").replace("d", ""))


func _process(delta):
	tps += delta
	une_t -= delta
	ws.poll()
	var s := ws.get_ready_state()
	if s == WebSocketPeer.STATE_OPEN:
		while ws.get_available_packet_count() > 0:
			traiter(ws.get_packet().get_string_from_utf8())
	elif s == WebSocketPeer.STATE_CLOSED:
		essai += delta
		if essai > 2.0:
			essai = 0.0
			ws.connect_to_url(URL)
	var cible_pan := 1.0 - clampf(reserves / RESERVE_MAX, 0.0, 1.0)
	pan = lerpf(pan, cible_pan, delta * 1.5)
	if shake > 0.0:
		shake -= delta
		position = Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 7.0 * clampf(shake, 0.0, 1.0)
	else:
		position = Vector2.ZERO
	bouger(delta)
	queue_redraw()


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
	for p in pieces:
		p["p"] += delta * 1.3
	pieces = pieces.filter(func(p): return p["p"] < 1.0)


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
			var c = gens[i]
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
	var a = gens[i]
	var b = gens[j]
	var t_txt := str(e["texte"])
	a.propos = t_txt
	if t_txt.length() > 52:
		t_txt = t_txt.substr(0, 51) + "…"
	a.conv = t_txt
	a.conv_t = 5.0
	a.conv_caisse = bool(e.get("parle_de_la_caisse", false))
	nb_messages += 1
	fil.append({"de": PRENOMS[i % PRENOMS.size()], "vers": PRENOMS[j % PRENOMS.size()], "texte": str(e["texte"]), "caisse": bool(e.get("parle_de_la_caisse", false)), "jour": int(e.get("temps_sim", 0))})
	if fil.size() > 40:
		fil.pop_front()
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
	var c = gens[i]
	reserves = maxf(0.0, reserves - float(e.get("montant", 0.0)))
	var x: float = AG_X[ag]
	c.etat = "file"
	c.a_retire = true
	c.ag = ag
	c.file_t = 5.0
	c.va_parler = false
	c.cible = Vector2(x + (-16.0 if j % 2 == 0 else 16.0), 428.0 + (j / 2) * 20.0)
	pieces.append({"p": 0.0, "a": Vector2(576, 205), "b": c.cible + Vector2(0, -30)})
	nb_retraits += 1
	var t := clampi(temps, 0, par_jour.size() - 1)
	par_jour[t] += 1


func _input(event):
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
		fil_visible = not fil_visible


func _unhandled_input(event):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		selection = -1
		var best := 24.0
		for c in gens:
			var d: float = event.position.distance_to(c.pos + Vector2(0, -20))
			if d < best:
				best = d
				selection = c.idx


func _draw():
	var font := ThemeDB.fallback_font
	var ton := Color.WHITE.lerp(Color(0.75, 0.55, 0.55), pan)
	dessiner_ciel()
	oiseaux()
	draw_rect(Rect2(0, 300, 1152, 120), Color(0.4, 0.66, 0.34) * ton)
	draw_rect(Rect2(0, 420, 1152, 228), Color(0.87, 0.79, 0.6) * ton)
	draw_rect(Rect2(0, 416, 1152, 6), Color(0.7, 0.62, 0.45) * ton)
	for k in AG_X:
		draw_line(Vector2(576, 274), Vector2(AG_X[k], 402), Color(0.87, 0.79, 0.6) * ton, 26.0)
	maisons(ton)
	lampadaires()
	arbres(ton)
	fontaine(ton)
	dessiner_caisse(font)
	for k in AG_X:
		dessiner_agence(font, AG_X[k], AG_NOM[k])
	var tri := gens.duplicate()
	tri.sort_custom(func(a, b): return a.pos.y < b.pos.y)
	for c in tri:
		dessiner_citoyen(font, c)
	for c in tri:
		if c.conv_t > 0.0:
			var st := 3 if c.conv_caisse else 2
			bulle(font, c.pos, c.conv, c.conv_t, -104.0, st)
		if c.bulle_t > 0.0:
			var st2 := 0 if c.bulle.begins_with("Je retire") else 1
			bulle(font, c.pos, c.bulle, c.bulle_t, -78.0, st2)
	for p in pieces:
		var q: Vector2 = p["a"].lerp(p["b"], p["p"]) + Vector2(0, -sin(p["p"] * PI) * 70.0)
		draw_circle(q, 6.0, Color(1.0, 0.82, 0.1))
		draw_arc(q, 6.0, 0.0, TAU, 12, Color(0.7, 0.5, 0.0), 1.5)
	pluie()
	dessiner_hud(font)
	dessiner_fil(font)


func ecrire(font: Font, pos: Vector2, txt: String, taille: int):
	draw_string(font, pos + Vector2(1, 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, taille, Color(0, 0, 0, 0.7))
	draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, taille, Color.WHITE)


func dessiner_ciel():
	var haut := Color(0.33, 0.58, 0.9).lerp(Color(0.25, 0.05, 0.09), pan)
	var bas := Color(0.78, 0.9, 0.98).lerp(Color(0.92, 0.42, 0.25), pan)
	for k in range(30):
		draw_rect(Rect2(0, k * 10, 1152, 11), haut.lerp(bas, k / 29.0))
	if pan > 0.45:
		var sa := clampf((pan - 0.45) * 2.0, 0.0, 1.0)
		for k in range(40):
			var sx := fposmod(k * 97.0 + 31.0, 1152.0)
			var sy := fposmod(k * 53.0 + 11.0, 190.0)
			var tw := 0.5 + 0.5 * sin(tps * 2.0 + k)
			draw_circle(Vector2(sx, sy), 1.3, Color(1, 1, 0.9, sa * tw))
	draw_circle(Vector2(130, 95), 38.0, Color(1, 0.95, 0.6, 0.35 * (1.0 - pan)))
	draw_circle(Vector2(130, 95), 26.0, Color(1, 0.93, 0.5, 1.0 - pan * 0.8))
	for n in range(3):
		var x := fposmod(n * 420.0 + tps * (8.0 + n * 4.0), 1350.0) - 120.0
		var y := 130.0 + n * 34.0
		var col := Color(1, 1, 1, 0.85).lerp(Color(0.35, 0.2, 0.22, 0.9), pan)
		draw_circle(Vector2(x, y), 20.0, col)
		draw_circle(Vector2(x + 22, y - 8), 26.0, col)
		draw_circle(Vector2(x + 48, y), 20.0, col)
	montagnes()
	draw_colored_polygon(collines, Color(0.35, 0.58, 0.4).lerp(Color(0.25, 0.15, 0.17), pan))


func montagnes():
	var c1 := Color(0.55, 0.62, 0.75).lerp(Color(0.3, 0.18, 0.22), pan)
	var pts := PackedVector2Array([Vector2(0, 300), Vector2(0, 230), Vector2(140, 170), Vector2(230, 215), Vector2(360, 140), Vector2(470, 205), Vector2(560, 175), Vector2(690, 225), Vector2(820, 150), Vector2(950, 210), Vector2(1060, 165), Vector2(1152, 205), Vector2(1152, 300)])
	draw_colored_polygon(pts, c1)
	var neige := Color(0.95, 0.97, 1.0).lerp(Color(0.6, 0.45, 0.5), pan)
	for pic in [Vector2(140, 170), Vector2(360, 140), Vector2(820, 150), Vector2(1060, 165)]:
		draw_colored_polygon(PackedVector2Array([Vector2(pic.x - 30, pic.y + 18), pic, Vector2(pic.x + 30, pic.y + 18)]), neige)


func oiseaux():
	if pan > 0.5:
		return
	var a := 1.0 - pan * 2.0
	for k in range(4):
		var x := fposmod(tps * (26.0 + k * 6.0) + k * 280.0, 1250.0) - 50.0
		var y := 70.0 + k * 22.0 + sin(tps * 2.0 + k) * 8.0
		var ail := sin(tps * 9.0 + k) * 5.0
		draw_line(Vector2(x - 8, y - ail), Vector2(x, y), Color(0.15, 0.15, 0.2, a), 2.0)
		draw_line(Vector2(x, y), Vector2(x + 8, y - ail), Color(0.15, 0.15, 0.2, a), 2.0)


func maisons(ton):
	var xs := [70.0, 300.0, 840.0, 1050.0]
	for k in range(xs.size()):
		var x: float = xs[k]
		var murs := Color(0.93, 0.86, 0.72) if k % 2 == 0 else Color(0.85, 0.78, 0.68)
		draw_rect(Rect2(x - 17, 306, 34, 26), murs * ton)
		draw_colored_polygon(PackedVector2Array([Vector2(x - 22, 307), Vector2(x, 290), Vector2(x + 22, 307)]), Color(0.6, 0.3, 0.22) * ton)
		draw_rect(Rect2(x - 4, 316, 8, 16), Color(0.4, 0.27, 0.17) * ton)
		var fen := Color(0.62, 0.82, 0.95)
		if pan > 0.4:
			fen = Color(0.98, 0.9, 0.5)
		draw_rect(Rect2(x + 7, 311, 7, 7), fen)
		if k % 2 == 0 and pan < 0.7:
			draw_rect(Rect2(x + 8, 288, 5, 12), Color(0.5, 0.35, 0.3) * ton)
			for sm in range(3):
				var ph := fposmod(tps * 0.6 + sm * 0.33 + k, 1.0)
				draw_circle(Vector2(x + 10 + ph * 12.0, 284 - ph * 34.0), 3.0 + ph * 4.0, Color(0.9, 0.9, 0.92, 0.5 * (1.0 - ph)))


func lampadaires():
	var nuit := clampf((pan - 0.3) * 2.5, 0.0, 1.0)
	for x in [90.0, 330.0, 520.0, 640.0, 830.0, 1060.0]:
		draw_rect(Rect2(x - 2, 394, 4, 36), Color(0.2, 0.2, 0.25))
		draw_circle(Vector2(x, 392), 6.0, Color(1.0, 0.95, 0.7, 0.35 + 0.65 * nuit))
		if nuit > 0.0:
			draw_circle(Vector2(x, 392), 26.0, Color(1.0, 0.9, 0.5, 0.18 * nuit))
			draw_circle(Vector2(x, 392), 16.0, Color(1.0, 0.9, 0.5, 0.25 * nuit))


func arbres(ton):
	for x in [40.0, 360.0, 800.0, 1110.0]:
		draw_rect(Rect2(x - 5, 360, 10, 34), Color(0.4, 0.27, 0.15) * ton)
		draw_circle(Vector2(x, 345), 26.0, Color(0.22, 0.52, 0.28) * ton)
		draw_circle(Vector2(x - 14, 355), 18.0, Color(0.25, 0.58, 0.3) * ton)
		draw_circle(Vector2(x + 14, 355), 18.0, Color(0.25, 0.58, 0.3) * ton)


func fontaine(ton):
	var c := Vector2(576, 505)
	draw_set_transform(c, 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 50.0, Color(0.72, 0.7, 0.68) * ton)
	draw_circle(Vector2.ZERO, 42.0, Color(0.45, 0.7, 0.85) * ton)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_rect(Rect2(c.x - 4, c.y - 30, 8, 28), Color(0.78, 0.76, 0.72) * ton)
	if not effondre:
		for k in range(8):
			var ph := fposmod(tps * 0.9 + k * 0.125, 1.0)
			var ang := k * 0.785
			var px := c.x + cos(ang) * ph * 22.0
			var py := c.y - 30.0 - sin(ph * PI) * 26.0 + ph * 22.0
			draw_circle(Vector2(px, py), 2.2, Color(0.7, 0.88, 1.0, 0.9 - ph * 0.5))


func pluie():
	if not effondre:
		return
	for k in range(90):
		var x := fposmod(k * 61.0 + tps * 40.0, 1180.0) - 14.0
		var y := fposmod(k * 37.0 + tps * 520.0 + k * 13.0, 660.0)
		draw_line(Vector2(x, y), Vector2(x - 5, y + 14), Color(0.75, 0.82, 0.95, 0.45), 1.5)


func dessiner_caisse(font: Font):
	var cx := 576.0
	var ton := Color.WHITE.lerp(Color(0.75, 0.6, 0.6), pan)
	draw_rect(Rect2(cx - 132, 264, 264, 10), Color(0.72, 0.72, 0.76) * ton)
	draw_rect(Rect2(cx - 122, 254, 244, 10), Color(0.8, 0.8, 0.84) * ton)
	draw_rect(Rect2(cx - 112, 132, 224, 122), Color(0.92, 0.88, 0.78) * ton)
	for k in range(6):
		var x := cx - 98.0 + k * 38.0
		draw_rect(Rect2(x, 136, 14, 118), Color(0.98, 0.96, 0.92) * ton)
		draw_rect(Rect2(x - 2, 136, 18, 6), Color(0.82, 0.8, 0.74) * ton)
	draw_colored_polygon(PackedVector2Array([Vector2(cx - 128, 132), Vector2(cx, 78), Vector2(cx + 128, 132)]), Color(0.78, 0.34, 0.3) * ton)
	draw_line(Vector2(cx, 78), Vector2(cx, 42), Color(0.3, 0.3, 0.3), 2.0)
	var fc := Color(0.2, 0.45, 0.85)
	if effondre:
		fc = Color(0.12, 0.12, 0.12)
	var fp := PackedVector2Array()
	for k in range(7):
		fp.append(Vector2(cx + k * 5.0, 44.0 + sin(tps * 5.0 + k * 0.7) * 2.5))
	for k in range(6, -1, -1):
		fp.append(Vector2(cx + k * 5.0, 56.0 + sin(tps * 5.0 + k * 0.7) * 2.5))
	draw_colored_polygon(fp, fc)
	draw_string(font, Vector2(cx - 40, 120), "CAISSE", HORIZONTAL_ALIGNMENT_CENTER, 80, 20, Color.WHITE)
	draw_rect(Rect2(cx - 54, 152, 108, 92), Color(0.35, 0.24, 0.15))
	draw_rect(Rect2(cx - 48, 158, 96, 80), Color(0.1, 0.09, 0.12))
	var p := clampf(reserves / RESERVE_MAX, 0.0, 1.0)
	var couches := int(ceil(p * 10.0))
	for k in range(couches):
		var col := Color(1.0, 0.82, 0.15) if k % 2 == 0 else Color(0.95, 0.7, 0.1)
		draw_rect(Rect2(cx - 44, 234.0 - (k + 1) * 7.6, 88, 6.6), col)
	if effondre:
		draw_rect(Rect2(cx - 48, 158, 96, 80), Color(0.12, 0.1, 0.12, 0.92))
		for k in range(5):
			draw_line(Vector2(cx - 48, 158 + k * 20), Vector2(cx + 48, 158 + k * 20), Color(0.3, 0.3, 0.33), 4.0)
		draw_rect(Rect2(cx - 132, 190, 264, 34), Color(0.8, 0.1, 0.1))
		draw_string(font, Vector2(cx - 130, 214), "FERMÉE : FAILLITE", HORIZONTAL_ALIGNMENT_CENTER, 260, 22, Color.WHITE)
	ecrire(font, Vector2(cx - 100, 296), "Réserves : %d (%d %%)" % [int(reserves), int(p * 100)], 14)


func dessiner_agence(font: Font, x: float, nom: String):
	var ton := Color.WHITE.lerp(Color(0.75, 0.6, 0.6), pan)
	draw_rect(Rect2(x - 60, 342, 120, 60), Color(0.94, 0.86, 0.7) * ton)
	draw_colored_polygon(PackedVector2Array([Vector2(x - 74, 344), Vector2(x, 304), Vector2(x + 74, 344)]), Color(0.55, 0.28, 0.2) * ton)
	draw_rect(Rect2(x - 56, 322, 112, 18), Color(0.4, 0.26, 0.15))
	draw_string(font, Vector2(x - 56, 336), nom, HORIZONTAL_ALIGNMENT_CENTER, 112, 12, Color.WHITE)
	draw_rect(Rect2(x - 12, 368, 24, 34), Color(0.33, 0.2, 0.13))
	draw_rect(Rect2(x - 50, 354, 22, 18), Color(0.62, 0.82, 0.95) * ton)
	draw_rect(Rect2(x + 28, 354, 22, 18), Color(0.62, 0.82, 0.95) * ton)
	if effondre:
		draw_rect(Rect2(x - 60, 342, 120, 60), Color(0.15, 0.15, 0.18, 0.75))
		draw_string(font, Vector2(x - 40, 378), "FERMÉ", HORIZONTAL_ALIGNMENT_CENTER, 80, 18, Color(1, 0.4, 0.4))


func dessiner_citoyen(font: Font, c):
	var bob := 0.0
	if c.marche:
		bob = absf(sin(tps * 11.0 + c.phase)) * 3.0
	var base: Vector2 = c.pos
	if effondre and c.etat == "file":
		base.x += sin(tps * 25.0 + c.phase) * 1.5
	draw_set_transform(base, 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 11.0, Color(0, 0, 0, 0.25))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pas := sin(tps * 11.0 + c.phase) * 4.0 if c.marche else 0.0
	var sombre := Color(0.2, 0.2, 0.28)
	draw_line(base + Vector2(-3, -9 - bob), base + Vector2(-3 + pas, 0), sombre, 3.0)
	draw_line(base + Vector2(3, -9 - bob), base + Vector2(3 - pas, 0), sombre, 3.0)
	var corps: Color = CORPS_COL[c.idx % 4]
	draw_rect(Rect2(base.x - 8, base.y - 28 - bob, 16, 20), corps)
	var tete := base + Vector2(0, -36 - bob)
	draw_circle(tete, 9.0, PEAU_COL[(c.idx / 4) % 4])
	draw_circle(tete + Vector2(-3, -1), 1.4, Color(0.1, 0.1, 0.1))
	draw_circle(tete + Vector2(3, -1), 1.4, Color(0.1, 0.1, 0.1))
	var inquiet: bool = effondre or c.humeur > 0.6
	if inquiet:
		draw_arc(tete + Vector2(0, 6), 3.5, PI + 0.3, TAU - 0.3, 8, Color(0.5, 0.1, 0.1), 1.5)
	else:
		draw_arc(tete + Vector2(0, 2), 3.5, 0.3, PI - 0.3, 8, Color(0.5, 0.1, 0.1), 1.5)
	if c.a_retire:
		draw_circle(base + Vector2(13, -14 - bob), 6.0, Color(1.0, 0.82, 0.1))
		draw_string(font, base + Vector2(10, -10 - bob), "$", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.5, 0.35, 0.0))
	draw_string(font, base + Vector2(-30, 14), PRENOMS[c.idx % PRENOMS.size()], HORIZONTAL_ALIGNMENT_CENTER, 60, 10, Color(0.25, 0.18, 0.1))
	if c.idx == selection:
		draw_arc(base + Vector2(0, -20), 26.0, 0.0, TAU, 32, Color.WHITE, 2.5)


func bulle(font: Font, pos: Vector2, txt: String, reste: float, haut: float, style: int):
	var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0
	var p := pos + Vector2(-w / 2.0, haut)
	p.x = clampf(p.x, 4.0, 1148.0 - w)
	var a := clampf(reste, 0.0, 1.0)
	var fond := Color(0.92, 0.97, 1.0, a)
	if style == 0:
		fond = Color(1.0, 0.86, 0.84, a)
	elif style == 2:
		fond = Color(1.0, 0.97, 0.78, a)
	elif style == 3:
		fond = Color(1.0, 0.85, 0.6, a)
	draw_rect(Rect2(p, Vector2(w, 22)), fond)
	draw_rect(Rect2(p, Vector2(w, 22)), Color(0.2, 0.2, 0.25, a), false, 1.5)
	draw_colored_polygon(PackedVector2Array([Vector2(pos.x - 5, p.y + 22), Vector2(pos.x + 5, p.y + 22), Vector2(pos.x, p.y + 30)]), fond)
	draw_string(font, p + Vector2(7, 16), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.1, 0.1, 0.15, a))


func dessiner_hud(font: Font):
	ecrire(font, Vector2(22, 34), "GUICHET : un monde vivant", 24)
	var lien := "connecté" if ws.get_ready_state() == WebSocketPeer.STATE_OPEN else "déconnecté (lance bridge.py)"
	var run_txt := cle_run if cle_run != "" else "en attente d'événements"
	ecrire(font, Vector2(22, 56), "%s · jour %d · %s" % [run_txt, temps, lien], 14)
	draw_rect(Rect2(900, 14, 236, 96), Color(0, 0, 0, 0.45))
	draw_string(font, Vector2(910, 32), "Retraits par jour (total : %d)" % nb_retraits, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	draw_string(font, Vector2(910, 124), "Conversations : %d" % nb_messages, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	var mx: int = 1
	for v in par_jour:
		mx = maxi(mx, v)
	for k in range(par_jour.size()):
		var h: float = 56.0 * par_jour[k] / mx
		var col := Color(1.0, 0.45, 0.35) if k == temps else Color(0.95, 0.8, 0.3)
		draw_rect(Rect2(910 + k * 11.0, 102.0 - h, 9, h), col)
	draw_rect(Rect2(14, 66, 400, 140), Color(0, 0, 0, 0.55))
	var texte := "Clique sur un habitant pour lire sa pensée."
	if selection >= 0:
		var c = gens[selection]
		var nom: String = PRENOMS[selection % PRENOMS.size()]
		texte = "%s · %s" % [nom, PROFILS[selection % 4]]
		if c.decision != null:
			var d: Dictionary = c.decision
			texte += "\njour %d · croyance de chute %.2f · anticipation des autres %.2f\naction : %s\n« %s »" % [int(d["temps_sim"]), float(d["croyance_chute"]), float(d["anticipation_autres"]), d["action"], d["justification"]]
		else:
			texte += "\n(pas encore de décision)"
		if c.propos != "":
			texte += "\nDernier propos : « %s »" % c.propos
	draw_multiline_string(font, Vector2(24, 86), texte, HORIZONTAL_ALIGNMENT_LEFT, 380, 13, 6, Color.WHITE)
	if une_t > 0.0:
		var a := clampf(une_t, 0.0, 1.0)
		var col2 := Color(0.85, 0.35, 0.2)
		if une_biais == "rassurant":
			col2 = Color(0.25, 0.6, 0.4)
		elif une_biais == "rumeur":
			col2 = Color(0.85, 0.6, 0.15)
		draw_rect(Rect2(14, 214, 400, 84), Color(0.98, 0.96, 0.9, 0.95 * a))
		draw_rect(Rect2(14, 214, 400, 22), Color(col2.r, col2.g, col2.b, a))
		draw_string(font, Vector2(22, 230), "%s  [%s]" % [une_source, une_biais], HORIZONTAL_ALIGNMENT_LEFT, 384, 13, Color(1, 1, 1, a))
		draw_multiline_string(font, Vector2(22, 254), une_texte, HORIZONTAL_ALIGNMENT_LEFT, 384, 12, 3, Color(0.1, 0.1, 0.12, a))


func dessiner_fil(font: Font):
	var x := 736.0
	var y0 := 134.0
	var larg := 400.0
	var haut := 268.0
	if not fil_visible:
		ecrire(font, Vector2(x + 110, 150), "[C] afficher les conversations", 12)
		return
	draw_rect(Rect2(x, y0, larg, haut), Color(0, 0, 0, 0.62))
	draw_string(font, Vector2(x + 10, y0 + 18), "Conversations (%d) · [C] masquer" % nb_messages, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.9, 0.5))
	var dispo := haut - 30.0
	var blocs: Array = []
	var total := 0.0
	for k in range(fil.size() - 1, -1, -1):
		var m: Dictionary = fil[k]
		var hh: float = font.get_multiline_string_size(str(m["texte"]), HORIZONTAL_ALIGNMENT_LEFT, larg - 20.0, 12).y + 22.0
		if total + hh > dispo:
			break
		total += hh
		blocs.push_front(m)
	var y := y0 + 30.0
	for m in blocs:
		var col := Color(1.0, 0.75, 0.4) if m["caisse"] else Color(0.8, 0.9, 1.0)
		draw_string(font, Vector2(x + 10, y + 11), "%s à %s · jour %d" % [m["de"], m["vers"], m["jour"]], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
		var hh2: float = font.get_multiline_string_size(str(m["texte"]), HORIZONTAL_ALIGNMENT_LEFT, larg - 20.0, 12).y
		draw_multiline_string(font, Vector2(x + 10, y + 26), str(m["texte"]), HORIZONTAL_ALIGNMENT_LEFT, larg - 20.0, 12, 3, Color.WHITE)
		y += hh2 + 22.0
