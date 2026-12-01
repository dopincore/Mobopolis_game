## Feet on uneven ground (stairs, kerbs, slopes), on top of whatever animation plays.
##
## The clips were made on flat ground. Each tick, after the animation: the ground under each foot
## is found with a ray, the foot is moved up or down by the difference (keeping its height above
## the ground from the clip, so a lifted foot stays lifted), and the leg reaches it with a two-bone
## IK that keeps the knee pointing where the clip had it. The hips drop by what the lower foot needs,
## so it can reach. The hips' height also takes out the sudden jumps of the capsule on each step
## (scripts/mm_stairs.gd lifts it a whole step at once), so the body climbs smoothly.
##
## Add as a child of the Skeleton3D. Bone names are our Unreal-style skeleton's.
extends SkeletonModifier3D

const LEGS := [["thigh_l", "calf_l", "foot_l"], ["thigh_r", "calf_r", "foot_r"]]
const PELVIS := "pelvis"
const RAY_UP := 0.6           ## m above the flat ground the ray starts...
const RAY_DOWN := 0.7         ## ...and how far below it it looks
const MAX_RAISE := 0.45       ## m, the most a foot is lifted
const MAX_DROP := 0.45        ## m, the most a foot (or the hips) is lowered
const HIP_HALFLIFE := 0.07    ## s, how fast the hips settle to a new height
const HIP_FAST_HALFLIFE := 0.02  ## s, the same with fast_hips_down (going down) or fast_hips_up (going up)
const FOOT_HALFLIFE := 0.05   ## s, how fast each foot's offset follows the ground

## The body whose floor the clip's flat ground is (the motion matching capsule). Its collision is
## left out of the rays.
var body: CharacterBody3D
var _hip_level := NAN         # smoothed world height of the hips' "ground", see _process_modification_with_delta
var _foot_offset := [0.0, 0.0]
var _weight := 0.0            # 0 in the air, 1 on the ground
## The hips settle downward faster (HIP_DOWN_HALFLIFE): run down stairs, the smoothing trailed the
## body by its sinking speed times HIP_HALFLIFE / ln 2 (0.2 m and more), further than the legs reach,
## and the feet hung above the steps. The jumps it is there for are the step-ups, which stay smoothed.
var fast_hips_down := false
## The same going up: run up stairs a step comes every few ticks, there is no single jump left to
## smooth, and the smoothing only kept the hips 0.2 m too low (the knees folded up).
var fast_hips_up := false
## The hips drop by what the higher foot needs, not the lower: run up stairs both feet are on steps
## behind and below the capsule (it is lifted onto each step as soon as its front meets the riser),
## and dropped for the trailing foot the body sank into a lunge.
var hips_by_higher_foot := false
## false: a clip that already has the feet on steps (running up stairs) - the feet are left as the
## clip has them; only the hips' height is still smoothed.
var follow_ground := true
## Foot locking: a foot the clip has down on the ground stays where it came down in the world until
## the clip lifts it, whatever the body does meanwhile (the capsule's speed never matches the clip's
## exactly, and the difference shows as feet skating). Off for the game's own clips, which are
## played at speeds they were not made for.
var lock_feet := false
const BALLS := ["ball_l", "ball_r"]
const PLANT_BALL := 0.035     ## m: the ball of the foot this near its rest height...
const PLANT_ANKLE := 0.06     ## ...and the ankle this near its own: the foot is down
const LIFT_MARGIN := 0.02     ## m more before it counts as lifted again
const MAX_STRETCH := 0.18     ## m a locked foot may be from where the clip has it before it lets go (further than
                              ## this, when two clips cross-fade at different strides, the leg was wrenched round)
