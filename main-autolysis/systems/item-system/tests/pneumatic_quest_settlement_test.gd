extends SceneTree
## 使用正式预制场景、交互分发、逐件库存和拉杆行程验收成对提交。

const PLAYER_SCENE: PackedScene = preload("res://main-autolysis/player/autolysis_player.tscn")
const TUBE_SCENE: PackedScene = preload("res://main-autolysis/scenes/prefabs/prefab_machines/machine_pneumatic_tube_0.tscn")
const BASIC_QUEST: AutolysisQuestPrintDefinition = preload("res://main-autolysis/systems/quest-print-system/quests/quest_test_0.tres")
const PAPER: AutolysisItemDefinition = preload("res://main-autolysis/systems/item-system/items/quest_paper.tres")
const CAPSULE: AutolysisItemDefinition = preload("res://main-autolysis/systems/item-system/items/pneumatic_capsule.tres")
const EVIDENCE = preload("res://main-autolysis/systems/item-system/tests/test_evidence.gd")

var _world: Node3D
var _player: AutolysisPlayer
var _tube: AutolysisPneumaticTube
var _inventory: AutolysisInventoryController
var _settlement: AutolysisQuestSettlement
var _assertions: Array[Dictionary] = []
var _failures: int = 0
var _notifications: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		push_error("气动委托结算专项使用无图形后端。")
		quit(1)
		return
	_settlement = root.get_node("AutolysisRuntimeSession").get("quest_settlement") as AutolysisQuestSettlement
	_world = Node3D.new()
	root.add_child(_world)
	_player = PLAYER_SCENE.instantiate() as AutolysisPlayer
	_world.add_child(_player)
	_player.set_physics_process(false)
	_player._clear_landing_stun()
	_inventory = _player.inventory_controller
	_player.focus_controller.configure(_player, _player.camera, _player.held_item_presenter, _can_enter_without_mouse_capture)
	_tube = _add_tube(Vector3(0.0, 1.15, -0.6))
	_settlement.records_changed.connect(_on_records_changed)
	await _focus(_tube)
	var fail_first: bool = "--known-failure" in OS.get_cmdline_user_args()
	await _prepare_first_pair(not fail_first)
	await _submit_first_pair(fail_first)
	await _retry_at_another_tube()
	await _submit_unassociated_papers()
	_world.queue_free()
	await process_frame
	_write_report()
	quit(1 if _failures > 0 else 0)


func _prepare_first_pair(packed: bool) -> void:
	var paper: AutolysisItemInstance = _new_paper()
	_place(_tube.paper_slot, paper)
	await _expect_restricted_pull(_tube, "缺少胶囊时拉杆受限")
	_check(_tube.paper_slot.transfer_interaction.try_interact(_player) and _inventory.get_focused_instance() == paper, "缺少胶囊时可取回原任务文件")
	_check(_inventory.cycle_focus(1), "切换到空道具格放置气动胶囊")
	var capsule: AutolysisItemInstance = _new_capsule(packed)
	_place(_tube.capsule_slot, capsule)
	await _expect_restricted_pull(_tube, "缺少任务文件时拉杆受限")
	_check(_inventory.cycle_focus(-1) and _inventory.get_focused_instance() == paper, "切回原任务文件道具格")
	_tube.paper_slot.visual_root.child_entered_tree.connect(_queue_candidate_for_deletion, CONNECT_ONE_SHOT)
	_check(not _inventory.try_transfer_pneumatic_tube_slot(_player, _tube.paper_slot), "候选展示中断触发取放回滚")
	_check(_inventory.get_focused_instance() == paper and _tube.paper_slot.get_stored_instance() == null and _tube.capsule_slot.get_stored_instance() == capsule, "取放回滚保留手持原件和另一槽库存")
	_check(_tube.paper_slot.transfer_interaction.try_interact(_player) and _tube.paper_slot.get_stored_instance() == paper, "回滚后原委托单可正常放入")
	var live_definition: AutolysisQuestPrintDefinition = BASIC_QUEST
	var saved_requirement: AutolysisQuestSubmissionRequirement = live_definition.submission_requirement
	live_definition.submission_requirement = null
	await _expect_restricted_pull(_tube, "已登记委托要求无效时拉杆受限")
	_check(_tube.paper_slot.get_stored_instance() == paper and _tube.capsule_slot.get_stored_instance() == capsule, "配置无效时两槽保留实交原件")
	live_definition.submission_requirement = saved_requirement
	var handle: AutolysisDeviceHandle = _tube.handle
	_check(handle.drag_interaction.try_interact(_player) and handle.is_dragging_for(_player) and not handle.is_restricted_drag(), "配置恢复后两件道具有完整行程")
	handle.apply_vertical_motion(_player, 0.25 * handle.full_travel / handle.get_active_mouse_ratio())
	handle.release_drag(_player)
	await _wait_until_handle_idle(handle)
	_check(_settlement.get_records().is_empty() and _notifications.is_empty() and not _tube.is_interaction_locked(), "槽位缺件、取放回滚、配置错误和提前松开均无结果或通知")
	_check(_tube.paper_slot.get_stored_instance() == paper and _tube.capsule_slot.get_stored_instance() == capsule, "提前松开保留同一轮两件道具")


