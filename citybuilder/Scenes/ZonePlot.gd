class_name ZonePlot
extends Node2D

enum ZoneType { RESIDENTIAL, COMMERCIAL, OFFICE, INDUSTRIAL }
enum Density { LOW, MEDIUM, HIGH }

@export var allowed_types: Array[ZoneType] = [ZoneType.RESIDENTIAL]
@export var density: Density = Density.LOW

@onready var poly_visual: Polygon2D = $Polygon2D
@onready var border_line: Line2D = $Line2D
@onready var area_2d: Area2D = $Area2D
@onready var collision_poly: CollisionPolygon2D = $Area2D/CollisionPolygon2D

func build_plot(points: PackedVector2Array, types: Array[ZoneType], plot_density: Density) -> void:
	if points.size() < 3 or types.is_empty():
		queue_free()
		return
	
	# Regla de negocio: Industria no se puede mixtear
	if types.has(ZoneType.INDUSTRIAL) and types.size() > 1:
		allowed_types = [ZoneType.INDUSTRIAL]
	else:
		allowed_types = types.duplicate()
		
	density = plot_density
	
	poly_visual.polygon = points
	collision_poly.polygon = points
	
	border_line.points = points
	border_line.closed = true
	border_line.width = 2.0
	
	_apply_visuals()

# Devuelve true si el lote admite un uso específico 
func accepts_type(type: ZoneType) -> bool:
	return allowed_types.has(type)

func is_mixed() -> bool:
	return allowed_types.size() > 1

func _apply_visuals() -> void:
	var final_color := _get_mixed_color()
	
	# Ajustar intensidad/opacidad según densidad desde blanco hasta sin derechos
	var alpha := 0.35
	match density:
		Density.LOW:    alpha = 0.30
		Density.MEDIUM: alpha = 0.50
		Density.HIGH:   alpha = 0.75
		
	poly_visual.color = Color(final_color.r, final_color.g, final_color.b, alpha)
	border_line.default_color = final_color.lightened(0.2) if density == Density.HIGH else final_color

func _get_mixed_color() -> Color:
	if allowed_types.size() == 1:
		return _get_base_color(allowed_types[0])
	
	# Si es zona mixta, mezclamos los fcking colores
	var mixed := _get_base_color(allowed_types[0])
	for i in range(1, allowed_types.size()):
		mixed = mixed.lerp(_get_base_color(allowed_types[i]), 0.5)
	return mixed

func _get_base_color(type: ZoneType) -> Color:
	match type:
		ZoneType.RESIDENTIAL: return Color.LIME_GREEN
		ZoneType.COMMERCIAL:  return Color.DODGER_BLUE
		ZoneType.OFFICE:      return Color.CYAN
		ZoneType.INDUSTRIAL:  return Color.GOLD
	return Color.WHITE
