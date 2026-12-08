extends Node
## Autoload "Catalog": the cars, engines and paint colours, exported from the web version's data.js
## by tools/export_catalog.mjs into data/catalog.json, so both versions share one source.

var cars: Array = []
var paint_colors: Array = []


func _ready() -> void:
	var f := FileAccess.open("res://data/catalog.json", FileAccess.READ)
	if f == null:
		push_error("data/catalog.json is missing: run `node godot/tools/export_catalog.mjs` from the repository root")
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("data/catalog.json could not be parsed")
		return
	cars = data.cars
	paint_colors = data.paintColors


func find(id: String) -> Dictionary:
	for c in cars:
		if c.id == id:
			return c
	return cars[0] if cars.size() > 0 else {}
