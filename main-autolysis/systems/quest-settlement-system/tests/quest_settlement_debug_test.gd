extends SceneTree
## 验证正式主场景的打印接线和计数界面，使用无图形后端。

const MAIN_SCENE: PackedScene = preload("res://main-autolysis/scenes/01-autolysis-test.tscn")
const DEBUG_SCENE: PackedScene = preload("res://main-autolysis/ui/autolysis_quest_settlement_debug.tscn")
const CAPSULE_DEFINITION: AutolysisItemDefinition = preload("res://main-autolysis/systems/item-system/items/pneumatic_capsule.tres")
const PAPER_DEFINITION: AutolysisItemDefinition = preload("res://main-autolysis/systems/item-system/items/quest_paper.tres")
const EVIDENCE = preload("res://main-autolysis/systems/item-system/tests/test_evidence.gd")

var _world: Node3D
var _failures: int = 0
var _checks: Array[Dictionary] = []
var _samples: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(DisplayServer.get_name() == "headless", "主场景专项使用无图形后端")
	root.size = Vector2i(int(ProjectSettings.get_setting("display/window/size/viewport_width")), int(ProjectSettings.get_setting("display/window/size/viewport_height")))
	_world = MAIN_SCENE.instantiate() as Node3D
	root.add_child(_world)
	var layer: CanvasLayer = _world.get_node_or_null("QuestSettlementDebug") as CanvasLayer
	var label: Label = _world.get_node_or_null("QuestSettlementDebug/ResultCounts") as Label
	var session: Node = root.get_node_or_null("AutolysisRuntimeSession")
	var settlement: AutolysisQuestSettlement = session.get("quest_settlement") as AutolysisQuestSettlement if session != null else null
	_check(layer != null and label != null and settlement != null, "主场景直接装配计数画布并使用运行会话记录")
	if layer == null or label == null or settlement == null:
		await _finish()
		return
	await _frames(2)
	_check(layer.get_child_count() == 1 and label.get_child_count() == 0 and label.is_visible_in_tree(), "计数画布仅包含一个可见文本标签")
	_check(label.mouse_filter == Control.MOUSE_FILTER_IGNORE and label.focus_mode == Control.FOCUS_NONE, "单行标签忽略鼠标且不接收焦点")
	_check_label(label, "成功委托：0；失败委托：0", "新进程主场景")
	var full_size: Vector2 = root.get_visible_rect().size
	var full_margins: Vector2 = _check_layout(label, "工程视口尺寸")
	root.size = Vector2i(1280, 720)
	await _frames(2)
	var compact_margins: Vector2 = _check_layout(label, "缩小后的视口尺寸")
	_check(root.get_visible_rect().size.x < full_size.x and compact_margins.is_equal_approx(full_margins), "视口缩小时计数与右上角的边距保持一致")

	var paper: AutolysisItemInstance = await _obtain_main_scene_paper(label)
	if paper == null:
		await _finish()
		return
	var capsule: AutolysisItemInstance = _matching_capsule()
	var completed: Dictionary = settlement.prepare_result(capsule, paper)
	_check(completed.get("task_id") == "quest_test_0" and completed.get("status") == AutolysisQuestSettlement.Status.COMPLETED, "正常打印取得的内置委托与运行会话目录相符")
	settlement.commit_prepared_result(completed)
	await _frames(2)
	_check_label(label, "成功委托：1；失败委托：0", "写入一次完成")
	var blank_paper: AutolysisItemInstance = AutolysisItemInstance.create(PAPER_DEFINITION)
	var failed: Dictionary = settlement.prepare_result(capsule, blank_paper)
	_check(failed.has("task_id") and failed["task_id"] == null and failed.get("status") == AutolysisQuestSettlement.Status.FAILED, "空白纸生成无关联的失败")
	settlement.commit_prepared_result(failed)
	await _frames(2)
	_check_label(label, "成功委托：1；失败委托：1", "写入一次无关联失败")

	layer.queue_free()
	await _frames(2)
	var rebuilt: CanvasLayer = DEBUG_SCENE.instantiate() as CanvasLayer
	_world.add_child(rebuilt)
	var rebuilt_label: Label = rebuilt.get_node("ResultCounts") as Label
	await _frames(2)
	_check_label(rebuilt_label, "成功委托：1；失败委托：1", "重建计数画布")
	var previous_rect: Rect2 = rebuilt_label.get_global_rect()
	for _index: int in 9:
		settlement.commit_prepared_result(settlement.prepare_result(capsule, blank_paper))
	await _frames(2)
	_check_label(rebuilt_label, "成功委托：1；失败委托：10", "失败计数增加至两位")
	var expanded_rect: Rect2 = rebuilt_label.get_global_rect()
	_check(expanded_rect.position.x < previous_rect.position.x and is_equal_approx(expanded_rect.end.x, previous_rect.end.x), "位数增加时标签向左扩展并保持右侧位置")
	_check_layout(rebuilt_label, "两位数计数的布局")
	await _finish()


