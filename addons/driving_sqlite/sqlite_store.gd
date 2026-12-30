class_name SQLite
extends RefCounted

const QUIET := 0
var path: String = "user://driving_sim.db"
var verbosity_level: int = QUIET
var is_open: bool = false
var _sessions_path: String = "user://driving_sim_sessions.json"
var _trials_path: String = "user://driving_sim_trials.jsonl"
var _sessions: Dictionary = {}

func open_db() -> bool:
_load_sessions()
var f := FileAccess.open(_trials_path, FileAccess.READ_WRITE)
if f == null:
f = FileAccess.open(_trials_path, FileAccess.WRITE)
if f == null:
return false
f.close()
is_open = true
return true

func query(_sql: String) -> bool:
return is_open

func query_with_bindings(sql: String, bindings: Array) -> bool:
if not is_open:
return false
var upper := sql.strip_edges().to_upper()
if upper.begins_with("INSERT OR REPLACE INTO SESSIONS") and bindings.size() >= 5:
var sid := str(bindings[0])
_sessions[sid] = {
"session_id": sid,
"participant_id": bindings[1],
"experiment_mode": bindings[2],
"speed_kmh": bindings[3],
"started_at": bindings[4],
"firebase_uploaded": 0
}
_save_sessions()
return true
if upper.begins_with("INSERT INTO TRIALS") and bindings.size() >= 17:
var row := {
"session_id": bindings[0],
"trial_index": bindings[1],
"trial_no": bindings[2],
"timestamp": bindings[3],
"oncoming_condition": bindings[4],
"decision_type": bindings[5],
"scenario_code": bindings[6],
"scenario_name": bindings[7],
"ego_speed_kmh": bindings[8],
"swerve_onset_dist_m": bindings[9],
"ego_rt_ms": bindings[10],
"ack_rt_ms": bindings[11],
"following_distance_m": bindings[12],
"rear_collision": bindings[13],
"impact_speed_diff_kmh": bindings[14],
"damage_percent": bindings[15],
"avg_fps": bindings[16]
}
var f := FileAccess.open(_trials_path, FileAccess.READ_WRITE)
if f == null:
f = FileAccess.open(_trials_path, FileAccess.WRITE)
if f != null:
f.seek_end()
f.store_line(JSON.stringify(row))
f.close()
return true
if upper.begins_with("UPDATE SESSIONS SET") and bindings.size() >= 14:
var sid := str(bindings[13])
var s: Dictionary = _sessions.get(sid, {"session_id": sid})
s["completed_at"] = bindings[0]
s["total_trials"] = bindings[1]
s["avg_rt_ms"] = bindings[2]
s["valid_rt_count"] = bindings[3]
s["collisions"] = bindings[4]
s["false_alarm_count"] = bindings[5]
s["false_alarm_brake"] = bindings[6]
s["correct_ack_count"] = bindings[7]
s["missed_ack_count"] = bindings[8]
s["missed_brake_count"] = bindings[9]
s["fatigue_score"] = bindings[10]
s["stress_score"] = bindings[11]
s["firebase_uploaded"] = bindings[12]
_sessions[sid] = s
_save_sessions()
return true
return false

func _load_sessions() -> void:
_sessions.clear()
if not FileAccess.file_exists(_sessions_path):
return
var parsed = JSON.parse_string(FileAccess.get_file_as_string(_sessions_path))
if parsed is Dictionary:
_sessions = parsed

func _save_sessions() -> void:
var f := FileAccess.open(_sessions_path, FileAccess.WRITE)
if f != null:
f.store_string(JSON.stringify(_sessions, "\t"))
f.close()
