extends RefCounted

const MIN_SCALE := 0.1
const MAX_SCALE := 100.0

const MODELS := {
	"Bush_Common": "Растения",
	"Bush_Common_Flowers": "Растения",
	"Clover_1": "Растения",
	"Clover_2": "Растения",
	"CommonTree_1": "Деревья",
	"CommonTree_2": "Деревья",
	"CommonTree_3": "Деревья",
	"CommonTree_4": "Деревья",
	"CommonTree_5": "Деревья",
	"DeadTree_1": "Деревья",
	"DeadTree_2": "Деревья",
	"DeadTree_3": "Деревья",
	"DeadTree_4": "Деревья",
	"DeadTree_5": "Деревья",
	"Fern_1": "Растения",
	"Flower_3_Group": "Цветы",
	"Flower_3_Single": "Цветы",
	"Flower_4_Group": "Цветы",
	"Flower_4_Single": "Цветы",
	"Grass_Common_Short": "Трава",
	"Grass_Common_Tall": "Трава",
	"Grass_Wispy_Short": "Трава",
	"Grass_Wispy_Tall": "Трава",
	"Mushroom_Common": "Грибы",
	"Mushroom_Laetiporus": "Грибы",
	"Pebble_Round_1": "Камни",
	"Pebble_Round_2": "Камни",
	"Pebble_Round_3": "Камни",
	"Pebble_Round_4": "Камни",
	"Pebble_Round_5": "Камни",
	"Pebble_Square_1": "Камни",
	"Pebble_Square_2": "Камни",
	"Pebble_Square_3": "Камни",
	"Pebble_Square_4": "Камни",
	"Pebble_Square_5": "Камни",
	"Pebble_Square_6": "Камни",
	"Petal_1": "Цветы",
	"Petal_2": "Цветы",
	"Petal_3": "Цветы",
	"Petal_4": "Цветы",
	"Petal_5": "Цветы",
	"Pine_1": "Деревья",
	"Pine_2": "Деревья",
	"Pine_3": "Деревья",
	"Pine_4": "Деревья",
	"Pine_5": "Деревья",
	"Plant_1": "Растения",
	"Plant_1_Big": "Растения",
	"Plant_7": "Растения",
	"Plant_7_Big": "Растения",
	"RockPath_Round_Small_1": "Каменные тропы",
	"RockPath_Round_Small_2": "Каменные тропы",
	"RockPath_Round_Small_3": "Каменные тропы",
	"RockPath_Round_Thin": "Каменные тропы",
	"RockPath_Round_Wide": "Каменные тропы",
	"RockPath_Square_Small_1": "Каменные тропы",
	"RockPath_Square_Small_2": "Каменные тропы",
	"RockPath_Square_Small_3": "Каменные тропы",
	"RockPath_Square_Thin": "Каменные тропы",
	"RockPath_Square_Wide": "Каменные тропы",
	"Rock_Medium_1": "Камни",
	"Rock_Medium_2": "Камни",
	"Rock_Medium_3": "Камни",
	"TwistedTree_1": "Деревья",
	"TwistedTree_2": "Деревья",
	"TwistedTree_3": "Деревья",
	"TwistedTree_4": "Деревья",
	"TwistedTree_5": "Деревья",
}

static func caption(id: String) -> String:
	if id == "Mushroom_Common":
		return "Mushroom 01"
	if id == "Mushroom_Laetiporus":
		return "Mushroom 02"
	if id.begins_with("Pebble_"):
		return "Pebble %02d" % (int(id.get_slice("_", 2)) + (0 if id.begins_with("Pebble_Round") else 5))
	return id.replace("_", " ")
