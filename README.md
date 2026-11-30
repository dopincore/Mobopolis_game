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
| Left mouse / F | shoot (from the current stance); hold for the SMG and rifle |
| G | choose a gun: a row of cards (click one, or press 1-4; G / Esc / right mouse closes) |
| Mouse wheel | next / previous gun |
| T | talk (standing); standing still plays waiting animations |
| R | punch combo: jab, cross, hook, uppercut (keep pressing); while aiming: reload |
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

The game opens on a character menu (M reopens it) with the choice of three genders. The player has no
specialization: one way of standing (`Idle`), walking (`Walk`, 1.35 m/s) and running (5.4 m/s), and when left
standing it looks around or takes out the phone (`STYLE` in `scripts/player.gd`).

The bystanders' clothes come in three outfit sets (still named after the old specializations in
`scripts/wardrobe.gd`) plus a suit:

| Outfit set | Clothes |
|---|---|
| Craftsman | navy work coverall with hi-vis trim, work boots, hard hat |
| Fixer | black leather jacket, dark jeans, black boots, beanie |
| Dealer | dark suit with white collar and cuffs, red tie, polished shoes |

Bodies: Quaternius Universal Base Characters (Superhero Male / Female, Standard, CC0) with hair from the
same pack. "Non-binary" uses the female body with a buzz cut and a looser top. The outfits and hats were
built on the bodies in Blender (`source/character_*.blend`); each `assets/character_*.glb` holds all three.
The bodies are the pack's own, unchanged, with its full-resolution (2048) skin, hair and eye textures.
`tools/refit_body.py` puts them in (Blender, on each `.blend`; `pack=` points at the downloaded pack, `export=` writes
the `.glb`): it removes only skin that every outfit hides, keeps a border under each opening, and pushes the cloth out
wherever the body would come through (mostly the collar).

**The player** uses `assets/character_*_bare.glb`: the pack's character exactly as it ships (full body, its own
materials and textures, eyes and eyebrows) with the game's skeleton, animations and the pack hairstyle, and no
clothes. `tools/build_bare.py` makes them from `source/character_*.blend` and the pack (the .blend is not changed).
(Optional: `back=0.1` makes the back and shoulders 10 % slimmer; the game's files are built without it.)
The player walks up edges up to 25 cm high (curbs, slabs) without jumping (`_move_with_steps` in `player.gd`).
Bystanders still use the dressed `assets/character_*.glb`.
Animations: Quaternius Universal Animation Library 1 + 2 (Standard, CC0) plus clips made in Blender.

**Everyday stance.** The library's standing clips all share a fighting stance (one foot far back and turned out,
twisted hips, dipped head, fists). `tools/relax_stance.py` (run in Blender on each `source/character_*.blend`) rebuilds
them: feet side by side at hip width (two-bone IK), hips and chest square, head up. The four idles become 10 s loops
with loose arms, open hands, a slow weight shift and look-around; waits, talking and emotes keep their acting on the new
stance; walks keep their legs but get open hands, arms nearer the body and the head up. `tools/splice_clips.py` copies
the rebuilt clips into `assets/character_*.glb` without touching anything else:

    Blender -b source/character_male.blend -P tools/relax_stance.py -- save export=/tmp/clips_male.glb
    python3 tools/splice_clips.py /tmp/clips_male.glb assets/character_male.glb --check Sprint_Loop

## Footsteps

Each time one of the player's feet comes down it makes a sound, chosen by what it lands on (`scripts/footsteps.gd`).
The steps come from the feet themselves, not from timings per clip: a foot that has lifted and come back down to the
ground plays a step as it stops, so walking, running, crouching, the aiming walk and any change of speed stay in time.
A landing from a jump or a fall plays both feet at once, louder and deeper the harder it was. Running is louder,
crouching quieter; in a car, lying down, crawling or diving there are no steps.

| Ground | Where | Sound |
|---|---|---|
| asphalt | every road | duller tick, grit, a soft scuff |
| concrete | pavements, quays, platforms; rocks and anything unknown | sharp heel tick, short thud |
| wood | footbridges, docks, the crate stack | knock and the hollow ring of deck boards |
| metal | metal plates and rails, car roofs | clank and a long ring |
| grass | lawns, verges, parks, open country | soft thud, blades brushing and snapping |
| dirt / gravel / sand | bare ground, footpaths, beaches | dull thud and crumbs / crunch / dry slide |
| water | ankle-deep water | splash, spray, bubbles; shin-deep or more: a heavy slosh |
| snow | everything outdoors once snow has settled (K: weather) | squeaky crunch |

