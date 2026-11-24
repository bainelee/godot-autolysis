class_name AutolysisQuestSettlement
extends RefCounted
## 运行会话内的委托结果。以实交纸张的内部标识识别已登记委托。

signal records_changed

enum Status { COMPLETED, FAILED }

var _definitions_by_task_id: Dictionary[String, AutolysisQuestPrintDefinition] = {}
var _reported_configuration_errors: Dictionary[String, String] = {}
var _records: Array[Dictionary] = []


func _init(definitions: Array[AutolysisQuestPrintDefinition] = []) -> void:
	for definition: AutolysisQuestPrintDefinition in definitions:
		if definition == null or definition.task_id.is_empty():
			push_warning("委托结算配置无效：缺少可登记的委托标识。")
			continue
		var task_id: String = definition.task_id
		if _definitions_by_task_id.has(task_id):
			# 保持标识已登记，用空值标记冲突，以便拒绝对应提交。
			_definitions_by_task_id[task_id] = null
		else:
			_definitions_by_task_id[task_id] = definition
	for task_id: String in _definitions_by_task_id:
		_validate_registered_definition(task_id)


func can_submit(paper: AutolysisItemInstance) -> bool:
	return _is_valid_paper(paper) and _can_submit_task(_get_paper_task_id(paper))


## 返回待写结果。空字典表示本次不具备提交许可。
func prepare_result(capsule: AutolysisItemInstance, paper: AutolysisItemInstance) -> Dictionary:
	if capsule == null or not capsule.is_pneumatic_capsule() or not capsule.is_valid_instance() or not _is_valid_paper(paper):
		return {}
	var task_id: String = _get_paper_task_id(paper)
	if not _can_submit_task(task_id):
		return {}
	if not _definitions_by_task_id.has(task_id):
		return {"status": Status.FAILED, "task_id": null}
	var requirement: AutolysisQuestSubmissionRequirement = _definitions_by_task_id[task_id].submission_requirement
	var status: Status = Status.COMPLETED if requirement.matches_contents(capsule.packing_contents) else Status.FAILED
	return {"status": status, "task_id": task_id}


## 由气动管在同一同步段清除两槽后调用，传入本次已准备的结果。
func commit_prepared_result(result: Dictionary) -> void:
	if not result.has("status") or not result.has("task_id"):
		return
	var status: Variant = result["status"]
	if status != Status.COMPLETED and status != Status.FAILED:
		return
	var task_id: Variant = result["task_id"]
	if task_id == null:
		if status != Status.FAILED:
			return
	elif not task_id is String or not _definitions_by_task_id.has(task_id) or not _find_result(task_id).is_empty():
		return
	_records.append({"status": status, "task_id": task_id})
	_emit_records_changed.call_deferred()


func get_result(task_id: String) -> Dictionary:
	return _find_result(task_id).duplicate()


func get_records() -> Array[Dictionary]:
	return _records.duplicate(true)


func get_counts() -> Dictionary[String, int]:
	var completed: int = 0
	for record: Dictionary in _records:
		if record["status"] == Status.COMPLETED:
			completed += 1
	return {"completed": completed, "failed": _records.size() - completed}


func _emit_records_changed() -> void:
	records_changed.emit()


func _can_submit_task(task_id: String) -> bool:
	if not _definitions_by_task_id.has(task_id):
		return true
	return _validate_registered_definition(task_id) and _find_result(task_id).is_empty()


func _validate_registered_definition(task_id: String) -> bool:
	var definition: AutolysisQuestPrintDefinition = _definitions_by_task_id[task_id]
	var error: String = _get_definition_error(task_id, definition)
	if error.is_empty():
		_reported_configuration_errors.erase(task_id)
		return true
	if _reported_configuration_errors.get(task_id, "") != error:
		_reported_configuration_errors[task_id] = error
		push_warning("委托结算配置无效（%s）：%s" % [task_id, error])
	return false


func _find_result(task_id: String) -> Dictionary:
	for record: Dictionary in _records:
		var recorded_task_id: Variant = record["task_id"]
		if recorded_task_id is String and recorded_task_id == task_id:
			return record
	return {}


static func _get_definition_error(task_id: String, definition: AutolysisQuestPrintDefinition) -> String:
	if definition == null:
		return "委托标识重复。"
	if definition.task_id != task_id:
		return "委托标识与登记时不一致。"
	if definition.submission_requirement == null:
		return "缺少实际提交要求。"
	return definition.submission_requirement.get_configuration_error()


static func _is_valid_paper(paper: AutolysisItemInstance) -> bool:
	return paper != null and paper.is_quest_paper() and paper.is_valid_instance()


static func _get_paper_task_id(paper: AutolysisItemInstance) -> String:
	var contents: AutolysisQuestPaperContents = paper.quest_paper_contents
	return "" if contents == null else contents.task_id
