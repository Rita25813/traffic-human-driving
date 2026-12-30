extends Node3D

# === 統一標準車體大小（所有情境皆一致） ===
const STD_CAR_SIZE := Vector3(1.9, 1.48, 4.3)

# === 標準 5 情境設定（對齊網頁選單） ===
const SCENARIOS = {
	"S1": "S1 | 對向侵入・寬後車間隙",
	"S2": "S2 | 前方掉落物・寬後車間隙",
	"S3": "S3 | 對向侵入・短後車間隙",
	"S4": "S4 | 前方掉落物・短後車間隙",
	"S5": "S5 | 雙前向危險・短後車・亮斑・右界受限"
}
const DISTANCES = [15.0, 30.0, 50.0]
const ONCOMING_CONDITIONS = ["incident_only", "intrusion_swerve"]
const FIRESTORE_URL = "https://firestore.googleapis.com/v1/projects/traffic-human/databases/(default)/documents/traffic_human_records"
const SPEEDS = [50.0, 70.0, 90.0]

const EXCEL_HEADERS := [
	"組別", "時間", "受測者", "實驗模式", "對向條件", "決策判定",
	"情境代號", "情境名稱", "時速(km/h)", "侵入啟動距離(m)", "煞車RT(ms)",
	"確認E_RT(ms)", "後車距離(m)", "追撞", "碰撞速差(km/h)", "車損(%)", "平均FPS"
]
const SUMMARY_HEADERS := [
	"受測者", "時間", "實驗模式", "車速模式", "正式組數",
	"侵入組平均RT(ms)", "後車追撞次數", "巡航搶按", "過度煞車",
	"正確確認E", "漏按E", "漏煞次數", "疲勞評分", "壓力評分"
]

# === 狀態機 ===
var mixed_speed_mode: bool = true
var trial_speed_kmh: float = 70.0
var sim_state: String = "idle" # idle | cruising | hazard | rear_sim | interval | practice_pause | complete
var trial_queue: Array = []
var practice_queue: Array = []
var current_trial_index: int = -1
var current_practice_index: int = -1
var records: Array = []
var auto_exported_this_session: bool = false

var _excel_path: String = ""
var _csv_path: String = ""
var _excel_trial_rows: Array[String] = []
var _excel_summary_rows: Array[String] = []
var _last_main_win_pos: Vector2i = Vector2i(-999999, -999999)
var _last_main_win_size: Vector2i = Vector2i(-1, -1)

var participant_id: String = ""
var selected_speed_kmh: float = 70.0
var experiment_mode: String = "both" # both | incident_only | intrusion_swerve
var is_practice_trial: bool = false
var false_alarm_count: int = 0
var false_alarm_brake_count: int = 0
var correct_ack_count: int = 0
var missed_brake_count: int = 0
var missed_ack_count: int = 0
var fatigue_score: int = 5
var stress_score: int = 5

var scenario_code: String = "S1"
var follow_dist_m: float = 50.0
var oncoming_condition: String = "intrusion_swerve"
var hazard_base_x: float = -1.8
var intrusion_target_x: float = 1.8

# === 物理與動態變數 ===
var current_speed_kmh: float = 70.0
var ego_speed_ms: float = 70.0 / 3.6
var rear_speed_ms: float = 70.0 / 3.6
var hazard_distance_m: float = 65.0
var rear_gap_m: float = 50.0
var rear_reaction_delay_s: float = 0.9
var rear_sim_time: float = 0.0
var ego_braking: bool = false
var rear_braking: bool = false
var rear_collision: bool = false
var impact_speed_diff: float = 0.0
var damage_pct: float = 0.0

var trial_timer: float = 0.0
var hazard_trigger_delay: float = 1.8
var hazard_start_time_ms: int = 0
var swerve_started: bool = false
var swerve_onset_time_ms: int = 0
var swerve_onset_dist_m: float = 0.0
var current_rt_ms: float = -1.0
var current_ack_rt_ms: float = -1.0
var ack_pressed_this_trial: bool = false
var current_decision_type: String = ""
var interval_timer: float = 0.0
var elapsed_time: float = 0.0
var fps_samples: Array = []
var brake_pitch: float = 0.0

# === 3D 與視覺節點 ===
var camera: Camera3D
var env: Environment
var scenery_items: Array = []
var hazard_root: Node3D
var s5_secondary_hazard: Node3D
var s5_right_barrier: Node3D
var glare_overlay: ColorRect
var speed_hud_label: Label
var false_alarm_label: Label
var rule_banner_label: Label
var feedback_card: PanelContainer
var feedback_card_label: Label
var yellow_light: OmniLight3D
var rescue_light: OmniLight3D
var dash: ColorRect
var dash_rim: ColorRect
var wheel_box: ColorRect

# === 獨立側邊後車模擬視窗 ===
var rear_sim_window: Window
var rear_sim_panel: ColorRect

# === 音效與網路 ===
var sfx_player: AudioStreamPlayer
var http_req: HTTPRequest

# === 視窗節點 ===
var start_dialog: AcceptDialog
var name_input: LineEdit
var speed_option: OptionButton
var condition_option: OptionButton
var name_error_label: Label
var practice_done_dialog: AcceptDialog
var survey_dialog: AcceptDialog
var fatigue_slider: HSlider
var stress_slider: HSlider
var fatigue_val_lbl: Label
var stress_val_lbl: Label
var end_dialog: AcceptDialog

# === 場景 UI 節點 ===
@onready var top_bar: Label = $UI/TopBar
@onready var status_hint: Label = $UI/StatusHint
@onready var rear_result: Label = $UI/RearResult
@onready var start_btn: Button = $UI/StartButton
@onready var export_btn: Button = $UI/ExportButton
@onready var radar: Control = $UI/RadarControl
@onready var beep_player: AudioStreamPlayer = $BeepPlayer


func _ready() -> void:
	randomize()
	_init_export_files()
	_setup_audio_and_http()
	_setup_rear_sim_window()
	_setup_ui()
	_setup_cockpit()
	_setup_dialogs()
	_setup_environment()
	_setup_camera_and_headlights()
	_build_rich_provincial_road()
	_build_sky_stars()
	if not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)
	start_btn.pressed.connect(open_start_dialog)
	export_btn.text = "手動更新 Excel + CSV"
	export_btn.pressed.connect(export_csv_and_excel)
	status_hint.text = "請先閱讀操作規則，並完成 4 題練習組再進入正式實驗。（資料將自動更新至 traffic_human_experiment.xml）"
	open_start_dialog()

func _exit_tree() -> void:
	if is_instance_valid(rear_sim_window):
		rear_sim_window.queue_free()

func _setup_rear_sim_window() -> void:
	if rear_sim_window != null:
		return
	rear_sim_window = Window.new()
	rear_sim_window.title = "後車動態模擬與雷達"
	rear_sim_window.size = Vector2i(330, 520)
	rear_sim_window.unresizable = false
	rear_sim_window.always_on_top = false
	rear_sim_window.close_requested.connect(func():
		rear_sim_window.hide()
	)
	add_child(rear_sim_window)

	rear_sim_panel = ColorRect.new()
	rear_sim_panel.color = Color(0.05, 0.07, 0.12, 1.0)
	rear_sim_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	rear_sim_window.add_child(rear_sim_panel)

	if radar.get_parent() != rear_sim_panel:
		radar.reparent(rear_sim_panel)
	if rear_result.get_parent() != rear_sim_panel:
		rear_result.reparent(rear_sim_panel)

	_position_rear_sim_window(true)
	rear_sim_window.hide()

func _position_rear_sim_window(force: bool = false) -> void:
	if not is_instance_valid(rear_sim_window):
		return
	var main_win := get_window()
	if main_win == null:
		return
	var win_pos := main_win.position
	var win_size := main_win.size
	if not force and win_pos == _last_main_win_pos and win_size == _last_main_win_size:
		return
	_last_main_win_pos = win_pos
	_last_main_win_size = win_size

	var screen_idx := main_win.current_screen
	var usable := DisplayServer.screen_get_usable_rect(screen_idx)
	var desired_x := win_pos.x + win_size.x + 12
	if desired_x + rear_sim_window.size.x > usable.end.x:
		desired_x = maxi(usable.position.x, win_pos.x - rear_sim_window.size.x - 12)
	var desired_y := clampi(win_pos.y, usable.position.y, maxi(usable.position.y, usable.end.y - rear_sim_window.size.y))
	rear_sim_window.position = Vector2i(desired_x, desired_y)

