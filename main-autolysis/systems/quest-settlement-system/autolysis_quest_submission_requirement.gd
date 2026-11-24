class_name AutolysisQuestSubmissionRequirement
extends Resource
## 保存委托的实际提交要求，每份原药占用一条记录。

@export var raw_material_ids: Array[String] = []
@export var phase_rgb: Vector3 = Vector3.ZERO
@export var wave_coordinates: Array[int] = []
@export_enum("针剂:0", "酊剂:1", "粉剂:2") var packing_type: int = -1


func get_configuration_error() -> String:
	if not AutolysisLiquidContents.are_valid_raw_material_ids(raw_material_ids):
		return "原药条目为空、超过容量或包含未知原药。"
	if not phase_rgb.is_finite():
		return "相位坐标必须为有限值。"
	if wave_coordinates.size() != 5:
		return "波形要求须包含四项参数和一项倍率。"
	for index: int in 4:
		if wave_coordinates[index] != 0 and wave_coordinates[index] != 1:
			return "前四项波形参数必须为零或一。"
	# 复用液体内容的倍率许可，确保要求可用同一种数据表示。
	var liquid: AutolysisLiquidContents = AutolysisLiquidContents.new()
	if not liquid.set_wave(false, false, false, false, wave_coordinates[4]):
		return "波形倍率超出液体内容允许的范围。"
	if not AutolysisPackingContents.is_valid_packing_type(packing_type):
		return "封装类型无效。"
	return ""


func matches_contents(contents: AutolysisPackingContents) -> bool:
	if contents == null or not contents.is_valid_contents():
		return false
	return contents.get_packing_type() == packing_type \
		and contents.get_phase_rgb() == phase_rgb \
		and contents.get_wave_coordinates() == wave_coordinates \
		and _count_materials(contents.get_raw_material_ids()) == _count_materials(raw_material_ids)


static func _count_materials(ids: Array[String]) -> Dictionary[String, int]:
	var counts: Dictionary[String, int] = {}
	for id: String in ids:
		counts[id] = int(counts.get(id, 0)) + 1
	return counts
