extends Node
## Drives the real updater client against tools/fake_release_server.py (a local fake of the release feed).
## Started by tools/run_tests.py, never by the unit-test runner. Prints one line:
##   INTEGRATION-RESULT {json}
## User arguments: --server=<http://127.0.0.1:port> --flow=<full|twice|disabled> --channel=<stable|preview>

var _result: Dictionary = {}


func _ready() -> void:
	var server: String = ""
	var flow: String = "full"
	var channel: String = "stable"
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--server="):
			server = argument.trim_prefix("--server=")
		elif argument.begins_with("--flow="):
			flow = argument.trim_prefix("--flow=")
		elif argument.begins_with("--channel="):
			channel = argument.trim_prefix("--channel=")
	await _run(server, flow, channel)
	print("INTEGRATION-RESULT " + JSON.stringify(_result))
	get_tree().quit(0)


func _run(server: String, flow: String, channel: String) -> void:
	var work: String = UpdateFixture.temp_dir("integration-" + flow)
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	settings.set_enabled(flow != "disabled")
	settings.set_channel(channel)
	var store: UpdateStore = UpdateStore.new(work.path_join("updates"))
	var download: UpdateDownload = UpdateDownload.new()
	download.allow_loopback = true
	download.timeout_seconds = 10.0
	add_child(download)
	var client: UpdateClient = UpdateClient.new(settings, store, download)
	client.listing_url = server + "/repos/EaW-Revised/EaW-Revised/releases?per_page=30"
	client.installed_version = "0.3.1"
	client.retry_delays = [0.05, 0.05, 0.05]
	add_child(client)
	_result["check"] = await client.check(true)
	if UpdateData.flag(UpdateData.dict(_result["check"]).get("update")):
		_result["fetch"] = await client.fetch_and_stage()
		if UpdateData.flag(UpdateData.dict(_result["fetch"]).get("ok")):
			_result["activate"] = client.activate()
	if flow == "twice":
		_result["check2"] = await client.check(true)
	_result["versions"] = Array(store.installed_versions())
	_result["current"] = store.resolve()
	_result["staging"] = Array(DirAccess.get_files_at(store.staging_dir()))
	_result["state"] = store.read_state()
