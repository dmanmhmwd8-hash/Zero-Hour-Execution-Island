class_name Inventory
extends RefCounted
## One main carry slot. Heavy items slow the player down slightly.

var held_item: String = ""


func is_empty() -> bool:
	return held_item == ""


func pickup(item_id: String) -> bool:
	if held_item != "":
		return false
	held_item = item_id
	return true


func drop() -> String:
	var item := held_item
	held_item = ""
	return item


func speed_multiplier() -> float:
	if held_item == "":
		return 1.0
	return Balance.item_slowdown(ItemCatalog.weight(held_item))
