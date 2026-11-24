extends Node

const FIRST_QUEST: AutolysisQuestPrintDefinition = preload("res://main-autolysis/systems/quest-print-system/quests/quest_test_0.tres")

var quest_settlement: AutolysisQuestSettlement:
	get:
		return _quest_settlement

var _quest_settlement: AutolysisQuestSettlement = AutolysisQuestSettlement.new([FIRST_QUEST])
var _telephone_test_consumed: bool = false


func consume_telephone_test_once() -> bool:
	if _telephone_test_consumed:
		return false
	_telephone_test_consumed = true
	return true


func is_telephone_test_consumed() -> bool:
	return _telephone_test_consumed
