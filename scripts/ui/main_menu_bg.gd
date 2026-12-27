extends Control
## 主菜单像素风黄昏村落背景：暮色天空、流云与新月、落日、层叠远山与薄雾、林线、亮着暖窗的茅屋、
## 篝火旁的家人剪影、萤火与火星。全部用程序化像素块绘制，不依赖外部贴图；按 1280×720 基准等比适配。

const BASE := Vector2(1280.0, 720.0)

var _stars: Array = []
var _fireflies: Array = []
var _clouds: Array = []
var _t: float = 0.0
var _redraw_acc: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261227
	for i in range(130):
		_stars.append({
			"x": rng.randf_range(0.01, 0.99),
			"y": rng.randf_range(0.01, 0.43),
			"a": rng.randf_range(0.16, 0.85),
			"s": rng.randf_range(1.0, 2.6),
			"ph": rng.randf_range(0.0, TAU),
			"sp": rng.randf_range(0.5, 1.6),
			"bright": rng.randf() < 0.14,
		})
	for i in range(24):
		_fireflies.append({
			"x": rng.randf_range(0.03, 0.97),
			"y": rng.randf_range(0.68, 0.94),
			"ph": rng.randf_range(0.0, TAU),
			"sp": rng.randf_range(0.5, 1.2),
			"amp": rng.randf_range(6.0, 16.0),
			"r": rng.randf_range(1.6, 2.8),
		})
	# 流云：高位冷紫云与近地平线暖色薄云
	var cloud_specs := [
		[0.06, 0.22, 0.26, 0.020, 0.20, 0.44, 0.46, 0.56],
		[0.42, 0.17, 0.32, 0.024, 0.14, 0.50, 0.48, 0.62],
		[0.72, 0.28, 0.24, 0.018, 0.16, 0.52, 0.45, 0.58],
		[0.18, 0.42, 0.34, 0.030, 0.20, 0.62, 0.46, 0.52],
		[0.55, 0.48, 0.38, 0.026, 0.18, 0.70, 0.50, 0.48],
		[0.84, 0.44, 0.26, 0.022, 0.22, 0.68, 0.48, 0.46],
		[0.30, 0.57, 0.30, 0.016, 0.24, 0.84, 0.58, 0.42],
	]
	for cs in cloud_specs:
		_clouds.append({
			"x": float(cs[0]), "y": float(cs[1]), "w": float(cs[2]), "h": float(cs[3]),
			"speed": float(cs[4]), "cr": float(cs[5]), "cg": float(cs[6]), "cb": float(cs[7]),
		})
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	_t += delta
	_redraw_acc += delta
	if _redraw_acc >= 0.05:
		_redraw_acc = 0.0
		queue_redraw()


func _sx(v: float) -> float:
	return v * size.x / BASE.x


func _sy(v: float) -> float:
	return v * size.y / BASE.y


func _draw() -> void:
	if size.x < 4.0 or size.y < 4.0:
		return
	_draw_sky()
	_draw_stars_and_moon()
	_draw_clouds()
	# 远山 → 落日 → 薄雾 → 中近山与林线，形成大气层次
	_draw_ridge(0.605, [Color("3a3f5c"), Color("4b5074")], 12.0, 10.0)
	_draw_sun()
	_draw_mist(0.60, 0.055, Color(0.86, 0.56, 0.46, 0.10))
	_draw_ridge(0.636, [Color("2b2e47"), Color("3a3d5a")], 53.0, 24.0)
	_draw_mist(0.648, 0.04, Color(0.72, 0.56, 0.55, 0.07))
	_draw_ridge(0.668, [Color("1e2132"), Color("2a2d42")], 91.0, 16.0)
	_draw_forest_line(0.688, Color("17262d"), 18.0, 0.0)
	_draw_forest_line(0.704, Color("0e161a"), 22.0, 20.0)
	_draw_ground()
	_draw_mid_trees()
	# 村落
	_draw_hut(Vector2(170.0, 585.0), 128.0, 86.0, 1.0)
	_draw_hut(Vector2(310.0, 604.0), 96.0, 68.0, 0.85)
	_draw_hut(Vector2(1010.0, 580.0), 150.0, 98.0, 1.05)
	_draw_hut(Vector2(1140.0, 606.0), 88.0, 62.0, 0.8)
	_draw_hut(Vector2(520.0, 616.0), 74.0, 52.0, 0.62)
	_draw_fences()
	# 篝火与家人剪影（主题：爱、婚姻与家庭）
	_draw_ground_warmth()
	_draw_campfire(Vector2(724.0, 648.0))
	_draw_family_silhouette(Vector2(648.0, 652.0))
	_draw_foreground()
	_draw_fireflies()
	_draw_vignette()