func _init_export_files() -> void:
	_excel_path = _get_export_dir().path_join("traffic_human_experiment.xml")
	_load_existing_excel_rows()
	_csv_path = _get_export_dir().path_join("driving_brake_lab_data.csv")
	if not FileAccess.file_exists(_csv_path):
		var f := FileAccess.open(_csv_path, FileAccess.WRITE)
		if f:
			f.store_buffer(PackedByteArray([0xEF, 0xBB, 0xBF]))
			f.store_line("組別,時間,受測者,實驗模式,對向條件,決策判定,情境代號,情境名稱,時速(km/h),侵入啟動距離(m),煞車RT(ms),確認E_RT(ms),後車距離(m),追撞,碰撞速差(km/h),車損(%),平均FPS,巡航搶按,過度煞車,正確確認E,漏按E,漏煞次數,疲勞評分,壓力評分")
			f.close()

func _on_viewport_resized() -> void:
	_setup_ui()
	_layout_cockpit()
	_position_rear_sim_window(true)

func _setup_audio_and_http() -> void:
	sfx_player = AudioStreamPlayer.new()
	add_child(sfx_player)
	http_req = HTTPRequest.new()
	add_child(http_req)
	http_req.request_completed.connect(_on_firebase_uploaded)

func _is_audio_enabled() -> bool:
	return is_practice_trial

func _play_synth_tone(freq_hz: float, duration_s: float, volume: float = 0.25) -> void:
	if not _is_audio_enabled():
		return
	var gen = AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = duration_s + 0.05
	sfx_player.stream = gen
	sfx_player.play()
	var pb = sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if not pb:
		return
	var samples = int(22050.0 * duration_s)
	for i in range(samples):
		var t = float(i) / 22050.0
		var env_f = 1.0 - (t / duration_s)
		var v = sin(TAU * freq_hz * t) * env_f * volume
		pb.push_frame(Vector2(v, v))

func _setup_ui() -> void:
	var vp := get_viewport().get_visible_rect().size

	for ctrl in [top_bar, status_hint, start_btn, export_btn]:
		ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)

	top_bar.position = Vector2(20, 14)

	var left_w: float = maxf(400.0, vp.x - 60.0)
	status_hint.position = Vector2(20, 48)
	status_hint.custom_minimum_size = Vector2(left_w, 0)
	status_hint.size = Vector2(left_w, 36)
	status_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	start_btn.position = Vector2(20, 92)
	export_btn.position = Vector2(280, 92)
	start_btn.z_index = 10
	export_btn.z_index = 10

	if is_instance_valid(rear_sim_window):
		var panel_w: float = float(rear_sim_window.size.x) - 40.0
		radar.set_anchors_preset(Control.PRESET_TOP_LEFT)
		radar.custom_minimum_size = Vector2(panel_w, 330.0)
		radar.size = Vector2(panel_w, 330.0)
		radar.position = Vector2(20, 20)

		rear_result.set_anchors_preset(Control.PRESET_TOP_LEFT)
		rear_result.position = Vector2(20, 368)
		rear_result.custom_minimum_size = Vector2(panel_w, 120.0)
		rear_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	if glare_overlay == null:
		glare_overlay = ColorRect.new()
		glare_overlay.color = Color(1.0, 0.99, 0.9, 0.0)
		glare_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glare_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		$UI.add_child(glare_overlay)
		$UI.move_child(glare_overlay, 0)

	if false_alarm_label == null:
		false_alarm_label = Label.new()
		false_alarm_label.modulate = Color("#f97316")
		false_alarm_label.text = ""
		$UI.add_child(false_alarm_label)
	false_alarm_label.position = Vector2(20, 140)
	false_alarm_label.custom_minimum_size = Vector2(left_w, 0)
	false_alarm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	if feedback_card == null:
		feedback_card = PanelContainer.new()
		feedback_card.visible = false
		feedback_card.custom_minimum_size = Vector2(560, 110)
		var st = StyleBoxFlat.new()
		st.bg_color = Color(0.06, 0.09, 0.16, 0.94)
		st.border_color = Color("#38bdf8")
		st.set_border_width_all(3)
		st.set_corner_radius_all(14)
		st.set_content_margin_all(18)
		feedback_card.add_theme_stylebox_override("panel", st)
		feedback_card.set_anchors_preset(Control.PRESET_CENTER)
		feedback_card.offset_left = -280
		feedback_card.offset_right = 280
		feedback_card.offset_top = -55
		feedback_card.offset_bottom = 55
		$UI.add_child(feedback_card)

		feedback_card_label = Label.new()
		feedback_card_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		feedback_card_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		feedback_card_label.add_theme_font_size_override("font_size", 22)
		feedback_card_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		feedback_card.add_child(feedback_card_label)

func _setup_cockpit() -> void:
	dash = ColorRect.new()
	dash.color = Color(0.03, 0.04, 0.07, 0.92)
	dash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$UI.add_child(dash)

	dash_rim = ColorRect.new()
	dash_rim.color = Color(0.18, 0.25, 0.36, 0.45)
	dash_rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$UI.add_child(dash_rim)

	wheel_box = ColorRect.new()
	wheel_box.color = Color(0.06, 0.07, 0.10, 0.95)
	wheel_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wheel_box.size = Vector2(220, 26)
	$UI.add_child(wheel_box)

	speed_hud_label = Label.new()
	speed_hud_label.text = "70 km/h"
	speed_hud_label.add_theme_font_size_override("font_size", 28)
	speed_hud_label.modulate = Color("#38bdf8")
	$UI.add_child(speed_hud_label)

	rule_banner_label = Label.new()
	rule_banner_label.text = "【Space】對向侵入／前方掉落物／雙前向危險 急煞"
	rule_banner_label.add_theme_font_size_override("font_size", 15)
	rule_banner_label.modulate = Color("#e2e8f0")
	$UI.add_child(rule_banner_label)

	_layout_cockpit()

func _layout_cockpit() -> void:
	var vp := get_viewport().get_visible_rect().size
	dash.position = Vector2(0, vp.y - 68)
	dash.size = Vector2(vp.x, 68)
	dash_rim.position = Vector2(0, vp.y - 68)
	dash_rim.size = Vector2(vp.x, 2)
	wheel_box.position = Vector2(vp.x * 0.22, vp.y - 92)
	speed_hud_label.position = Vector2(vp.x * 0.5 - 65, vp.y - 52)
	rule_banner_label.position = Vector2(vp.x * 0.5 + 85, vp.y - 44)

