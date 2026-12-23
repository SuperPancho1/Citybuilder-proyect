
extends Node2D
class_name RoadMeshGenerator

const EPSILON := 0.0001
const MITER_LIMIT := 2.0
const JUNCTION_COLOR := Color("#383838")
const TUNNEL_PORTAL_COLOR := Color("#1a1c20")
const BRIDGE_PILLAR_COLOR := Color("#2a2d34")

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

@onready var graph: GraphManager = get_parent() as GraphManager
@onready var pixels_per_meter: float = graph.pixels_per_meter
@export var texture_tile_meters: float = 6.0

var tile_length: float:
	get:
		return maxf(texture_tile_meters * pixels_per_meter, EPSILON)

# Faltaba esto para los RIDs de las junctions
var node_rids: Dictionary = {}
var dirty_roads: Dictionary = {}
var dirty_nodes: Dictionary = {}
var rebuild_scheduled := false


func _ready() -> void:
	z_index = -2
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED

	graph.road_geometry_changed.connect(mark_road_changed)

	if graph.has_signal("road_deleted"):
		graph.road_deleted.connect(free_road_canvas_item)

	graph.visible_height_changed.connect(update_visible_height)

	for seg: RoadSegment in graph.roads.values():
		mark_road_changed(seg)


func mark_road_changed(seg: RoadSegment) -> void:
	dirty_roads[seg.id] = true

	for node: RoadNode in [seg.start, seg.end]:
		if node != null:
			dirty_nodes[node.id] = true

			for road: RoadSegment in node.roads:
				dirty_roads[road.id] = true

	if not rebuild_scheduled:
		rebuild_scheduled = true
		flush_changes.call_deferred()


# Recorta las puntas para que no se metan encima de la junction
func _get_trimmed_points(seg: RoadSegment) -> PackedVector2Array:
	var pts := PackedVector2Array(seg.points)

	if pts.size() < 2:
		return pts

	var half_w := (seg.profile.width * pixels_per_meter) * 0.5

	if seg.start.roads.size() >= 2:
		pts = _trim_start(pts, half_w * 0.85)

	if pts.size() >= 2 and seg.end.roads.size() >= 2:
		pts.reverse()
		pts = _trim_start(pts, half_w * 0.85)
		pts.reverse()

	return pts


func _trim_start(pts: PackedVector2Array, trim_dist: float) -> PackedVector2Array:
	var accumulated := 0.0

	for i in range(pts.size() - 1):
		var seg_len := pts[i].distance_to(pts[i + 1])

		if accumulated + seg_len >= trim_dist:
			var remain := trim_dist - accumulated
			var new_start := pts[i].lerp(
				pts[i + 1],
				remain / maxf(seg_len, EPSILON)
			)

			var result := PackedVector2Array([new_start])

			for j in range(i + 1, pts.size()):
				result.append(pts[j])

			return result

		accumulated += seg_len

	return pts


func create_road_geometry(seg: RoadSegment, points: PackedVector2Array) -> Dictionary:
	var geometry: Dictionary = {}
	var width: float = seg.profile.width * pixels_per_meter
	var accumulated_offset: float = width * 0.5
	var n: int = points.size()
	var last: int = n - 1

	for part in range(seg.profile.profile.size()):
		var part_width: float = seg.profile.profile[part].width_meters * pixels_per_meter
		var left_offset: float = accumulated_offset - part_width
		var vertices := PackedVector2Array()
		vertices.resize(2 * n)

		for i in range(n):
			var direction: Vector2

			if i == 0:
				direction = (points.get(1) - points.get(0)).normalized()

			elif i == last:
				direction = (points[i] - points[i - 1]).normalized()

			else:
				var incoming: Vector2 = (points[i] - points[i - 1]).normalized()
				var outgoing: Vector2 = (points[i + 1] - points[i]).normalized()

				direction = (incoming + outgoing).normalized()

				if direction.length_squared() < EPSILON:
					direction = outgoing

			var normal := Vector2(-direction.y, direction.x)

			vertices[i] = points[i] + normal * accumulated_offset
			vertices[n + i] = points[i] + normal * left_offset

		geometry[part] = vertices
		accumulated_offset = left_offset

	return geometry


