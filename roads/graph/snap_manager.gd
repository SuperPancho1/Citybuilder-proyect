extends Node2D
class_name RoadSnapManager

enum SnapType { LANES, NODES, SEGMENTS, ANGLES, EXTENSIONS }

const SNAP_PRIORITY: Array[SnapType] = [
	SnapType.LANES, 
	SnapType.NODES,
	SnapType.SEGMENTS,
	SnapType.ANGLES,
	SnapType.EXTENSIONS,
]

@onready var graph: GraphManager = get_parent()

var snap_dist: float:
	get:
		return 24.0

func get_snap_position(origin_node: RoadNode = null) -> Vector2:
	var result: Dictionary = evaluate_candidates(origin_node)
	return result["position"]

func snap_to_nodes(target_pos: Vector2 = graph.current_mouse_pos, max_distance: float = snap_dist) -> RoadNode:
	if graph.astar.get_point_count() == 0:
		return null
	var closest_id: int 
	var closest: RoadNode = null
	var disconected: Array[int] = []
	while true:
		closest_id = graph.astar.get_closest_point(target_pos)
		if closest_id == -1:
			break
		if graph.nodes[closest_id].pos.distance_squared_to(target_pos) >max_distance*max_distance:
			break
		if graph.nodes[closest_id].height != graph.current_height:
			graph.astar.set_point_disabled(closest_id, true)
			if not disconected.has(closest_id):
				disconected.append(closest_id)
		if graph.nodes[closest_id].height == graph.current_height:
			closest = graph.nodes[closest_id]
			break
	for id in disconected:
		graph.astar.set_point_disabled(id, false)
	return closest

func snap_to_segments(target_pos: Vector2 = graph.current_mouse_pos) -> Vector2:
	var hit := graph.find_closest_segment(target_pos, true)
	return hit["point"]

func snap_to_angles(node: RoadNode) -> Variant:
	var mouse_offset: Vector2 = get_global_mouse_position() - node.pos
	if mouse_offset.is_zero_approx():
		return null

	var road_dir: Vector2 = mouse_offset.normalized()
	var tolerance: float = deg_to_rad(5.0)
	var step: float = deg_to_rad(15.0)
	var best_difference: float = INF
	var best_position: Variant = null

	for seg: RoadSegment in node.roads:
		var config: RoadSegmentEnd = seg.start_config if seg.start == node else seg.end_config
		var reference: Vector2 = -config.outward_direction
		if reference.is_zero_approx():
			continue

		var angle: float = reference.angle_to(road_dir)
		var target: float = snappedf(angle, step)
		if is_equal_approx(absf(target), PI):
			continue

		var difference: float = absf(angle - target)
		if difference <= tolerance and difference < best_difference:
			best_difference = difference
			var snapped_direction: Vector2 = reference.normalized().rotated(target)
			best_position = node.pos + snapped_direction * mouse_offset.length()

	return best_position
	road_dir = (graph.current_mouse_pos - node.pos).normalized()
	tolerance = deg_to_rad(5.0)
	best_difference = INF
	var best_angle: float = INF

	for seg: RoadSegment in node.roads:
		var is_start: bool = node == seg.start
		var config: RoadSegmentEnd = seg.start_config if is_start else seg.end_config

		var angle: float = (-config.outward_direction).angle_to(road_dir)
		var target: float = snappedf(angle, deg_to_rad(15.0))

		if is_equal_approx(absf(target), PI):
			continue

		var difference: float = absf(angle - target)

		if difference <= tolerance and difference < best_difference:
			best_difference = difference
			best_angle = target

	return best_angle

#func snap_to_parallel():
	#pass