After rain the hard surfaces (asphalt, concrete, wood, metal) get a thin splash on top that grows with how wet they are.

What the ground is made of comes from the atlas: its drawn tiles carry a colour, roughness, metalness and finish on
every vertex, its collision tiles carry nothing. `tools/bake_ground.gd` matches every collision face to the drawn floor
over it once and writes the surface of each face to `assets/ground_surfaces.res`; in play a ray under the foot names
the face it hit, and the table answers (`surface_of` in `scripts/city_atlas.gd`). Checked against the drawn ground at
400 random points in the city it agrees at 397. Bake it again after the atlas data changes (about ten minutes):

    godot --headless --path . -s tools/bake_ground.gd

The sounds (`assets/sounds/steps/<ground>_<1..4>.wav`, four takes each) are synthesized by
`tools/make_step_sounds.py` (`python3 tools/make_step_sounds.py`): a heel strike and the ball of the foot 80 ms later,
each ground answering in its own way. Every step picks a take it did not just play, at a slightly different pitch
and level.

## Car

- Getting in: walk to the door, `Car_Door_Open`, `Car_Enter` (right leg in, duck, sit, left leg in), `Car_Door_Close` (pull shut). Getting out plays the same clips backwards.
- Door: latch release, swing to a 68 degree stop with a small bounce, accelerating slam that rocks the body.
- Steering wheel turns with the steering, brake lights glow when braking, one sedan is a taxi with a roof sign.
- Models are rebuilt by `/scripts/car_build.py` (bevelled panels, clearcoat paint, plates, indicators, sills, aerial).

## Pistol

`assets/pistol.glb` (source: `source/pistol.blend`, built by `gun_build.py`): slide with serrations, ejection port and sights,
barrel, frame with rail, trigger and guard, raked grip with panels, magazine base, controls. The `Slide` node kicks back on
each shot, a flash shows at the `Muzzle` node and a brass case is thrown out.

## Guns

Four guns (`scripts/weapons.gd`). G opens the gun picker (`scripts/gun_menu.gd`): a card for each gun with its picture,
rounds and fire mode; click one or press its number. The mouse wheel steps through them, and a card in the bottom-right
corner shows the gun in hand and its rounds. Each one has its own rate of fire, damage
(a multiplier on the body-part damage in `scripts/hit_zones.gd`), magazine, reload time, spread, recoil and lens:

| Gun | Fire | Rounds | Damage | Notes |
|---|---|---|---|---|
| Pistol | one shot per press | 12 | x1.0 | the hand-built pistol above |
| SMG | automatic, 15 / s | 30 | x0.6 | wide spread, short reach |
| Rifle | automatic, 11 / s | 30 | x1.1 | tighter lens while aiming |
| Sniper | one shot, 1.2 / s | 5 | x3.5 | scope view when fully aimed, 250 m reach |

