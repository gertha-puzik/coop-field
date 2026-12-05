extends MultiMeshInstance3D

const LIFETIME := 7.0
const FADE_TIME := 3.0
const STEP := 0.30
const CAPACITY := 80
const PAW_SHADER := preload("res://footprint.gdshader")

var marks: Array[Dictionary] = []
var travel := 0.0
var left := false

func _ready() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(0.07, 0.09)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var material := ShaderMaterial.new()
	material.shader = PAW_SHADER
	material.set_shader_parameter("paw", load("res://assets/footprint-paw.svg"))
	plane.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = plane
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func reset() -> void:
	marks.clear()
	travel = 0.0
	left = false
	if multimesh:
		multimesh.visible_instance_count = 0

func observe(terrain: Node3D, point: Vector3, facing: float, stride: float) -> void:
	if stride <= 0.0 or not is_instance_valid(terrain):
		travel = 0.0
		return
	travel += stride
	if travel < STEP:
		return
	travel = fposmod(travel, STEP)
	left = not left
	var lateral := Vector3.RIGHT.rotated(Vector3.UP, facing)
	var at := point + lateral * (0.105 if left else -0.105)
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.18, at - Vector3.UP * 0.15, 16)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var ground: Vector3 = hit.position
	var cell := Vector2(ground.x, ground.z) / float(terrain.CELL)
	var surface: String = terrain.footprint_surface(cell)
	if surface.is_empty():
		return
	var normal: Vector3 = hit.normal
	var right := lateral.slide(normal).normalized()
	var basis := Basis(right, normal, right.cross(normal))
	var color := Color("#594233") if surface == "dirt" else Color("#957844")
	if marks.size() >= CAPACITY:
		marks.pop_front()
	marks.append({"transform": Transform3D(basis, ground + normal * 0.009), "color": color, "life": LIFETIME})

func _process(delta: float) -> void:
	if marks.is_empty():
		return
	for mark: Dictionary in marks:
		mark.life -= delta
	while not marks.is_empty() and marks.front().life <= 0.0:
		marks.pop_front()
	multimesh.visible_instance_count = marks.size()
	for i in marks.size():
		var mark: Dictionary = marks[i]
		var color: Color = mark.color
		color.a = minf(1.0, mark.life / FADE_TIME) * 0.48
		multimesh.set_instance_color(i, color)
		multimesh.set_instance_transform(i, mark.transform)
