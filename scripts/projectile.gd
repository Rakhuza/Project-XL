extends Node3D
## Projétil teleguiado simples (flecha, bola de fogo...). Sempre acerta o alvo.

var source = null
var target = null
var damage := 10.0
var speed := 16.0
var _color := Color.WHITE


func setup(src, tgt, dmg: float, col: Color) -> void:
	source = src
	target = tgt
	damage = dmg
	_color = col


func _ready() -> void:
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.15
	s.height = 0.3
	m.mesh = s
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = _color
	m.material_override = mat
	add_child(m)


func _physics_process(delta: float) -> void:
	if target == null or not is_instance_valid(target) or target.dead:
		queue_free()
		return
	var aim: Vector3 = target.global_position + Vector3(0.0, 1.0, 0.0)
	var to := aim - global_position
	var step := speed * delta
	if to.length() <= step + 0.2:
		var src = source if is_instance_valid(source) else null
		target.take_damage(damage, src)
		if src != null and src.has_method("efeitos_do_golpe"):
			src.efeitos_do_golpe(target)
		queue_free()
	else:
		global_position += to.normalized() * step