const RELEASE_HALFLIFE := 0.06  ## s, a released foot catching up with the clip
const SWING_LOW := 0.08       ## m the ankle is above its rest height: below this the lock acts in full...
const SWING_HIGH := 0.22      ## ...above this not at all
const KNEE_AHEAD := 0.06      ## m: how strongly a knee is drawn to bend straight ahead (against the clip's own bend, in m)
const PLANT_SPEED := 2.2      ## m/s over the ground at most for a low foot to count as coming down
var _was_at := [Vector3.ZERO, Vector3.ZERO]
var stretch_releases := 0     ## times a planted foot had to let go because the body got too far from it
var _locked := [false, false]
var _lock_at := [Vector3.ZERO, Vector3.ZERO]
var _catch_up := [Vector3.ZERO, Vector3.ZERO]   # world offset a released foot still has from the clip


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or body == null:
		return
	var on_ground := body.is_on_floor()
	_weight = move_toward(_weight, 1.0 if on_ground else 0.0, delta * 6.0)
	var to_world := sk.global_transform
	var to_skel := to_world.affine_inverse()
	var flat := to_world.origin.y                             # the clip's ground, in the world
	var space := sk.get_world_3d().direct_space_state

	# where each foot should be: same height above the ground as in the clip
	var targets := []
	var offsets := []
	for i in LEGS.size():
		var foot := sk.find_bone(LEGS[i][2])
		var p := to_world * sk.get_bone_global_pose(foot).origin
		var want := 0.0
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, flat + RAY_UP, p.z), Vector3(p.x, flat - RAY_DOWN, p.z))
		q.exclude = [body.get_rid()]
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			want = clampf((hit.position as Vector3).y - flat, -MAX_DROP, MAX_RAISE)
		if not follow_ground:
			want = 0.0
		_foot_offset[i] = lerpf(_foot_offset[i], want, _damp(FOOT_HALFLIFE, delta))
		offsets.append(_foot_offset[i] * _weight)
		# the lock (and the catching up after it) only acts on a foot near the ground: a leg folded up
		# in its swing is left as the clip has it (shifting a foot that is tucked under the hip threw
		# the knee out sideways at a run)
		var lift: float = sk.get_bone_global_pose(foot).origin.y - sk.get_bone_global_rest(foot).origin.y
		var shift := (_locked_spot(sk, i, p, on_ground, delta) - p) * (1.0 - smoothstep(SWING_LOW, SWING_HIGH, lift))
		targets.append(p + shift + Vector3.UP * offsets[i])

	# the hips: down by what the lower foot needs, and smoothed in the world so the capsule's
	# step-up jumps do not show
	var hip_drop := minf(maxf(offsets[0], offsets[1]) if hips_by_higher_foot else minf(offsets[0], offsets[1]), 0.0)
	var level := flat + hip_drop
	if is_nan(_hip_level) or not on_ground or absf(_hip_level - level) > 1.0:
		_hip_level = level
	var fast := (fast_hips_down and level < _hip_level) or (fast_hips_up and level > _hip_level)
	var hip_halflife := HIP_FAST_HALFLIFE if fast else HIP_HALFLIFE
	_hip_level = lerpf(_hip_level, level, _damp(hip_halflife, delta))
	var hip_shift := clampf(_hip_level - flat, -MAX_DROP, MAX_DROP)
	var pelvis := sk.find_bone(PELVIS)
	var pelvis_pose := sk.get_bone_global_pose(pelvis)
	pelvis_pose.origin += to_skel.basis * Vector3.UP * hip_shift
	sk.set_bone_global_pose(pelvis, pelvis_pose)

	for i in LEGS.size():
		_reach(sk, LEGS[i], to_skel * (targets[i] as Vector3))