func _obtain_main_scene_paper(label: Label) -> AutolysisItemInstance:
	var trigger: AutolysisQuestPrintTestTrigger = _world.get_node("QuestPrintTestTrigger") as AutolysisQuestPrintTestTrigger
	var player: AutolysisPlayer = _world.get_node("autolysis_player") as AutolysisPlayer
	var machine: AutolysisQuestMachine = _world.get_node("interaction_prefabs/machines/quest_machine_0") as AutolysisQuestMachine
	_check(trigger.machine == machine and trigger.player == player and trigger.task_definition.task_id == "quest_test_0", "主场景绑定基础委托打印资源及真实设备")
	player.set_physics_process(false)
	player._clear_landing_stun()
	# 无图形后端通过已有验收方式配置聚焦入口，保留生产设备的聚焦与库存路径。
	player.focus_controller.configure(player, player.camera, player.held_item_presenter, func() -> bool: return player._base_input_allowed() and not player.focus_controller.has_control())
	var entered: bool = player.focus_controller.try_enter(machine.focus_target)
	_check(entered, "从主场景进入正式打印设备聚焦")
	if not entered:
		return null
	var focused: bool = await _wait_for(func() -> bool: return player.focus_controller.is_focused_on(machine.focus_target), "打印设备聚焦完成")
	if not focused:
		return null
	_check(label.is_visible_in_tree(), "设备聚焦时计数仍显示")
	# 缩短本次夹具的可配置动作时长，由正式打印流程自然完成整张纸。
	machine.first_descent_seconds = 0.02
	machine.first_wait_seconds = 0.02
	machine.first_left_seconds = 0.02
	machine.print_line_seconds = 0.02
	machine.return_left_seconds = 0.02
	machine.next_line_seconds = 0.02
	machine.center_seconds = 0.02
	machine.reset_seconds = 0.02
	var started: bool = trigger.request_test_print() and machine.try_start_print(player)
	_check(started, "主场景打印入口受理并启动基础委托")
	if not started:
		return null
	var printed: bool = await _wait_for(func() -> bool: return machine.state == AutolysisQuestMachine.PrintState.COMPLETE, "委托单自然打印和复位")
	if not printed:
		return null
	var source: AutolysisQuestPaper = machine.get_current_paper()
	var taken: bool = source != null and player.inventory_controller.try_take_quest_paper(player, source)
	_check(taken, "正式库存事务取得打印完成的委托单")
	if not taken:
		return null
	var paper: AutolysisItemInstance = player.inventory_controller.get_focused_instance()
	var contents: AutolysisQuestPaperContents = paper.quest_paper_contents if paper != null else null
	var valid: bool = contents != null and contents.task_id == "quest_test_0" and contents.data_lines.has("委托编号：07003141")
	_check(valid, "取得的纸张携带基础委托内部标识与独立纸面编号")
	if valid:
		_samples.append({"阶段": "正式打印取得", "关联标识": contents.task_id, "纸面数据": contents.data_lines, "打印轨迹": machine.get_print_snapshot()})
	return paper if valid else null


