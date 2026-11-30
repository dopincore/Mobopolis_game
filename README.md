# Character Sandbox (Godot 4.4+)

Open `project.godot` in Godot and press F5.

| Key | Action |
|---|---|
| W A S D | move (walk) |
| Shift | run |
| Space | jump (also stands up) |
| C | crouch; while running: dive to prone |
| Z | prone / crawl |
| X | lie down / get up |
| E | pick up the nearest yellow box |
| Right mouse / Q (hold) | aim (standing, crouched, prone) |
| Left mouse / F | shoot (from the current stance) |
| T | talk (standing); standing still plays waiting animations |
| R | punch combo: jab, cross, hook, uppercut (keep pressing) |
| G | kick combo: low, front, roundhouse |
| V (hold) | guard |
| 1-0 | emotes: laugh, wave, cheer, yes, no, sad, angry, surprised, shrug, dance |
| E | also: open / close the house door, get in / out of the car |
| Mouse | look, Esc frees the cursor |

## Driving and destruction

Three cars are parked on the island: a red sedan near the start, a yellow sedan and a blue hatchback on
the ring road. Walk up to one and press E: the character walks to the driver's door, bends to the handle,
pulls the door open, climbs in behind the wheel, and the door shuts. E again opens the door and climbs back out.

| Key | Driving |
|---|---|
| W / S | throttle / brake and reverse |
| A / D | steer |
| Space | handbrake |
| E | get out; while the car is moving the driver jumps clear (a roll at low speed, a fall and get-up above about 25 km/h) |
| B | repair the car and set it back on its wheels |

The cars have an interior, glass you can see the driver through, and separate doors, bonnet, boot lid and
bumpers. Hard hits dent the panels where they land and knock those parts off as loose physics objects;
the car smokes below 60 %, burns below 18 %, and at 0 % the engine dies. At speed it smashes fences into
planks, fells trees, and scatters the brick wall, the crate stack and the traffic cones on the ring road.
Rocks, the house and the island's edge do not give way.

Car models: Cartoon Vehicles Pack 1 by Divinux (CC0, via OpenGameArt), coloured and prepared in Blender
(`source/cars/*.blend`). Small debris, crates and cones: Kenney Car Kit 3.1 (CC0).
Driving uses Godot's built-in VehicleBody3D.

## Character

The game opens on a character menu (M reopens it): three genders and the three specializations
of the Mobopolis story, each with its own outfit.

| Specialization | Outfit |
|---|---|
| Craftsman | navy work coverall with hi-vis trim, work boots, hard hat |
| Fixer | black leather jacket, dark jeans, black boots, beanie |
| Dealer | dark suit with white collar and cuffs, red tie, polished shoes |

Bodies: Quaternius Universal Base Characters (Superhero Male / Female, Standard, CC0) with hair from the
same pack. "Non-binary" uses the female body with a buzz cut and a looser top. The outfits and hats were
built on the bodies in Blender (`source/character_*.blend`); each `assets/character_*.glb` holds all three.
Animations: Quaternius Universal Animation Library 1 + 2 (Standard, CC0) plus clips made in Blender.


## Character types (specializations)

Each specialization has its own build, breathing and state animations (`STYLES` in `scripts/player.gd`):

| Type | Build (w/h/d) | Breathing | Stance / walk | Waiting habits | Walk / run |
|---|---|---|---|---|---|
| Craftsman | 1.07 / 0.98 / 1.07 (stocky) | slow, deep | `Idle_Craftsman`, `Walk_Craftsman` | `Wait_Craftsman`, looks around | 1.25 / 5.0 m/s |
| Fixer | 0.97 / 1.03 / 0.97 (tall, lean) | quick, shallow | `Idle_Fixer`, `Walk_Fixer` | on the phone, looks around | 1.4 / 5.7 m/s |
| Dealer | 0.94 / 1.0 / 0.94 (slim) | calm, light | `Idle_Dealer`, `Walk_Dealer` | `Wait_Dealer`, folds arms | 1.5 / 5.3 m/s |

Breathing is procedural (`_breathe`, chest bone scale after the animation) and gets faster and deeper after running.

## Car

- Getting in: walk to the door, `Car_Door_Open`, `Car_Enter` (right leg in, duck, sit, left leg in), `Car_Door_Close` (pull shut). Getting out plays the same clips backwards.
- Door: latch release, swing to a 68 degree stop with a small bounce, accelerating slam that rocks the body.
- Steering wheel turns with the steering, brake lights glow when braking, one sedan is a taxi with a roof sign.
- Models are rebuilt by `/scripts/car_build.py` (bevelled panels, clearcoat paint, plates, indicators, sills, aerial).

## Pistol

`assets/pistol.glb` (source: `source/pistol.blend`, built by `gun_build.py`): slide with serrations, ejection port and sights,
barrel, frame with rail, trigger and guard, raked grip with panels, magazine base, controls. The `Slide` node kicks back on
each shot, a flash shows at the `Muzzle` node and a brass case is thrown out.

## Tyres and fuel tank