## Where foot `i` goes on the ground plane: where it came down while the clip has it planted, else
## where the clip has it (`p`, world), catching up smoothly after a release.
func _locked_spot(sk: Skeleton3D, i: int, p: Vector3, on_ground: bool, delta: float) -> Vector3:
	if not lock_feet or not on_ground:
		_locked[i] = false
		_catch_up[i] = Vector3.ZERO
		return p
	var foot := sk.find_bone(LEGS[i][2])
	var ball := sk.find_bone(BALLS[i])
	var margin := LIFT_MARGIN if _locked[i] else 0.0
	var down: bool = sk.get_bone_global_pose(ball).origin.y - sk.get_bone_global_rest(ball).origin.y < PLANT_BALL + margin \
		and sk.get_bone_global_pose(foot).origin.y - sk.get_bone_global_rest(foot).origin.y < PLANT_ANKLE + margin
	# the ball of the foot is what stays put (the heel lifts and the ankle rolls over it), so it is the
	# ball that is locked; the ankle is carried along by the same shift
	var b: Vector3 = sk.global_transform * sk.get_bone_global_pose(ball).origin
	# a foot swinging through low is not down: it must also be nearly still over the ground
	var step: Vector3 = b - _was_at[i]
	_was_at[i] = b
	var slow := Vector2(step.x, step.z).length() / maxf(delta, 0.0001) < PLANT_SPEED
	if _locked[i]:
		var off: Vector3 = _lock_at[i] - b
		off.y = 0.0
		if not down or off.length() > MAX_STRETCH:
			if down:
				stretch_releases += 1
			_locked[i] = false
			_catch_up[i] = off
	elif down and slow:
		_locked[i] = true
		_lock_at[i] = b + _catch_up[i]
	if _locked[i]:
		return p + Vector3(_lock_at[i].x - b.x, 0.0, _lock_at[i].z - b.z)
	_catch_up[i] = (_catch_up[i] as Vector3).lerp(Vector3.ZERO, _damp(RELEASE_HALFLIFE, delta))
	return p + _catch_up[i]


## Two-bone IK in skeleton space: thigh and calf turn so the foot is at `target`; the knee stays
## on the side the clip bent it to; the foot keeps the orientation the clip gave it.
func _reach(sk: Skeleton3D, leg: Array, target: Vector3) -> void:
	var hip_b := sk.find_bone(leg[0])
	var knee_b := sk.find_bone(leg[1])
	var foot_b := sk.find_bone(leg[2])
	var hip := sk.get_bone_global_pose(hip_b)
	var knee := sk.get_bone_global_pose(knee_b)
	var foot := sk.get_bone_global_pose(foot_b)
	var foot_basis := foot.basis
	var upper := hip.origin.distance_to(knee.origin)
	var lower := knee.origin.distance_to(foot.origin)
	if target.distance_to(foot.origin) < 0.003:
		return                                                 # the clip already has the foot there: leave the leg as it is
	var to_target := target - hip.origin
	var reach := clampf(to_target.length(), absf(upper - lower) + 0.001, (upper + lower) * 0.999)
	var along := to_target.normalized()
	# the way the knee bends: as in the clip, leaning toward straight ahead. A nearly straight leg has
	# next to no bend to read a direction from (it is noise), and the knee then swung out sideways -
	# up to 120 degrees - whenever the leg had to bend more; ahead is where a knee goes.
	var bend := (knee.origin - hip.origin) - along * (knee.origin - hip.origin).dot(along)
	var ahead := Vector3(0, 0, 1) - along * along.z            # the body faces +Z in skeleton space
	if ahead.length() > 0.001:
		bend += ahead.normalized() * KNEE_AHEAD
	if bend.length() < 0.001:
		bend = (foot.origin - hip.origin).cross(Vector3.RIGHT).cross(along)
	bend = bend.normalized()
	var cos_hip := clampf((upper * upper + reach * reach - lower * lower) / (2.0 * upper * reach), -1.0, 1.0)
	var new_knee := hip.origin + upper * (along * cos_hip + bend * sqrt(1.0 - cos_hip * cos_hip))
	var new_foot := hip.origin + along * reach
	# turn the thigh so the knee lands where wanted
	var thigh_turn := Quaternion((knee.origin - hip.origin).normalized(), (new_knee - hip.origin).normalized())
	hip.basis = Basis(thigh_turn) * hip.basis
	sk.set_bone_global_pose(hip_b, hip)
	# then the calf, from wherever the thigh now puts it
	knee = sk.get_bone_global_pose(knee_b)
	foot = sk.get_bone_global_pose(foot_b)
	var calf_turn := Quaternion((foot.origin - knee.origin).normalized(), (new_foot - knee.origin).normalized())
	knee.basis = Basis(calf_turn) * knee.basis
	sk.set_bone_global_pose(knee_b, knee)
	foot = sk.get_bone_global_pose(foot_b)
	foot.basis = foot_basis                                    # the foot itself keeps the clip's angle
	sk.set_bone_global_pose(foot_b, foot)


static func _damp(halflife: float, delta: float) -> float:
	return 1.0 - exp(-0.6931472 * delta / halflife)
