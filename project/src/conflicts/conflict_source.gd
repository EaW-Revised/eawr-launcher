class_name ConflictSource
extends RefCounted
## What the load order and the Conflicts tab need to know about a profile's files (game#10289). The mods service
## owns every answer (search order, which copy is read, what is never read); this class only holds it. A subclass
## fills it from the service; tests fill it directly.
##
## An entry is one file of one layer: {path, other (layer key of the other copy, "" for none), other_note (the other
## copy's archive, may be empty), reason (why it loses or is never read), archive (name of the wholly unused .meg it
## is in, else ""), identical (the two copies have no functional difference)}. With a file that a submod patches (PatchWords)
## also: patches and other_patches (the features that make this and the other copy), partial (two patches of one file: only
## what both set is lost). "wins" may then hold a path more than once, with another `other`.

signal changed()

const SECTIONS: Array[String] = ["wins", "loses", "dead", "only"]


## The layer keys that have a file view, weakest first (the order the list shows them).
func layers() -> Array[String]:
	return []


func layer_name(key: String) -> String:
	return key


## "loading", "failed" or "" for the entries of one section.
func state(_layer: String, _section: String) -> String:
	return ""


## The entries of `layer` in `section` (one of SECTIONS).
func entries(_layer: String, _section: String) -> Array[Dictionary]:
	return []
