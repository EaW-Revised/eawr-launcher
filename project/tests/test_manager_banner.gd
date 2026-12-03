extends TestCase
## The banner line that says a game is running names the profile, not its file-name id.


func test_running_game_line_uses_the_profile_name() -> void:
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	model.profiles = [{"id": "profile-90b8c2ea9aa2a3c74a4df0d28d64f4e0", "name": "My first profile", "status": "ok"}]
	check_equal(ManagerBanner.profile_label(model, "profile-90b8c2ea9aa2a3c74a4df0d28d64f4e0"), "My first profile", "name shown")
	check_equal(ManagerBanner.profile_label(model, "profile-unknown"), "a deleted profile", "an unknown id never shows (#98)")
	model.profiles = [{"id": "profile-1", "name": "", "status": "ok"}]
	check_equal(ManagerBanner.profile_label(model, "profile-1"), "an unnamed profile", "an empty name never shows the id (#98)")
	var banner: Label = Label.new()
	var copy: Button = Button.new()
	var stale: Button = Button.new()
	var parent: Control = Control.new()
	parent.add_child(banner)
	model.profiles = [{"id": "profile-1", "name": "My first profile", "status": "ok"}]
	model.game_profile = "profile-1"
	var unchecked: ConfirmationDialog = ConfirmationDialog.new()
	ManagerBanner.render(model, banner, unchecked, copy, stale)
	check_equal(banner.text, "Game starting or running: My first profile", "banner text")
	parent.free()
	unchecked.free()
	copy.free()
	stale.free()
