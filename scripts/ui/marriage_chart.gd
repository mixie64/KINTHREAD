class_name MarriageFormChart
extends Control
## 婚姻形式历史分布图：按年份堆叠展示各类婚姻形式实际发生的次数。

const SERIES := [
	["monogamy", "一夫一妻制", Color(0.82, 0.66, 0.4)],
	["polygyny", "一夫多妻制", Color(0.74, 0.36, 0.28)],
	["polyandry", "一妻多夫制", Color(0.3, 0.56, 0.6)],
	["polygamy", "双方多配偶", Color(0.56, 0.44, 0.68)],
	["group_marriage", "群婚制", Color(0.5, 0.64, 0.38)],
]

var buckets: Array = []
var ticks_per_year: int = 20


func _ready() -> void:
	custom_minimum_size = Vector2(0, 180)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_data(list: Array, tpy: int) -> void:
	buckets = list
	ticks_per_year = maxi(tpy, 1)
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var left := 46.0
	var right := size.x - 20.0
	var top := 18.0
	var bottom := size.y - 34.0
	var plot_w := maxf(right - left, 10.0)
	var plot_h := maxf(bottom - top, 10.0)
	draw_line(Vector2(left, bottom), Vector2(right, bottom), Color(0.5, 0.43, 0.32, 0.7), 1.2, true)
	draw_line(Vector2(left, top), Vector2(left, bottom), Color(0.5, 0.43, 0.32, 0.45), 1.0, true)
	if buckets.is_empty():
		draw_string(font, Vector2(left + 10.0, (top + bottom) * 0.5), "尚无婚姻记录", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.7, 0.64, 0.53))
		return
	var max_total := 1
	for b_v in buckets:
		var b: Dictionary = b_v
		var total := 0
		for s in SERIES:
			total += int(b.get(str(s[0]), 0))
		max_total = maxi(max_total, total)
	# 纵轴刻度
	for k in range(0, max_total + 1):
		if max_total > 5 and k % int(ceil(float(max_total) / 4.0)) != 0 and k != max_total:
			continue
		var y := bottom - plot_h * float(k) / float(max_total)
		draw_line(Vector2(left - 4.0, y), Vector2(right, y), Color(0.45, 0.39, 0.3, 0.25), 1.0)
		var label := str(k)
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, Vector2(left - 8.0 - tw, y + 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.62, 0.56, 0.45))
	var n := buckets.size()
	var slot_w := plot_w / float(n)
	var bar_w := clampf(slot_w * 0.58, 5.0, 34.0)
	var label_every := maxi(int(ceil(float(n) / 10.0)), 1)
	for i in range(n):
		var b2: Dictionary = buckets[i]
		var total2 := 0
		for s2 in SERIES:
			total2 += int(b2.get(str(s2[0]), 0))
		if total2 <= 0:
			continue
		var cx := left + slot_w * (float(i) + 0.5)
		var y_base := bottom
		for s3 in SERIES:
			var cnt := int(b2.get(str(s3[0]), 0))
			if cnt <= 0:
				continue
			var seg_h := plot_h * float(cnt) / float(max_total)
			draw_rect(Rect2(cx - bar_w * 0.5, y_base - seg_h, bar_w, maxf(seg_h - 1.0, 1.0)), s3[2], true)
			y_base -= seg_h
		if i % label_every == 0:
			var yr_label := "第%d年" % int(b2.get("year", 0))
			var lw := font.get_string_size(yr_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_string(font, Vector2(cx - lw * 0.5, bottom + 18.0), yr_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.62, 0.56, 0.45))
