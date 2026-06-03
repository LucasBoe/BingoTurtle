extends Node
class_name WorldHUD

@onready var loading_layer: CanvasLayer = $loading_layer
@onready var loading_status_label: Label = $loading_layer/loading_panel/loading_content/loading_status_label
@onready var loading_progress_label: Label = $loading_layer/loading_panel/loading_content/loading_progress_label
@onready var loading_progress_bar: ProgressBar = $loading_layer/loading_panel/loading_content/loading_progress_bar
@onready var debug_label: Label = $debug_layer/debug_panel/debug_label


func set_loading_visible(is_visible: bool) -> void:
	if is_instance_valid(loading_layer):
		loading_layer.visible = is_visible


func set_loading_progress(progress: float, status: String) -> void:
	if is_instance_valid(loading_progress_bar):
		loading_progress_bar.value = clampf(progress, 0.0, 1.0) * 100.0
	if is_instance_valid(loading_status_label):
		loading_status_label.text = status
	if is_instance_valid(loading_progress_label):
		loading_progress_label.text = "%s%%" % roundi(clampf(progress, 0.0, 1.0) * 100.0)


func set_runtime_debug_text(text: String) -> void:
	if is_instance_valid(debug_label):
		debug_label.text = text