func _submit_first_pair(failure_expected: bool) -> void:
	_pull_to_limit(_tube)
	_check(_tube.is_interaction_locked() and _both_slots_empty(_tube), "拉杆触底同步锁定设备并清除两槽库存来源")
	var expected_status: int = AutolysisQuestSettlement.Status.FAILED if failure_expected else AutolysisQuestSettlement.Status.COMPLETED
	_check(_settlement.get_result(BASIC_QUEST.task_id) == {"task_id": BASIC_QUEST.task_id, "status": expected_status}, "成对提交当下可以按基础委托标识读取预期结果")
	_check(_notifications.is_empty(), "同步写入时观察通知尚未发布")
	_check(_player.focus_controller.request_exit(), "玩家可在发送表现期间退出聚焦")
	var natural_finishes: Array[StringName] = []
	var remember_finish: Callable = func(animation: StringName) -> void:
		natural_finishes.append(animation)
	_tube.capsule_animation_player.animation_finished.connect(remember_finish)
	_tube.paper_animation_player.animation_finished.connect(remember_finish)
	await _wait_until_ready(_tube)
	_check(natural_finishes.has(AutolysisPneumaticTube.CAPSULE_SEND) and natural_finishes.has(AutolysisPneumaticTube.PAPER_SEND), "两项原发送动画各自自然结束")
	_check(_settlement.get_records().size() == 1 and _notifications.size() == 1, "退出聚焦、自然结束、复位与冷却均不产生第二条记录和通知")
	_check(_notifications == [{"槽位已清除": true, "记录数": 1}], "延迟通知观察到两槽和结果均已提交")


func _retry_at_another_tube() -> void:
	var second: AutolysisPneumaticTube = _add_tube(Vector3(3.0, 1.15, -0.6))
	await _focus(second)
	var paper: AutolysisItemInstance = _new_paper()
	var capsule: AutolysisItemInstance = _new_capsule(true)
	var first: Dictionary = _settlement.get_result(BASIC_QUEST.task_id)
	_place(second.capsule_slot, capsule)
	_place(second.paper_slot, paper)
	await _expect_restricted_pull(second, "另一台设备收到同标识的另一张纸时拉杆受限")
	_check(not second.is_interaction_locked() and _settlement.get_records().size() == 1 and _settlement.get_result(BASIC_QUEST.task_id) == first, "同标识再次尝试保留首次结果")
	_check(second.paper_slot.transfer_interaction.try_interact(_player) and _inventory.get_focused_instance() == paper, "被拒绝的委托单仍可取回同一原件")
	_check(_inventory.cycle_focus(1), "切换到空道具格取回另一件道具")
	_check(second.capsule_slot.transfer_interaction.try_interact(_player) and _inventory.get_focused_instance() == capsule, "被拒绝的胶囊仍可取回同一原件")
	_check(_inventory.cycle_focus(1), "切换到空道具格准备下一次提交")
	_check(_player.focus_controller.request_exit(), "退出第二台设备聚焦")
	await _wait_until_outside_focus()


func _submit_unassociated_papers() -> void:
	var unknown_task: String = "unknown_settlement_test"
	_tube.capsule_animation_player.speed_scale = 0.75
	_tube.paper_animation_player.speed_scale = 1.35
	for task_id: String in ["", unknown_task, unknown_task]:
		await _focus(_tube)
		var paper: AutolysisItemInstance = AutolysisItemInstance.create(PAPER)
		if not task_id.is_empty():
			paper.quest_paper_contents = AutolysisQuestPaperContents.create_result(task_id, ["未知委托测试纸"])
		_place(_tube.paper_slot, paper)
		_place(_tube.capsule_slot, _new_capsule(false))
		var previous: int = _settlement.get_records().size()
		_pull_to_limit(_tube)
		var records: Array[Dictionary] = _settlement.get_records()
		_check(_both_slots_empty(_tube) and records.size() == previous + 1 and records.back() == {"task_id": null, "status": AutolysisQuestSettlement.Status.FAILED}, "空白或未知纸每次成对送出均记录一条无关联失败")
		_tube.capsule_animation_player.stop(true)
		_check(_player.focus_controller.request_exit(), "表现中断后玩家可退出聚焦")
		await _wait_until_ready(_tube)
		_check(_settlement.get_records().size() == previous + 1 and _notifications.size() == previous + 1, "不同播放速度下中断、复位和冷却只处理本轮表现")
	_check(_settlement.get_result(unknown_task).is_empty(), "多张使用同一未知标识的纸不会形成委托关联")


func _on_records_changed() -> void:
	_notifications.append({"槽位已清除": _both_slots_empty(_tube), "记录数": _settlement.get_records().size()})


