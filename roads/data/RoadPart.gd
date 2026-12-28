extends Resource
class_name RoadPart

enum PartType {
	GENERAL_LANE,
	BUS_LANE,
	FREIGHT_LANE,
	FAST_LANE,

	TRAIN_TRACK,
	TRAM_TRACK,
	METRO_TRACK,

	SIDEWALK,
	BIKE_LANE,

	PARKING,
	MEDIAN,
	SHOULDER,

	GRASS,
	TREES
}

@export var type: PartType = PartType.GENERAL_LANE
@export var width_meters: float = 3.5
@export var speed_limit_kmh: float = 50.0
enum Direction {
	FORWARD,
	BACKWARD,
	BIDIRECTIONAL,
	NONE
} 
@export var direction: Direction = Direction.FORWARD
@export var texture: Texture2D
@export var material: ShaderMaterial
