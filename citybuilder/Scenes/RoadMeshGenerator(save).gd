extends Node2D
class_name RoadMeshGenerator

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
const TILE_METERS := {
	RoadPart.PartType.GENERAL_LANE: 6.0,
	RoadPart.PartType.FAST_LANE: 6.0,
	RoadPart.PartType.SIDEWALK: 2.0,
	RoadPart.PartType.BUS_LANE: 24.0,
	RoadPart.PartType.FREIGHT_LANE: 24.0,
	RoadPart.PartType.BIKE_LANE: 24.0,
	RoadPart.PartType.PARKING: 5.0,
	RoadPart.PartType.TREES: 8.0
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
@export var texture_tile_meters: float = 2.0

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
	graph.visible_height_changed.connect(update_visible_height)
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

func flush_changes() -> void:
	rebuild_scheduled = false
	for node_id in dirty_nodes:
		var node: RoadNode = graph.nodes.get(node_id)
		if node:
			for seg: RoadSegment in node.roads:
				dirty_roads[seg.id] = true
	for road_id in dirty_roads:
		var seg: RoadSegment = graph.roads.get(road_id)
		replace_source("road:%s" % road_id, generate_segment_mesh(seg) if seg else {})
	for node_id in dirty_nodes:
		var node: RoadNode = graph.nodes.get(node_id)
		replace_source("node:%s" % node_id, generate_junction_mesh(node) if node else {})
	dirty_roads.clear()
	dirty_nodes.clear()
	for coord in dirty_chunks:
		rebuild_chunk(coord)
	dirty_chunks.clear()

func get_profile(seg: RoadSegment) -> RoadProfile:
	return seg.profile if seg.profile else graph.profile_two

func clean_points(seg: RoadSegment) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point in seg.points:
		if points.is_empty() or points[-1].distance_squared_to(point) > EPSILON * EPSILON:
			points.append(point)
	return points

func cumulative_distances(points: PackedVector2Array) -> PackedFloat32Array:
	var distances := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		distances.append(distances[-1] + points[i - 1].distance_to(points[i]))
	return distances

func outward_direction(seg: RoadSegment, node: RoadNode) -> Vector2:
	var points := clean_points(seg)
	if points.size() < 2:
		return Vector2.ZERO
	if node == seg.start:
		return (points[1] - points[0]).normalized()
	return (points[-2] - points[-1]).normalized()

func junction_trim(seg: RoadSegment, node: RoadNode, length: float) -> float:
	if node.roads.size() <= 1:
		return 0.0
	var direction := outward_direction(seg, node)
	var profile := get_profile(seg)
	if profile == null or direction.is_zero_approx():
		return 0.0
	var half_width := profile.width * pixels_per_meter * 0.5
	var trim := 0.0
	for other: RoadSegment in node.roads:
		if other == seg:
			continue
		var other_profile := get_profile(other)
		var other_direction := outward_direction(other, node)
		if other_profile == null or other_direction.is_zero_approx():
			continue
		var other_half := other_profile.width * pixels_per_meter * 0.5
		var cosine := clampf(direction.dot(other_direction), -1.0, 1.0)
		var sine := absf(direction.cross(other_direction))
		if sine < EPSILON:
			if cosine < 0.0:
				trim = maxf(trim, absf(half_width - other_half))
			else:
				trim = maxf(trim, maxf(half_width, other_half))
			continue
		var corner_distance := (other_half + half_width * cosine) / sine
		trim = maxf(trim, minf(corner_distance, 3.0 * maxf(half_width, other_half)))
	# Keep both ends from consuming the entire road.
	return clampf(trim, 0.0, length * 0.45)

func point_at_distance(points: PackedVector2Array, distances: PackedFloat32Array, distance: float) -> Vector2:
	for i in range(1, points.size()):
		if distance <= distances[i]:
			return points[i - 1].lerp(points[i], inverse_lerp(distances[i - 1], distances[i], distance))
	return points[-1]

func trimmed_road(seg: RoadSegment) -> Dictionary:
	var points := clean_points(seg)
	if points.size() < 2:
		return {}
	var distances := cumulative_distances(points)
	var length := distances[-1]
	var start_distance := junction_trim(seg, seg.start, length)
	var end_distance := length - junction_trim(seg, seg.end, length)
	var result := PackedVector2Array([point_at_distance(points, distances, start_distance)])
	var result_distances := PackedFloat32Array([start_distance])
	for i in range(1, points.size() - 1):
		if distances[i] > start_distance + EPSILON and distances[i] < end_distance - EPSILON:
			result.append(points[i])
			result_distances.append(distances[i])
	result.append(point_at_distance(points, distances, end_distance))
	result_distances.append(end_distance)
	return {"points": result, "distances": result_distances}

func calculate_normals(points: PackedVector2Array) -> PackedVector2Array:
	var normals := PackedVector2Array()
	for i in range(points.size()):
		if i == 0:
			normals.append(-(points[1] - points[0]).normalized().orthogonal())
		elif i == points.size() - 1:
			normals.append(-(points[i] - points[i - 1]).normalized().orthogonal())
		else:
			var incoming := -(points[i] - points[i - 1]).normalized().orthogonal()
			var outgoing := -(points[i + 1] - points[i]).normalized().orthogonal()
			var miter := (incoming + outgoing).normalized()
			var denominator := miter.dot(outgoing)
			if denominator < EPSILON:
				normals.append(outgoing)
			else:
				normals.append(miter * minf(1.0 / denominator, MITER_LIMIT))
	return normals

func generate_segment_mesh(seg: RoadSegment) -> Dictionary:
	var geometry: Dictionary = {}
	var profile := get_profile(seg)
	var trimmed := trimmed_road(seg)
	if profile == null or trimmed.is_empty():
		return geometry
	var points: PackedVector2Array = trimmed["points"]
	var distances: PackedFloat32Array = trimmed["distances"]
	var normals := calculate_normals(points)
	var offset := -profile.width * pixels_per_meter * 0.5
	var heights := Vector2i(mini(seg.start.height, seg.end.height), maxi(seg.start.height, seg.end.height))
	for part: RoadPart in profile.profile:
		var width := part.width_meters * pixels_per_meter
		if width <= EPSILON:
			continue
		generate_part_geometry(geometry, points, normals, distances, heights, part, offset, offset + width)
		offset += width
	return geometry

func generate_part_geometry(
	geometry: Dictionary, points: PackedVector2Array, normals: PackedVector2Array,
	distances: PackedFloat32Array, heights: Vector2i, part: RoadPart,
	left_offset: float, right_offset: float
) -> void:
	var texture: Texture2D = part.texture if part.texture else TEXTURES.get(part.type)
	var tile_length := maxf(TILE_METERS.get(part.type, texture_tile_meters), EPSILON) * pixels_per_meter
	for i in range(points.size() - 1):
		var left_a := points[i] + normals[i] * left_offset
		var right_a := points[i] + normals[i] * right_offset
		var left_b := points[i + 1] + normals[i + 1] * left_offset
		var right_b := points[i + 1] + normals[i + 1] * right_offset
		var v_a := distances[i] / tile_length
		var v_b := distances[i + 1] / tile_length
		var u_left := 0.0
		var u_right := 1.0
		if part.direction == RoadPart.Direction.BACKWARD:
			u_left = 1.0
			u_right = 0.0
			v_a = -v_a
			v_b = -v_b
		var a := Vector4(left_a.x, left_a.y, u_left, v_a)
		var b := Vector4(right_a.x, right_a.y, u_right, v_a)
		var c := Vector4(left_b.x, left_b.y, u_left, v_b)
		var d := Vector4(right_b.x, right_b.y, u_right, v_b)
		distribute_triangle(geometry, texture, heights, false, a, b, c)
		distribute_triangle(geometry, texture, heights, false, b, d, c)

func generate_junction_mesh(node: RoadNode) -> Dictionary:
	var geometry: Dictionary = {}
	if node.roads.size() < 2:
		return geometry
	var corners := PackedVector2Array([node.pos])
	var mouths: Array[Dictionary] = []
	for seg: RoadSegment in node.roads:
		var profile := get_profile(seg)
		var trimmed := trimmed_road(seg)
		if profile == null or trimmed.is_empty():
			continue
		var points: PackedVector2Array = trimmed["points"]
		var index := 0 if node == seg.start else points.size() - 1
		var half_width := profile.width * pixels_per_meter * 0.5
		var at_start := node == seg.start
		var adjacent := 1 if at_start else index - 1
		var outward := (points[adjacent] - points[index]).normalized()
		var normal := Vector2(-outward.y, outward.x)
		var first: RoadPart = profile.profile.front() if not profile.profile.is_empty() else null
		var last: RoadPart = profile.profile.back() if not profile.profile.is_empty() else null
		var before := junction_side(points[index], -normal, half_width, first if at_start else last)
		var after := junction_side(points[index], normal, half_width, last if at_start else first)
		var distances: PackedFloat32Array = trimmed["distances"]
		corners.append(before["outer"])
		corners.append(after["outer"])
		mouths.append({
			"before": before, "after": after, "outward": outward,
			"angle": outward_direction(seg, node).angle(), "half_width": half_width,
			"at_start": at_start, "distance": distances[index],
		})
	if corners.size() < 3:
		return geometry
	var heights := Vector2i(node.height, node.height)
	if mouths.size() >= 2 and build_sidewalk_corners(geometry, mouths, heights):
		return geometry
	var polygon := Geometry2D.convex_hull(corners)
	if polygon.size() > 1 and polygon[0].is_equal_approx(polygon[-1]):
		polygon.remove_at(polygon.size() - 1)
	if polygon.size() < 3:
		return geometry
	draw_junction_pavement(geometry, polygon, Geometry2D.triangulate_polygon(polygon), heights)
	return geometry

func junction_side(center: Vector2, normal: Vector2, half_width: float, part: RoadPart) -> Dictionary:
	var outer := center + normal * half_width
	if part and part.type == RoadPart.PartType.SIDEWALK and part.width_meters * pixels_per_meter > EPSILON:
		return {"outer": outer, "inner": outer - normal * part.width_meters * pixels_per_meter, "part": part}
	return {"outer": outer, "inner": outer, "part": null}

func build_sidewalk_corners(geometry: Dictionary, mouths: Array[Dictionary], heights: Vector2i) -> bool:
	mouths.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["angle"] < b["angle"])
	var pavement := PackedVector2Array()
	var pieces: Array[Dictionary] = []
	for i in range(mouths.size()):
		var mouth := mouths[i]
		var neighbor := mouths[(i + 1) % mouths.size()]
		var a: Dictionary = mouth["after"]
		var b: Dictionary = neighbor["before"]
		var gap := fposmod(neighbor["angle"] - mouth["angle"], TAU)
		if a["part"] and b["part"] and gap > EPSILON and gap < PI - EPSILON:
			var limit := 3.0 * maxf(mouth["half_width"], neighbor["half_width"])
			var outer = sidewalk_crossing(a["outer"], mouth["outward"], b["outer"], neighbor["outward"], limit)
			var inner = sidewalk_crossing(a["inner"], mouth["outward"], b["inner"], neighbor["outward"], limit)
			if outer != null and inner != null:
				var first := sidewalk_corner_piece(mouth, a, inner, outer, false)
				var second := sidewalk_corner_piece(neighbor, b, inner, outer, true)
				if not first.is_empty() and not second.is_empty():
					pieces.append(first)
					pieces.append(second)
					append_junction_vertex(pavement, a["inner"])
					append_junction_vertex(pavement, inner)
					append_junction_vertex(pavement, b["inner"])
					continue
		append_junction_vertex(pavement, a["outer"])
		append_junction_vertex(pavement, b["outer"])
	if pieces.is_empty():
		return false
	if pavement[0].distance_squared_to(pavement[-1]) <= EPSILON * EPSILON:
		pavement.remove_at(pavement.size() - 1)
	var triangles := Geometry2D.triangulate_polygon(pavement)
	if triangles.is_empty():
		return false
	draw_junction_pavement(geometry, pavement, triangles, heights)
	for piece in pieces:
		var vertices: Array[Vector4] = piece["vertices"]
		var indices: PackedInt32Array = piece["triangles"]
		for i in range(0, indices.size(), 3):
			distribute_triangle(geometry, piece["texture"], heights, false,
				vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]])
	return true