func _draw_sky() -> void:
	# 更饱满的暮色分层：深靛夜空 → 紫灰 → 玫红 → 琥珀地平线
	var sky_colors := [
		Color("08101c"), Color("0d1828"), Color("142338"), Color("1e3047"),
		Color("2e3b52"), Color("494560"), Color("6d5266"), Color("945c5c"),
		Color("bd7550"), Color("d89158"),
	]
	var horizon := 0.70
	var steps := 64
	for i in range(steps):
		var t := float(i) / float(steps - 1)
		var f := t * float(sky_colors.size() - 1)
		var idx := mini(int(floor(f)), sky_colors.size() - 2)
		var frac := f - float(idx)
		var c: Color = (sky_colors[idx] as Color).lerp(sky_colors[idx + 1], frac)
		var y0 := _sy(BASE.y * horizon * float(i) / float(steps))
		var y1 := _sy(BASE.y * horizon * float(i + 1) / float(steps))
		draw_rect(Rect2(0.0, y0, size.x, y1 - y0 + 1.0), c, true)


func _draw_stars_and_moon() -> void:
	for st_v in _stars:
		var st: Dictionary = st_v
		var p := Vector2(float(st["x"]) * size.x, float(st["y"]) * size.y)
		var tw := 0.62 + 0.38 * sin(_t * float(st["sp"]) + float(st["ph"]))
		var a := float(st["a"]) * tw
		var s := float(st["s"])
		var col := Color(0.98, 0.91, 0.76, a)
		draw_rect(Rect2(floorf(p.x), floorf(p.y), s, s), col, true)
		if bool(st["bright"]):
			var ext := s * 2.2
			draw_rect(Rect2(floorf(p.x - ext), floorf(p.y + s * 0.35), ext * 2.0 + s, 1.0), Color(0.98, 0.91, 0.76, a * 0.42), true)
			draw_rect(Rect2(floorf(p.x + s * 0.35), floorf(p.y - ext), 1.0, ext * 2.0 + s), Color(0.98, 0.91, 0.76, a * 0.42), true)
	# 右上角新月与柔光
	var moon := Vector2(size.x * 0.865, size.y * 0.135)
	var mr := _sy(21.0)
	draw_circle(moon, mr * 3.6, Color(0.96, 0.88, 0.68, 0.04))
	draw_circle(moon, mr * 2.2, Color(0.96, 0.88, 0.68, 0.065))
	draw_circle(moon, mr * 1.5, Color(0.98, 0.92, 0.76, 0.06))
	# 月牙：外圆减去右上偏移的内圆，形成两端尖细的弯月
	var cres := PackedVector2Array()
	for i in range(25):
		var a := deg_to_rad(lerpf(23.2, 261.0, float(i) / 24.0))
		cres.append(moon + Vector2(cos(a), sin(a)) * mr)
	var inner_c := moon + Vector2(mr * 0.45, -mr * 0.35)
	var inner_r := mr * 0.88
	for i in range(1, 20):
		var a2 := deg_to_rad(lerpf(226.5, 57.8, float(i) / 20.0))
		cres.append(inner_c + Vector2(cos(a2), sin(a2)) * inner_r)
	draw_colored_polygon(cres, Color(0.98, 0.93, 0.78, 0.95))
	# 月牙边缘的小亮星
	for off_v in [Vector2(-46.0, -18.0), Vector2(34.0, 26.0), Vector2(-28.0, 30.0)]:
		var off: Vector2 = off_v
		var sp: Vector2 = moon + Vector2(_sx(off.x), _sy(off.y))
		draw_rect(Rect2(floorf(sp.x), floorf(sp.y), 2.0, 2.0), Color(0.98, 0.92, 0.78, 0.75), true)


func _draw_clouds() -> void:
	for cv in _clouds:
		var c: Dictionary = cv
		var x := fmod(float(c["x"]) + _t * float(c["speed"]) * 0.01, 1.24) - 0.10
		var px := x * size.x
		var py := _sy(BASE.y * float(c["y"]))
		var pw := _sx(BASE.x * float(c["w"]))
		var ph := _sy(BASE.y * float(c["h"]))
		var col := Color(float(c["cr"]), float(c["cg"]), float(c["cb"]))
		# 像素云：多层错落横条，两端逐级收窄并降低透明度，避免生硬的矩形边缘
		var rows := [
			[0.0, 1.0, 0.0, 0.045],
			[0.08, 0.84, -0.50, 0.06],
			[0.18, 0.64, -1.00, 0.075],
			[0.30, 0.40, -0.55, 0.07],
			[0.04, 0.92, 0.80, 0.04],
		]
		for rv in rows:
			var r: Array = rv
			var rx := px + pw * float(r[0])
			var rw := pw * float(r[1])
			var ry := py + ph * float(r[2])
			var rh := ph * (0.55 if float(r[2]) < 0.2 else 0.42)
			draw_rect(Rect2(rx, ry, rw, rh), Color(col.r, col.g, col.b, float(r[3])), true)
		# 两端小团块，柔化云头
		draw_rect(Rect2(px - pw * 0.04, py + ph * 0.35, pw * 0.14, ph * 0.5), Color(col.r, col.g, col.b, 0.035), true)
		draw_rect(Rect2(px + pw * 0.90, py + ph * 0.25, pw * 0.12, ph * 0.5), Color(col.r, col.g, col.b, 0.035), true)


