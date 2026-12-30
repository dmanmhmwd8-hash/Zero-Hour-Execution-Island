class_name Interactable
extends Area3D
## Interactable: an area the player can use when looking at it.

@export var interact_id: String = ""
@export var prompt: String = "تفاعل"
@export var enabled: bool = true
@export var kind: String = "generic"
var callback: Callable
var condition: Callable
var prompt_provider: Callable


func setup(id: String, prompt_text: String, use_kind: String, cb: Callable, cond: Callable = Callable(), provider: Callable = Callable()) -> void:
	interact_id = id
	prompt = prompt_text
	kind = use_kind
	callback = cb
	condition = cond
	prompt_provider = provider


func get_prompt(player: Node) -> String:
	if not enabled:
		return ""
	if condition.is_valid() and not bool(condition.call(player)):
		return ""
	if prompt_provider.is_valid():
		return String(prompt_provider.call(player))
	return prompt


func interact(player: Node) -> void:
	if not enabled:
		return
	if condition.is_valid() and not bool(condition.call(player)):
		return
	AudioManager.play("interact")
	if callback.is_valid():
		callback.call(player)