func _matching_capsule() -> AutolysisItemInstance:
	var capsule: AutolysisItemInstance = AutolysisItemInstance.create(CAPSULE_DEFINITION)
	var liquid: AutolysisLiquidContents = AutolysisLiquidContents.create_result(["sodium_benzoate", "caffeine"])
	var packing: AutolysisPackingContents = AutolysisPackingContents.create_result(liquid, AutolysisPackingContents.PackingType.INJECTION)
	if capsule == null or packing == null or not capsule.set_packing_contents(packing):
		return null
	return capsule


func _check_label(label: Label, expected: String, stage: String) -> void:
	_check(label.is_visible_in_tree() and label.text == expected and label.get_line_count() == 1, stage + "仅显示一行正确的计数")
	_samples.append({"阶段": stage, "实际文本": label.text, "可见": label.is_visible_in_tree(), "行数": label.get_line_count()})


func _check_layout(label: Label, stage: String) -> Vector2:
	var viewport_rect: Rect2 = root.get_visible_rect()
	var text_rect: Rect2 = label.get_global_rect()
	var margins := Vector2(viewport_rect.end.x - text_rect.end.x, text_rect.position.y - viewport_rect.position.y)
	var anchored: bool = label.anchor_left == 1.0 and label.anchor_right == 1.0 and label.anchor_top == 0.0 and label.anchor_bottom == 0.0
	_check(anchored and margins.x > 0.0 and margins.y > 0.0 and viewport_rect.encloses(text_rect), stage + "标签锚定右上角且在有效视口内")
	_samples.append({"阶段": stage, "视口宽高": [viewport_rect.size.x, viewport_rect.size.y], "标签位置与尺寸": [text_rect.position.x, text_rect.position.y, text_rect.size.x, text_rect.size.y], "右上边距": [margins.x, margins.y]})
	return margins


func _wait_for(condition: Callable, stage: String) -> bool:
	for _index: int in 300:
		if condition.call() == true:
			return true
		await _frames(1)
	_check(false, "超过测试等待上限：" + stage)
	return false


func _frames(count: int) -> void:
	for _index: int in count:
		await physics_frame
		await process_frame


func _check(condition: bool, description: String) -> void:
	_checks.append({"说明": description, "通过": condition})
	print(("通过：" if condition else "失败：") + description)
	if not condition:
		_failures += 1


func _finish() -> void:
	var audio_references: Array[WeakRef] = []
	for source: Node in _world.find_children("*", "AudioStreamPlayer3D", true, false):
		var audio: AudioStreamPlayer3D = source as AudioStreamPlayer3D
		if audio.has_stream_playback():
			audio_references.append(weakref(audio.get_stream_playback()))
	_world.queue_free()
	await _frames(3)
	var deadline: int = Time.get_ticks_msec() + 2000
	while _audio_is_active(audio_references) and Time.get_ticks_msec() < deadline:
		# 给混音线程让出调度，实际弱引用失效才表示退役。
		OS.delay_msec(1)
		await process_frame
	_check(not _audio_is_active(audio_references), "退出前正式打印音源全部退役")
	var directory: String = EVIDENCE.directory("道具系统/委托结算/主场景计数界面")
	DirAccess.make_dir_recursive_absolute(directory)
	var report := FileAccess.open(directory.path_join("主场景计数界面报告.json"), FileAccess.WRITE)
	_check(report != null, "可写入主场景计数界面报告")
	if report != null:
		report.store_string(JSON.stringify({"方式": "无图形；正式场景打印与取件入口；无原生输入", "引擎": Engine.get_version_info(), "断言": _checks, "样本": _samples, "失败数": _failures}, "\t"))
		report.close()
	quit(1 if _failures > 0 else 0)


func _audio_is_active(references: Array[WeakRef]) -> bool:
	for reference: WeakRef in references:
		if reference.get_ref() != null:
			return true
	return false