func _draw_sun() -> void:
	var sun_c := Vector2(size.x * 0.57, size.y * 0.588)
	var sun_r := _sy(44.0)
	var pulse := 1.0 + 0.03 * sin(_t * 1.1)
	draw_circle(sun_c, sun_r * 4.6 * pulse, Color(0.98, 0.62, 0.34, 0.055))
	draw_circle(sun_c, sun_r * 3.1 * pulse, Color(0.99, 0.68, 0.38, 0.09))
	draw_circle(sun_c, sun_r * 2.0, Color(1.0, 0.76, 0.46, 0.16))
	draw_circle(sun_c, sun_r, Color(1.0, 0.84, 0.56, 0.94))
	draw_circle(sun_c, sun_r * 0.72, Color(1.0, 0.92, 0.70, 0.96))
	# 掠过落日的细薄云带
	draw_rect(Rect2(sun_c.x - sun_r * 2.6, sun_c.y + sun_r * 0.22, sun_r * 5.2, _sy(4.0)), Color(0.42, 0.28, 0.30, 0.42), true)
	draw_rect(Rect2(sun_c.x - sun_r * 1.8, sun_c.y + sun_r * 0.52, sun_r * 3.4, _sy(3.0)), Color(0.48, 0.30, 0.30, 0.34), true)


func _draw_mist(y_ratio: float, height_ratio: float, color: Color) -> void:
	var bands := 6
	for i in range(bands):
		var t := float(i) / float(bands - 1)
		var a := color.a * (1.0 - absf(t * 2.0 - 1.0) * 0.55)
		var y := _sy(BASE.y * (y_ratio - height_ratio * 0.5 + height_ratio * t))
		draw_rect(Rect2(0.0, y, size.x, _sy(BASE.y * height_ratio / float(bands)) + 1.0), Color(color.r, color.g, color.b, a), true)


func _draw_ridge(horizon_ratio: float, colors: Array, phase: float, amp_shift: float) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	pts.append(Vector2(0.0, _sy(BASE.y)))
	var steps := 64
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var x := t * BASE.x
		var wave := sin(t * 9.0 + phase * 0.05) * 26.0 + sin(t * 21.0 + phase * 0.11) * 12.0 + sin(t * 3.2 + phase) * 34.0
		var y := BASE.y * horizon_ratio - 44.0 - wave - amp_shift
		pts.append(Vector2(_sx(x), _sy(y)))
	pts.append(Vector2(size.x, _sy(BASE.y)))
	draw_colored_polygon(pts, colors[0])
	for i in range(0, steps, 2):
		var t2 := float(i) / float(steps)
		var x2 := t2 * BASE.x
		var wave2 := sin(t2 * 9.0 + phase * 0.05) * 26.0 + sin(t2 * 21.0 + phase * 0.11) * 12.0 + sin(t2 * 3.2 + phase) * 34.0
		var y2 := BASE.y * horizon_ratio - 44.0 - wave2 - amp_shift
		draw_rect(Rect2(_sx(x2), _sy(y2 + 3.0), _sx(14.0), _sy(2.0)), colors[1], true)


func _draw_forest_line(base_ratio: float, color: Color, height: float, phase: float) -> void:
	var x := -20.0
	var idx := 0
	while x < BASE.x + 20.0:
		var h := height + float((idx * 37) % 17)
		var w := 16.0 + float((idx * 13) % 9)
		var by := _sy(BASE.y * base_ratio)
		var px := _sx(x)
		draw_colored_polygon(PackedVector2Array([
			Vector2(px - _sx(w), by + _sy(4.0)),
			Vector2(px, by - _sy(h)),
			Vector2(px + _sx(w), by + _sy(4.0)),
		]), color)
		draw_rect(Rect2(px - _sx(2.5), by - _sy(4.0), _sx(5.0), _sy(12.0)), color, true)
		x += w * 1.15
		idx += 1