- Wheels use `assets/cars/wheel.glb` (treaded tyre + five-spoke alloy rim, source `source/cars/wheel.blend`).
- A bullet in a tyre makes a puncture (flat in about 3 s); a second bullet, or a hard knock at the wheel, bursts it.
  A flat sinks onto the rim, grips badly, slows the car and pulls the steering to its side. The driving HUD shows
  `Tyres: OOoX` (O good, o leaking/flat, X burst).
- The fuel tank is under the boot floor behind the rear axle (filler cap on the left rear wing). A bullet in it starts a
  fire and the car explodes about a second later: fireball, blast wave on nearby objects, panels and tyres blown off,
  a burnt-out wreck. Anyone in the car or within 8 m is thrown down. B repairs everything.

## Aiming

Hold right mouse / Q: the camera moves in over the right shoulder and zooms, the upper body follows the camera up and
down, and a four-tick crosshair closes in (wider while walking or firing) and turns red over something a bullet affects
(tyre, fuel tank, loose objects). Works standing, crouched and prone.

## Handling

- Quick steering for weaving, with visible body roll in corners and nose dive under braking.
- Braking hard above ~35 km/h locks the wheels: the car slides, and steering during the slide swings the tail.
- Handbrake (Space) locks the rear wheels only: handbrake turns and drifts.
- Sliding tyres smoke and leave black skid marks; a bare rim leaves a pale scratch and throws sparks above ~30 km/h.
- A blowout kicks the car towards the dead wheel, which then drags at its own corner and shakes the steering.
- An exploded car loses every door and window and cannot be entered until repaired (B).

## Male body

`build.py` slims the male base mesh (shoulders, chest, lats, arms, thighs) before the clothes are cut from it.

## Changing the controls

Open the menu (M): under "Controls" click an action, then press the key or mouse button it should use (Esc cancels).
"Aim: hold / press once" switches between hold-to-aim and toggle. "Reset controls" restores the defaults
(right click or Q aims, left click or F shoots). Choices are saved in `user://controls.cfg`.

## The city (Crescent Sound)

The game now starts in `scenes/city.tscn`: the Crescent Sound regional atlas from the Blackprint / Mobopolis project
(`regional_atlas/`, copied unchanged except one Godot 4.4 guard in `regional_climate.gd`). `scripts/city_atlas.gd` makes the
atlas follow the game camera and loads ground collision around the player and every car; `scripts/city.gd` places the
player, three cars and props at the Penny Avenue streetcar crossing.
J travels between eight places, N switches day / night, K cycles the weather. Deep water puts the character back on dry
ground; a car driven into it dies and B tows it back to the road. The old island is still in `scenes/main.tscn`.

## People, the big map, suits, and the rest (latest round)

- **Bystanders** (`scripts/npc.gd`, spawned by `city.gd`): about ten people on the pavements around you, in random bodies and
  clothes. They walk, stop, phone, chat in pairs. Aim at one from close by and the hands go up; a shot or an explosion makes
  them run (some crouch first); two punches floor one; a car knocks them down (above ~40 km/h for good); a bullet kills.
  Pavements are found by shape (the raised strip beside a road), so people appear wherever the city has pavements.
- **Big map** (Tab): the whole region, drawn from `assets/city_map.jpg` (rendered from the atlas, 2.2 m per pixel), with your
  position and heading, the cars and the J-travel places. Mouse wheel zooms in on you.
- **Aiming**: looking around is now read before the interface, and the crosshair ignores the mouse - it used to swallow both
  mouse movement and the fire button while aiming.
- **Both front doors**: E uses the nearer door. From the passenger side the mirrored clips play (`*_Right`) and you slide across
  to the wheel. H changes seat at any time; from the passenger seat E leaves by that door.
- **Glass**: each pane breaks on its own - a bullet stars it, a second one (or a hard knock nearby) shatters it into shards.
- **Speed**: wider lens, camera lag under acceleration, shake and a radial smear above ~70 km/h (`_speed_look` in `player.gd`).
- **Hands out of the body** (`scripts/body_fix.gd`): measured per body and outfit, applied after every animation frame.
- **Suit**: a second outfit for every body (menu > Clothes): shirt, tie, jacket with lapels, trousers, oxfords; colour per
  specialization (`scripts/wardrobe.gd`).

## Traffic (bystanders driving)

`scripts/traffic.gd` keeps about ten cars driving around you, each with a bystander at the wheel.
- **Roads**: there is no road data in the atlas, so the network was traced from the region map (`/scripts/roads2d.py`:
  asphalt colour -> skeleton -> junctions, 85 km of road), given heights from the ground and bridge decks so over- and
  underpasses stay apart (`assets/roads.json`), and checked by sweeping a car-sized box along every lane: lanes that run
  into a streetcar platform, shelter, wall or tree are left out (`assets/roads_blocked.json`, 139 of 668).
- **Driving**: one lane each way, kept right; straight on most often at junctions; slows for bends (it brakes in time for
  the tightest one ahead), and for anything a car-sized box swept ahead of it meets (cars, you, people, posts). One car at
  a time through a junction; the others wait at its edge.
- **Drivers react**: a crash, a burst tyre or a fire - they stop and run; a shot nearby - they speed off, or abandon a
  stopped car; a gun pointed at a stopped driver - they get out and run. E at a traffic car pulls the driver out.
- Tested headless: 3 minutes, 56 cars, 12.4 km driven, no collisions.
