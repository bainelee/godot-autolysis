extends SceneTree
## 使用实际打印定义与封装资源接口验证委托结算的数据规则。

const BASE_DEFINITION: AutolysisQuestPrintDefinition = preload("res://main-autolysis/systems/quest-print-system/quests/quest_test_0.tres")
const CAPSULE_DEFINITION: AutolysisItemDefinition = preload("res://main-autolysis/systems/item-system/items/pneumatic_capsule.tres")
const PAPER_DEFINITION: AutolysisItemDefinition = preload("res://main-autolysis/systems/item-system/items/quest_paper.tres")
const EVIDENCE = preload("res://main-autolysis/systems/item-system/tests/test_evidence.gd")
const BASE_MATERIALS: Array[String] = ["sodium_benzoate", "caffeine"]
const BASE_WAVE: Array[int] = [0, 0, 0, 0, 0]

var _failures: int = 0
var _checks: Array[Dictionary] = []
var _samples: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(DisplayServer.get_name() == "headless", "数据专项使用无图形后端")
	_check(BASE_DEFINITION.task_id == "quest_test_0" and BASE_DEFINITION.data_lines.has("委托编号：07003141"), "基础委托区分内部标识与纸面编号")
	_test_matching_matrix()
	_test_anonymous_failures()
	_test_invalid_configurations()
	await _test_records_and_observers()
	_finish()


func _test_matching_matrix() -> void:
	var full_paper: AutolysisItemInstance = _paper(BASE_DEFINITION.create_contents())
	var title_only: AutolysisItemInstance = _paper(AutolysisQuestPaperContents.create_result(BASE_DEFINITION.task_id, PackedStringArray(["咖啡因针剂（基础）"])))
	var completed: int = AutolysisQuestSettlement.Status.COMPLETED
	var failed: int = AutolysisQuestSettlement.Status.FAILED
	_match_case("基础委托完全匹配", full_paper, _capsule(), completed)
	_match_case("纸面仅有药剂名称", title_only, _capsule(), completed)
	_match_case("原药槽位互换", full_paper, _capsule(["caffeine", "sodium_benzoate"]), completed)
	_match_case("原药同比例双倍", full_paper, _capsule(["sodium_benzoate", "sodium_benzoate", "caffeine", "caffeine"]), failed)
	_match_case("缺少一种原药", full_paper, _capsule(["caffeine"]), failed)
	_match_case("原药替换但总份数相同", full_paper, _capsule(["caffeine", "caffeine"]), failed)
	_match_case("增加一份同种原药", full_paper, _capsule(["sodium_benzoate", "caffeine", "caffeine"]), failed)
	for index: int in 3:
		var phase := Vector3.ZERO
		# 采用接近零的非零值，验证相位按坐标精确比较。
		phase[index] = 0.000001
		_match_case("相位第 %d 项变化" % (index + 1), full_paper, _capsule(BASE_MATERIALS, phase), failed)
	for index: int in 5:
		var wave: Array[int] = BASE_WAVE.duplicate()
		wave[index] = 1
		_match_case("波形第 %d 项变化" % (index + 1), full_paper, _capsule(BASE_MATERIALS, Vector3.ZERO, wave), failed)
	_match_case("封装为酊剂", full_paper, _capsule(BASE_MATERIALS, Vector3.ZERO, BASE_WAVE, AutolysisPackingContents.PackingType.TINCTURE), failed)
	_match_case("封装为粉剂", full_paper, _capsule(BASE_MATERIALS, Vector3.ZERO, BASE_WAVE, AutolysisPackingContents.PackingType.POWDER), failed)
	_match_case("有效委托与空胶囊", full_paper, AutolysisItemInstance.create(CAPSULE_DEFINITION), failed)

	var varied_definition: AutolysisQuestPrintDefinition = BASE_DEFINITION.duplicate() as AutolysisQuestPrintDefinition
	var varied_requirement: AutolysisQuestSubmissionRequirement = BASE_DEFINITION.submission_requirement.duplicate() as AutolysisQuestSubmissionRequirement
	var varied_materials: Array[String] = ["caffeine", "sodium_benzoate", "caffeine"]
	var varied_wave: Array[int] = [1, 0, 1, 1, 4]
	var varied_phase := Vector3(2.0, 0.0, 1.0)
	varied_definition.submission_requirement = varied_requirement
	varied_requirement.raw_material_ids = varied_materials
	varied_requirement.phase_rgb = varied_phase
	varied_requirement.wave_coordinates = varied_wave
	varied_requirement.packing_type = AutolysisPackingContents.PackingType.POWDER
	_match_case("相同的重复原药份数与非零相位波形及粉剂匹配", full_paper, _capsule(["sodium_benzoate", "caffeine", "caffeine"], varied_phase, varied_wave, varied_requirement.packing_type), completed, varied_definition)
	_match_case("相同的原药种类但重复份数分配不同", full_paper, _capsule(["sodium_benzoate", "sodium_benzoate", "caffeine"], varied_phase, varied_wave, varied_requirement.packing_type), failed, varied_definition)
	_match_case("非零相位数值相同但坐标顺序不同", full_paper, _capsule(varied_materials, Vector3(0.0, 2.0, 1.0), varied_wave, varied_requirement.packing_type), failed, varied_definition)
	_match_case("波形四项取值相同但坐标顺序不同", full_paper, _capsule(varied_materials, varied_phase, [0, 1, 1, 1, 4], varied_requirement.packing_type), failed, varied_definition)


