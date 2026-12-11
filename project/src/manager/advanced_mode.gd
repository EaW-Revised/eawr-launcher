class_name AdvancedMode
extends RefCounted
## The launcher-wide "Advanced mode" tick (game#10294), kept per user like the other view settings. Off: the load
## order lists only the mods and the right side offers Details and Launch. On: the base game rows and every tab.

const SETTING: String = "advanced_mode"
const SIMPLE_TABS: PackedStringArray = ["Details", "Launch"]


static func on(model: ManagerModel) -> bool:
	return model.names.setting(SETTING) == true


static func bind(box: CheckBox, model: ManagerModel, redraw: Callable) -> void:
	box.set_pressed_no_signal(on(model))
	box.toggled.connect(func(pressed: bool) -> void:
		if not model.names.set_setting(SETTING, pressed):
			model.show_error("Could not save the Advanced mode choice.")
		redraw.call())


## Simple mode has Details and Launch only; a check that holds up Play reports in a dialog (PlayCheckDialog). Call
## after the Records view has synced: in Advanced mode that view (and its pop-out) decides about its own tab.
static func apply(tabs: TabContainer, model: ManagerModel) -> void:
	# The first-run card has no mods list or tabs to change yet.
	(tabs.owner.get_node("%AdvancedMode") as CheckBox).visible = not model.first_run
	var all: bool = on(model)
	for index: int in tabs.get_tab_count():
		var title: String = tabs.get_tab_control(index).name
		if all and title == "Records":
			continue
		tabs.set_tab_hidden(index, not (all or SIMPLE_TABS.has(title)))
	if tabs.is_tab_hidden(tabs.current_tab):
		tabs.current_tab = 0
	ConflictsController.of(tabs, model).render()
