class_name ManagerFocus
extends RefCounted
## Keep keyboard navigation within the current window when tabs pop out.


static func apply(screen: Control, first_run_card: FirstRunCard) -> void:
	var files: FileConflictsView = screen.get_node("%Files") as FileConflictsView
	var conflicts: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	var load_check: LoadCheckView = screen.get_node("%LoadCheck") as LoadCheckView
	var records: RecordsView = screen.get_node("%Records") as RecordsView
	var controls: Array[Control] = []
	var names: Array[String] = names_for((screen.get_node("%AddPopup") as PopupPanel).visible)
	for control_name: String in names:
		if control_name == "Create":
			controls.append_array(first_run_card.focus_controls())
		if control_name == "Play" and records.is_visible_in_tree():
			controls.append_array(records.focus_controls())
		if control_name == "Play" and files.is_visible_in_tree():
			controls.append_array(files.focus_controls())
		if control_name == "Play" and conflicts.is_visible_in_tree():
			controls.append_array(conflicts.focus_controls())
		if control_name == "Play" and load_check.is_visible_in_tree():
			for button_name: String in ["RunLoadCheck", "CancelLoadCheck", "SkipLoadCheck", "LoadCheckDetails"]:
				var button: Button = load_check.get_node("%" + button_name) as Button
				if not button.disabled:
					controls.append(button)
		append_control(controls, screen.get_node("%" + control_name) as Control)
	connect_controls(controls, screen.get_window())


static func names_for(popup: bool) -> Array[String]:
	var names: Array[String] = [
		"ClearStaleState", "ProfilePicker", "ProfileMenu", "WorkshopMenu", "Refresh",
		"AdvancedMode", "WarningDetails", "NewProfile", "FirstName", "Create",
		"CancelName", "PicksName", "AddFromSteam", "AddFromZip", "GuideAddFolder", "CreateFromPicks", "GuideRetry",
		"GuideReview", "GuidePlay", "Profiles", "Layers", "RenameLayer",
		"ResetLayerName", "OpenWorkshop", "AddMenu",
		"AddLayerChoice", "AddLayer", "SeparatorLabel", "AddSeparator", "RemoveSeparator", "SaveOrder",
		"RevertOrder", "AcceptOrderWarnings", "Details", "LayerDetails", "UseMyFPS", "FPS",
		"NoFog", "SkipIntros", "RenderDriver", "GameFiles", "GameFilesShow", "LaunchArguments",
		"SaveLaunch", "CheckBeforePlay", "ThreadWarningOption", "SteamNames",
		"RefreshSteamNames", "Play"]
	if popup:
		names = ["AddLayerChoice", "AddLayer", "SeparatorLabel", "AddSeparator", "RemoveSeparator",
			"AddFolder", "ManualFolderChoice", "ForgetFolder"]
	return names


static func append_control(controls: Array[Control], control: Control) -> void:
	if control.is_visible_in_tree():
		if control is TabContainer:
			var tabs: TabContainer = control
			controls.append(tabs.get_tab_bar())
		elif control is SpinBox:
			var spin: SpinBox = control
			controls.append(spin.get_line_edit())
		else:
			controls.append(control)


static func connect_controls(controls: Array[Control], window: Window) -> void:
	controls.assign(controls.filter(func(c: Control) -> bool: return c.get_window() == window)) # popped-out tabs
	for index: int in controls.size():
		var before: NodePath = controls[index].get_path_to(controls[(index - 1 + controls.size()) % controls.size()])
		var after: NodePath = controls[index].get_path_to(controls[(index + 1) % controls.size()])
		controls[index].focus_previous = before
		controls[index].focus_next = after
		controls[index].focus_neighbor_top = before
		controls[index].focus_neighbor_left = before
		controls[index].focus_neighbor_bottom = after
		controls[index].focus_neighbor_right = after
	if not controls.is_empty() and controls[0].get_viewport().gui_get_focus_owner() == null:
		controls[0].grab_focus()