func _match_case(description: String, paper: AutolysisItemInstance, capsule: AutolysisItemInstance, expected: int, definition: AutolysisQuestPrintDefinition = BASE_DEFINITION) -> void:
	var settlement := AutolysisQuestSettlement.new([definition])
	_check(is_instance_valid(capsule) and settlement.can_submit(paper), description + "：具备发送许可与实际胶囊")
	var result: Dictionary = settlement.prepare_result(capsule, paper)
	_check(not result.is_empty() and result.get("task_id") == definition.task_id and result.get("status") == expected, description + "：判定及委托关联正确")
	_check(settlement.get_records().is_empty(), description + "：准备结果未产生记录")
	if result.is_empty():
		return
	settlement.commit_prepared_result(result)
	var counts: Dictionary[String, int] = settlement.get_counts()
	var success: bool = expected == AutolysisQuestSettlement.Status.COMPLETED
	_check(settlement.get_result(definition.task_id) == result and counts["completed"] == int(success) and counts["failed"] == int(not success), description + "：提交后可读取一次结果和对应计数")
	var replacement: AutolysisItemInstance = _paper(definition.create_contents())
	_check(not settlement.can_submit(replacement) and settlement.prepare_result(capsule, replacement).is_empty() and settlement.get_records().size() == 1, description + "：同标识另一纸张无法重复结算")
	_samples.append({"用例": description, "结果": result, "累计": counts})


func _test_anonymous_failures() -> void:
	var settlement := AutolysisQuestSettlement.new([BASE_DEFINITION])
	var capsule: AutolysisItemInstance = _capsule()
	var unknown: AutolysisQuestPaperContents = AutolysisQuestPaperContents.create_result("settlement_test_unknown", PackedStringArray(["未登记委托"]))
	var papers: Array[AutolysisItemInstance] = [_paper(null), _paper(unknown), _paper(unknown)]
	for index: int in papers.size():
		var paper: AutolysisItemInstance = papers[index]
		var description: String = ["空白纸", "未登记标识纸张", "同一未登记标识的另一纸张"][index]
		_check(settlement.can_submit(paper), description + "：可以提交")
		var result: Dictionary = settlement.prepare_result(capsule, paper)
		_check(result.has("task_id") and result["task_id"] == null and result.get("status") == AutolysisQuestSettlement.Status.FAILED, description + "：只有失败结果，委托关联为空")
		if result.is_empty():
			continue
		settlement.commit_prepared_result(result)
		var counts: Dictionary[String, int] = settlement.get_counts()
		_check(counts["completed"] == 0 and counts["failed"] == index + 1 and settlement.get_records().size() == index + 1, description + "：每次提交各新增一条失败")
		_samples.append({"用例": description, "结果": result, "累计": counts})
	_check(settlement.get_result("settlement_test_unknown").is_empty() and settlement.get_result("").is_empty(), "匿名失败无法通过未知标识或空标识查询")


func _test_invalid_configurations() -> void:
	var definition: AutolysisQuestPrintDefinition = BASE_DEFINITION.duplicate() as AutolysisQuestPrintDefinition
	var paper: AutolysisItemInstance = _paper(definition.create_contents())
	var capsule: AutolysisItemInstance = _capsule()
	var changed := AutolysisQuestSettlement.new([definition])
	_check(changed.can_submit(paper), "修改配置前原登记委托可以提交")
	definition.submission_requirement = null
	_check(not changed.can_submit(paper) and changed.prepare_result(capsule, paper).is_empty() and changed.get_records().is_empty(), "已登记的实际要求失效时拒绝写入")
	var duplicate_definition: AutolysisQuestPrintDefinition = BASE_DEFINITION.duplicate() as AutolysisQuestPrintDefinition
	var duplicate := AutolysisQuestSettlement.new([BASE_DEFINITION, duplicate_definition])
	_check(not duplicate.can_submit(paper) and duplicate.prepare_result(capsule, paper).is_empty(), "重复登记的标识在提交前被拒绝")
	_check(duplicate.can_submit(_paper(null)), "标识配置失效时空白纸仍可提交")


