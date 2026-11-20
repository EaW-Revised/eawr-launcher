class_name PrivateAccessBox
extends VBoxContainer
## Where an invited tester enters the private channel's repository and access token. The token field hides what is
## typed and is emptied the moment it is saved; the saved token is never shown again, only its presence.

signal saved
signal remove_requested

var settings: UpdateSettings

var _repo: LineEdit = LineEdit.new()
var _token: LineEdit = LineEdit.new()
var _status: Label = Label.new()


func _init(update_settings: UpdateSettings) -> void:
	settings = update_settings


func _ready() -> void:
	visible = false
	var hint: Label = Label.new()
	hint.text = "Private test kits are for invited testers. Enter the repository (owner/name) and the access token you were given. " \
		+ "They are stored only in this launcher's settings on this computer."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)
	var row: HBoxContainer = HBoxContainer.new()
	add_child(row)
	_repo.placeholder_text = "owner/name"
	_repo.custom_minimum_size = Vector2(220, 0)
	_repo.tooltip_text = "Private repository"
	row.add_child(_repo)
	_token.secret = true
	_token.custom_minimum_size = Vector2(280, 0)
	_token.tooltip_text = "Access token"
	row.add_child(_token)
	var save: Button = Button.new()
	save.text = "Save access"
	save.pressed.connect(_on_save)
	row.add_child(save)
	var remove: Button = Button.new()
	remove.text = "Remove access"
	remove.pressed.connect(func() -> void: remove_requested.emit())
	row.add_child(remove)
	add_child(_status)
	refresh()


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


## Shows the saved repository and whether a token is saved (never the token itself).
func refresh() -> void:
	_repo.text = settings.private_repo()
	_token.text = ""
	_token.placeholder_text = "A token is saved" if not settings.private_token().is_empty() else "Access token"
	_status.text = "Private channel available." if settings.private_ready() else "Not set up."


func _on_save() -> void:
	var done: bool = settings.set_private_access(_repo.text, _token.text)
	_token.text = ""
	if done:
		refresh()
		saved.emit()
	else:
		_status.text = "The repository (owner/name) or the token is not valid. Nothing was saved."