func sidewalk_crossing(a: Vector2, outward_a: Vector2, b: Vector2, outward_b: Vector2, limit: float) -> Variant:
	var crossing = Geometry2D.line_intersects_line(a, outward_a, b, outward_b)
	if crossing == null:
		return null
	var from_a := a - Vector2(crossing)
	var from_b := b - Vector2(crossing)
	# Extend both borders toward the junction and cap the extension at acute angles.
	if from_a.dot(outward_a) < -EPSILON or from_b.dot(outward_b) < -EPSILON:
		return null
	if maxf(from_a.length_squared(), from_b.length_squared()) > limit * limit:
		return null
	return crossing

func sidewalk_corner_piece(mouth: Dictionary, side: Dictionary, inner: Vector2, outer: Vector2, before: bool) -> Dictionary:
	var part: RoadPart = side["part"]
	var at_start: bool = mouth["at_start"]
	var outward: Vector2 = mouth["outward"]
	var outer_u := 0.0 if before == at_start else 1.0
	var tile_length: float = TILE_METERS[RoadPart.PartType.SIDEWALK] * pixels_per_meter
	var direction := 1.0 if at_start else -1.0
	var inner_mouth: Vector2 = side["inner"]
	var outer_mouth: Vector2 = side["outer"]
	var polygon := PackedVector2Array()
	var vertices: Array[Vector4] = []
	var points := [outer_mouth, outer, inner, inner_mouth]
	for i in range(points.size()):
		var point: Vector2 = points[i]
		append_junction_vertex(polygon, point)
		if polygon.size() == vertices.size():
			continue
		var u := outer_u if i < 2 else 1.0 - outer_u
		var v := (float(mouth["distance"]) + direction * (point - outer_mouth).dot(outward)) / tile_length
		if part.direction == RoadPart.Direction.BACKWARD:
			u = 1.0 - u
			v = -v
		vertices.append(Vector4(point.x, point.y, u, v))
	var triangles := Geometry2D.triangulate_polygon(polygon)
	if triangles.is_empty():
		return {}
	return {"vertices": vertices, "triangles": triangles, "texture": part.texture if part.texture else TEXTURES[part.type]}