func _draw_ground() -> void:
	var top := _sy(BASE.y * 0.708)
	draw_rect(Rect2(0.0, top, size.x, size.y - top), Color("17130e"), true)
	draw_rect(Rect2(0.0, top, size.x, _sy(6.0)), Color("3a2c1c"), true)
	draw_rect(Rect2(0.0, top + _sy(6.0), size.x, _sy(3.0)), Color("2c2217"), true)
	draw_rect(Rect2(0.0, top + _sy(9.0), size.x, _sy(28.0)), Color("1e1812"), true)
	draw_rect(Rect2(0.0, top + _sy(60.0), size.x, size.y - top - _sy(60.0)), Color("100e0b"), true)
	# 地表像素纹理带
	for i in range(7):
		var y := top + _sy(14.0 + float(i) * 13.0)
		var a := 0.05 + 0.012 * float(i)
		draw_rect(Rect2(0.0, y, size.x, _sy(4.0)), Color(0.55, 0.44, 0.30, a), true)
	# 通往篝火的小径
	_draw_path(PackedVector2Array([
		Vector2(_sx(250.0), _sy(606.0)), Vector2(_sx(340.0), _sy(612.0)),
		Vector2(_sx(700.0), _sy(654.0)), Vector2(_sx(720.0), _sy(676.0)),
		Vector2(_sx(610.0), _sy(684.0)), Vector2(_sx(290.0), _sy(640.0)),
	]), Color(0.30, 0.23, 0.15, 0.85))
	_draw_path(PackedVector2Array([
		Vector2(_sx(1010.0), _sy(608.0)), Vector2(_sx(930.0), _sy(614.0)),
		Vector2(_sx(752.0), _sy(652.0)), Vector2(_sx(742.0), _sy(674.0)),
		Vector2(_sx(840.0), _sy(682.0)), Vector2(_sx(1000.0), _sy(636.0)),
	]), Color(0.30, 0.23, 0.15, 0.80))
	# 小径中心浅色磨损
	_draw_path(PackedVector2Array([
		Vector2(_sx(320.0), _sy(626.0)), Vector2(_sx(612.0), _sy(664.0)),
		Vector2(_sx(724.0), _sy(662.0)), Vector2(_sx(842.0), _sy(666.0)),
		Vector2(_sx(980.0), _sy(622.0)), Vector2(_sx(990.0), _sy(632.0)),
		Vector2(_sx(840.0), _sy(678.0)), Vector2(_sx(724.0), _sy(674.0)),
		Vector2(_sx(610.0), _sy(676.0)), Vector2(_sx(312.0), _sy(636.0)),
	]), Color(0.42, 0.33, 0.22, 0.42))


func _draw_path(pts: PackedVector2Array, color: Color) -> void:
	draw_colored_polygon(pts, color)


func _draw_mid_trees() -> void:
	# 中景松树与灌木，增加村落前后的纵深
	for spec in [
		[Vector2(56.0, 596.0), 92.0], [Vector2(104.0, 610.0), 64.0],
		[Vector2(430.0, 600.0), 70.0], [Vector2(884.0, 602.0), 78.0],
		[Vector2(938.0, 612.0), 52.0], [Vector2(1236.0, 598.0), 96.0],
	]:
		_draw_pine(spec[0] as Vector2, float(spec[1]))
	for spec2 in [
		[Vector2(258.0, 622.0), 46.0], [Vector2(380.0, 630.0), 38.0],
		[Vector2(968.0, 628.0), 44.0], [Vector2(1188.0, 628.0), 40.0],
	]:
		_draw_bush(spec2[0] as Vector2, float(spec2[1]))


func _draw_pine(pos: Vector2, height: float) -> void:
	var px := _sx(pos.x)
	var by := _sy(pos.y)
	var h := _sy(height)
	var w := _sx(height * 0.34)
	draw_rect(Rect2(px - _sx(3.0), by - h * 0.18, _sx(6.0), h * 0.22), Color("17110c"), true)
	for layer in range(4):
		var lt := float(layer) / 3.0
		var ly := by - h * 0.12 - h * 0.82 * lt
		var lw := w * (1.0 - lt * 0.62)
		var lh := h * 0.38
		draw_colored_polygon(PackedVector2Array([
			Vector2(px - lw, ly), Vector2(px, ly - lh), Vector2(px + lw, ly),
		]), Color("101b1c") if layer % 2 == 0 else Color("0d1617"))
		# 靠篝火一侧的暖色轮廓光
		draw_line(Vector2(px + lw * 0.55, ly - lh * 0.35), Vector2(px + lw * 0.98, ly), Color(0.72, 0.42, 0.22, 0.22), 1.5, true)


func _draw_bush(pos: Vector2, w: float) -> void:
	var px := _sx(pos.x)
	var py := _sy(pos.y)
	var pw := _sx(w)
	draw_circle(Vector2(px, py), pw * 0.5, Color("0f1918"))
	draw_circle(Vector2(px - pw * 0.35, py + pw * 0.12), pw * 0.34, Color("0d1515"))
	draw_circle(Vector2(px + pw * 0.38, py + pw * 0.10), pw * 0.36, Color("121d1c"))