func _setup_dialogs() -> void:
	start_dialog = AcceptDialog.new()
	start_dialog.title = "實驗開始前設定與判斷規則"
	start_dialog.ok_button_text = "開始 4 題練習組"
	start_dialog.dialog_hide_on_ok = false
	start_dialog.unresizable = true

	var vbox = VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(620, 290)
	vbox.add_theme_constant_override("separation", 9)

	var intro = Label.new()
	intro.text = "⚠️ 什麼時候才該按下按鍵？（請先看畫面，不要憑聲音搶按！）\n1. 觀察「中央雙黃線」與「本車道前方」：\n   • 對向車跨越雙黃線侵入、前方出現掉落物、或 S5 雙前向危險 → 按【Space】緊急煞車。\n2. 練習組有音效與回饋字卡；正式實驗完全靜音且不顯示情境名稱，請完全依視覺判斷。"
	vbox.add_child(intro)

	var name_lbl = Label.new()
	name_lbl.text = "請輸入您的姓名或受測者代號："
	vbox.add_child(name_lbl)

	name_input = LineEdit.new()
	name_input.placeholder_text = "例如：P01"
	name_input.text_submitted.connect(func(_t): _on_start_dialog_confirmed())
	vbox.add_child(name_input)

	var spd_lbl = Label.new()
	spd_lbl.text = "實驗行駛車速："
	vbox.add_child(spd_lbl)

	speed_option = OptionButton.new()
	speed_option.add_item("50 / 70 / 90 km/h 穿插實驗（預設）", 0)
	speed_option.add_item("固定 50 km/h（市區省道）", 50)
	speed_option.add_item("固定 70 km/h（一般省道）", 70)
	speed_option.add_item("固定 90 km/h（快速省道）", 90)
	speed_option.select(0)
	vbox.add_child(speed_option)

	var cond_lbl = Label.new()
	cond_lbl.text = "正式組實驗分組（練習組皆固定含雙條件）："
	vbox.add_child(cond_lbl)

	condition_option = OptionButton.new()
	condition_option.add_item("全部 5 情境（穿插時 15 組；固定速 5 組）", 0)
	condition_option.add_item("僅前方掉落物 S2/S4（穿插時 6 組；固定速 2 組）", 1)
	condition_option.add_item("僅對向侵入 S1/S3/S5（穿插時 9 組；固定速 3 組）", 2)
	condition_option.select(0)
	vbox.add_child(condition_option)

	name_error_label = Label.new()
	name_error_label.text = ""
	name_error_label.modulate = Color("#ef4444")
	vbox.add_child(name_error_label)

	start_dialog.add_child(vbox)
	start_dialog.confirmed.connect(_on_start_dialog_confirmed)
	$UI.add_child(start_dialog)

	practice_done_dialog = AcceptDialog.new()
	practice_done_dialog.title = "練習組已完成"
	practice_done_dialog.ok_button_text = "開始正式實驗"
	practice_done_dialog.unresizable = true
	practice_done_dialog.confirmed.connect(_on_practice_done_confirmed)
	$UI.add_child(practice_done_dialog)

	survey_dialog = AcceptDialog.new()
	survey_dialog.title = "主觀疲勞與壓力評估（NASA-TLX 簡易版）"
	survey_dialog.ok_button_text = "提交評分並查看結果"
	survey_dialog.unresizable = true

	var svbox = VBoxContainer.new()
	svbox.custom_minimum_size = Vector2(480, 150)
	svbox.add_theme_constant_override("separation", 10)

	fatigue_val_lbl = Label.new()
	fatigue_val_lbl.text = "視覺疲勞程度（1 輕鬆 ～ 10 極疲勞）：5"
	svbox.add_child(fatigue_val_lbl)
	fatigue_slider = HSlider.new()
	fatigue_slider.min_value = 1; fatigue_slider.max_value = 10; fatigue_slider.step = 1; fatigue_slider.value = 5
	fatigue_slider.value_changed.connect(func(v): fatigue_val_lbl.text = "視覺疲勞程度（1 輕鬆 ～ 10 極疲勞）：%d" % int(v))
	svbox.add_child(fatigue_slider)

	stress_val_lbl = Label.new()
	stress_val_lbl.text = "整體緊張壓力（1 放鬆 ～ 10 極緊張）：5"
	svbox.add_child(stress_val_lbl)
	stress_slider = HSlider.new()
	stress_slider.min_value = 1; stress_slider.max_value = 10; stress_slider.step = 1; stress_slider.value = 5
	stress_slider.value_changed.connect(func(v): stress_val_lbl.text = "整體緊張壓力（1 放鬆 ～ 10 極緊張）：%d" % int(v))
	svbox.add_child(stress_slider)

	survey_dialog.add_child(svbox)
	survey_dialog.confirmed.connect(_on_survey_confirmed)
	$UI.add_child(survey_dialog)

	end_dialog = AcceptDialog.new()
	end_dialog.title = "測驗已完成"
	end_dialog.ok_button_text = "確定（已自動更新 Excel）"
	end_dialog.unresizable = true
	end_dialog.confirmed.connect(export_and_upload)
	$UI.add_child(end_dialog)

func open_start_dialog() -> void:
	name_error_label.text = ""
	name_input.text = participant_id
	start_dialog.popup_centered(Vector2i(660, 440))
	name_input.grab_focus()

func _on_start_dialog_confirmed() -> void:
	var entered = name_input.text.strip_edges()
	if entered == "":
		name_error_label.text = "⚠️ 請先輸入您的名字或代號，才能開始測驗！"
		name_input.grab_focus()
		return
	participant_id = entered
	var spd_id := speed_option.get_selected_id()
	if spd_id == 0:
		mixed_speed_mode = true
		selected_speed_kmh = 70.0
	else:
		mixed_speed_mode = false
		selected_speed_kmh = float(spd_id)
	match condition_option.get_selected_id():
		1: experiment_mode = "incident_only"
		2: experiment_mode = "intrusion_swerve"
		_: experiment_mode = "both"
	name_error_label.text = ""
	start_dialog.hide()
	start_session()

func _on_practice_done_confirmed() -> void:
	practice_done_dialog.hide()
	is_practice_trial = false
	current_trial_index = 0
	var trial = trial_queue[current_trial_index]
	scenario_code = trial["scenario_code"]
	follow_dist_m = _scenario_gap_m(scenario_code, trial["follow_dist_m"])
	oncoming_condition = _scenario_condition(scenario_code, trial["oncoming_condition"])
	trial_speed_kmh = float(trial.get("speed_kmh", selected_speed_kmh))
	_setup_single_trial()

func _scenario_gap_m(code: String, fallback_m: float) -> float:
	match code:
		"S1", "S2": return 50.0
		"S3", "S4", "S5": return 15.0
		_: return fallback_m

func _scenario_condition(code: String, fallback_cond: String) -> String:
	match code:
		"S1", "S2", "S3", "S4", "S5": return "intrusion_swerve"
		_: return fallback_cond

func _setup_environment() -> void:
	var we = WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#091022")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#1e293b")
	env.ambient_light_energy = 0.38
	env.fog_enabled = true
	env.fog_light_color = Color("#111a2e")
	env.fog_density = 0.015
	env.glow_enabled = true
	env.glow_intensity = 0.85
	we.environment = env
	add_child(we)

func _setup_camera_and_headlights() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(1.8, 1.35, 0.0)
	camera.fov = 65.0
	add_child(camera)

	for dx in [-0.75, 0.75]:
		var headlight = SpotLight3D.new()
		headlight.position = Vector3(1.8 + dx, 0.85, -0.5)
		headlight.light_color = Color("#fff7d6")
		headlight.light_energy = 7.0
		headlight.spot_range = 82.0
		headlight.spot_angle = 34.0
		headlight.spot_attenuation = 1.15
		headlight.rotation_degrees = Vector3(-6.0, 0.0, 0.0)
		add_child(headlight)

