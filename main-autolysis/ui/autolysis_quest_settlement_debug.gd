extends CanvasLayer

var _settlement: AutolysisQuestSettlement
@onready var _result_counts: Label = $ResultCounts


func _ready() -> void:
	var runtime_session: Node = get_node_or_null("/root/AutolysisRuntimeSession")
	if runtime_session == null:
		return
	_settlement = runtime_session.get("quest_settlement") as AutolysisQuestSettlement
	if _settlement == null:
		return
	_settlement.records_changed.connect(_refresh_counts)
	_refresh_counts()


func _refresh_counts() -> void:
	var counts: Dictionary[String, int] = _settlement.get_counts()
	_result_counts.text = "成功委托：%d；失败委托：%d" % [counts["completed"], counts["failed"]]
