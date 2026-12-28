extends Node2D
class_name RoadMeshGenerator

const EPSILON := 0.0001
const CORNER_STEPS := 12
const MITER_LIMIT := 2.0
const JUNCTION_COLOR := Color("#383838")
const TEXTURES := {
	RoadPart.PartType.GENERAL_LANE: preload("res://roads/textures/general_lane.svg"),
	RoadPart.PartType.BUS_LANE: preload("res://roads/textures/bus_lane.svg"),
	RoadPart.PartType.FREIGHT_LANE: preload("res://roads/textures/freight_lane.svg"),
	RoadPart.PartType.FAST_LANE: preload("res://roads/textures/fast_lane.svg"),
	RoadPart.PartType.TRAIN_TRACK: preload("res://roads/textures/train_track.svg"),
	RoadPart.PartType.TRAM_TRACK: preload("res://roads/textures/tram_track.svg"),
	RoadPart.PartType.METRO_TRACK: preload("res://roads/textures/metro_track.svg"),
	RoadPart.PartType.SIDEWALK: preload("res://roads/textures/sidewalk.svg"),
	RoadPart.PartType.BIKE_LANE: preload("res://roads/textures/bike_lane.svg"),
	RoadPart.PartType.PARKING: preload("res://roads/textures/parking.svg"),
	RoadPart.PartType.MEDIAN: preload("res://roads/textures/median.svg"),
	RoadPart.PartType.SHOULDER: preload("res://roads/textures/shoulder.svg"),
	RoadPart.PartType.GRASS: preload("res://roads/textures/grass.svg"),
	RoadPart.PartType.TREES: preload("res://roads/textures/trees.svg")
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
@onready var pixels_per_meter: float = graph.pixels_per_meter if graph else 16.0
#Este de arriba cambie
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
	graph.road_deleted.connect(free_canvas_item)
	graph.node_deleted.connect(free_canvas_item)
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
		flush_changes.call_deferred()

func create_road_geometry(seg: RoadSegment) -> Dictionary:
	var geometry: Dictionary = {}
	var points = seg.points
	var n: int = points.size()
	if n < 2:
		return geometry
	var width: float = seg.profile.width * pixels_per_meter
	var accumulated_offset: float = width / 2.0
	var last: int = n - 1
	for part in range(seg.profile.profile.size()):
		var part_width: float = seg.profile.profile[part].width_meters * pixels_per_meter
		var left_offset: float = accumulated_offset - part_width
		var vertices := PackedVector2Array()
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
				var sum: Vector2 = incoming + outgoing
				direction = incoming if sum.length_squared() <= EPSILON else sum.normalized()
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

func create_uvs(distances: PackedFloat32Array) -> PackedVector2Array:
	var n: int = distances.size()
	var uvs := PackedVector2Array()
	uvs.resize(2 * n)
	var v:float = 0.0
	for i in range(n):
		v = distances[i]/tile_length
		uvs[i] = Vector2(0,v)
		uvs[n+i] = Vector2(1,v)
	return uvs

#RenderingServer.canvas_item_create() crea un rid, RenderingServer.free_rid(seg.render_rid) lo libera y seg.render_rid = RID() lo invalida.
#RenderingServer.canvas_item_clear(seg.render_rid) permite elimianr las instrucciones de dibujo para reutilizar un RID
func prepare_canvas_item(element) -> void:
	if element.render_rid.is_valid():
		RenderingServer.canvas_item_clear(element.render_rid)
	else:
		element.render_rid = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(element.render_rid, get_canvas_item())
		RenderingServer.canvas_item_set_default_texture_repeat(
			element.render_rid,
			RenderingServer.CANVAS_ITEM_TEXTURE_REPEAT_ENABLED
		)

func render_road(seg: RoadSegment) -> void:
	if seg.points.size() < 2:
		free_canvas_item(seg)
		return
	prepare_canvas_item(seg)
	var height: int = maxi(seg.start.height, seg.end.height)
	RenderingServer.canvas_item_set_z_index(seg.render_rid, height * 10)
	var geometry: Dictionary = create_road_geometry(seg)
	var indices := create_indices(seg.points.size())
	var uvs := create_uvs(seg.distances)
	for part in range(seg.profile.profile.size()):
		var texture: Texture2D = TEXTURES[seg.profile.profile[part].type]
		var texture_rid: RID = texture.get_rid()
		RenderingServer.canvas_item_add_triangle_array(
			seg.render_rid,
			indices,
			geometry[part],
			PackedColorArray([Color.WHITE]),
			uvs,
			PackedInt32Array(),
			PackedFloat32Array(),
			texture_rid
		)

func flush_changes() -> void:
	rebuild_scheduled = false
	for node_id in dirty_nodes:
		var node: RoadNode = graph.nodes.get(node_id)
		if node != null:
			render_junction(node)
	dirty_nodes.clear()
	for r in dirty_roads:
		var road: RoadSegment = graph.roads.get(r)
		if road != null:
			render_road(road)
	dirty_roads.clear()

func free_canvas_item(element) -> void:
	if element.render_rid.is_valid():
		RenderingServer.free_rid(element.render_rid)
		element.render_rid = RID()

func _exit_tree() -> void:
	for seg: RoadSegment in graph.roads.values():
		free_canvas_item(seg)
	for node: RoadNode in graph.nodes.values():
		free_canvas_item(node)

#func calculate_junction_geometry(node: RoadNode) -> PackedVector2Array:
	#var max_width: float = 0.0
	#for road: RoadSegment in node.roads:
		#max_width = maxf(max_width, road.profile.width)
	#var automatic_offset: float = max_width * 0.5 + 2.0 if node.roads.size() > 1 else 0.0
#
	#var config: RoadSegmentEnd
	#var direccion: Vector2
	#for seg: RoadSegment in node.roads:
		#if node == seg.start:
			#config = seg.start_config
			#direccion = (seg.points[1] - node.pos).normalized()
		#else:
			#config = seg.end_config
			#direccion = (seg.points[-2] - node.pos).normalized()
		#var normal:Vector2 = Vector2(-direccion.y, direccion.x)
		#var effective_offset: float = automatic_offset if config.auto_offset else config.offset
		#var cut_center: Vector2 = node.pos + direccion * effective_offset * pixels_per_meter
		#cut_center += config.shift * pixels_per_meter * normal
		#var half_width: float = (seg.profile.width * pixels_per_meter * config.stretch)/2
		#var angle := deg_to_rad(clampf(config.rotation, -85.0, 85.0))
		#var cut_half_width: float = half_width / cos(angle)
		#var cut_normal: Vector2 = normal.rotated(angle)
		#var left_point: Vector2 = cut_center - cut_normal*cut_half_width
		#var right_point: Vector2 = cut_center + cut_normal*cut_half_width
		#config.left_point = left_point
		#config.right_point = right_point
		#config.outward_direction = direccion
		#config.cut_center = cut_center
		#config.right_corner.clear()
		#config.left_control = left_point
		#config.right_control = right_point
	#if node.roads.size() < 2:
		#return PackedVector2Array()
	#node.roads.sort_custom(func(a: RoadSegment, b: RoadSegment):
		#var config_a := a.start_config if a.start == node else a.end_config
		#var config_b := b.start_config if b.start == node else b.end_config
#
		#return config_a.outward_direction.angle() < config_b.outward_direction.angle()
		#)
	#var n: int = node.roads.size()
	#var polygon := PackedVector2Array()
	#for i in range(n):
		#var current := node.roads[i]
		#var next := node.roads[(i+1)%n]
		#var current_config: RoadSegmentEnd = current.start_config if current.start == node else current.end_config
		#var next_config: RoadSegmentEnd = next.start_config if next.start == node else next.end_config
		#var point_a: Vector2 = current_config.right_point
		#var point_b: Vector2 = next_config.left_point
		#var distance: float = point_a.distance_to(point_b)
		#if distance <= EPSILON:
			#current_config.right_corner.append(point_a)
			#polygon.append(point_a)
			#continue
#
		#var length_a: float = distance * clampf(current_config.right_handle_strength, 0.0, 1.0)
		#var length_b: float = distance * clampf(next_config.left_handle_strength, 0.0, 1.0)
		#var control_a: Vector2 = point_a - current_config.outward_direction * length_a
		#var control_b: Vector2 = point_b - next_config.outward_direction * length_b
		#current_config.right_control = control_a
		#next_config.left_control = control_b
#
		#for step in range(CORNER_STEPS + 1):
			#var t := float(step) / CORNER_STEPS
			#current_config.right_corner.append(point_a.bezier_interpolate(control_a, control_b, point_b, t))
		#polygon.append_array(current_config.right_corner)
	#return polygon

func calculate_junction_geometry(node: RoadNode) -> PackedVector2Array:
	if node.roads.size() < 2:
		return PackedVector2Array()
	var polygon := PackedVector2Array()
	for seg in node.roads:
		if seg.points.size() < 2 or seg.distances.size() < 2:
			continue
		var is_start: bool = node == seg.start
		var dir: Vector2
		var seg_config: RoadSegmentEnd
		if is_start:
			seg_config = seg.start_config
			dir = (seg.points[1] - seg.points[0]).normalized()
		else:
			seg_config = seg.end_config
			dir = (seg.points[-2] - seg.points[-1]).normalized()
		seg_config.outward_direction = dir

		# Ancho mínimo basado solo en las calles que cruzan a esta (no la opuesta)
		var min_offset: float = 0.0
		for other in node.roads:
			if other == seg or other.points.size() < 2 or other.profile == null:
				continue
			var o_start: bool = node == other.start
			var o_config: RoadSegmentEnd = other.start_config if o_start else other.end_config
			var o_dir: Vector2 = (other.points[1] - other.points[0]).normalized() if o_start else (other.points[-2] - other.points[-1]).normalized()
			var o_hw: float = other.profile.width * o_config.stretch * pixels_per_meter * 0.5
			var cross_factor: float = absf(dir.cross(o_dir))
			min_offset = maxf(min_offset, o_hw * cross_factor)
		min_offset += pixels_per_meter * 1.0

		var half_width: float = seg.profile.width * seg_config.stretch * pixels_per_meter / 2.0
		var side: float = 1.0 if is_start else -1.0
		var total_len: float = seg.distances[-1]
		var last_idx: int = seg.points.size() - 1

		var eff_right: float = maxf(seg_config.right_offset, min_offset)
		var r_o: float = clampf(eff_right if is_start else total_len - eff_right, 0.0, total_len)
		var a: int = clampi(seg.distances.bsearch(r_o), 1, last_idx)
		var b: Vector2 = (seg.points[a] - seg.points[a - 1]).normalized()
		seg_config.right_point = seg.points[a - 1] + b * (r_o - seg.distances[a - 1]) + Vector2(-b.y, b.x) * half_width * side

		var eff_left: float = maxf(seg_config.left_offset, min_offset)
		var l_o: float = clampf(eff_left if is_start else total_len - eff_left, 0.0, total_len)
		var c: int = clampi(seg.distances.bsearch(l_o), 1, last_idx)
		var d: Vector2 = (seg.points[c] - seg.points[c - 1]).normalized()
		seg_config.left_point = seg.points[c - 1] + d * (l_o - seg.distances[c - 1]) - Vector2(-d.y, d.x) * half_width * side
		seg_config.right_direction = b * side
		seg_config.left_direction = d * side

	node.roads.sort_custom(func(a: RoadSegment, b: RoadSegment):
		var config_a: RoadSegmentEnd = a.start_config if node == a.start else a.end_config
		var config_b: RoadSegmentEnd = b.start_config if node == b.start else b.end_config
		return config_a.outward_direction.angle() < config_b.outward_direction.angle()
	)

	var n: int = node.roads.size()
	for i in range(n):
		var a: RoadSegment = node.roads[i]
		var b: RoadSegment = node.roads[(i + 1) % n]
		var config_a := a.start_config if node == a.start else a.end_config
		var config_b := b.start_config if node == b.start else b.end_config

		var angle: float = absf(rad_to_deg(
			(-config_a.right_direction).angle_to(config_b.left_direction)
		))
		if angle >= 45.0:
			var point_a: Vector2 = config_a.right_point
			var point_b: Vector2 = config_b.left_point
			var max_ctrl_dist: float = point_a.distance_to(point_b) * 2.0
			var control: Variant = Geometry2D.line_intersects_line(
				point_a, config_a.right_direction,
				point_b, config_b.left_direction
			)
			var use_bezier: bool = (
				control != null
				and (control as Vector2).distance_to(point_a) <= max_ctrl_dist
				and (control as Vector2).distance_to(point_b) <= max_ctrl_dist
			)
			for x in range(CORNER_STEPS + 1):
				var t: float = float(x) / CORNER_STEPS
				if use_bezier:
					polygon.append(_quadratic_bezier(point_a, control as Vector2, point_b, t))
				else:
					polygon.append(point_a.lerp(point_b, t))
		else:
			var point_a: Vector2 = config_a.right_point
			var point_b: Vector2 = config_b.left_point
			var displacement: Vector2 = point_b - point_a
			var projection_a: float = absf(displacement.dot(-config_a.right_direction))
			var projection_b: float = absf(-displacement.dot(-config_b.left_direction))
			var control_a: Vector2 = point_a - config_a.right_direction * projection_a * config_a.right_handle_strength
			var control_b: Vector2 = point_b - config_b.left_direction * projection_b * config_b.left_handle_strength
			for x in range(CORNER_STEPS + 1):
				var t: float = float(x) / CORNER_STEPS
				polygon.append(point_a.bezier_interpolate(control_a, control_b, point_b, t))
	return polygon
func _quadratic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var q0: Vector2 = p0.lerp(p1, t)
	var q1: Vector2 = p1.lerp(p2, t)
	return q0.lerp(q1, t)
	
func render_junction(node: RoadNode) -> void:
	var polygon := calculate_junction_geometry(node)

	if polygon.size() < 3 or Geometry2D.triangulate_polygon(polygon).is_empty():
		free_canvas_item(node)
		return

	prepare_canvas_item(node)
	var height: int = int(node.height)
	RenderingServer.canvas_item_set_z_index(node.render_rid, height * 10 + 1)
	RenderingServer.canvas_item_add_polygon(
		node.render_rid,
		polygon,
		PackedColorArray([JUNCTION_COLOR])
	)