func _build_rich_provincial_road() -> void:
	var ground = _make_box(Vector3(120.0, 0.1, 240.0), Color("#111a16"), false)
	ground.position = Vector3(0.0, -0.12, -100.0)
	add_child(ground)

	var road_mesh = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = Vector3(7.6, 0.1, 240.0)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color("#242b38")
	mat.roughness = 0.85
	box.material = mat
	road_mesh.mesh = box
	road_mesh.position = Vector3(0.0, -0.05, -100.0)
	add_child(road_mesh)

	for dx in [-0.12, 0.12]:
		var line = _make_box(Vector3(0.1, 0.02, 240.0), Color("#facc15"), false)
		line.position = Vector3(dx, 0.01, -100.0)
		add_child(line)
	for dx in [-3.6, 3.6]:
		var line = _make_box(Vector3(0.12, 0.02, 240.0), Color("#e2e8f0"), false)
		line.position = Vector3(dx, 0.01, -100.0)
		add_child(line)
	for dx in [-4.35, 4.35]:
		var rail = _make_box(Vector3(0.18, 0.42, 240.0), Color("#475569"), false)
		rail.position = Vector3(dx, 0.55, -100.0)
		add_child(rail)

	var mountain_specs = [
		{"pos": Vector3(-38, 12, -165), "size": Vector3(55, 28, 22)},
		{"pos": Vector3(-8, 9, -172), "size": Vector3(48, 22, 22)},
		{"pos": Vector3(26, 14, -168), "size": Vector3(60, 32, 24)},
		{"pos": Vector3(58, 10, -160), "size": Vector3(44, 24, 20)}
	]
	for ms in mountain_specs:
		var mtn = _make_box(ms["size"], Color("#0f172a"), false)
		mtn.position = ms["pos"]
		mtn.rotation_degrees = Vector3(0, 0, randf_range(-12, 12))
		add_child(mtn)

	for i in range(12):
		var segment = Node3D.new()
		segment.position = Vector3(0, 0, -i * 16.0)

		var cat_yellow = _make_box(Vector3(0.10, 0.04, 0.14), Color("#fde047"), true)
		cat_yellow.position = Vector3(0.0, 0.03, 0.0)
		segment.add_child(cat_yellow)
		for cx in [-3.55, 3.55]:
			var cat_white = _make_box(Vector3(0.10, 0.04, 0.14), Color("#e2e8f0"), true)
			cat_white.position = Vector3(cx, 0.03, 8.0)
			segment.add_child(cat_white)

		for dx in [-4.05, 4.05]:
			var post = _make_box(Vector3(0.08, 0.72, 0.08), Color("#334155"), false)
			post.position = Vector3(dx, 0.36, 0)
			segment.add_child(post)
			var reflector = _make_box(Vector3(0.09, 0.14, 0.09), Color("#f97316"), true)
			reflector.position = Vector3(dx, 0.62, 0.02)
			segment.add_child(reflector)

		if i % 3 == 1:
			var epole = _make_box(Vector3(0.24, 7.6, 0.24), Color("#3b4252"), false)
			epole.position = Vector3(-5.2, 3.8, 0); segment.add_child(epole)
			var cross = _make_box(Vector3(1.8, 0.14, 0.14), Color("#475569"), false)
			cross.position = Vector3(-5.2, 6.9, 0); segment.add_child(cross)

		if i % 6 == 3:
			var spost = _make_box(Vector3(0.10, 3.2, 0.10), Color("#64748b"), false)
			spost.position = Vector3(4.65, 1.6, 0); segment.add_child(spost)
			var sboard = _make_box(Vector3(1.5, 0.85, 0.08), Color("#047857"), false)
			sboard.position = Vector3(4.65, 3.3, 0); segment.add_child(sboard)
			var sborder = _make_box(Vector3(1.36, 0.72, 0.09), Color("#e2e8f0"), false)
			sborder.position = Vector3(4.65, 3.3, 0.01); segment.add_child(sborder)
			var sinner = _make_box(Vector3(1.26, 0.62, 0.10), Color("#065f46"), false)
			sinner.position = Vector3(4.65, 3.3, 0.015); segment.add_child(sinner)

		if i % 4 == 2:
			var b_side = -1.0 if (i % 8 == 2) else 1.0
			var bx = b_side * 15.5; var bh = randf_range(4.2, 6.8)
			var bldg = _make_box(Vector3(7.5, bh, 9.0), Color("#151c28"), false)
			bldg.position = Vector3(bx, bh * 0.5, 0); segment.add_child(bldg)
			var win_x = bx - b_side * 3.78
			var win = _make_box(Vector3(0.08, 0.9, 1.4), Color("#fde68a"), true)
			win.position = Vector3(win_x, 2.1, randf_range(-2.0, 2.0)); segment.add_child(win)

		add_child(segment)
		scenery_items.append(segment)

func _build_sky_stars() -> void:
	for s in range(45):
		var star = _make_box(Vector3(0.22, 0.22, 0.22), Color("#e2e8f0"), true)
		star.position = Vector3(randf_range(-75, 75), randf_range(22, 58), randf_range(-170, -135))
		add_child(star)

func _clear_hazard_nodes() -> void:
	if hazard_root:
		hazard_root.queue_free()
		hazard_root = null
	if s5_secondary_hazard:
		s5_secondary_hazard.queue_free()
		s5_secondary_hazard = null
	if s5_right_barrier:
		s5_right_barrier.queue_free()
		s5_right_barrier = null

func _make_cargo_node() -> Node3D:
	var n = Node3D.new()

	var main_box = _make_box(Vector3(1.05, 0.58, 0.88), Color("#6b4f35"), false)
	main_box.position = Vector3(0.0, 0.29, 0.0)
	main_box.rotation_degrees = Vector3(0.0, 11.0, 0.0)
	n.add_child(main_box)

	var tape = _make_box(Vector3(1.07, 0.09, 0.22), Color("#f97316"), true)
	tape.position = Vector3(0.0, 0.59, 0.0)
	tape.rotation_degrees = Vector3(0.0, 11.0, 0.0)
	n.add_child(tape)

	var side_box = _make_box(Vector3(0.52, 0.34, 0.46), Color("#334155"), false)
	side_box.position = Vector3(0.56, 0.17, 0.35)
	side_box.rotation_degrees = Vector3(8.0, -24.0, 12.0)
	n.add_child(side_box)

	var debris = _make_box(Vector3(0.32, 0.12, 0.26), Color("#e2e8f0"), true)
	debris.position = Vector3(-0.48, 0.06, 0.65)
	debris.rotation_degrees = Vector3(0.0, 37.0, 0.0)
	n.add_child(debris)

	return n

func _make_oncoming_car_node(with_high_beam: bool = true) -> Node3D:
	var n = Node3D.new()
	var car_y := STD_CAR_SIZE.y * 0.5
	var front_z := STD_CAR_SIZE.z * 0.5
	var car = _make_box(STD_CAR_SIZE, Color("#334155"), false)
	car.position = Vector3(0, car_y, 0)
	n.add_child(car)
	if with_high_beam:
		for dx in [-0.68, 0.68]:
			var bulb = _make_box(Vector3(0.38, 0.28, 0.15), Color("#ffffff"), true)
			bulb.position = Vector3(dx, 0.72, front_z + 0.03)
			n.add_child(bulb)
			var gl = SpotLight3D.new()
			gl.position = Vector3(dx, 0.72, front_z + 0.1)
			gl.rotation_degrees = Vector3(0, 180, 0)
			gl.light_color = Color("#fffbeb")
			gl.light_energy = 14.0
			gl.spot_range = 65.0
			n.add_child(gl)
	return n

func _spawn_hazard_3d(code: String) -> void:
	_clear_hazard_nodes()
	hazard_root = Node3D.new()
	yellow_light = null
	rescue_light = null
	intrusion_target_x = 1.8

	match code:
		"S1", "S3":
			# 對向侵入（寬／短後車間隙）
			hazard_base_x = -1.8
			hazard_root.position = Vector3(hazard_base_x, 0.0, -hazard_distance_m)
			hazard_root.add_child(_make_oncoming_car_node(true))
		"S2", "S4":
			# 前方掉落物（寬／短後車間隙，置於本車道前方）
			hazard_base_x = 1.8
			hazard_root.position = Vector3(hazard_base_x, 3.6, -hazard_distance_m)
			hazard_root.add_child(_make_cargo_node())
		"S5":
			# 雙前向危險・短後車・亮斑・右界受限
			hazard_base_x = -1.8
			hazard_root.position = Vector3(hazard_base_x, 0.0, -hazard_distance_m)
			hazard_root.add_child(_make_oncoming_car_node(true))

			s5_secondary_hazard = _make_cargo_node()
			s5_secondary_hazard.position = Vector3(1.8, 0.0, -(hazard_distance_m * 0.72))
			add_child(s5_secondary_hazard)

			s5_right_barrier = _make_box(Vector3(0.32, 1.1, 46.0), Color("#f97316"), true)
			s5_right_barrier.position = Vector3(3.75, 0.55, -36.0)
			add_child(s5_right_barrier)
		_:
			hazard_base_x = -1.8
			hazard_root.position = Vector3(hazard_base_x, 0.0, -hazard_distance_m)
			hazard_root.add_child(_make_oncoming_car_node(true))

	add_child(hazard_root)

