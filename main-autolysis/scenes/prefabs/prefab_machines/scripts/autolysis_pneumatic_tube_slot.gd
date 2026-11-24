class_name AutolysisPneumaticTubeSlot
extends StaticBody3D
## 保存逐件资源，并将该件物品的展示附在设备动画根节点下。

enum ItemKind { CAPSULE, QUEST_PAPER }

@export var transfer_interaction: AutolysisInteractionComponent
@export var visual_root: Node3D
@export var visual_transform: Transform3D = Transform3D.IDENTITY
@export var item_kind: ItemKind = ItemKind.CAPSULE

var _machine: AutolysisPneumaticTube
var _stored_instance: AutolysisItemInstance
var _visual: Node3D
var _transfer_serial: int = 0
var _transfer_token: int = 0
var _transfer_actor: Node3D
var _transfer_inventory: AutolysisInventoryController
var _prepared_visual: Node3D


func configure(machine: AutolysisPneumaticTube) -> void:
	if not _live(machine) or not machine.is_ancestor_of(self) or not has_visual_root():
		return
	if not _live(transfer_interaction) or transfer_interaction.get_parent() != self or transfer_interaction.interaction_mode != AutolysisInteractionComponent.InteractionMode.DIRECT:
		return
	_machine = machine
	transfer_interaction.set_availability_check(_can_interact)
	transfer_interaction.set_execution_handler(_on_interaction_requested)
	transfer_interaction.is_enabled = true


func get_machine() -> AutolysisPneumaticTube:
	return _machine


func get_stored_instance() -> AutolysisItemInstance:
	return _stored_instance


func accepts(instance: AutolysisItemInstance) -> bool:
	if not is_instance_valid(instance) or not instance.is_valid_instance():
		return false
	return instance.is_pneumatic_capsule() if item_kind == ItemKind.CAPSULE else instance.is_quest_paper()


func has_visual_root() -> bool:
	return _live(visual_root) and is_ancestor_of(visual_root)


func can_transfer(actor: Node3D, within_transfer: bool = false) -> bool:
	return _live(_machine) and has_visual_root() and _live(transfer_interaction) and transfer_interaction.get_parent() == self and transfer_interaction.is_enabled and transfer_interaction.has_execution_handler(_on_interaction_requested) and _machine.can_transfer(actor, self, within_transfer)


func begin_transfer(actor: Node3D, inventory: AutolysisInventoryController) -> int:
	if not can_transfer(actor) or not actor is AutolysisPlayer or actor.inventory_controller != inventory or not _machine.begin_transfer(actor, self):
		return 0
	_transfer_serial += 1
	_transfer_token = _transfer_serial
	_transfer_actor = actor
	_transfer_inventory = inventory
	return _transfer_token


func is_transfer_current(actor: Variant, inventory: Variant, token: int) -> bool:
	return token > 0 and token == _transfer_token and actor == _transfer_actor and inventory == _transfer_inventory


func attach_prepared_visual(actor: Node3D, inventory: AutolysisInventoryController, token: int, visual: Node3D, anchor: Node3D) -> bool:
	if not is_transfer_current(actor, inventory, token) or _stored_instance != null or not _live(anchor) or visual_root != anchor or not is_instance_valid(visual) or visual.is_queued_for_deletion() or visual.get_parent() != null:
		return false
	_prepared_visual = visual
	visual.transform = visual_transform
	anchor.add_child(visual)
	return _live(self) and _live(visual) and _live(anchor) and visual.get_parent() == anchor


func can_finish_transfer(actor: Node3D, inventory: AutolysisInventoryController, token: int, anchor: Node3D, instance: AutolysisItemInstance, placing: bool) -> bool:
	if not is_transfer_current(actor, inventory, token) or not can_transfer(actor, true) or anchor != visual_root or not accepts(instance):
		return false
	if placing:
		return _stored_instance == null and _live(_prepared_visual) and _prepared_visual.get_parent() == anchor
	return _stored_instance == instance


## 库存完成双方预检后同步提交；此方法只修改字段。
func commit_transfer(instance: AutolysisItemInstance, placing: bool) -> Node3D:
	if placing:
		_stored_instance = instance
		_visual = _prepared_visual
		_prepared_visual = null
		return null
	_stored_instance = null
	var previous: Node3D = _visual if is_instance_valid(_visual) else null
	_visual = null
	return previous


func end_transfer(actor: Variant, inventory: Variant, token: int) -> void:
	if not is_transfer_current(actor, inventory, token):
		return
	var candidate: Variant = _prepared_visual
	_prepared_visual = null
	dispose_visual(candidate)
	if not is_instance_valid(self):
		return
	_transfer_token = 0
	_transfer_actor = null
	_transfer_inventory = null
	if _live(_machine):
		_machine.end_transfer(self)


func commit_send() -> void:
	_stored_instance = null


func clear_sent_visual() -> void:
	var previous: Variant = _visual
	_visual = null
	dispose_visual(previous)


static func dispose_visual(visual: Variant) -> void:
	if not is_instance_valid(visual):
		return
	var parent: Node = visual.get_parent()
	if is_instance_valid(parent):
		parent.remove_child(visual)
	if is_instance_valid(visual) and not visual.is_queued_for_deletion():
		visual.queue_free()


func _can_interact(actor: Node3D) -> bool:
	return actor is AutolysisPlayer and _live(actor.inventory_controller) and actor.inventory_controller.can_transfer_pneumatic_tube_slot(actor, self)


func _on_interaction_requested(actor: Node3D) -> void:
	if actor is AutolysisPlayer and _live(actor.inventory_controller):
		actor.inventory_controller.try_transfer_pneumatic_tube_slot(actor, self)


static func _live(node: Variant) -> bool:
	return is_instance_valid(node) and node is Node and node.is_inside_tree() and not node.is_queued_for_deletion()