R while aiming reloads (the magazine drops out and a new one goes in); an empty gun reloads by itself.
Recoil: each shot snaps the gun back into the shoulder (the pistol into the wrist) and flips the muzzle up on a stiff
spring that settles with a small bounce, and the hands follow it. The camera climb eases in over a few frames, grows over a
long burst and wanders to one side; once the trigger is let go, most of it settles back. Pulling the mouse down during a
burst counts against the settling. The bullet's streak flies at 450 m/s.
Each gun has its own shot (`assets/sounds/guns/*.wav`, synthesized by `tools/make_gun_sounds.py`: crack, thump,
street tail, echoes and the gun's mechanism; the sniper's bolt is worked after each shot), played from the muzzle with
a slightly different pitch each time. An empty gun clicks (`dry.wav`) and reloads by itself. Each reload has its own
sound (`<gun>_reload.wav`), as long as the reload and in step with the magazine: release and slide out, a rustle from the
pouch, the new one slides in and clicks home, then the slide snaps forward (pistol), the charging handle is pulled and let
go (SMG, rifle) or the bolt is worked (sniper); switching guns cuts it off. The muzzle flash (`scripts/muzzle_flash.gd`) is two crossed glowing cards for the
flame and a star facing forward, white-hot in the middle and orange at the edges, turned and stretched differently each
shot and gone in about three frames, with a flicker of warm light and a thin puff of smoke left in the air.
Long guns sit with the butt in the right shoulder (placed from the body's own `upperarm_r` joint, so they fit any body),
in a bladed stance, pointing where the camera looks. Both arms reach for the gun by IK (`TwoBoneIK3D`) and
`scripts/gun_hands.gd` then turns the hands to the gun and closes the fingers: right hand round the grip with the trigger
finger along the frame, left hand round the SMG's magazine or under the rifle's and sniper's fore-end. With the pistol the
left hand comes round to cup the right.

Models: Quaternius "Modular Sci-Fi Guns" (CC0): SMG_1, AR_4 and Sniper_3 with Scope_1. `tools/build_guns.py` (run in
Blender on the downloaded pack) recolours them to the pistol's palette (blued steel, black polymer, bright steel, walnut in
place of the pack's white and orange), scales them to real size, turns them to the pistol's axes, adds the `Muzzle`,
`Support`, `Butt` and `Eject` markers and writes `assets/weapons/*.glb` and `source/weapons.blend`. `tools/render_gun_icons.py` renders the picker's pictures
(`assets/weapons/icons/`).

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

`tools/slim_forearms.py` makes the forearms of all three bodies 30 % narrower (skin and every sleeve together, fading
out at the elbow and wrist). It runs on `assets/character_*.glb` and, inside Blender, on `source/character_*.blend`, and
marks each file so a second run changes nothing.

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

Changes made to the atlas since it was copied:
- **Loaded piece by piece.** Nothing is read up front any more: every map tile streams in on worker threads when it comes
  into view, the nearest first, and tiles out of view stay unloaded (`regional_geometry.gd`, up to 4 reads at a time in
  `atlas_mesh_stream.gd`). Ground collision is read in the background from 160 m out and put in at 54 m; a spawn or a
  J jump still reads its ground at once, and a tile something stands on never waits.
- **Sharper image.** The 3D resolution cap is 3.7 megapixels instead of 1.6 (`atlas_render_quality.gd`); it still steps
  down when the frame rate drops. The player camera's miniature depth-of-field blur is off (`player.gd`).

## People, the big map, suits, and the rest (latest round)

- **Bystanders** (`scripts/npc.gd`, spawned by `city.gd`): about ten people on the pavements around you, in random bodies and
  clothes. They walk, stop, phone, chat in pairs. Aim at one from close by and the hands go up; a shot or an explosion makes
  them run (some crouch first); two punches floor one; a car knocks them down (above ~40 km/h for good); bullets hurt by body part (see Health and blood).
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

## Health and blood

- **Your health** (bar above the minimap): explosions (by distance), cars driving into you (by speed, and you are thrown
  down) and falls of more than about 5 m hurt. The screen edges flash red on a hit and pulse when health is low. After
  6 s without a new hurt it comes back at 4 per second. At zero you black out where you are and come round with full health.
- **Where a bullet hits** (`scripts/hit_zones.gd`): people are hit by body part, not by their collision capsule. Capsules
  along the animated bones (head, neck, chest, belly, hips, arms, hands, legs, feet) are read at the moment of the shot,
  so a swinging arm, a leg mid-step or a body on the ground is hit exactly, and a bullet past the side or between the
  legs misses. Damage per part (`DAMAGE`): head 100 (kills), neck 70, chest 40, belly 34, leg 24, arm 18, foot 12, hand 10;
  bystanders have 100.
- **Reaction**: the part that was hit jolts in the bullet's direction (the bone and the two above it swing about their
  roots and settle back into the animation in about 0.75 s; a body on the ground jolts too). Head, neck and body:
  knocked back a step with `Hit_Head` / `Hit_Chest`. Arm: a flinch and they run. Leg: down onto a knee, then they limp off.
- **Blood** (`scripts/blood.gd`, textures drawn in code): droplets spray out along the bullet and a few back out of the
  entry, with a dark haze; a wound mark is painted onto the skin or clothes where the bullet went in (and out, through
  arms, legs and neck) and moves with that bone; splashes land on the wall or car behind and on the ground below; a
  wounded bystander leaves drops as they go, and a pool spreads under a body. Up to 160 marks stay; they fade after about 2 minutes.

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