func _make_box(size: Vector3, col: Color, emissive: bool) -> MeshInstance3D:
	var m = MeshInstance3D.new(); var b = BoxMesh.new(); b.size = size
	var mat = StandardMaterial3D.new(); mat.albedo_color = col
	if col.a < 1.0: mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emissive:
		mat.emission_enabled = true; mat.emission = col; mat.emission_energy_multiplier = 2.0
	b.material = mat; m.mesh = b; return m

func build_practice_queue() -> Array:
	if mixed_speed_mode:
		return [
			{"scenario_code": "S1", "follow_dist_m": 50.0, "oncoming_condition": "intrusion_swerve", "speed_kmh": 50.0},
			{"scenario_code": "S2", "follow_dist_m": 50.0, "oncoming_condition": "intrusion_swerve", "speed_kmh": 70.0},
			{"scenario_code": "S3", "follow_dist_m": 15.0, "oncoming_condition": "intrusion_swerve", "speed_kmh": 90.0},
			{"scenario_code": "S5", "follow_dist_m": 15.0, "oncoming_condition": "intrusion_swerve", "speed_kmh": 70.0}
		]
	return [
		{"scenario_code": "S1", "follow_dist_m": 50.0, "oncoming_condition": "intrusion_swerve", "speed_kmh": selected_speed_kmh},
		{"scenario_code": "S2", "follow_dist_m": 50.0, "oncoming_condition": "intrusion_swerve", "speed_kmh": selected_speed_kmh},
		{"scenario_code": "S3", "follow_dist_m": 15.0, "oncoming_condition": "intrusion_swerve", "speed_kmh": selected_speed_kmh},
		{"scenario_code": "S5", "follow_dist_m": 15.0, "oncoming_condition": "intrusion_swerve", "speed_kmh": selected_speed_kmh}
	]

func build_trial_queue() -> Array:
	var list: Array = []
	var codes: Array = SCENARIOS.keys()
	match experiment_mode:
		"incident_only": codes = ["S2", "S4"]
		"intrusion_swerve": codes = ["S1", "S3", "S5"]
		_: codes = SCENARIOS.keys()

	var speeds: Array = SPEEDS if mixed_speed_mode else [selected_speed_kmh]
	for spd in speeds:
		for code in codes:
			list.append({
				"scenario_code": code,
				"oncoming_condition": _scenario_condition(code, "intrusion_swerve"),
				"follow_dist_m": _scenario_gap_m(code, 30.0),
				"speed_kmh": float(spd)
			})
	list.shuffle()
	return list

func start_session() -> void:
	auto_exported_this_session = false
	records.clear()
	false_alarm_count = 0
	false_alarm_brake_count = 0
	correct_ack_count = 0
	missed_brake_count = 0
	missed_ack_count = 0
	false_alarm_label.text = ""
	feedback_card.visible = false
	practice_queue = build_practice_queue()
	trial_queue = build_trial_queue()
	current_practice_index = 0
	current_trial_index = -1
	start_btn.disabled = true
	is_practice_trial = true
	var p = practice_queue[current_practice_index]
	scenario_code = p["scenario_code"]
	follow_dist_m = _scenario_gap_m(scenario_code, p["follow_dist_m"])
	oncoming_condition = _scenario_condition(scenario_code, p["oncoming_condition"])
	trial_speed_kmh = float(p.get("speed_kmh", selected_speed_kmh))
	_setup_single_trial()

func run_next_trial() -> void:
	feedback_card.visible = false
	if is_practice_trial:
		current_practice_index += 1
		if current_practice_index < practice_queue.size():
			var p = practice_queue[current_practice_index]
			scenario_code = p["scenario_code"]
			follow_dist_m = _scenario_gap_m(scenario_code, p["follow_dist_m"])
			oncoming_condition = _scenario_condition(scenario_code, p["oncoming_condition"])
			trial_speed_kmh = float(p.get("speed_kmh", selected_speed_kmh))
			_setup_single_trial()
			return
		sim_state = "practice_pause"
		current_speed_kmh = 0.0
		glare_overlay.color.a = 0.0
		if is_instance_valid(rear_sim_window):
			rear_sim_window.hide()
		status_hint.text = "練習組已完成！請確認視窗後開始正式實驗（正式實驗無音效）。"
		var spd_desc := "50/70/90 穿插" if mixed_speed_mode else "%.0f km/h" % selected_speed_kmh
		practice_done_dialog.dialog_text = "您已完成 4 題練習組！\n\n接下來將開始正式實驗（共 %d 組，車速：%s）：\n• 正式實驗全程沒有提示音效，也不顯示情境名稱。\n• 對向侵入、前方掉落物或 S5 雙前向危險皆請按【Space】急煞。" % [trial_queue.size(), spd_desc]
		practice_done_dialog.popup_centered(Vector2i(580, 250))
		return

	current_trial_index += 1
	if current_trial_index >= trial_queue.size():
		sim_state = "complete"
		current_speed_kmh = 0.0
		start_btn.disabled = false
		glare_overlay.color.a = 0.0
		if is_instance_valid(rear_sim_window):
			rear_sim_window.hide()
		status_hint.text = "🎉 全部 %d 組正式測驗已完成！請填寫主觀疲勞與壓力評分。" % trial_queue.size()
		survey_dialog.popup_centered(Vector2i(520, 240))
		return

	var trial = trial_queue[current_trial_index]
	scenario_code = trial["scenario_code"]
	follow_dist_m = _scenario_gap_m(scenario_code, trial["follow_dist_m"])
	oncoming_condition = _scenario_condition(scenario_code, trial["oncoming_condition"])
	trial_speed_kmh = float(trial.get("speed_kmh", selected_speed_kmh))
	_setup_single_trial()

func _setup_single_trial() -> void:
	sim_state = "cruising"
	if is_instance_valid(rear_sim_window):
		rear_sim_window.hide()
	ego_braking = false
	rear_braking = false
	swerve_started = false
	swerve_onset_time_ms = 0
	swerve_onset_dist_m = 0.0
	current_rt_ms = -1.0
	current_ack_rt_ms = -1.0
	ack_pressed_this_trial = false
	current_decision_type = ""
	false_alarm_label.text = ""
	current_speed_kmh = trial_speed_kmh
	ego_speed_ms = trial_speed_kmh / 3.6
	rear_speed_ms = trial_speed_kmh / 3.6
	hazard_distance_m = 65.0
	rear_gap_m = follow_dist_m
	rear_collision = false
	impact_speed_diff = 0.0
	damage_pct = 0.0
	rear_sim_time = 0.0
	brake_pitch = 0.0
	glare_overlay.color.a = 0.0
	fps_samples.clear()
	trial_timer = 0.0
	hazard_trigger_delay = randf_range(1.4, 2.8)
	_clear_hazard_nodes()
	env.ambient_light_energy = 0.48 if scenario_code == "S5" else 0.38
	var label_str = "【練習 %d/%d】" % [current_practice_index + 1, practice_queue.size()] if is_practice_trial else "第 %d/%d 組" % [current_trial_index + 1, trial_queue.size()]
	rear_result.text = "受測者: %s\n%s (%.0f km/h)\n後車距離: %.0f m" % [participant_id, label_str, trial_speed_kmh, follow_dist_m]
	if is_practice_trial:
		status_hint.text = "%s（%.0f km/h）：%s" % [label_str, trial_speed_kmh, SCENARIOS[scenario_code]]
	else:
		status_hint.text = "%s（%.0f km/h）：請專注前方路況並依規則反應" % [label_str, trial_speed_kmh]

func _on_survey_confirmed() -> void:
	fatigue_score = int(fatigue_slider.value)
	stress_score = int(stress_slider.value)
	auto_export_excel_on_finish()
	upload_to_firebase()
	_show_end_dialog()

func auto_export_excel_on_finish() -> void:
	if records.is_empty() or auto_exported_this_session:
		return
	_upsert_excel_summary_row()
	auto_exported_this_session = true
	status_hint.text = "📁 已自動更新 Excel：%s" % _excel_path

