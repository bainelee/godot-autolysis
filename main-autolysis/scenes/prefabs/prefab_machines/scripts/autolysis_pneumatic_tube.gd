class_name AutolysisPneumaticTube
extends StaticBody3D
## 承担设备聚焦、两槽互斥和一次发送的生命周期。

const CAPSULE_SEND: StringName = &"capsule_send_off"
const PAPER_SEND: StringName = &"quest_paper_put_in"
const RESET_POSE: StringName = &"RESET"
const COOLDOWN_SECONDS: float = 1.0

enum SendPhase { IDLE, SENDING, SETTLING, COOLDOWN }

@export var focus_target: AutolysisFocusTarget
@export var focus_camera: Camera3D
@export var focus_interaction: AutolysisInteractionComponent
@export var handle: AutolysisDeviceHandle
@export var capsule_slot: AutolysisPneumaticTubeSlot
@export var paper_slot: AutolysisPneumaticTubeSlot
@export var capsule_animation_player: AnimationPlayer
@export var paper_animation_player: AnimationPlayer
@export var reset_animation_player: AnimationPlayer
@export var indicator_mesh: MeshInstance3D
@export var indicator_partial_material: Material
@export var indicator_ready_material: Material
@export_range(0.1, 30.0, 0.1, "or_greater") var indicator_blink_hz: float = 6.0

var _phase: SendPhase = SendPhase.IDLE
var _active_transfer: AutolysisPneumaticTubeSlot
var _sending_capsule_slot: AutolysisPneumaticTubeSlot
var _sending_paper_slot: AutolysisPneumaticTubeSlot
var _capsule_player: AnimationPlayer
var _paper_player: AnimationPlayer
var _capsule_finished: bool = false
var _paper_finished: bool = false
var _cooldown_remaining: float = 0.0
var _cooldown_started_frame: int = -1
var _indicator_original_material: Material
var _indicator_dim_material: StandardMaterial3D
var _blink_phase: float = 0.0
var _quest_settlement: AutolysisQuestSettlement


func _ready() -> void:
	set_process(false)
	var runtime_session: Node = get_node_or_null("/root/AutolysisRuntimeSession")
	if runtime_session != null:
		_quest_settlement = runtime_session.get("quest_settlement") as AutolysisQuestSettlement
	if _live(indicator_mesh):
		_indicator_original_material = indicator_mesh.material_override
	if indicator_ready_material is StandardMaterial3D:
		_indicator_dim_material = indicator_ready_material.duplicate() as StandardMaterial3D
		_indicator_dim_material.emission_energy_multiplier = 0.0
	if not _live(focus_target) or not _live(focus_interaction):
		push_error("气动传输管缺少聚焦登记或机座交互。")
		return
	focus_interaction.set_availability_check(_can_enter)
	focus_interaction.set_execution_handler(_on_entry_requested)
	var handle_configured: bool = _live(handle) and handle.device_root == self and handle.configure(focus_target, _can_drag_handle, _on_handle_completed, _can_send_from_handle)
	if not focus_target.configure_pneumatic_tube(self, focus_camera, focus_interaction, handle if handle_configured else null):
		push_error("气动传输管的机座交互或聚焦相机无效。")
		return
	focus_interaction.is_enabled = true
	if _live(capsule_slot) and capsule_slot.item_kind == AutolysisPneumaticTubeSlot.ItemKind.CAPSULE:
		capsule_slot.configure(self)
	if _live(paper_slot) and paper_slot.item_kind == AutolysisPneumaticTubeSlot.ItemKind.QUEST_PAPER:
		paper_slot.configure(self)
	if handle_configured:
		handle.drag_interaction.is_enabled = true
	if _live(capsule_animation_player) and _live(paper_animation_player) and capsule_animation_player != paper_animation_player:
		_capsule_player = capsule_animation_player
		_paper_player = paper_animation_player
		_capsule_player.animation_finished.connect(_on_send_animation_finished.bind(_capsule_player))
		_paper_player.animation_finished.connect(_on_send_animation_finished.bind(_paper_player))
	if not _apply_reset_pose() or not _send_animations_configured():
		push_error("气动传输管的发送或复位动画配置无效。")


func is_interaction_locked() -> bool:
	return _phase != SendPhase.IDLE


func owns_slot(slot: Variant) -> bool:
	return _live(slot) and slot is AutolysisPneumaticTubeSlot and (slot == capsule_slot or slot == paper_slot) and slot.get_machine() == self and is_ancestor_of(slot)


