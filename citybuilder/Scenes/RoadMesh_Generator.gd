extends Node2D
class_name RoadMesh_Generator

const EPSILON := 0.0001
const MITER_LIMIT := 2.0
const JUNCTION_COLOR := Color("#383838")
const TEXTURES := {
	RoadPart.PartType.GENERAL_LANE: preload("res://Resources/RoadTextures/general_lane.svg"),
	RoadPart.PartType.BUS_LANE: preload("res://Resources/RoadTextures/bus_lane.svg"),
	RoadPart.PartType.FREIGHT_LANE: preload("res://Resources/RoadTextures/freight_lane.svg"),
	RoadPart.PartType.FAST_LANE: preload("res://Resources/RoadTextures/fast_lane.svg"),
	RoadPart.PartType.TRAIN_TRACK: preload("res://Resources/RoadTextures/train_track.svg"),
	RoadPart.PartType.TRAM_TRACK: preload("res://Resources/RoadTextures/tram_track.svg"),
	RoadPart.PartType.METRO_TRACK: preload("res://Resources/RoadTextures/metro_track.svg"),
	RoadPart.PartType.SIDEWALK: preload("res://Resources/RoadTextures/sidewalk.svg"),
	RoadPart.PartType.BIKE_LANE: preload("res://Resources/RoadTextures/bike_lane.svg"),
	RoadPart.PartType.PARKING: preload("res://Resources/RoadTextures/parking.svg"),
	RoadPart.PartType.MEDIAN: preload("res://Resources/RoadTextures/median.svg"),
	RoadPart.PartType.SHOULDER: preload("res://Resources/RoadTextures/shoulder.svg"),
	RoadPart.PartType.GRASS: preload("res://Resources/RoadTextures/grass.svg"),
	RoadPart.PartType.TREES: preload("res://Resources/RoadTextures/trees.svg")
}

class MeshBatch:
	var texture: Texture2D
	var heights: Vector2i
	var junction: bool
	var vertices := PackedVector2Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	func _init(image: Texture2D, height_range: Vector2i, is_junction: bool) -> void:
		texture = image
		heights = height_range
		junction = is_junction

	func append_triangle(a: Vector4, b: Vector4, c: Vector4, origin: Vector2) -> void:
		var first := vertices.size()
		for vertex in [a, b, c]:
			vertices.append(Vector2(vertex.x, vertex.y) - origin)
			uvs.append(Vector2(vertex.z, vertex.w))
		indices.append_array(PackedInt32Array([first, first + 1, first + 2]))

	func merge(other: MeshBatch) -> void:
		var first := vertices.size()
		vertices.append_array(other.vertices)
		uvs.append_array(other.uvs)
		for index in other.indices:
			indices.append(first + index)

@onready var graph: GraphManager = get_parent() as GraphManager
@onready var pixels_per_meter: float = graph.pixels_per_meter
@export var texture_tile_meters: float = 6.0
var tile_length: float:
	get:
		return maxf(texture_tile_meters * pixels_per_meter, EPSILON)

var road_meshes: Dictionary = {}
var chunk_sources: Dictionary = {}
var source_chunks: Dictionary = {}
var dirty_roads: Dictionary = {}
var dirty_nodes: Dictionary = {}
var dirty_chunks: Dictionary = {}
var rebuild_scheduled := false

func _ready() -> void:
	z_index = -2
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	graph.road_geometry_changed.connect(mark_road_changed)
	#graph.visible_height_changed.connect(update_visible_height)
	for seg: RoadSegment in graph.roads.values():
		mark_road_changed(seg)

func mark_road_changed(seg: RoadSegment) -> void:
	dirty_roads[seg.id] = true
	for node: RoadNode in [seg.start, seg.end]:
		dirty_nodes[node.id] = true
		for road: RoadSegment in node.roads:
			dirty_roads[road.id] = true
	if not rebuild_scheduled:
		rebuild_scheduled = true

func create_road_geometry(seg: RoadSegment) -> Dictionary:
	var geometry: Dictionary = {}
	var width: float = seg.profile.width * pixels_per_meter
	var accumulated_offset: float = width / 2.0
	var points = seg.points
	var n: int = points.size()
	var last: int = n - 1
	for part in range(seg.profile.profile.size()):
		var part_width: float = seg.profile.profile[part].width_meters * pixels_per_meter
		var left_offset: float = accumulated_offset - part_width
		var vertices: Array[Vector2] = []
		vertices.resize(2 * n)
		for i in range(n):
			var direction: Vector2
			if i == 0:
				direction = (points[i + 1] - points[i]).normalized()
			elif i == last:
				direction = (points[i] - points[i - 1]).normalized()
			else:
				var incoming: Vector2 = (points[i] - points[i - 1]).normalized()
				var outgoing: Vector2 = (points[i + 1] - points[i]).normalized()
				direction = (incoming + outgoing).normalized()
			var normal := Vector2(-direction.y, direction.x)
			vertices[i] = points[i] + normal * accumulated_offset
			vertices[n + i] = points[i] + normal * left_offset
		geometry[part] = vertices
		accumulated_offset = left_offset
	return geometry

func create_indices(n: int) -> PackedInt32Array:#n es la propiedad points de los roadsegment
	var indices :PackedInt32Array = []
	for i in range(n - 1):
		var a:int = i
		var b:int = i+1
		var c:int = n+i
		var d:int = n+b
		indices.append_array(PackedInt32Array([
			a, b, c,
			b, d, c
		]))
	return indices

func create_distances(points: Array[Vector2]) -> PackedFloat32Array:
	var distances :PackedFloat32Array= [0.0]
	var last:float = 0.0
	for i in range(points.size()-1):
		var a:int = i
		var b:int = i+1
		last += points[a].distance_to(points[b])
		distances.append(last)
	return distances