func _show_end_dialog() -> void:
	var rt_sum = 0.0; var rt_cnt = 0; var collisions = 0
	for r in records:
		if r["ego_rt_ms"] >= 0.0:
			rt_sum += r["ego_rt_ms"]
			rt_cnt += 1
		if r["rear_collision"]: collisions += 1
	var avg_rt = (rt_sum / rt_cnt) if rt_cnt > 0 else 0.0
	var spd_desc := "50/70/90 穿插" if mixed_speed_mode else "%.0f km/h" % selected_speed_kmh
	end_dialog.dialog_text = "感謝 %s 完成本次實驗（模式：%s）！\n\n• 正式組數：%d 組（車速：%s）\n• 侵入／掉落物平均 RT：%.1f ms（有效 %d 組）\n• 漏煞次數：%d 次\n• 後車追撞：%d 次  |  巡航搶按：%d 次\n\n已自動更新至：traffic_human_experiment.xml" % [
		participant_id, experiment_mode, records.size(), spd_desc,
		avg_rt, rt_cnt, missed_brake_count, collisions, false_alarm_count
	]
	end_dialog.popup_centered(Vector2i(600, 320))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			if sim_state == "hazard":
				if oncoming_condition == "intrusion_swerve":
					if not swerve_started:
						if not is_practice_trial: false_alarm_count += 1
						false_alarm_label.text = "⚠️ 對方尚未跨線即搶按 Space！（提前誤按：%d 次）" % false_alarm_count
						return
					trigger_brake("true_brake")
				else:
					if not is_practice_trial: false_alarm_brake_count += 1
					false_alarm_label.text = "⚠️ 對向未侵入卻按 Space 急煞！（過度煞車：%d 次）" % false_alarm_brake_count
					trigger_brake("false_alarm_brake")
			elif sim_state == "cruising":
				if not is_practice_trial: false_alarm_count += 1
				false_alarm_label.text = "⚠️ 狀況未出現前搶按！（累計：%d 次）" % false_alarm_count
		elif event.keycode == KEY_E:
			if sim_state == "hazard" and not ack_pressed_this_trial:
				ack_pressed_this_trial = true
				current_ack_rt_ms = float(Time.get_ticks_msec() - hazard_start_time_ms)
				if oncoming_condition == "incident_only":
					current_decision_type = "correct_ack"
					if not is_practice_trial: correct_ack_count += 1
					status_hint.text = "✅ 已按 E 確認（%.1f ms），維持通行。" % current_ack_rt_ms
				else:
					false_alarm_label.text = "⚠️ 本題為危險情境，請改按 Space 急煞！"
		elif event.keycode == KEY_M and sim_state != "idle":
			var order = ["both", "incident_only", "intrusion_swerve"]
			experiment_mode = order[(order.find(experiment_mode) + 1) % order.size()]
			status_hint.text = "已切換實驗模式為：%s（重新開始後套用完整佇列）" % experiment_mode

func trigger_brake(decision_type: String = "true_brake") -> void:
	if sim_state != "hazard" or ego_braking: return
	ego_braking = true
	current_decision_type = decision_type
	brake_pitch = -2.8
	_play_synth_tone(190.0, 0.25, 0.28)
	var now_ms = Time.get_ticks_msec()
	if decision_type == "true_brake" and swerve_onset_time_ms > 0:
		current_rt_ms = float(now_ms - swerve_onset_time_ms)
	else:
		current_rt_ms = float(now_ms - hazard_start_time_ms)
	rear_reaction_delay_s = 0.85 + min(0.4, (max(0.0, current_rt_ms) / 1000.0) * 0.2)
	rear_braking = false; rear_sim_time = 0.0
	sim_state = "rear_sim"
	if is_instance_valid(rear_sim_window):
		_position_rear_sim_window(true)
		rear_sim_window.show()
	rear_result.text = "⏳ 本車急煞中（%s）！\n後車反應延遲: %.2fs" % [decision_type, rear_reaction_delay_s]
	status_hint.text = "已煞車！反應時間 %.1f ms，請看右側獨立後車模擬視窗..." % current_rt_ms

func finish_rear_simulation() -> void:
	sim_state = "interval"
	interval_timer = 1.0 if is_practice_trial else 1.4
	if current_decision_type == "":
		if oncoming_condition == "incident_only":
			current_decision_type = "missed_ack"
			if not is_practice_trial: missed_ack_count += 1
		else:
			current_decision_type = "missed_brake"
			if not is_practice_trial: missed_brake_count += 1

	if is_practice_trial:
		if scenario_code in ["S2", "S4"]:
			feedback_card_label.text = "剛剛是：前方掉落物（應按 Space）\n你的結果：%s" % current_decision_type
		else:
			feedback_card_label.text = "剛剛是：對向侵入／雙前向危險（應按 Space）\n你的結果：%s" % current_decision_type
		feedback_card.visible = true

	if rear_collision:
		rear_result.text = "💥 發生追撞！ (%.0fm)\n碰撞速差: %.1f km/h\n預估車損: %.1f%%" % [follow_dist_m, impact_speed_diff, damage_pct]
	else:
		rear_result.text = "✅ 安全通過／煞停！ (%.0fm)\n判定: %s\n預估車損: 0.0%%" % [follow_dist_m, current_decision_type]

	if is_practice_trial:
		status_hint.text = "練習 %d/%d 完成！" % [current_practice_index + 1, practice_queue.size()]
		return

	var num = current_trial_index + 1
	status_hint.text = "第 %d/%d 組完成 (%.0f km/h)｜已寫入 Excel" % [num, trial_queue.size(), trial_speed_kmh]
	var avg_fps: float = 60.0
	if fps_samples.size() > 0:
		var sum: float = 0.0
		for f in fps_samples: sum += f
		avg_fps = sum / fps_samples.size()

	var rec := {
		"trial_no": "%d/%d" % [num, trial_queue.size()],
		"timestamp": Time.get_datetime_string_from_system(),
		"participant_id": participant_id,
		"experiment_mode": experiment_mode,
		"oncoming_condition": oncoming_condition,
		"decision_type": current_decision_type,
		"scenario_code": scenario_code,
		"scenario_name": SCENARIOS[scenario_code],
		"ego_speed_kmh": trial_speed_kmh,
		"swerve_onset_dist_m": snappedf(swerve_onset_dist_m, 0.1),
		"ego_rt_ms": snappedf(current_rt_ms, 0.1),
		"ack_rt_ms": snappedf(current_ack_rt_ms, 0.1),
		"following_distance_m": follow_dist_m,
		"rear_collision": rear_collision,
		"impact_speed_diff_kmh": snappedf(impact_speed_diff, 0.1),
		"damage_percent": snappedf(damage_pct, 0.1),
		"avg_fps": snappedf(avg_fps, 0.1)
	}
	records.append(rec)
	_append_excel_trial_row(rec)
	_append_csv_row(rec)