func can_transfer(actor: Node3D, slot: AutolysisPneumaticTubeSlot, within_transfer: bool = false) -> bool:
	if is_interaction_locked() or not owns_slot(slot) or not _actor_is_focused(actor):
		return false
	if within_transfer:
		return _active_transfer == slot
	return not _live(_active_transfer)


func begin_transfer(actor: Node3D, slot: AutolysisPneumaticTubeSlot) -> bool:
	if not can_transfer(actor, slot):
		return false
	_active_transfer = slot
	return true


func end_transfer(slot: AutolysisPneumaticTubeSlot) -> void:
	if _active_transfer == slot:
		_active_transfer = null


func refresh_indicator() -> void:
	if is_interaction_locked():
		return
	var capsule_loaded: bool = _slot_is_loaded(capsule_slot)
	var paper_loaded: bool = _slot_is_loaded(paper_slot)
	var material: Material = _indicator_original_material
	if capsule_loaded and paper_loaded and indicator_ready_material != null:
		material = indicator_ready_material
	elif capsule_loaded != paper_loaded and indicator_partial_material != null:
		material = indicator_partial_material
	_set_indicator_material(material)


func _can_enter(actor: Node3D) -> bool:
	return _live(actor) and actor is AutolysisPlayer and _live(actor.focus_controller) and actor.focus_controller.can_enter(focus_target)


func _on_entry_requested(actor: Node3D) -> void:
	if _can_enter(actor):
		(actor as AutolysisPlayer).focus_controller.try_enter(focus_target)


func _actor_is_focused(actor: Node3D) -> bool:
	return _live(actor) and actor is AutolysisPlayer and actor.is_focus_business_allowed() and actor.focus_controller.is_focused_on(focus_target)


func _slot_is_loaded(slot: AutolysisPneumaticTubeSlot) -> bool:
	return owns_slot(slot) and slot.accepts(slot.get_stored_instance())


func _can_drag_handle(actor: Node3D) -> bool:
	return not is_interaction_locked() and not _live(_active_transfer) and _actor_is_focused(actor)


func _can_send_from_handle(actor: Node3D) -> bool:
	if not _can_drag_handle(actor):
		return false
	if not _slot_is_loaded(capsule_slot) or not _slot_is_loaded(paper_slot) or not capsule_slot.has_visual_root() or not paper_slot.has_visual_root():
		return false
	if not _send_animations_configured() or not _can_start(_capsule_player) or not _can_start(_paper_player):
		return false
	return _quest_settlement != null and _quest_settlement.can_submit(paper_slot.get_stored_instance())


func _on_handle_completed(actor: Node3D) -> void:
	if not _can_send_from_handle(actor):
		return
	var submitted_capsule_slot: AutolysisPneumaticTubeSlot = capsule_slot
	var submitted_paper_slot: AutolysisPneumaticTubeSlot = paper_slot
	var capsule: AutolysisItemInstance = submitted_capsule_slot.get_stored_instance()
	var paper: AutolysisItemInstance = submitted_paper_slot.get_stored_instance()
	var result: Dictionary = _quest_settlement.prepare_result(capsule, paper)
	if result.is_empty() or not _can_send_from_handle(actor):
		return
	if capsule_slot != submitted_capsule_slot or paper_slot != submitted_paper_slot:
		return
	if capsule_slot.get_stored_instance() != capsule or paper_slot.get_stored_instance() != paper:
		return
	# 在同一段同步操作中锁定设备、成对清槽并写入结果。
	_phase = SendPhase.SENDING
	_sending_capsule_slot = submitted_capsule_slot
	_sending_paper_slot = submitted_paper_slot
	_sending_capsule_slot.commit_send()
	_sending_paper_slot.commit_send()
	_quest_settlement.commit_prepared_result(result)
	_capsule_finished = false
	_paper_finished = false
	_blink_phase = 0.0
	_update_blink(0.0)
	set_process(true)
	_capsule_player.play(CAPSULE_SEND)
	if _live(self) and _phase == SendPhase.SENDING and _live(_paper_player):
		_paper_player.play(PAPER_SEND)


func _on_send_animation_finished(animation: StringName, player: AnimationPlayer) -> void:
	if _phase != SendPhase.SENDING:
		return
	if player == _capsule_player and animation == CAPSULE_SEND:
		_capsule_finished = true
	elif player == _paper_player and animation == PAPER_SEND:
		_paper_finished = true
	if _capsule_finished and _paper_finished:
		_phase = SendPhase.SETTLING
		_settle_send.call_deferred()


