class_name ServiceTransport
extends RefCounted
## Line transport between ModsServiceClient and a service. Subclasses replace every method.
##
## A transport moves complete lines without their trailing newline. It never parses them.


## Starts the connection. Returns false and sets last_error() when it cannot.
func open() -> bool:
	return false


## Sends one line. Returns false when the transport is closed or the write failed.
func send_line(_line: String) -> bool:
	return false


## Returns the complete lines received since the last call, oldest first.
func read_lines() -> PackedStringArray:
	return PackedStringArray()


func is_open() -> bool:
	return false


## Ends the connection and releases the process or file. Safe to call more than once.
func close() -> void:
	pass


func last_error() -> String:
	return ""


## A short hint from the other side for an error message (for example the service's last log line).
func diagnostics() -> String:
	return ""