func _test_records_and_observers() -> void:
	var second: AutolysisQuestPrintDefinition = BASE_DEFINITION.duplicate() as AutolysisQuestPrintDefinition
	second.task_id = "settlement_test_second"
	var settlement := AutolysisQuestSettlement.new([BASE_DEFINITION, second])
	var capsule: AutolysisItemInstance = _capsule()
	var notified: Array[Dictionary] = []
	_check(settlement.get_counts() == {"completed": 0, "failed": 0}, "同一会话未提交时两项计数均为零")
	var first_result: Dictionary = settlement.prepare_result(capsule, _paper(BASE_DEFINITION.create_contents()))
	var second_result: Dictionary = settlement.prepare_result(capsule, _paper(second.create_contents()))
	_check(not first_result.is_empty() and not second_result.is_empty(), "相同配方的不同内部标识独立准备结果")
	if first_result.is_empty() or second_result.is_empty():
		return
	var observer := func() -> void: notified.append(settlement.get_counts())
	settlement.records_changed.connect(observer)
	settlement.commit_prepared_result(first_result)
	_check(notified.is_empty() and settlement.get_records().size() == 1, "结果立即可读，观察通知在提交后延迟发布")
	await process_frame
	await process_frame
	_check(notified.size() == 1 and notified[0]["completed"] == 1 and notified[0]["failed"] == 0, "首轮通知可读取已写入的计数")
	settlement.commit_prepared_result(second_result)
	await process_frame
	await process_frame
	_check(notified.size() == 2 and notified[1]["completed"] == 2, "同配方的两个委托各追加一条完成")
	settlement.records_changed.disconnect(observer)
	_check(settlement.get_result(BASE_DEFINITION.task_id) == first_result and settlement.get_result(second.task_id) == second_result, "两个内部标识各自查询首次结果")
	var snapshot: Array[Dictionary] = settlement.get_records()
	if snapshot.size() == 2:
		snapshot[0]["task_id"] = "替换快照"
	snapshot.clear()
	var one: Dictionary = settlement.get_result(BASE_DEFINITION.task_id)
	one.clear()
	_check(settlement.get_records().size() == 2 and settlement.get_result(BASE_DEFINITION.task_id) == first_result, "修改读取的结果快照不会改动记录")
	_samples.append({"用例": "同配方独立结算与通知", "记录": settlement.get_records(), "通知计数": notified})


func _paper(contents: AutolysisQuestPaperContents) -> AutolysisItemInstance:
	var paper: AutolysisItemInstance = AutolysisItemInstance.create(PAPER_DEFINITION)
	if paper != null and contents != null and not paper.set_quest_paper_contents(contents):
		return null
	return paper


func _capsule(materials: Array[String] = BASE_MATERIALS, phase: Vector3 = Vector3.ZERO, wave: Array[int] = BASE_WAVE, type: int = AutolysisPackingContents.PackingType.INJECTION) -> AutolysisItemInstance:
	var liquid: AutolysisLiquidContents = AutolysisLiquidContents.create_result(materials)
	if liquid == null or not liquid.set_phase_rgb(phase) or not liquid.set_wave(bool(wave[0]), bool(wave[1]), bool(wave[2]), bool(wave[3]), wave[4]):
		return null
	var capsule: AutolysisItemInstance = AutolysisItemInstance.create(CAPSULE_DEFINITION)
	var packing: AutolysisPackingContents = AutolysisPackingContents.create_result(liquid, type)
	if capsule == null or packing == null or not capsule.set_packing_contents(packing):
		return null
	return capsule


func _check(condition: bool, description: String) -> void:
	_checks.append({"说明": description, "通过": condition})
	print(("通过：" if condition else "失败：") + description)
	if not condition:
		_failures += 1


func _finish() -> void:
	var directory: String = EVIDENCE.directory("道具系统/委托结算/数据匹配")
	DirAccess.make_dir_recursive_absolute(directory)
	var report := FileAccess.open(directory.path_join("委托结算数据报告.json"), FileAccess.WRITE)
	_check(report != null, "可写入数据专项报告")
	if report != null:
		report.store_string(JSON.stringify({"方式": "无图形数据专项", "引擎": Engine.get_version_info(), "断言": _checks, "样本": _samples, "失败数": _failures}, "\t"))
		report.close()
	quit(1 if _failures > 0 else 0)