func _process(delta: float) -> void:
	_position_rear_sim_window(false)
	elapsed_time += delta
	var fps = Engine.get_frames_per_second()
	var prog_txt = "練習 %d/%d" % [current_practice_index + 1, practice_queue.size()] if is_practice_trial else "%d / %d 組" % [max(0, current_trial_index + 1), trial_queue.size()]
	top_bar.text = "受測者: %s   |   進度: %s   |   FPS: %d   |   時速: %.0f km/h   |   誤按: %d" % [
		participant_id if participant_id != "" else "未輸入", prog_txt, fps, current_speed_kmh, false_alarm_count
	]
	if speed_hud_label: speed_hud_label.text = "%.0f km/h" % current_speed_kmh

	brake_pitch = lerpf(brake_pitch, 0.0, delta * 5.0)
	camera.rotation_degrees.x = brake_pitch

	if current_speed_kmh > 0.0 and sim_state in ["cruising", "hazard", "rear_sim"]:
		for item in scenery_items:
			item.position.z += (current_speed_kmh / 3.6) * delta
			if item.position.z > 10.0: item.position.z -= 12.0 * 16.0
		if sim_state != "rear_sim": fps_samples.append(fps)

	if sim_state == "cruising":
		trial_timer += delta
		if trial_timer >= hazard_trigger_delay:
			sim_state = "hazard"
			hazard_start_time_ms = Time.get_ticks_msec()
			_spawn_hazard_3d(scenario_code)
			if _is_audio_enabled():
				_play_synth_tone(880.0, 0.10, 0.15)
				if beep_player and beep_player.stream: beep_player.play()

	if sim_state in ["hazard", "rear_sim"] and hazard_root:
		var oncoming_extra := 45.0 if scenario_code in ["S1", "S3", "S5"] else 0.0
		var closing_speed_ms := (current_speed_kmh + oncoming_extra) / 3.6
		hazard_distance_m -= closing_speed_ms * delta
		hazard_root.position.z = -hazard_distance_m

		var progress := clampf(1.0 - (hazard_distance_m / 65.0), 0.0, 1.0)

		if scenario_code in ["S1", "S3", "S5"]:
			# 對向車在 progress >= 0.45 時開始跨越雙黃線侵入本車道
			hazard_root.position.y = 0.0
			hazard_root.rotation_degrees.x = 0.0
			hazard_root.rotation_degrees.z = 0.0
			if progress >= 0.45:
				if not swerve_started and sim_state == "hazard":
					swerve_started = true
					swerve_onset_time_ms = Time.get_ticks_msec()
					swerve_onset_dist_m = hazard_distance_m
					if _is_audio_enabled():
						_play_synth_tone(1040.0, 0.08, 0.16)
				var swerve_t := clampf((progress - 0.45) / 0.45, 0.0, 1.0)
				hazard_root.position.x = lerpf(hazard_base_x, intrusion_target_x, swerve_t)
				hazard_root.rotation_degrees.y = lerpf(0.0, -14.0, swerve_t)
			else:
				hazard_root.position.x = hazard_base_x
				hazard_root.rotation_degrees.y = 0.0
		elif scenario_code in ["S2", "S4"]:
			# 掉落物一出現就立刻允許按 Space 煞車，並記錄 RT 起算點
			if not swerve_started and sim_state == "hazard":
				swerve_started = true
				swerve_onset_time_ms = Time.get_ticks_msec()
				swerve_onset_dist_m = hazard_distance_m
				if _is_audio_enabled():
					_play_synth_tone(1040.0, 0.08, 0.16)

			# 前方掉落物：高空墜落 + 落地彈跳（不跨中線）
			var fall_t := clampf(progress / 0.28, 0.0, 1.0)
			var ease_fall := fall_t * fall_t
			var drop_y := lerpf(3.6, 0.0, ease_fall)
			var bounce := 0.0
			if fall_t > 0.55:
				var b_t := (fall_t - 0.55) / 0.45
				bounce = absf(sin(b_t * PI * 1.5)) * (1.0 - b_t) * 0.42
			hazard_root.position.x = hazard_base_x
			hazard_root.position.y = drop_y + bounce
			hazard_root.rotation_degrees = Vector3(
				lerpf(-22.0, 0.0, clampf(fall_t / 0.7, 0.0, 1.0)),
				0.0,
				lerpf(9.0, 0.0, fall_t)
			)

		if s5_secondary_hazard:
			s5_secondary_hazard.position.z = -(hazard_distance_m * 0.72)
		if s5_right_barrier:
			s5_right_barrier.position.z += (current_speed_kmh / 3.6) * delta
			if s5_right_barrier.position.z > 10.0:
				s5_right_barrier.position.z = -56.0

		if scenario_code == "S5":
			glare_overlay.color.a = clampf((progress - 0.30) * 1.10, 0.0, 0.62)
		else:
			glare_overlay.color.a = 0.0

		if sim_state == "hazard" and hazard_distance_m <= -10.0:
			if oncoming_condition == "intrusion_swerve":
				trigger_brake("missed_brake")
			else:
				finish_rear_simulation()

	if sim_state == "rear_sim":
		rear_sim_time += delta
		ego_speed_ms = maxf(0.0, ego_speed_ms - 7.5 * delta)
		current_speed_kmh = ego_speed_ms * 3.6
		if rear_sim_time >= rear_reaction_delay_s:
			rear_braking = true
			rear_speed_ms = maxf(0.0, rear_speed_ms - 6.5 * delta)
		rear_gap_m += (ego_speed_ms - rear_speed_ms) * delta
		if rear_gap_m <= 0.0:
			rear_gap_m = 0.0; rear_collision = true; radar.collision_flash = 0.65
			_play_synth_tone(95.0, 0.45, 0.45)
			impact_speed_diff = maxf(0.0, (rear_speed_ms - ego_speed_ms) * 3.6)
			damage_pct = minf(100.0, (impact_speed_diff / 65.0) * 100.0)
			finish_rear_simulation()
		elif ego_speed_ms <= 0.0 and rear_speed_ms <= 0.0:
			rear_collision = false; impact_speed_diff = 0.0; damage_pct = 0.0
			finish_rear_simulation()

	if sim_state == "interval":
		interval_timer -= delta
		glare_overlay.color.a = lerpf(glare_overlay.color.a, 0.0, delta * 4.0)
		if interval_timer <= 0.0: run_next_trial()

	radar.ego_braking = ego_braking; radar.rear_braking = rear_braking
	radar.rear_collision = rear_collision; radar.rear_gap_m = rear_gap_m
	radar.collision_flash = radar.collision_flash * 0.90 if radar.collision_flash > 0.05 else 0.0
	if is_instance_valid(rear_sim_window) and rear_sim_window.visible:
		radar.queue_redraw()

# === 匯出目錄（打包後寫執行檔旁、編輯器寫專案目錄旁） ===
func _get_export_dir() -> String:
	if OS.has_feature("standalone"):
		return OS.get_executable_path().get_base_dir()
	return ProjectSettings.globalize_path("res://")

func _xml_escape(val: String) -> String:
	return val.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&apos;")

func _build_excel_cell(type_str: String, val: String) -> String:
	return "<Cell><Data ss:Type=\"%s\">%s</Data></Cell>" % [type_str, _xml_escape(val)]

func _load_existing_excel_rows() -> void:
	_excel_trial_rows.clear()
	_excel_summary_rows.clear()
	if not FileAccess.file_exists(_excel_path):
		return
	var f := FileAccess.open(_excel_path, FileAccess.READ)
	if not f:
		return
	var content := f.get_as_text()
	f.close()

	var regex := RegEx.new()
	regex.compile("<Worksheet ss:Name=\"逐題紀錄\">[\\s\\S]*?<Table>([\\s\\S]*?)</Table></Worksheet>")
	var m := regex.search(content)
	if m:
		var row_re := RegEx.new()
		row_re.compile("<Row>[\\s\\S]*?</Row>")
		var matches := row_re.search_all(m.get_string(1))
		for i in range(1, matches.size()):
			_excel_trial_rows.append(matches[i].get_string())

	var sum_re := RegEx.new()
	sum_re.compile("<Worksheet ss:Name=\"受測者摘要\">[\\s\\S]*?<Table>([\\s\\S]*?)</Table></Worksheet>")
	var sm := sum_re.search(content)
	if sm:
		var row_re := RegEx.new()
		row_re.compile("<Row>[\\s\\S]*?</Row>")
		var matches := row_re.search_all(sm.get_string(1))
		for i in range(1, matches.size()):
			_excel_summary_rows.append(matches[i].get_string())

func _append_excel_trial_row(r: Dictionary) -> void:
	var row_xml := "<Row>"
	row_xml += _build_excel_cell("String", str(r["trial_no"]))
	row_xml += _build_excel_cell("String", str(r["timestamp"]))
	row_xml += _build_excel_cell("String", str(r["participant_id"]))
	row_xml += _build_excel_cell("String", str(r["experiment_mode"]))
	row_xml += _build_excel_cell("String", str(r["oncoming_condition"]))
	row_xml += _build_excel_cell("String", str(r["decision_type"]))
	row_xml += _build_excel_cell("String", str(r["scenario_code"]))
	row_xml += _build_excel_cell("String", str(r["scenario_name"]))
	row_xml += _build_excel_cell("Number", str(r["ego_speed_kmh"]))
	row_xml += _build_excel_cell("Number", str(r["swerve_onset_dist_m"]))
	row_xml += _build_excel_cell("Number", str(r["ego_rt_ms"]))
	row_xml += _build_excel_cell("Number", str(r["ack_rt_ms"]))
	row_xml += _build_excel_cell("Number", str(r["following_distance_m"]))
	row_xml += _build_excel_cell("String", "是" if r["rear_collision"] else "否")
	row_xml += _build_excel_cell("Number", str(r["impact_speed_diff_kmh"]))
	row_xml += _build_excel_cell("Number", str(r["damage_percent"]))
	row_xml += _build_excel_cell("Number", str(r["avg_fps"]))
	row_xml += "</Row>"
	_excel_trial_rows.append(row_xml)
	_write_excel_workbook()

