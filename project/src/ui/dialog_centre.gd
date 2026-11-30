class_name DialogCentre
extends RefCounted
## Keeps a dialog centred on the window. A dialog that grows after popup_centered (its buttons or wrapped text need
## more room than the size it was opened with) grows to the right and down, which put About and the zip clash
## dialog right of centre (v7 re-shoot 2026-11-30). This re-centres it whenever its size changes while shown.


static func keep_centred(dialog: Window) -> void:
	if not dialog.has_meta(&"keep_centred"):
		dialog.set_meta(&"keep_centred", true)
		dialog.size_changed.connect(func() -> void:
			if dialog.visible:
				dialog.move_to_center())
	dialog.move_to_center()
	dialog.move_to_center.call_deferred()