func create_indices(n: int) -> PackedInt32Array:
	var indices := PackedInt32Array()
	indices.resize((n - 1) * 6)

	var idx := 0

	for i in range(n - 1):
		var a := i
		var b := i + 1
		var c := n + i
		var d := n + b

		indices[idx] = a
		indices[idx + 1] = b
		indices[idx + 2] = c
		indices[idx + 3] = b
		indices[idx + 4] = d
		indices[idx + 5] = c

		idx += 6

	return indices


func create_distances(points: PackedVector2Array) -> PackedFloat32Array:
	var n := points.size()
	var distances := PackedFloat32Array()
	distances.resize(n)
	distances.set(0, 0.0)

	var last := 0.0

	for i in range(n - 1):
		last += points[i].distance_to(points[i + 1])
		distances[i + 1] = last

	return distances


func create_uvs(distances: PackedFloat32Array) -> PackedVector2Array:
	var n: int = distances.size()
	var uvs := PackedVector2Array()
	uvs.resize(2 * n)

	var inv_tile := 1.0 / tile_length

	for i in range(n):
		var v := distances[i] * inv_tile
		uvs[i] = Vector2(0.0, v)
		uvs[n + i] = Vector2(1.0, v)

	return uvs


func prepare_road_canvas_item(seg: RoadSegment) -> void:
	if seg.render_rid.is_valid():
		RenderingServer.canvas_item_clear(seg.render_rid)

	else:
		seg.render_rid = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(seg.render_rid, get_canvas_item())

		RenderingServer.canvas_item_set_default_texture_repeat(
			seg.render_rid,
			RenderingServer.CANVAS_ITEM_TEXTURE_REPEAT_ENABLED
		)


func render_road(seg: RoadSegment) -> void:
	prepare_road_canvas_item(seg)

	var points := _get_trimmed_points(seg)

	if points.size() < 2:
		return

	var seg_height := int(maxf(seg.start.height, seg.end.height))

	RenderingServer.canvas_item_set_z_index(seg.render_rid, seg_height * 10)
	_apply_height_visuals(seg.render_rid, seg.start.height, seg.end.height)

	# Faltaban los pilares de los puentes
	if seg.start.height > 0.0 or seg.end.height > 0.0:
		_draw_bridge_supports(
			seg.render_rid,
			points,
			seg.profile.width * pixels_per_meter
		)

	var geometry: Dictionary = create_road_geometry(seg, points)
	var indices := create_indices(points.size())
	var distances := create_distances(points)
	var uvs := create_uvs(distances)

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

	if seg.slope == RoadSegment.slope_types.ramp:
		_draw_tunnel_portals(seg, points)


func _draw_bridge_supports(rid: RID, points: PackedVector2Array, width: float) -> void:
	var pillar_radius := clampf(width * 0.18, 4.0, 14.0)
	var dist_acc := 0.0
	var pillar_spacing := 96.0

	for i in range(points.size() - 1):
		dist_acc += points[i].distance_to(points[i + 1])

		if dist_acc >= pillar_spacing:
			dist_acc = 0.0
			RenderingServer.canvas_item_add_circle(
				rid,
				points[i + 1],
				pillar_radius,
				BRIDGE_PILLAR_COLOR
			)


# Entrada del tunel cuando baja de nivel
func _draw_tunnel_portals(seg: RoadSegment, points: PackedVector2Array) -> void:
	var width := seg.profile.width * pixels_per_meter
	var half_w := width * 0.52

	if seg.start.height < 0.0 and seg.end.height >= 0.0:
		var p0 := points.get(0)
		var p1 := points.get(1)
		var dir := (p1 - p0).normalized()
		var n := Vector2(-dir.y, dir.x)

		var portal := PackedVector2Array([
			p0 + n * half_w,
			p0 - n * half_w,
			p0 - n * half_w + dir * 10.0,
			p0 + n * half_w + dir * 10.0
		])

		RenderingServer.canvas_item_add_polygon(
			seg.render_rid,
			portal,
			PackedColorArray([TUNNEL_PORTAL_COLOR])
		)

	elif seg.end.height < 0.0 and seg.start.height >= 0.0:
		var p_last := points[-1]
		var p_prev := points[-2]
		var dir := (p_prev - p_last).normalized()
		var n := Vector2(-dir.y, dir.x)

		var portal := PackedVector2Array([
			p_last + n * half_w,
			p_last - n * half_w,
			p_last - n * half_w + dir * 10.0,
			p_last + n * half_w + dir * 10.0
		])

		RenderingServer.canvas_item_add_polygon(
			seg.render_rid,
			portal,
			PackedColorArray([TUNNEL_PORTAL_COLOR])
		)