func _draw_hut(pos: Vector2, w: float, h: float, scale_k: float) -> void:
	var px := _sx(pos.x)
	var py := _sy(pos.y)
	var pw := _sx(w) * scale_k
	var ph := _sy(h) * scale_k
	# 屋顶高度先算出来，用于烟囱烟雾
	var roof_h := ph * 0.72
	# 地面阴影与窗前暖光池
	draw_rect(Rect2(px - pw * 0.08, py + ph * 0.92, pw * 1.16, _sy(8.0)), Color(0.04, 0.035, 0.03, 0.65), true)
	draw_circle(Vector2(px + pw * 0.74, py + ph * 1.0), pw * 0.42, Color(0.96, 0.62, 0.28, 0.07))
	draw_circle(Vector2(px + pw * 0.50, py + ph * 1.02), pw * 0.30, Color(0.98, 0.68, 0.32, 0.08))
	# 烟囱与袅袅炊烟
	var chimney := Vector2(px + pw * 0.72, py - roof_h * 0.55)
	draw_rect(Rect2(chimney.x - _sx(7.0), chimney.y - _sy(16.0), _sx(14.0), _sy(22.0)), Color("3a2a1d"), true)
	draw_rect(Rect2(chimney.x - _sx(9.0), chimney.y - _sy(19.0), _sx(18.0), _sy(5.0)), Color("4c3826"), true)
	for i in range(5):
		var st := fmod(_t * 0.16 + float(i) * 0.19 + pos.x * 0.013, 1.0)
		var sx := chimney.x + _sx(10.0 + float(i) * 3.0) + sin(_t * 0.7 + float(i) * 1.3 + pos.x) * _sx(9.0) * st
		var sy := chimney.y - _sy(22.0) - st * _sy(70.0)
		var sa := (1.0 - st) * 0.22
		var sr := _sx(5.0 + st * 9.0)
		draw_circle(Vector2(sx, sy), sr, Color(0.78, 0.74, 0.70, sa))
	# 墙体：土墙与木梁
	draw_rect(Rect2(px, py, pw, ph), Color("3d2c20"), true)
	draw_rect(Rect2(px + _sx(4.0), py + _sy(6.0), pw - _sx(8.0), ph - _sy(6.0)), Color("4c3828"), true)
	for i in range(1, 4):
		var bx := px + pw * float(i) / 4.0
		draw_rect(Rect2(bx - _sx(1.5), py + _sy(2.0), _sx(3.0), ph - _sy(2.0)), Color("2b1f17"), true)
	# 屋顶下方暖色反光
	draw_rect(Rect2(px + _sx(4.0), py + _sy(6.0), pw - _sx(8.0), _sy(5.0)), Color(0.72, 0.46, 0.24, 0.22), true)
	# 茅草屋顶（分层像素）
	var roof_pts := PackedVector2Array([
		Vector2(px - pw * 0.14, py + _sy(4.0)),
		Vector2(px + pw * 0.5, py - roof_h),
		Vector2(px + pw * 1.14, py + _sy(4.0)),
	])
	draw_colored_polygon(roof_pts, Color("6a4a2a"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(px - pw * 0.14, py + _sy(4.0)),
		Vector2(px + pw * 0.5, py - roof_h),
		Vector2(px + pw * 0.5, py - roof_h + _sy(10.0)),
		Vector2(px + pw * 0.06, py + _sy(4.0)),
	]), Color("805a32"))
	# 茅草层次纹理
	for k in range(1, 6):
		var kt := float(k) / 6.0
		var ly := py + _sy(4.0) - roof_h * kt
		var half := pw * 0.64 * (1.0 - kt)
		draw_rect(Rect2(px + pw * 0.5 - half, ly, half * 2.0, _sy(2.5)), Color(0.28, 0.19, 0.11, 0.52), true)
	# 屋檐与屋脊
	draw_rect(Rect2(px - pw * 0.16, py + _sy(2.0), pw * 1.32, _sy(6.0)), Color("3f2c1a"), true)
	draw_rect(Rect2(px + pw * 0.5 - _sx(3.0), py - roof_h - _sy(6.0), _sx(6.0), _sy(8.0)), Color("4a331e"), true)
	# 受暮色映照的屋脊高光
	draw_line(Vector2(px + pw * 0.5, py - roof_h), Vector2(px + pw * 1.10, py), Color(0.94, 0.62, 0.34, 0.30), maxf(1.2, _sy(1.6)), true)
	# 门与暖光窗
	draw_rect(Rect2(px + pw * 0.38, py + ph * 0.42, pw * 0.24, ph * 0.58), Color("1b130d"), true)
	draw_rect(Rect2(px + pw * 0.41, py + ph * 0.46, pw * 0.18, ph * 0.5), Color("2a1c12"), true)
	draw_rect(Rect2(px + pw * 0.47, py + ph * 0.60, pw * 0.05, ph * 0.32), Color(0.96, 0.66, 0.32, 0.55), true)
	var win := Rect2(px + pw * 0.68, py + ph * 0.34, pw * 0.16, ph * 0.2)
	draw_circle(win.get_center(), win.size.y * 2.4, Color(0.96, 0.66, 0.30, 0.11))
	draw_circle(win.get_center(), win.size.y * 1.4, Color(0.98, 0.74, 0.40, 0.13))
	draw_rect(win, Color("f0b45a"), true)
	draw_rect(Rect2(win.position.x + win.size.x * 0.30, win.position.y + win.size.y * 0.18, win.size.x * 0.40, win.size.y * 0.64), Color("ffe3a0"), true)
	draw_rect(Rect2(win.position.x + win.size.x * 0.45, win.position.y, _sx(2.0), win.size.y), Color("5b3a1c"), true)
	draw_rect(Rect2(win.position.x, win.position.y + win.size.y * 0.45, win.size.x, _sy(2.0)), Color("5b3a1c"), true)
	# 门边挂灯
	var lamp := Vector2(px + pw * 0.34, py + ph * 0.44)
	draw_circle(lamp, _sx(10.0), Color(0.98, 0.70, 0.34, 0.16))
	draw_rect(Rect2(lamp.x - _sx(2.5), lamp.y - _sy(4.0), _sx(5.0), _sy(8.0)), Color("ffd48a"), true)