func _process(delta: float) -> void:
	_update_blink(delta)
	if _phase == SendPhase.COOLDOWN:
		# 清除模型的当帧可能仍有帧处理，冷却从下一帧计时。
		if Engine.get_process_frames() > _cooldown_started_frame:
			_cooldown_remaining -= delta
			if _cooldown_remaining <= 0.0:
				_finish_cooldown()
		return
	if _phase != SendPhase.SENDING:
		return
	var capsule_active: bool = _sending_slot_is_valid(_sending_capsule_slot, capsule_slot) and _send_still_active(_capsule_player, CAPSULE_SEND, _capsule_finished)
	var paper_active: bool = _sending_slot_is_valid(_sending_paper_slot, paper_slot) and _send_still_active(_paper_player, PAPER_SEND, _paper_finished)
	if not _send_animations_configured() or not capsule_active or not paper_active:
		_cancel_send_presentation()


func _sending_slot_is_valid(submitted: AutolysisPneumaticTubeSlot, configured: AutolysisPneumaticTubeSlot) -> bool:
	return submitted == configured and owns_slot(submitted) and submitted.has_visual_root()


func _send_still_active(player: AnimationPlayer, animation: StringName, finished: bool) -> bool:
	# 暂停保留活跃动作。停止或改播结束本次表现等待。
	return finished or (_live(player) and player.assigned_animation == animation and player.is_animation_active())


func _cancel_send_presentation() -> void:
	_phase = SendPhase.SETTLING
	if _live(_capsule_player) and _capsule_player.assigned_animation == CAPSULE_SEND:
		_capsule_player.stop(true)
	if _live(_paper_player) and _paper_player.assigned_animation == PAPER_SEND:
		_paper_player.stop(true)
	_settle_send.call_deferred()


func _settle_send() -> void:
	if not _live(self) or _phase != SendPhase.SETTLING:
		return
	_phase = SendPhase.COOLDOWN
	if _live(_sending_capsule_slot):
		_sending_capsule_slot.clear_sent_visual()
	if not _live(self):
		return
	if _live(_sending_paper_slot):
		_sending_paper_slot.clear_sent_visual()
	if not _live(self):
		return
	_sending_capsule_slot = null
	_sending_paper_slot = null
	_apply_reset_pose()
	_cooldown_started_frame = Engine.get_process_frames()
	_cooldown_remaining = COOLDOWN_SECONDS


func _finish_cooldown() -> void:
	if not _live(self) or _phase != SendPhase.COOLDOWN:
		return
	_phase = SendPhase.IDLE
	set_process(false)
	refresh_indicator()


func _send_animations_configured() -> bool:
	return _capsule_player == capsule_animation_player and _paper_player == paper_animation_player and _can_finish(_capsule_player, CAPSULE_SEND) and _can_finish(_paper_player, PAPER_SEND) and _live(reset_animation_player) and is_ancestor_of(reset_animation_player) and reset_animation_player.has_animation(RESET_POSE)


func _can_finish(player: AnimationPlayer, animation: StringName) -> bool:
	return _live(player) and is_ancestor_of(player) and player.has_animation(animation) and player.get_animation(animation).loop_mode == Animation.LOOP_NONE


func _can_start(player: AnimationPlayer) -> bool:
	return player.active and is_finite(player.speed_scale) and player.speed_scale > 0.0


func _apply_reset_pose() -> bool:
	var player: AnimationPlayer = reset_animation_player
	if not _live(player) or not is_ancestor_of(player) or not player.has_animation(RESET_POSE):
		return false
	if player.is_animation_active():
		player.stop(true)
	player.assigned_animation = RESET_POSE
	player.seek(0.0, true, true)
	return true


func _update_blink(delta: float) -> void:
	var rate: float = indicator_blink_hz if is_finite(indicator_blink_hz) and indicator_blink_hz > 0.0 else 0.0
	_blink_phase = fposmod(_blink_phase + delta * rate, 1.0)
	var dim: bool = _indicator_dim_material != null and _blink_phase >= 0.5
	_set_indicator_material(_indicator_dim_material if dim else indicator_ready_material)


func _set_indicator_material(material: Material) -> void:
	if _live(indicator_mesh) and is_ancestor_of(indicator_mesh) and indicator_mesh.material_override != material:
		indicator_mesh.material_override = material


static func _live(node: Variant) -> bool:
	return is_instance_valid(node) and node is Node and node.is_inside_tree() and not node.is_queued_for_deletion()
