extends Control

var ego_braking: bool = false
var rear_braking: bool = false
var rear_collision: bool = false
var rear_gap_m: float = 30.0
var collision_flash: float = 0.0
var target_dist_m: float = 30.0

func _draw() -> void:
	var w = size.x
	var h = size.y
	var font = ThemeDB.fallback_font

	# 背景與車道線
	draw_rect(Rect2(0, 0, w, h), Color("#0b1224"))
	draw_rect(Rect2(0, 0, w, h), Color("#334155"), false, 2.0)
	draw_line(Vector2(w * 0.49, 0), Vector2(w * 0.49, h), Color("#facc15"), 2.0)
	draw_line(Vector2(w * 0.51, 0), Vector2(w * 0.51, h), Color("#facc15"), 2.0)

	# 標題
	draw_string(font, Vector2(10, 20), "後車雷達俯視圖", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#94a3b8"))

	# 追撞閃紅遮罩
	if collision_flash > 0.05:
		draw_rect(Rect2(0, 0, w, h), Color(0.94, 0.27, 0.27, collision_flash))

	var ego_y = 55.0
	var ego_bottom = ego_y + 58.0

	# 距離刻度線 (15m / 30m / 50m)
	for d in [15.0, 30.0, 50.0]:
		var line_y = ego_bottom + (d / 50.0) * 165.0
		draw_line(Vector2(w * 0.53, line_y), Vector2(w - 10, line_y), Color(0.58, 0.64, 0.72, 0.35), 1.0)
		draw_string(font, Vector2(12, line_y + 4), "%.0fm 刻度" % d, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#64748b"))

	# 本車
	var ego_rect = Rect2(w * 0.58, ego_y, 48, 58)
	draw_rect(ego_rect, Color("#ef4444") if ego_braking else Color("#38bdf8"))
	draw_string(font, Vector2(ego_rect.position.x + 8, ego_rect.position.y + 34), "本車", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#0f172a"))

	# 後車
	var gap_px = clampf((rear_gap_m / 50.0) * 165.0, 0.0, 175.0)
	var rear_y = ego_bottom + gap_px
	var rear_col = Color("#dc2626") if rear_collision else (Color("#ef4444") if rear_braking else Color("#f59e0b"))
	var rear_rect = Rect2(w * 0.58, rear_y, 48, 58)
	draw_rect(rear_rect, rear_col)
	draw_string(font, Vector2(rear_rect.position.x + 8, rear_rect.position.y + 34), "後車", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#0f172a"))

	# 距離標示
	draw_string(font, Vector2(10, h - 14), "即時距: %.1f m" % rear_gap_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#facc15"))

	if rear_collision:
		draw_string(font, Vector2(w * 0.22, h * 0.5), "💥 發生追撞！", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("#ffffff"))
