extends Resource
class_name RoadSegmentEnd

var auto_offset: bool = true
var offset: float = 0.0
var left_offset: float = 256.0
var right_offset: float = 256.0
var stretch: float = 1.0
var lateral_offset: float = 0.0
var connected_lane_indices: Array[int] = []
var crosswalk: bool = true
var allow_uturn: bool = false

@export_range(0.0, 1.0, 0.01) var left_handle_strength: float = 0.4
@export_range(0.0, 1.0, 0.01) var right_handle_strength: float = 0.4

var left_point: Vector2
var right_point: Vector2
var cut_center: Vector2
var outward_direction: Vector2
var right_direction:Vector2
var left_direction:Vector2
var position: Vector2
var lane_index: int = -1
