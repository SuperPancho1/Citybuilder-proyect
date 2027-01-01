extends Resource
class_name RoadSegment

var start:RoadNode
var end:RoadNode
enum slope_types {ramp, flat}
var slope:slope_types = slope_types.flat
var id:int

var distances := PackedFloat32Array()
var length: float:
	get:
		return distances[-1] if not distances.is_empty() else 0.0

var points: Array[Vector2] = []:
	set(value):
		points = value
		rebuild_distances()

var profile: RoadProfile
var render_rid:RID
var start_config: RoadSegmentEnd = RoadSegmentEnd.new()
var end_config: RoadSegmentEnd = RoadSegmentEnd.new()


func rebuild_distances() -> void:
	distances.resize(points.size())
	if points.is_empty():
		return
	distances[0] = 0.0
	var accumulated: float = 0.0
	for i in range(1, points.size()):
		accumulated += points[i - 1].distance_to(points[i])
		distances[i] = accumulated
	if points.size() >= 2:
		start_config.outward_direction = (points[1] - points[0]).normalized()
		end_config.outward_direction = (points[-2] - points[-1]).normalized()
	else:
		start_config.outward_direction = Vector2.ZERO
		end_config.outward_direction = Vector2.ZERO
