class_name ItemCatalog
extends RefCounted
## Definitions of all escape items and their candidate spawn points.

const ITEMS: Dictionary = {
	"bolt_cutters": {
		"name": "مقص حديد",
		"description": "لقطع القضبان والسلاسل المثبتة بالقارب.",
		"color": Color(0.75, 0.2, 0.2),
		"weight": 2,
		"candidates": [Vector3(36, 0.6, -6), Vector3(16, 0.6, 16), Vector3(-10, 0.6, -15)],
	},
	"fuel_canister": {
		"name": "جالون وقود",
		"description": "وقود كافٍ لمحرك القارب.",
		"color": Color(0.85, 0.55, 0.1),
		"weight": 3,
		"candidates": [Vector3(54, 0.6, 6), Vector3(18, 0.6, 17), Vector3(6, 0.6, -19)],
	},
	"oars_lifejackets": {
		"name": "مجاديف وسترات نجاة",
		"description": "مجاديف احتياطية وسترات نجاة للفريق.",
		"color": Color(0.2, 0.65, 0.8),
		"weight": 2,
		"candidates": [Vector3(34, 0.6, -14), Vector3(44, 0.6, -9), Vector3(50, 0.6, -8)],
	},
	"boat_key": {
		"name": "مفتاح القارب",
		"description": "مفتاح المحرك من مكتب قائد الميناء.",
		"color": Color(0.9, 0.85, 0.3),
		"weight": 1,
		"candidates": [Vector3(40, 0.6, 8), Vector3(-24, 0.6, 14), Vector3(42, 0.6, -4)],
	},
}

const REQUIRED_ITEMS: Array[String] = ["bolt_cutters", "fuel_canister", "oars_lifejackets", "boat_key"]


static func display_name(id: String) -> String:
	return String(ITEMS.get(id, {}).get("name", id))


static func color(id: String) -> Color:
	return ITEMS.get(id, {}).get("color", Color.WHITE)


static func weight(id: String) -> int:
	return int(ITEMS.get(id, {}).get("weight", 1))