func append_junction_vertex(polygon: PackedVector2Array, point: Vector2) -> void:
	if polygon.is_empty() or polygon[-1].distance_squared_to(point) > EPSILON * EPSILON:
		polygon.append(point)

func draw_junction_pavement(geometry: Dictionary, polygon: PackedVector2Array, triangles: PackedInt32Array, heights: Vector2i) -> void:
	for i in range(0, triangles.size(), 3):
		var a := polygon[triangles[i]]
		var b := polygon[triangles[i + 1]]
		var c := polygon[triangles[i + 2]]
		distribute_triangle(geometry, null, heights, true,
			Vector4(a.x, a.y, 0.0, 0.0),
			Vector4(b.x, b.y, 0.0, 0.0),
			Vector4(c.x, c.y, 0.0, 0.0))

func batch_key(texture: Texture2D, heights: Vector2i, junction: bool) -> String:
	var texture_id := texture.get_instance_id() if texture else 0
	return "%s:%s:%s:%s" % [texture_id, heights.x, heights.y, junction]

func distribute_triangle(
	geometry: Dictionary, texture: Texture2D, heights: Vector2i, junction: bool,
	a: Vector4, b: Vector4, c: Vector4
) -> void:
	var bounds := Rect2(Vector2(a.x, a.y), Vector2.ZERO)
	bounds = bounds.expand(Vector2(b.x, b.y)).expand(Vector2(c.x, c.y))
	var key := batch_key(texture, heights, junction)
	for coord: Vector2i in graph.get_chunks_covered_by_rect(bounds):
		var origin := Vector2(coord) * graph.CHUNK_SIZE
		var polygon: Array[Vector4] = [a, b, c]
		polygon = clip_edge(polygon, 0, origin.x, true)
		polygon = clip_edge(polygon, 0, origin.x + graph.CHUNK_SIZE, false)
		polygon = clip_edge(polygon, 1, origin.y, true)
		polygon = clip_edge(polygon, 1, origin.y + graph.CHUNK_SIZE, false)
		for i in range(1, polygon.size() - 1):
			var p := Vector2(polygon[i].x - polygon[0].x, polygon[i].y - polygon[0].y)
			var q := Vector2(polygon[i + 1].x - polygon[0].x, polygon[i + 1].y - polygon[0].y)
			if absf(p.cross(q)) <= EPSILON:
				continue
			if not geometry.has(coord):
				geometry[coord] = {}
			var batches: Dictionary = geometry[coord]
			if not batches.has(key):
				batches[key] = MeshBatch.new(texture, heights, junction)
			var batch: MeshBatch = batches[key]
			batch.append_triangle(polygon[0], polygon[i], polygon[i + 1], origin)

