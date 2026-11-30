extends Node

const FIRST_QUEST: AutolysisQuestPrintDefinition = preload("res://main-autolysis/systems/quest-print-system/quests/quest_test_0.tres")
const CAFFEINE_INJECTION_DOUBLE_QUEST: AutolysisQuestPrintDefinition = preload("res://main-autolysis/systems/quest-print-system/quests/quest_caffeine_injection_double.tres")
const OPIUM_TINCTURE_QUEST: AutolysisQuestPrintDefinition = preload("res://main-autolysis/systems/quest-print-system/quests/quest_opium_tincture.tres")
const MORPHEUS_INJECTION_QUEST: AutolysisQuestPrintDefinition = preload("res://main-autolysis/systems/quest-print-system/quests/quest_morpheus_injection.tres")

var quest_settlement: AutolysisQuestSettlement:
	get:
		return _quest_settlement

var _quest_settlement: AutolysisQuestSettlement = AutolysisQuestSettlement.new([
	FIRST_QUEST,
	CAFFEINE_INJECTION_DOUBLE_QUEST,
	OPIUM_TINCTURE_QUEST,
	MORPHEUS_INJECTION_QUEST,
])
var _telephone_test_consumed: bool = false


func consume_telephone_test_once() -> bool:
	if _telephone_test_consumed:
		return false
	_telephone_test_consumed = true
	return true


func is_telephone_test_consumed() -> bool:
	return _telephone_test_consumed
