extends Resource
class_name RoadSegmentEnd

var auto_offset: bool = true

var offset: float = 0.0
var shift: float = 0.0
var rotation: float = 0.0
var stretch: float = 1.0
var slope: float = 0.0

var crosswalk: bool = true
var allow_uturn: bool = false

@export_range(0.0, 1.0, 0.01) var left_handle_strength: float = 0.4
@export_range(0.0, 1.0, 0.01) var right_handle_strength: float = 0.4

var left_point: Vector2
var right_point: Vector2
var cut_center: Vector2
var outward_direction: Vector2
var left_control: Vector2
var right_control: Vector2
# Desde right_point hasta el left_point del siguiente extremo en sentido horario.
var right_corner := PackedVector2Array()