func clip_edge(polygon: Array[Vector4], axis: int, boundary: float, keep_greater: bool) -> Array[Vector4]:
	var result: Array[Vector4] = []
	if polygon.is_empty():
		return result
	var previous := polygon[-1]
	var previous_inside := previous[axis] >= boundary if keep_greater else previous[axis] <= boundary
	for current in polygon:
		var inside := current[axis] >= boundary if keep_greater else current[axis] <= boundary
		if inside != previous_inside:
			var fraction := inverse_lerp(previous[axis], current[axis], boundary)
			var intersection := previous.lerp(current, fraction)
			intersection[axis] = boundary
			result.append(intersection)
		if inside:
			result.append(current)
		previous = current
		previous_inside = inside
	return result

func replace_source(source: String, geometry: Dictionary) -> void:
	for coord in source_chunks.get(source, []):
		var sources: Dictionary = chunk_sources[coord]
		sources.erase(source)
		if sources.is_empty():
			chunk_sources.erase(coord)
		dirty_chunks[coord] = true
	source_chunks.erase(source)
	if geometry.is_empty():
		return
	source_chunks[source] = geometry.keys()
	for coord in geometry:
		if not chunk_sources.has(coord):
			chunk_sources[coord] = {}
		chunk_sources[coord][source] = geometry[coord]
		dirty_chunks[coord] = true

