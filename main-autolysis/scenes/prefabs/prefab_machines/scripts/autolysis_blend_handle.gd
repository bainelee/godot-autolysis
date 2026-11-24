class_name AutolysisBlendHandle
extends AutolysisDeviceHandle
## 原药混合器保留受限行程及加工许可，共用设备拉杆处理拖动和回弹。


func _get_device_configuration_error() -> String:
	if not device_root is AutolysisBlendMachine:
		return "拉杆必须绑定配药器根物理体"
	return ""


func _device_allows_drag(_actor: Node3D, continuing: bool) -> bool:
	var machine: AutolysisBlendMachine = device_root as AutolysisBlendMachine
	return not machine.is_interaction_locked() and (not continuing or _restricted_drag or machine.can_start_processing())


func _get_start_denial_reason(_actor: Node3D) -> StringName:
	return (device_root as AutolysisBlendMachine).get_start_denial_reason()