func _draw_fences() -> void:
	# 左侧与右侧屋前的木栅栏，增加生活气息
	_draw_fence_run(64.0, 250.0, 612.0, 620.0)
	_draw_fence_run(950.0, 1092.0, 612.0, 618.0)
	_draw_fence_run(1130.0, 1230.0, 624.0, 630.0)


func _draw_fence_run(x0: float, x1: float, y0: float, y1: float) -> void:
	var steps := int(maxf(2.0, (x1 - x0) / 30.0))
	var rail := Color("3a2a1c")
	var top := Color("5a4229")
	var prev := Vector2(_sx(x0), _sy(y0))
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var cur := Vector2(_sx(lerpf(x0, x1, t)), _sy(lerpf(y0, y1, t)))
		draw_line(prev + Vector2(0.0, -_sy(8.0)), cur + Vector2(0.0, -_sy(8.0)), rail, maxf(1.5, _sy(2.2)), true)
		draw_line(prev + Vector2(0.0, -_sy(3.0)), cur + Vector2(0.0, -_sy(3.0)), top, maxf(1.0, _sy(1.4)), true)
		draw_rect(Rect2(cur.x - _sx(2.2), cur.y - _sy(15.0), _sx(4.4), _sy(16.0)), rail, true)
		draw_rect(Rect2(cur.x - _sx(2.2), cur.y - _sy(15.0), _sx(4.4), _sy(2.5)), top, true)
		prev = cur


func _draw_ground_warmth() -> void:
	# 篝火在地面的暖色光晕
	var c := Vector2(_sx(724.0), _sy(654.0))
	draw_circle(c, _sx(190.0), Color(0.95, 0.52, 0.22, 0.045))
	draw_circle(c, _sx(120.0), Color(0.98, 0.60, 0.26, 0.07))
	draw_circle(c, _sx(64.0), Color(1.0, 0.72, 0.36, 0.10))


