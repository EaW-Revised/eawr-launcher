extends SceneTree
## Starts the manager core without constructing a window or connecting to the service.


func _initialize() -> void:
	var service: ModsServiceClient = ModsServiceClient.new()
	var core: ManagerModel = ManagerModel.new(service)
	if core == null:
		quit(1)
		return
	print("EAWR_SELF_CHECK_OK")
	quit(0)
