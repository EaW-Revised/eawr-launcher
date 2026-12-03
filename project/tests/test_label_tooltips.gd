extends ManagerTestCase
## A Label ignores the mouse by default, so its tooltip never shows: the real window showed no tooltip for the full
## path of the zip result line. Every label that carries a tooltip must take the mouse.


func test_labels_with_a_tooltip_receive_the_mouse() -> void:
	var middle: MiddleLabel = MiddleLabel.new()
	check(middle.mouse_filter != Control.MOUSE_FILTER_IGNORE, "middle-trimmed label shows its full text as a tooltip")
	middle.free()
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	var screen: ManagerScreen = _screen(model)
	check((screen.get_node("%Game") as Label).mouse_filter != Control.MOUSE_FILTER_IGNORE, "game line")
	check((screen.get_node("%ProfileName") as Label).mouse_filter != Control.MOUSE_FILTER_IGNORE, "profile name heading")
	var zip: ZipImportController = screen.get_node("ZipImport") as ZipImportController
	check(zip.result_label.mouse_filter != Control.MOUSE_FILTER_IGNORE, "zip result line (full path tooltip)")
	screen.free()