func _draw_campfire(pos: Vector2) -> void:
	var c := Vector2(_sx(pos.x), _sy(pos.y))
	var flick := 1.0 + 0.07 * sin(_t * 7.0) + 0.04 * sin(_t * 11.3 + 1.0)
	var glow_r := _sy(112.0) * flick
	draw_circle(c + Vector2(0.0, -_sy(18.0)), glow_r, Color(0.95, 0.52, 0.22, 0.055))
	draw_circle(c + Vector2(0.0, -_sy(14.0)), glow_r * 0.62, Color(0.98, 0.60, 0.25, 0.09))
	draw_circle(c + Vector2(0.0, -_sy(8.0)), glow_r * 0.34, Color(1.0, 0.72, 0.36, 0.12))
	# 石圈
	for i in range(8):
		var ang := float(i) / 8.0 * TAU
		var p := c + Vector2(cos(ang) * _sx(24.0), sin(ang) * _sy(7.5) + _sy(4.0))
		draw_rect(Rect2(p.x - _sx(4.5), p.y - _sy(3.0), _sx(9.0), _sy(5.0)), Color("4c463d"), true)
		draw_rect(Rect2(p.x - _sx(4.5), p.y - _sy(3.0), _sx(9.0), _sy(1.6)), Color(0.62, 0.54, 0.44, 0.55), true)
	# 柴火与火焰像素
	draw_rect(Rect2(c.x - _sx(20.0), c.y - _sy(2.0), _sx(40.0), _sy(6.0)), Color("2a1b10"), true)
	draw_rect(Rect2(c.x - _sx(14.0), c.y - _sy(6.0), _sx(28.0), _sy(4.0)), Color("3d2817"), true)
	var fh1 := _sy(22.0 + 4.0 * sin(_t * 8.0))
	var fh2 := _sy(32.0 + 5.0 * sin(_t * 9.5 + 0.8))
	var fh3 := _sy(24.0 + 3.0 * sin(_t * 10.7 + 2.0))
	draw_rect(Rect2(c.x - _sx(12.0), c.y - fh1, _sx(24.0), fh1), Color("e2692c"), true)
	draw_rect(Rect2(c.x - _sx(7.0), c.y - fh2, _sx(14.0), fh2), Color("f59a3c"), true)
	draw_rect(Rect2(c.x - _sx(3.0), c.y - fh3, _sx(7.0), fh3), Color("ffe08a"), true)
	draw_rect(Rect2(c.x - _sx(1.5), c.y - _sy(12.0), _sx(3.5), _sy(9.0)), Color("fff3c4"), true)
	# 火星
	for i in range(9):
		var ph := float(i) * 1.7 + pos.x * 0.01
		var rise := fmod(_t * (0.28 + 0.05 * float(i % 3)) + float(i) * 0.13, 1.0)
		var sp := c + Vector2(sin(_t * 1.8 + ph) * _sx(16.0) * rise + _sx(6.0) * float(i % 3 - 1), -_sy(34.0) - rise * _sy(92.0))
		var sa := (1.0 - rise) * 0.85
		var ss := _sx(2.0 + float(i % 2) * 1.0)
		draw_rect(Rect2(sp.x, sp.y, ss, ss), Color(1.0, 0.76, 0.38, sa), true)


func _draw_family_silhouette(pos: Vector2) -> void:
	var c := Vector2(_sx(pos.x), _sy(pos.y))
	var rim := Color(0.86, 0.44, 0.20, 0.55)
	var rim_off := Vector2(_sx(4.0), -_sy(2.0))
	_family_parts(c + rim_off, rim)
	_family_parts(c, Color("0a0806"))


func _family_parts(c: Vector2, col: Color) -> void:
	var s := func(x: float) -> float: return _sx(x)
	var sy := func(y: float) -> float: return _sy(y)
	# 母亲（左侧，长发长裙）
	draw_circle(c + Vector2(s.call(-40.0), sy.call(-78.0)), s.call(9.5), col)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(s.call(-49.0), sy.call(-68.0)),
		c + Vector2(s.call(-31.0), sy.call(-68.0)),
		c + Vector2(s.call(-26.0), sy.call(-12.0)),
		c + Vector2(s.call(-54.0), sy.call(-12.0)),
	]), col)
	draw_rect(Rect2(c + Vector2(s.call(-50.0), sy.call(-14.0)), Vector2(s.call(6.0), sy.call(14.0))), col, true)
	draw_rect(Rect2(c + Vector2(s.call(-32.0), sy.call(-14.0)), Vector2(s.call(6.0), sy.call(14.0))), col, true)
	# 父亲（右侧，宽肩）
	draw_circle(c + Vector2(s.call(6.0), sy.call(-84.0)), s.call(10.0), col)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(s.call(-10.0), sy.call(-74.0)),
		c + Vector2(s.call(22.0), sy.call(-74.0)),
		c + Vector2(s.call(17.0), sy.call(-14.0)),
		c + Vector2(s.call(-5.0), sy.call(-14.0)),
	]), col)
	draw_rect(Rect2(c + Vector2(s.call(-5.0), sy.call(-16.0)), Vector2(s.call(8.0), sy.call(16.0))), col, true)
	draw_rect(Rect2(c + Vector2(s.call(10.0), sy.call(-16.0)), Vector2(s.call(8.0), sy.call(16.0))), col, true)
	# 牵手的手臂
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(s.call(-30.0), sy.call(-58.0)),
		c + Vector2(s.call(-24.0), sy.call(-46.0)),
		c + Vector2(s.call(-2.0), sy.call(-50.0)),
		c + Vector2(s.call(-4.0), sy.call(-60.0)),
	]), col)
	# 孩子（站在父母中间前方）
	draw_circle(c + Vector2(s.call(-14.0), sy.call(-48.0)), s.call(7.5), col)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(s.call(-22.0), sy.call(-40.0)),
		c + Vector2(s.call(-6.0), sy.call(-40.0)),
		c + Vector2(s.call(-4.0), sy.call(-10.0)),
		c + Vector2(s.call(-24.0), sy.call(-10.0)),
	]), col)
	draw_rect(Rect2(c + Vector2(s.call(-21.0), sy.call(-12.0)), Vector2(s.call(5.0), sy.call(12.0))), col, true)
	draw_rect(Rect2(c + Vector2(s.call(-11.0), sy.call(-12.0)), Vector2(s.call(5.0), sy.call(12.0))), col, true)


