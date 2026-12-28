extends Resource
class_name RoadNode

var pos:Vector2
var conections:Array[RoadNode] = []
var roads:Array[RoadSegment] = []
var id:int
var height:int = 0
var render_rid: RID