func _queue_candidate_for_deletion(candidate: Node) -> void:
	candidate.queue_free()


func _can_enter_without_mouse_capture() -> bool:
	return _player._base_input_allowed() and not _player.focus_controller.has_control()


func _add_tube(location: Vector3) -> AutolysisPneumaticTube:
	var tube: AutolysisPneumaticTube = TUBE_SCENE.instantiate() as AutolysisPneumaticTube
	tube.position = location
	_world.add_child(tube)
	return tube


func _focus(tube: AutolysisPneumaticTube) -> void:
	var entry: AutolysisInteractionComponent = tube.focus_interaction
	_check(entry.try_interact(_player, entry.interaction_mode), "通过机座交互进入气动管聚焦")
	for index: int in range(30):
		if _player.focus_controller.is_focused_on(tube.focus_target):
			break
		await physics_frame
	_check(_player.focus_controller.is_focused_on(tube.focus_target), "正式聚焦过渡完成")


func _new_capsule(packed: bool) -> AutolysisItemInstance:
	var capsule: AutolysisItemInstance = AutolysisItemInstance.create(CAPSULE)
	if packed:
		var ingredients: Array[String] = ["caffeine", "sodium_benzoate"]
		var liquid: AutolysisLiquidContents = AutolysisLiquidContents.create_result(ingredients)
		capsule.packing_contents = AutolysisPackingContents.create_result(liquid, AutolysisPackingContents.PackingType.INJECTION)
	return capsule


func _new_paper() -> AutolysisItemInstance:
	var paper: AutolysisItemInstance = AutolysisItemInstance.create(PAPER)
	paper.quest_paper_contents = BASIC_QUEST.create_contents()
	return paper


func _place(slot: AutolysisPneumaticTubeSlot, item: AutolysisItemInstance) -> void:
	_check(_inventory.try_receive_instance(item), "当前空道具格接收逐件道具")
	_check(slot.transfer_interaction.try_interact(_player) and slot.get_stored_instance() == item, "正式槽位交互存入同一道具实例")


func _pull_to_limit(tube: AutolysisPneumaticTube) -> void:
	var handle: AutolysisDeviceHandle = tube.handle
	_check(handle.drag_interaction.try_interact(_player) and handle.is_dragging_for(_player) and not handle.is_restricted_drag(), "正式拉杆交互绑定当前玩家并可走完整行程")
	handle.apply_vertical_motion(_player, 2.0 * handle.full_travel / handle.get_active_mouse_ratio())
	handle.release_drag(_player)


func _both_slots_empty(tube: AutolysisPneumaticTube) -> bool:
	return tube.capsule_slot.get_stored_instance() == null and tube.paper_slot.get_stored_instance() == null


func _expect_restricted_pull(tube: AutolysisPneumaticTube, description: String) -> void:
	var handle: AutolysisDeviceHandle = tube.handle
	_check(handle.drag_interaction.try_interact(_player) and handle.is_dragging_for(_player) and handle.is_restricted_drag(), description)
	handle.apply_vertical_motion(_player, 2.0 * handle.full_travel / handle.get_active_mouse_ratio())
	handle.release_drag(_player)
	await _wait_until_handle_idle(handle)


func _wait_until_handle_idle(handle: AutolysisDeviceHandle) -> void:
	for index: int in range(30):
		if handle.state == AutolysisDeviceHandle.HandleState.IDLE:
			break
		await physics_frame
	_check(handle.state == AutolysisDeviceHandle.HandleState.IDLE, "拉杆自然回弹完成")


func _wait_until_ready(tube: AutolysisPneumaticTube) -> void:
	for index: int in range(180):
		if not tube.is_interaction_locked() and not _player.focus_controller.has_control():
			break
		await physics_frame
	_check(not tube.is_interaction_locked() and not _player.focus_controller.has_control(), "发送表现收尾后设备可开启下一轮")
	_check(tube.capsule_slot.visual_root.get_child_count() == 0 and tube.paper_slot.visual_root.get_child_count() == 0, "复位后发送模型已清除")


func _wait_until_outside_focus() -> void:
	for index: int in range(30):
		if not _player.focus_controller.has_control():
			break
		await physics_frame
	_check(not _player.focus_controller.has_control(), "退出聚焦过渡完成")


func _check(condition: bool, description: String) -> void:
	_assertions.append({"说明": description, "通过": condition})
	print(("通过：" if condition else "失败：") + description)
	if not condition:
		_failures += 1


func _write_report() -> void:
	var evidence: String = EVIDENCE.directory("道具系统/委托提交与结算/气动提交")
	var report: FileAccess = FileAccess.open(evidence.path_join("气动提交断言.json"), FileAccess.WRITE)
	if report == null:
		_check(false, "气动提交断言可写入历史目录")
		return
	report.store_string(JSON.stringify({"断言数": _assertions.size(), "失败数": _failures, "记录": _assertions}, "\t"))
	report.close()