func _draw_foreground() -> void:
	var base_y := _sy(BASE.y * 0.9)
	# 草簇与野花
	for i in range(84):
		var x := _sx(float(i) * 16.0 + float((i * 17) % 11))
		var y := base_y + _sy(float((i * 23) % 68))
		var h := _sy(6.0 + float((i * 7) % 11))
		var sway := sin(_t * 1.2 + float(i) * 0.7) * _sx(1.2)
		draw_rect(Rect2(x + sway, y - h, _sx(2.0), h), Color(0.16, 0.17, 0.12, 0.85), true)
		draw_rect(Rect2(x + _sx(4.0) + sway * 0.6, y - h * 0.7, _sx(2.0), h * 0.7), Color(0.12, 0.14, 0.10, 0.8), true)
		if i % 11 == 4:
			var fc := Color(0.86, 0.66, 0.62, 0.65) if i % 22 == 4 else Color(0.88, 0.82, 0.62, 0.55)
			draw_rect(Rect2(x + _sx(1.0), y - h - _sy(2.0), _sx(2.5), _sy(2.5)), fc, true)
	# 左右下角高草剪影，形成画框
	for side in [0, 1]:
		var base_x := 0.0 if side == 0 else size.x
		var dir := 1.0 if side == 0 else -1.0
		for i in range(12):
			var bx := base_x + dir * _sx(float(i) * 13.0)
			var by := size.y - _sy(6.0)
			var bh := _sy(26.0 + float((i * 19) % 34))
			var lean := _sx(6.0 + float((i * 7) % 8)) * dir
			draw_line(Vector2(bx, by), Vector2(bx + lean, by - bh), Color(0.07, 0.08, 0.06, 0.9), maxf(1.5, _sx(2.2)), true)
	# 小石子
	for sp in [Vector2(410.0, 690.0), Vector2(604.0, 706.0), Vector2(858.0, 698.0), Vector2(1106.0, 692.0)]:
		var p := Vector2(_sx((sp as Vector2).x), _sy((sp as Vector2).y))
		draw_circle(p, _sx(4.0), Color(0.22, 0.20, 0.17, 0.85))
		draw_rect(Rect2(p.x - _sx(3.0), p.y - _sy(2.0), _sx(5.0), _sy(1.4)), Color(0.34, 0.30, 0.24, 0.6), true)


func _draw_fireflies() -> void:
	for fv in _fireflies:
		var f: Dictionary = fv
		var bx := float(f["x"]) * size.x
		var by := float(f["y"]) * size.y
		var drift_x := sin(_t * float(f["sp"]) + float(f["ph"])) * _sx(float(f["amp"]))
		var drift_y := cos(_t * float(f["sp"]) * 0.8 + float(f["ph"]) * 1.3) * _sy(float(f["amp"]) * 0.6)
		var pulse := 0.35 + 0.65 * (0.5 + 0.5 * sin(_t * 1.7 + float(f["ph"]) * 2.0))
		var p := Vector2(bx + drift_x, by + drift_y)
		var r := _sx(float(f["r"]))
		draw_circle(p, r * 2.8, Color(0.96, 0.88, 0.48, 0.055 * pulse))
		draw_circle(p, r * 1.6, Color(1.0, 0.92, 0.58, 0.20 * pulse))
		draw_circle(p, r, Color(1.0, 0.96, 0.72, 0.85 * pulse))


func _draw_vignette() -> void:
	# 上下柔和暗角 + 两侧轻微压暗，让标题与按钮更突出
	var bands := 8
	for i in range(bands):
		var t := float(i) / float(bands)
		var a := 0.34 * (1.0 - t) * (1.0 - t)
		draw_rect(Rect2(0.0, _sy(84.0 * t), size.x, _sy(84.0 / float(bands)) + 1.0), Color(0.04, 0.03, 0.025, a), true)
		draw_rect(Rect2(0.0, size.y - _sy(72.0 * (1.0 - t)), size.x, _sy(72.0 / float(bands)) + 1.0), Color(0.03, 0.025, 0.02, a), true)
	for i in range(5):
		var t2 := float(i) / 5.0
		var a2 := 0.10 * (1.0 - t2) * (1.0 - t2)
		draw_rect(Rect2(0.0, 0.0, _sx(70.0 * t2), size.y), Color(0.02, 0.025, 0.035, a2), true)
		draw_rect(Rect2(size.x - _sx(70.0 * t2), 0.0, _sx(70.0 * t2), size.y), Color(0.02, 0.025, 0.035, a2), true)
