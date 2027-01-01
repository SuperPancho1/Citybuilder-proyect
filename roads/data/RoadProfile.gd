extends Resource
class_name RoadProfile

@export var profile_name: String
@export var profile: Array[RoadPart] = []
@export var cost: float = 0.0
var width: float:
	get:
		var total: float = 0.0
		for p in profile:
			total += p.width_meters
		return total

var positions: PackedFloat32Array:
	get:
		var centers := PackedFloat32Array()
		var edge := width * 0.5

		for part in profile:
			centers.append(edge - part.width_meters * 0.5)
			edge -= part.width_meters

		return centers