# Faltaba hacer las junctions, que paja calcular todo esto pero ya quedo
func render_junction(node: RoadNode) -> void:
	if node == null or not graph.nodes.has(node.id) or node.roads.size() < 2:
		free_junction_canvas_item(node.id if node != null else -1)
		return

	var rid: RID

	if node_rids.has(node.id) and node_rids[node.id].is_valid():
		rid = node_rids[node.id]
		RenderingServer.canvas_item_clear(rid)

	else:
		rid = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(rid, get_canvas_item())
		node_rids[node.id] = rid

	var hull_points := PackedVector2Array()

	for seg: RoadSegment in node.roads:
		var pts := _get_trimmed_points(seg)

		if pts.size() < 2:
			continue

		var half_w := (seg.profile.width * pixels_per_meter) * 0.5
		var p_edge: Vector2
		var p_dir: Vector2

		if seg.start == node:
			p_edge = pts.get(0)
			p_dir = (pts.get(1) - pts.get(0)).normalized()

		else:
			p_edge = pts[-1]
			p_dir = (pts[-2] - pts[-1]).normalized()

		var normal := Vector2(-p_dir.y, p_dir.x)

		hull_points.append(p_edge + normal * half_w)
		hull_points.append(p_edge - normal * half_w)

	var poly := Geometry2D.convex_hull(hull_points)

	if poly.size() >= 3:
		RenderingServer.canvas_item_add_polygon(
			rid,
			poly,
			PackedColorArray([JUNCTION_COLOR])
		)

		RenderingServer.canvas_item_set_z_index(rid, int(node.height) * 10 + 1)
		_apply_height_visuals(rid, node.height, node.height)


# Cambia transparencia segun la altura visible y si es tunel
func _apply_height_visuals(rid: RID, h_start: float, h_end: float) -> void:
	var vh := float(graph.visible_height)
	var min_h := minf(h_start, h_end)
	var max_h := maxf(h_start, h_end)

	if vh >= min_h and vh <= max_h:
		RenderingServer.canvas_item_set_modulate(rid, Color.WHITE)

	elif max_h < 0.0 and vh >= 0.0:
		RenderingServer.canvas_item_set_modulate(rid, Color(0.4, 0.7, 1.0, 0.4))

	else:
		RenderingServer.canvas_item_set_modulate(rid, Color(1.0, 1.0, 1.0, 0.25))

func update_visible_height(_new_height: int) -> void:
		for seg: RoadSegment in graph.roads.values():
			dirty_roads[seg.id] = true
		for node: RoadNode in graph.nodes.values():
			dirty_nodes[node.id] = true
		if not rebuild_scheduled:
			rebuild_scheduled = true
			flush_changes.call_deferred()

func flush_changes() -> void:
	rebuild_scheduled = false

	for r in dirty_roads:
		var road: RoadSegment = graph.roads.get(r)

		if road != null:
			render_road(road)

	dirty_roads.clear()

	# Faltaba actualizar los nodos aqui
	for n_id in dirty_nodes:
		var node: RoadNode = graph.nodes.get(n_id)

		if node != null:
			render_junction(node)

		else:
			free_junction_canvas_item(n_id)

	dirty_nodes.clear()


func free_road_canvas_item(seg: RoadSegment) -> void:
	if seg.render_rid.is_valid():
		RenderingServer.free_rid(seg.render_rid)
		seg.render_rid = RID()


func free_junction_canvas_item(node_id: int) -> void:
	if node_rids.has(node_id):
		var rid: RID = node_rids[node_id]

		if rid.is_valid():
			RenderingServer.free_rid(rid)

		node_rids.erase(node_id)


func _exit_tree() -> void:
	for seg: RoadSegment in graph.roads.values():
		free_road_canvas_item(seg)

	for node_id in node_rids.keys():
		free_junction_canvas_item(node_id)