func _upsert_excel_summary_row() -> void:
	var rt_sum := 0.0
	var rt_cnt := 0
	var collisions := 0
	for r in records:
		if r["ego_rt_ms"] >= 0.0:
			rt_sum += r["ego_rt_ms"]
			rt_cnt += 1
		if r["rear_collision"]:
			collisions += 1
	var avg_rt := (rt_sum / rt_cnt) if rt_cnt > 0 else 0.0

	var row_xml := "<Row>"
	row_xml += _build_excel_cell("String", participant_id)
	row_xml += _build_excel_cell("String", Time.get_datetime_string_from_system())
	row_xml += _build_excel_cell("String", experiment_mode)
	row_xml += _build_excel_cell("String", "mixed_50_70_90" if mixed_speed_mode else str(selected_speed_kmh))
	row_xml += _build_excel_cell("Number", str(records.size()))
	row_xml += _build_excel_cell("Number", "%.1f" % avg_rt)
	row_xml += _build_excel_cell("Number", str(collisions))
	row_xml += _build_excel_cell("Number", str(false_alarm_count))
	row_xml += _build_excel_cell("Number", str(false_alarm_brake_count))
	row_xml += _build_excel_cell("Number", str(correct_ack_count))
	row_xml += _build_excel_cell("Number", str(missed_ack_count))
	row_xml += _build_excel_cell("Number", str(missed_brake_count))
	row_xml += _build_excel_cell("Number", str(fatigue_score))
	row_xml += _build_excel_cell("Number", str(stress_score))
	row_xml += "</Row>"

	var prefix := "<Row><Cell><Data ss:Type=\"String\">%s</Data></Cell>" % _xml_escape(participant_id)
	var replaced := false
	for i in range(_excel_summary_rows.size()):
		if _excel_summary_rows[i].begins_with(prefix):
			_excel_summary_rows[i] = row_xml
			replaced = true
			break
	if not replaced:
		_excel_summary_rows.append(row_xml)
	_write_excel_workbook()

func _write_excel_workbook() -> void:
	var sb := PackedStringArray()
	sb.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
	sb.append("<?mso-application progid=\"Excel.Sheet\"?>")
	sb.append("<Workbook xmlns=\"urn:schemas-microsoft-com:office:spreadsheet\" xmlns:ss=\"urn:schemas-microsoft-com:office:spreadsheet\">")

	sb.append("<Worksheet ss:Name=\"逐題紀錄\"><Table><Row>")
	for h in EXCEL_HEADERS:
		sb.append(_build_excel_cell("String", h))
	sb.append("</Row>")
	for r_xml in _excel_trial_rows:
		sb.append(r_xml)
	sb.append("</Table></Worksheet>")

	sb.append("<Worksheet ss:Name=\"受測者摘要\"><Table><Row>")
	for sh in SUMMARY_HEADERS:
		sb.append(_build_excel_cell("String", sh))
	sb.append("</Row>")
	for s_xml in _excel_summary_rows:
		sb.append(s_xml)
	sb.append("</Table></Worksheet>")

	sb.append("</Workbook>")
	var f := FileAccess.open(_excel_path, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(sb))
		f.close()
	else:
		push_error("Excel 寫入失敗，錯誤碼: %d, 路徑: %s" % [FileAccess.get_open_error(), _excel_path])

func _append_csv_row(r: Dictionary) -> void:
	if _csv_path.is_empty():
		_init_export_files()
	var f := FileAccess.open(_csv_path, FileAccess.READ_WRITE)
	if not f:
		push_error("CSV 寫入失敗，錯誤碼: %d, 路徑: %s" % [FileAccess.get_open_error(), _csv_path])
		return
	if f.get_length() == 0:
		f.store_buffer(PackedByteArray([0xEF, 0xBB, 0xBF]))
		f.store_line("組別,時間,受測者,實驗模式,對向條件,決策判定,情境代號,情境名稱,時速(km/h),侵入啟動距離(m),煞車RT(ms),確認E_RT(ms),後車距離(m),追撞,碰撞速差(km/h),車損(%),平均FPS,巡航搶按,過度煞車,正確確認E,漏按E,漏煞次數,疲勞評分,壓力評分")
	f.seek_end()
	f.store_line("%s,%s,%s,%s,%s,%s,%s,%s,%.0f,%.1f,%.1f,%.1f,%.0f,%s,%.1f,%.1f,%.1f,%d,%d,%d,%d,%d,%d,%d" % [
		r["trial_no"], r["timestamp"], r["participant_id"], r["experiment_mode"], r["oncoming_condition"], r["decision_type"],
		r["scenario_code"], r["scenario_name"], r["ego_speed_kmh"], r["swerve_onset_dist_m"], r["ego_rt_ms"], r["ack_rt_ms"], r["following_distance_m"],
		"是" if r["rear_collision"] else "否", r["impact_speed_diff_kmh"], r["damage_percent"], r["avg_fps"],
		false_alarm_count, false_alarm_brake_count, correct_ack_count, missed_ack_count, missed_brake_count, fatigue_score, stress_score
	])
	f.close()

func export_and_upload() -> void:
	export_csv_and_excel()
	upload_to_firebase()

func export_csv_and_excel() -> void:
	if not records.is_empty():
		_upsert_excel_summary_row()
	_write_excel_workbook()
	status_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_hint.text = "✅ 已更新單一檔案：\nExcel: %s\nCSV: %s" % [_excel_path, _csv_path]

func upload_to_firebase() -> void:
	if records.is_empty(): return
	var rt_sum = 0.0; var rt_cnt = 0; var collisions = 0
	for r in records:
		if r["ego_rt_ms"] >= 0.0:
			rt_sum += r["ego_rt_ms"]
			rt_cnt += 1
		if r["rear_collision"]: collisions += 1
	var avg_rt = (rt_sum / rt_cnt) if rt_cnt > 0 else 0.0
	var body = JSON.stringify({
		"fields": {
			"participant_id": {"stringValue": participant_id},
			"experiment_mode": {"stringValue": experiment_mode},
			"speed_mode": {"stringValue": "mixed_50_70_90" if mixed_speed_mode else "fixed"},
			"timestamp": {"stringValue": Time.get_datetime_string_from_system()},
			"speed_kmh": {"doubleValue": 70.0 if mixed_speed_mode else selected_speed_kmh},
			"avg_rt_ms": {"doubleValue": snappedf(avg_rt, 0.1)},
			"collisions": {"integerValue": str(collisions)},
			"false_alarms": {"integerValue": str(false_alarm_count)},
			"false_alarm_brakes": {"integerValue": str(false_alarm_brake_count)},
			"correct_acks": {"integerValue": str(correct_ack_count)},
			"missed_acks": {"integerValue": str(missed_ack_count)},
			"missed_brakes": {"integerValue": str(missed_brake_count)},
			"fatigue_score": {"integerValue": str(fatigue_score)},
			"stress_score": {"integerValue": str(stress_score)}
		}
	})
	http_req.request(FIRESTORE_URL, ["Content-Type: application/json"], HTTPClient.METHOD_POST, body)

func _on_firebase_uploaded(_result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if response_code >= 200 and response_code < 300:
		status_hint.text += "  |  ☁️ Firebase 雲端上傳成功！"
	else:
		status_hint.text += "  |  ⚠️ 雲端上傳失敗 (HTTP %d)，請確認 Firestore 規則與網路。" % response_code