func rebuild_chunk(coord: Vector2i) -> void:
	if road_meshes.has(coord):
		var old_root: Node2D = road_meshes[coord]
		remove_child(old_root)
		old_root.queue_free()
		road_meshes.erase(coord)
	if not chunk_sources.has(coord):
		return
	var combined: Dictionary = {}
	for source: Dictionary in chunk_sources[coord].values():
		for key in source:
			var batch: MeshBatch = source[key]
			if not combined.has(key):
				combined[key] = MeshBatch.new(batch.texture, batch.heights, batch.junction)
			combined[key].merge(batch)
	var chunk_root := Node2D.new()
	chunk_root.name = "Chunk_%s_%s" % [coord.x, coord.y]
	chunk_root.position = Vector2(coord) * graph.CHUNK_SIZE
	add_child(chunk_root)
	road_meshes[coord] = chunk_root
	for batch: MeshBatch in combined.values():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = batch.vertices
		arrays[Mesh.ARRAY_TEX_UV] = batch.uvs
		arrays[Mesh.ARRAY_INDEX] = batch.indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		var instance := MeshInstance2D.new()
		instance.mesh = mesh
		instance.texture = batch.texture
		instance.set_meta("heights", batch.heights)
		if batch.junction:
			instance.self_modulate = JUNCTION_COLOR
			instance.z_index = 1
		instance.visible = graph.visible_height >= batch.heights.x and graph.visible_height <= batch.heights.y
		chunk_root.add_child(instance)

func update_visible_height(height: int) -> void:
	for chunk_root: Node2D in road_meshes.values():
		for instance: MeshInstance2D in chunk_root.get_children():
			var heights: Vector2i = instance.get_meta("heights")
			instance.visible = height >= heights.x and height <= heights.y