func snap_to_extensions(node: RoadNode) -> Vector2:
	var points:Array[Vector2]=[]
	var closest_point:Vector2 = graph.current_mouse_pos
	var distance: float = graph.SNAP_DIST * graph.SNAP_DIST
	if node.roads.size() == 0: return closest_point
	for seg in node.roads:
		var is_start: bool = seg.start == node
		var config: RoadSegmentEnd = seg.start_config if is_start else seg.end_config
		var right_normal:Vector2 = Vector2(-config.outward_direction.y,config.outward_direction.x)
		var point1 := Geometry2D.get_closest_point_to_segment(graph.current_mouse_pos, node.pos, -config.outward_direction*300*graph.pixels_per_meter+node.pos)
		var point2 :=Geometry2D.get_closest_point_to_segment(graph.current_mouse_pos, node.pos, right_normal*300*graph.pixels_per_meter+node.pos)
		var point3 := Geometry2D.get_closest_point_to_segment(graph.current_mouse_pos, node.pos, -right_normal*300*graph.pixels_per_meter+node.pos)
		points.append(point1)
		points.append( point2)
		points.append( point3)
	
	for p in points:
		var dist_sq := p.distance_squared_to(graph.current_mouse_pos)
		if dist_sq < distance:
			distance = dist_sq
			closest_point = p

	return closest_point

#func snap_to_grid():
	#pass

#func snap_to_edges():
	#pass

func evaluate_candidates(origin_node: RoadNode = null) -> Dictionary:
	var mouse_pos: Vector2 = graph.current_mouse_pos
	var closest_node: RoadNode = snap_to_nodes(mouse_pos)

	if closest_node != null:
		var lane: Dictionary = snap_to_lanes(closest_node)
		if lane.has("position"):
			return {"type": SnapType.LANES, "position": lane["position"]}

		return {"type": SnapType.NODES, "position": closest_node.pos}

	var hit: Dictionary = graph.find_closest_segment(mouse_pos, true)
	if hit["segment"] != null:
		return {"type": SnapType.SEGMENTS, "position": hit["point"]}

	if origin_node != null:
		var angle_position: Variant = snap_to_angles(origin_node)
		if angle_position is Vector2:
			return {"type": SnapType.ANGLES, "position": angle_position}

	var guide_node: RoadNode = snap_to_nodes(mouse_pos, snap_dist * 3.0)
	if guide_node != null:
		var extension: Vector2 = snap_to_extensions(guide_node)
		if extension != mouse_pos:
			return {"type": SnapType.EXTENSIONS, "position": extension}

	return {"type": null, "position": mouse_pos}

func snap_to_lanes(node: RoadNode) -> Dictionary:
	if node.roads.size() != 1:
		return {}

	var seg: RoadSegment = node.roads[0]
	if seg.points.size() < 2:
		return {}

	var is_start: bool = seg.start == node
	var origin: Vector2
	var tangent: Vector2

	if is_start:
		origin = seg.points[0]
		tangent = (seg.points[1] - seg.points[0]).normalized()
	else:
		origin = seg.points[-1]
		tangent = (seg.points[-1] - seg.points[-2]).normalized()

	if tangent.is_zero_approx():
		return {}

	var normal := Vector2(-tangent.y, tangent.x)
	var mouse_pos: Vector2 = graph.current_mouse_pos
	var offset: float = seg.profile.width * 0.5
	var best_distance_sq: float = INF
	var best_lane: Dictionary = {}

	for i in range(seg.profile.profile.size()):
		var part: RoadPart = seg.profile.profile[i]
		var center: float = offset - part.width_meters * 0.5
		offset -= part.width_meters

		if part.type not in [
			RoadPart.PartType.GENERAL_LANE,
			RoadPart.PartType.FAST_LANE,
			RoadPart.PartType.BUS_LANE,
		]:
			continue

		var position: Vector2 = origin + normal * center * graph.pixels_per_meter
		var distance_sq: float = mouse_pos.distance_squared_to(position)

		if distance_sq <= snap_dist * snap_dist and distance_sq < best_distance_sq:
			best_distance_sq = distance_sq
			best_lane = {"position": position, "lane_index": i}

	return best_lane
