class_name ArenaCamera
extends Camera3D
## FR-C: 기울어진 원근 카메라(docs/FORMAT_REDESIGN.md §2.4). 1280x720 기준 KEEP_HEIGHT, FOV 30 세로, pitch -45.
## 주시점 (0, 0, 0.4), 거리 13 m → 위치 (0, 9.19, 9.59). 줌·회전 연출은 없고 펀치(±h/v 오프셋)와 흔들림만 있다.

const FOV := 30.0
const PITCH_DEG := -45.0
const LOOK_AT := Vector3(0.0, 0.0, 0.4)
const DISTANCE := 13.0
const PUNCH_MAX := 0.03          ## m, 펀치 1.0 기준 오프셋
const PUNCH_TIME := 0.12         ## s
const PUNCH_COOLDOWN := 1.5      ## s, 펀치 사이 최소 간격(실시간)

var _punch_t := 0.0
var _punch_dir := Vector2.ZERO
var _cool := 0.0
var _shake_t := 0.0
var _shake_amp := 0.0
var _shake_len := 0.001


func _ready() -> void:
	setup_pose()


## 투영 값을 고정한다. 노드를 옮긴 뒤 다시 부를 수 있다.
func setup_pose() -> void:
	projection = PROJECTION_PERSPECTIVE
	fov = FOV
	keep_aspect = KEEP_HEIGHT
	near = 0.5
	far = 60.0
	rotation_degrees = Vector3(PITCH_DEG, 0.0, 0.0)
	var fwd := Vector3(0.0, sin(deg_to_rad(-PITCH_DEG)), cos(deg_to_rad(-PITCH_DEG)))
	position = LOOK_AT + fwd * DISTANCE


func _process(delta: float) -> void:
	_cool = maxf(0.0, _cool - delta)
	if _punch_t > 0.0:
		_punch_t = maxf(0.0, _punch_t - delta)
		var k := sin(PI * (1.0 - _punch_t / PUNCH_TIME))
		h_offset = _punch_dir.x * PUNCH_MAX * k
		v_offset = _punch_dir.y * PUNCH_MAX * k
	elif _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		var a := _shake_amp * (_shake_t / _shake_len)
		h_offset = randf_range(-a, a)
		v_offset = randf_range(-a, a)
	else:
		h_offset = 0.0
		v_offset = 0.0


## 합 펀치: 쿨다운(PUNCH_COOLDOWN) 동안 다시 쓰지 않는다. strength 0..1.
func punch(strength: float = 1.0, dir := Vector2(0.0, -1.0)) -> bool:
	if _cool > 0.0:
		return false
	_cool = PUNCH_COOLDOWN
	_punch_t = PUNCH_TIME
	_punch_dir = dir.normalized() * clampf(strength, 0.0, 1.0)
	return true


## 화면 흔들림(BattleBoard.shake 대응). amp는 m 단위 최대 오프셋.
func shake(duration: float, amp: float) -> void:
	_shake_t = maxf(_shake_t, duration)
	_shake_len = maxf(duration, 0.001)
	_shake_amp = maxf(_shake_amp, amp)


## 3D 점의 화면 좌표(픽셀). 카메라 뒤면 INF 대신 (-1, -1)을 준다(호출부가 is_behind로 거른다).
func screen_of(world: Vector3) -> Vector2:
	if is_position_behind(world):
		return Vector2(-1.0, -1.0)
	return unproject_position(world)
