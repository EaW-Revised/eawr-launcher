class_name DialogButtons
extends RefCounted
## Mock-up v7 puts a dialog's buttons together on the right with a small gap (".b{gap:8px;justify-content:flex-end}"),
## not spread over the dialog width: the AcceptDialog's side spacers stop expanding and the row is right-aligned.

const GAP: int = 8


static func group_right(dialog: AcceptDialog) -> void:
	var row: HBoxContainer = dialog.get_ok_button().get_parent() as HBoxContainer
	if row == null:
		return
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", GAP)
	for child: Node in row.get_children():
		if not (child is Button):
			(child as Control).size_flags_horizontal = Control.SIZE_FILL
