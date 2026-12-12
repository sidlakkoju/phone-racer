# Roadster model log

Newest first. Dimensions are metres at real scale.

## 2026-12-11 — Active aero and exterior

- Compared the [Top Gear demonstration](https://www.youtube.com/watch?v=JdkIOhFmbKI&t=1721s), [Track Mode sequence](https://www.youtube.com/watch?v=6UTxB7GaQyI) and [studio views](https://www.evo.co.uk/tesla/roadster/20363/new-tesla-roadster-in-pictures) against the game. The model README records the observed motion and the estimates used for hidden pivots, timing and travel.
- Replaced both telescoping stages with folding links and a counter-rotating carrier, added the slotted blade and cut guides into the deck. The low-drag position sits lower and farther aft. Moved the hatch pivot up 17 mm to clear the stowed wing.
- Moved the hood pivot forward, separated the painted fender fairings and recessed the lamp cells. Rebuilt the four rotors and housings, closed the rear floor seal and split the front and rear control from the sides.
- Added woven carbon albedo and normals, lacquered paint, shaded ducts, polished lens edges and reversing camera trim. The export contains 98 nodes and 324,763 triangles including both passenger options.

## 2026-12-11 — Rocket cockpit and wheels

- Used [Top Gear’s walkaround](https://www.youtube.com/watch?v=JdkIOhFmbKI) for the dashboard and seat. [MotorTrend’s driver view](https://www.youtube.com/watch?v=y7oKy09ALfM) shows the open grips, bronze paddles, switch pods and blind stamp on the yoke. The centre screen alone shows the circuit, speed, inputs, active aero and timing. The base of the windscreen has a low defroster slot and the yoke carries physical controls. The camera moved down 26 mm and back 27 mm to frame the yoke under the road.
- Rebuilt the passenger vessel with fuller shoulders, wound composite, band clamps and a curved identification plate. The 400 L shape clears the screen, armrest and door. No reference showed this passenger installation. The second seat remains available on the other trim.
- Added upholstery grain, perforations, seams, retracted webbing, a headrest badge, roof lamps, a tinted interior roof surface and baked shading. The parked screen is a capture of the live instruments.
- Used the [evo gallery](https://www.evo.co.uk/tesla/roadster/20363/new-tesla-roadster-in-pictures) and [Petersen photos](https://supercarblondie.com/new-tesla-roadster-spotted-up-close-and-personal/) for the graphite spokes, light inserts, bronze pockets, hub and tyre markings. The raised edges stay inside the rim. The white vanes and inner spoke faces slope inwards towards the hub, forming deep triangular pockets. Refined the panel returns, side repeaters, glass and rear plate.
- The export preserves all 95 node names, transforms and custom properties. The full GLB grew from 273,905 to 314,513 triangles. Compared the model in Godot in daylight, golden hour and night.

## 2026-12-08 (twelfth pass): the doors are solid, and the trunk is shut off from the cabin

Two notes from the owner, each with a screenshot from the game with a part open.

### The door

"With the door open, looking at it from the side, the door is see-through: there is a gap between the outer skin and the inner panel."

**What was wrong.** The door itself was already a closed panel 22 mm thick. The door card was not part of it: it was a loose sheet standing 1 to 6 cm off the door's inner face with every edge open, and it was a different shape from the door. The card is a rectangle and the door leans, so the card reached past the door's front edge by 7 to 11 cm, past the rear edge by up to 5 cm low down, and below it by up to 4 cm. With the door up, that overhang hung in the air beside the door's white edge with daylight between the two. From outside it was not there at all, because the game draws one side of each face and the card faces the cabin.

**What it is now.** `door_fit()` in `rd_cabin.py`, called from `build_door_card`:

- **The card stops at the door.** It is cut along the door's own front, rear and bottom edges, 5 mm inside them (`DOOR_EDGE_IN`). `door_outline()` reads those edges off the door's mesh, so the cut follows the door if the body changes.
- **The cut-off pieces stay on the body.** They go into `interior` as jamb trim (`add_trim()`), so with the doors closed the cabin looks exactly as before. With a door open they stay where a real car's jamb trim would.
- **A shut face all the way round.** Every free edge of the card and of the liner above it gets a strip in `trim_black` that runs straight back into the door's panel and ends 3 mm inside it (`DOOR_SHUT_SINK`). The strips face out of the solid. Card, liner and door are now one closed body about 3 to 8 cm thick, with no slot at any edge.
- Nothing about the door's outside, its hinge or its nodes changed. `glass_door_l/r` still hold only glass.

### The trunk

"With the trunk lid open there is a gap from the trunk into the cabin": looking down past the tank you saw the seats.

**What was wrong.** Two things. The trunk lid reaches 31 cm forward of the glass partition, over the seats' heads, as far as the hoop. Lifting it took the roof off that strip of the cabin. And the partition was one sheet facing the cabin, so from the trunk it was not drawn.

**What it is now.** Both in `build_tub`:

- **The partition** is a pane 4 mm thick (`PART_T`) with a face each side and an edge.
- **A fixed inner roof** (`canopy()`) runs from the top of the partition forward into the hoop, 22 mm under the lid's glass, and sideways 3.5 cm past the lid's edges into the cant rails (`CANOPY_SIDE`). It finds the lid's edges by ray, so it follows the lid. Dark glass on top, headliner underneath. It is part of `interior`.
- From the cabin, the strip of roof glass behind the hoop is now lined. It is behind the driver's head and the glass there is 90 % opaque, so nothing else changes.
- The trunk liner already met the partition and the opening's edges; it is unchanged. `trunk`, `glass_trunk`, `trunk_hinge` and `copv_trunk` are unchanged.

**Checked.** Rendered with back faces culled against a magenta background, so any hole shows: door open from the side, rear, front, below, three-quarter and from inside; trunk open from above, rear three-quarter and the side; both closed from outside and from the driver's eye. No background shows through either part. The closed cabin views toward the door are the same picture as before. Door card vertices outside the shell: 2, against 79 before (the overhang).

**Export.** 95 nodes, same names, transforms, materials and images. 273,905 triangles (270,799 before): each door card +371, `interior` +2,364 (the jamb pieces, the partition's second face and the inner roof).

**Not done.**

- The pad's rear end, where it runs off the back of the card, is an open section a few millimetres tall. The card is behind it, so nothing shows through.
- Above the card's rear end the door's own dark inner face shows for about 7 cm, because the card is shorter than the door there.
- Not yet seen in the game.

## 2026-12-06 (eleventh pass): the sill stops for the front thrusters

The owner, with a side photo of the real car and a crop of ours: "the cars front thrusters are inside the bottom trim which is incorrect, properly carve the trim for the thruster."

**What was wrong.** The carbon sill panel ran at full height all the way to the front wheel arch, and the front nozzle's centre sat just inside its outer face. So half of each bell was buried in the panel, and the nozzle read as a relief stuck on the trim.

**What the real car does.** An Opus subagent gathered and measured photos (`reference/THRUSTER.md`, images `thr_*`). There is no notch. The black panel simply ends with a square, vertical face about 10 mm behind the nozzle's collar, roughly 140 mm behind the wheel arch. From there to the tyre the side is open from the white body's lower edge to the ground, and the nozzle hangs in that gap under its fairing. The nozzle is a wide collar, a beaded neck and a short bell that flares slightly, in satin metal.

**What it is now.**

- **The gap.** `front_gap()` in `rd_interior.py` removes the sill from y = 0.857 forward to the arch, on both sides, from `body` (the carbon panel) and from `body_under` (the black shell 14 mm behind it). The nozzle's centre is at y = 0.902, so the panel ends 45 mm behind it.
- **The recess.** With the sill gone the footwell would show through, so `body_under` gets a black recess: the panel's square end face, a wall about 23 mm in behind the collar (the footwell's kick panel is right behind it), a shelf at z = 0.226, and a wall about 90 mm in behind the bell. The arch liner is left alone (`cut_side_poly` has a new `xmin` for that).
- **The nozzle.** `thruster_stack()` in `rd_details.py` replaces the old bell for the front pair: collar 79 mm across and 29 mm tall, a 57 mm neck with one bead, and a 57 mm bell from 59 mm to 69 mm across at the exit. Two thin bracket rods run forward and inboard from the neck and a small clip sits at the back of the bell, as in the photo. Same materials, same origin (the centre of the exit), same axis extras.
- **The fairing.** It now stands 38 mm proud of the body at its base (it was 31; the photos give 40 to 60), which also covers the collar, and its base is closed so you cannot look up into it. The half of it inside the body is thinner than before. The first try widened both halves, and the cabin audit caught the inner half showing as paint in the footwell (7 pixels from the leaning eye point, against 1 before).

**Checked.** Cabin audit unchanged from the tenth pass: 12 paint and 20 leak pixels from the eye point, 0 and 5 sitting back, 1 and 3 leaning. The export has the same 95 nodes, transforms, materials and images; 270,799 triangles (272,452 before). In the game the nozzle hangs clear in the gap in the sunny, golden and night presets, from the side and from both three-quarter views.

**Not done.**

- The thin low blade that runs forward under the gap on the real car and sweeps up ahead of the nozzle. In the photos it lies outboard of the nozzle. Our nozzle hangs further out than the sill's face (its centre is on the body's surface, which the fairing's position sets), so a blade at the sill's face would cut through the bell.
- The tan shapes that show in the wheel arch ahead of the recess in low sun are the battery pack's lid and casing seen under the car. They were visible before this change too.

## 2026-12-06 (tenth pass): the door card's pad and light, done again

The owner, with a crop of the ninth pass's driver's door: "the door trim looks sloppy, straight angular pieces with even lighting." They were right on all three counts. The grey panel was a flat slab with hard corners, its nose was faceted, and the light was a uniform pale pink.

**What was wrong.**

- **Shape.** The panel was drawn as a polygon with small corner radii and cut into the card's loft station by station, so its raked front edge was a staircase. In the references it is a soft pad with rounded edges and a rounded tip.
- **Light.** The wash was set to 0.85 of full brightness all over the panel, with emission strength 9. The game (and Blender's preview) tonemap with AgX, which turns a strong pure red into pale pink. So the whole panel clipped to the same pink. The ramp texture was also written as linear values into an sRGB file, which made the falloff steeper than intended and harder to tune.
- **A crease down the card.** The card stands off the innermost point of the door's inner face, and that point was read at only a few heights. It jumped by up to 5 mm between stations (and by over 1.5 cm at one, where a ray missed), which put a vertical crease through the panel's nose.

**What it is now.**

- The card is a plain dark loft with the pad laid on it. The pad is a strip built along the pocket's lip: 13 rows of vertices from the lip out to an outer edge drawn as a smooth curve through `PAD`. It has a crown, a rolled outer edge and a lit inner wall. Round the bend and the nose the rows fan out, so the curves stay round at any size.
- Above the pocket the pad thins to a rim toward the rear, as in Tesla's animation, and sits on a dark band that stands 1 cm proud, so the pocket reads as a recess under it.
- The light is a thin line at the lip (2 to 3 mm) plus a bloom that falls off as a bell curve over the pad: 34 mm reach ahead of the pocket, 16 mm above, 11 mm below. Measured off the animation frame: the bloom is half gone a third of the way across the pad and gone by two thirds.
- A second ramp, `door_pad.png`, is the pad's base colour, grey going to dark red toward the lip. In the reference the green and blue of the grey drop as the red rises, which an emission alone cannot do.
- Emission strength is 1.2, down from 9.
- The reference point of the door's inner face is read at 200 heights and smoothed along the door. The card moved inboard by up to 1 cm between the bend and the dash as a result. Nothing touches it.

**A mistake on the way.** The first two exports still had strength 9, and the first had no `door_pad.png`: the `door_glow` material already existed in the saved blend, and `mat()` returns an existing material untouched. My quick test file deleted the material first, so it looked right there and wrong in the real build. `mat()` now refreshes `door_glow` every time. I caught it because the final renders looked flat again; I now read the strength back out of the GLB.

**Checked.** Renders from the game's eye point with back faces culled and the glass hidden, square-on renders of both doors, and the sweep from the ninth pass: 12 samples of paint and 20 of daylight from the driver's eye, 0 and 5 looking back. Same as before. 95 nodes, same names, extras, transforms and materials. 272,452 triangles, up from 263,408 (the two cards went from about 4,900 to 9,400 each). New in the GLB: the `door_pad` image. The Game Agent was told before the export and had no objection; it does not override `door_glow`.

## 2026-12-06 (ninth pass): door cards, a cabin audit from the driver's seat, and the camera housing

Two requests from the owner. First, with a press render of the cabin: "the red door lighting shape doesn't match the actual car. the shape of the trim on the door doesnt also match." Then, with four cockpit screenshots from the game and the press render marked at the top of the windscreen: "There are a lot of interior trim cleanups needed… Please audit the interior throughout and clean it up. Also notice the real car has no rear view mirror, rather it's where the autopilot camera housing".

**References.** Two Opus subagents pulled frames from Tesla's interior animation and the Top Gear and MotorTrend walkarounds and wrote `reference/DOOR.md` and `reference/CABIN.md`.

**Door cards.** The old card was a set of straight bands with an armrest and a red strip. The real one has no armrest (the white one in the photos is the seat's). Rebuilt from outlines drawn on the door's inner face: a suede roll, a full-length carbon strip, a light grey panel with a long dark pocket sunk into it whose front end is a raked prow, a ledge below the pocket that ends by the seat back, and a dark lower door. The red light now runs round the pocket (top edge, prow, bottom edge), brightest at the front, with a wash over the grey panel that dies away from the lip. It is one material, `door_glow`, reading its colour from a small ramp texture, `textures/door_glow.png`, through each vertex's UV.

**Why the cockpit looked broken.** The game draws one side of each face and hides the glass. Ordinary Blender renders do neither, so they hid all of this. I built a check that renders from the game's eye point with back faces culled and the glass hidden, and a ray-cast sweep that counts the directions in which the driver sees body paint, or sees out of the car without passing glass. At the start the sweep found 295 samples of paint and about 3,200 of daylight on a quarter-degree grid. Causes, in order of size:

- **Trim facing the wrong way.** Both rear side panels, both footwell side panels, the trunk liner, the glass partition behind the seats, half the bulkhead and the centre tray's floor faced the shell, so the game did not draw them: looking back, the driver saw the track through the body. `face_toward()` now turns every open sheet in `interior` to face the cabin.
- **Painted edges of the body's openings.** Every window showed a bright line round it. `glass_surrounds()` adds a dark band round each pane of the fixed glass and the trunk glass, just inside the glass, deeper along the foot of the windscreen and hanging down behind the dash's ends at the quarter lights.
- **The door's painted top.** The liner above the door card stopped short of both ends of the door and left the door's top lip bare. It now runs the door's length with a cap out to the glass.
- **The front thruster's fairing** came through the body side into the footwell by the door's front edge. A kick panel covers it. The thruster is not moved.
- **The headrest's top.** The seat's section has fixed-size features that fold over each other when the back narrows to nothing, which left jagged pieces at the top. The headrest now keeps its width to the top, as a shield, and closes in a low carbon crown; the side wings fade out up the headrest.
- **The roof's centre pad** was narrower than the seams between the three roof panes, which showed as lines across the glass. It is now 40 cm wide. The real one is wider still.

After: 12 samples of paint and 20 of daylight, all slivers at the foot of the left A-pillar and the rear hoop. One thing I tried and took out: leaning the surround's outer edge 2 cm into the car to shroud the opening's lip. It opened a gap behind the band and put the count back up to 442 and 650.

**A change the driver will notice.** Looking back, the dark glass partition behind the seats is now drawn. Before, it faced away and the driver saw the trunk tank and, past the missing liner, the track.

**Camera housing.** The mirror is gone. In its place: a gloss wedge under the glass ahead of the header, a flat dark plate on its rear end turned toward the driver, and one neck into the roof. The subagent could not tell from any source whether the plate is a mirror or a cover; a dark gloss plate is right either way.

**Not done.** The dash top's raised front lip, carbon strip and two red readouts at the windscreen's foot (show car only); the three-pad roof lining and its slot lights; the lit ROADSTER slot under the headrest; the thin red line across the dash face. Top Gear's car has its tank behind the seats with both seats fitted, which is not how our `rocket` trim is laid out; left for the owner to call.

**Checked.** The sweep above from three eye positions (straight, leaning to look back, and a taller driver), and renders at eleven headings and three pitches. 95 nodes, same names, extras and transforms. New in the GLB: the `door_glow` material and the `door_glow.png` texture; `cabin_grey` is no longer exported (only the old door card used it). 263,408 triangles, up from 256,008. The Game Agent was told before the export.

## 2026-12-06 (eighth pass): the steering column's slot in the dash

The owner sent three press images: "the section where the steering column meets the dash is too dramatic in our model… Its just a slight cut out in the dash for the steering column. The shape of the cutout is trapezoidal and narrow as it goes in."

**What we had.** A well 36 cm wide sunk into the dash top, with an aluminium rim, an angular shroud, two small instrument screens and stalks. None of it is on the car.

**References.** An Opus subagent pulled eight frames of the show car from two walkaround videos (Top Gear and MotorTrend) and wrote `reference/COLUMN.md`. What they agree on: the cut-out is a slot, not a dish, and no floor shows inside it; it is a trapezoid about 1.1 column diameters wide at its inner end and 2 to 2.5 at the dash edge; the door-side wall is nearly straight and the centre-side wall flares; the corners are round; a lip lines it; the column is a plain round drum as big as the hub with a deliberately bare middle stretch; it runs 5 to 10° off level with the yoke close to upright; and there are no stalks or instrument screens.

**Built.**

- The slot, from `notch_depth(x)`: 13.5 cm wide at its inner end, 16.5 cm deep, walls flaring 3.4 cm on the door side and 8 cm on the centre side, 3.5 cm corner radius, 2.5 cm fillets into the dash edge. About 28 cm across at the dash edge.
- A carbon lip 1.5 cm wide round it, the outline grown by a disc so it keeps its width along the steep wall. The renders show carbon; the show car's reads silver in the videos. I followed the renders.
- The column: a 12 cm drum behind the hub with one seam, the bare stretch (core, eight-sided plates, six slots on top), a second 12 cm cylinder with a seam ring into the slot, a small bracket on top of it, and a carbon blade underneath.
- The column and yoke now sit 8° off level (`COL`, was 20°). One angle for both, where the first try had the housing kinked up from the yoke to keep the cut shallow.
- The rim, shroud, two small screens and stalks are gone, and the vent slats stop short of the slot.

**Not done.** The yoke is still about 28 cm behind the dash edge. The photos put the hub face 12 to 18 cm behind it, so ours sits roughly 10 cm too far back. Moving it changes what the driver sees a good deal, so I left it for the owner to call.

**Checked.** Rendered against the references from the driver's eye, over the dash looking back, from the passenger seat and from above, next to the same views of the old model. Shell check unchanged. 95 nodes, same names and extras; `steering_wheel` keeps its origin and its rest tilt goes from 20° to 8°. The `screen` material is no longer exported (only the two small screens used it; the `screen` node and `screen_ui` are untouched). 256,008 triangles, up from 249,812.

## 2026-12-06 (seventh pass): pillars around the quarter glass, and one glass shade

The owner sent Tesla's interior press image with the two pillars at the front quarter glass circled, and a cockpit screenshot from the game: "The quarter glass has a pillar before and after it (but in our model the quarter glass has no pillar before it)", and "the quarter glass being a different shade from the other pieces of glass feels weird".

**Read of the image.** From the door forward: door glass, a thick suede pillar from the roof down to the belt line, a triangle of quarter glass, a slim diagonal pillar down to the dash, then the windscreen. The two pillars meet at the header corner.

**What we had.** One thick pillar, at the windscreen's side edge, where the real car has the slim one. Nothing at the door glass's leading edge, so the quarter glass ran straight into the door glass.

**Built.**

- `door_pillar()` adds the thick pillar. It finds the leading edge of the door glass by ray casting `glass_door_l`, sits 3.4 cm behind that seam so the quarter glass stays clear, and runs up into the cant rail like the branch of a Y. 10.5 cm wide, 6.2 cm deep, wider at the foot.
- The old pillar is slimmed ahead of the header corner to about 6.5 cm wide and 5 cm deep.
- The quarter glass that shows between them is about 12 cm across at the dash and closes by two thirds of the way up, because on our body the door seam and the windscreen edge are only 25° apart. The press image shows a bigger triangle.

**The shade.** Not a material difference. The game hides glass meshes in the cockpit view, but only those whose surfaces are all transparent. Our `glass` object (windscreen, quarter glass, roof and rear glass) carried twelve tiny paint faces at its corners, so it stayed visible while the door glass was hidden. From the driver's seat that gave three shades: no glass (door), windscreen tint, and the darker side tint on the quarter glass. `split_windshield()` now turns those faces into glass. In the cockpit view the whole `glass` object will now be hidden like the door glass. From outside nothing changes.

**Checked.** Rendered from the press image's angle, the driver's eye, close up at the foot and the top, from outside, and with the door open. Shell check unchanged. 95 nodes, no names or extras changed; 249,812 triangles.

## 2026-12-06 (sixth pass): thrusters fixed

The owner: "the rear thrusters shouldnt actuate (pop in and out). They are fixed. This applies to all the thrusters (they are fixed)".

**What was wrong.** The four down-thrusters carried `deploy_m` and `deploy_axis`, rested hidden (the front pair inside the fairing, the rear pair above the blade) and the game slid them down to fire. The hangar photo of the parked car (`to_Tesla-Roadster-Rocket-Nozzles_Max-Power_beffjezos.jpg`) shows all four hanging in view with nothing firing, so I had read a mechanism into the car that is not there.

**Changed.** `thruster_down_fl/fr/rl/rr` are built where they used to end up when dropped, and no longer carry `deploy_m` or `deploy_axis`. Their origins moved down by the old travel: the front pair to z 0.164 (was 0.276), the rear pair to z 0.199 (was 0.341). The geometry is the same as the old dropped pose. `pose()` lost its `thruster` key. The yaw and rear thrusters never moved and are unchanged.

**For the game.** This removes extras, so the game side was told before the export. Same 95 nodes, same names.

## 2026-12-06 (fifth pass): header and A-pillar joined

The owner sent a crop of the driver's-eye view: the windscreen header and the A-pillar "doesnt look solid" where they meet.

**What was wrong.** The header was a straight bar that stopped at x = ±0.56 with an open square end, lying over the side of the cant rail. Its end showed as a step, with a sliver of light above it.

**Built.** The header and its two corners are now one skin (`header()` in `rd_cabin.py`). Each end flares fore and aft in a fillet about 10 cm in radius and runs onto the rail along the rail's own centreline, 1.5 mm under its crown, so the rail's inboard shoulder is covered and the two read as one pressing.

**Also at the pillar foot.** Two things the same crop showed:

- The pillar ran straight on past the windscreen base, out of the skin, and the tuck step crumpled its end. It now turns down and inboard and ends under the dash top.
- The jagged dark pieces beside the foot were the front kick panel. Above the dash top its rays found the scuttle, not the body side, and built faces there. It now stops at the dash top forward of y = 1.12.

**Checked.** Rendered from the driver's eye, from below the corner, from the passenger side and from outside through the glass. Shell check as before: the same two vertices 2 mm out at the cant rail. 95 nodes, nothing renamed, no extras changed; 248,280 triangles.

## 2026-12-06 (fourth pass): wing arms after the press photo

The owner sent a crop of the real arm from `ae_New_Tesla_Roadster-2.jpg` and asked for the arms to look proper. Ours were a plain tube, a rod and a flat beam.

**Read of the photo.** A gloss black swan-neck: two plates rake up out of the deck at the tail edge with a cylinder and rod between them; they meet at a kink; above the kink a single thick post stands vertical; its head is a rounded block with a bolt through it, against the underside of the wing. The dead-rear launch image shows the same arm as a slim upright from behind.

**Built.** `wing_strut_l/r` are the two plates (splayed towards the deck) and the actuator barrel; `wing_rod_l/r` the rod and its eye at the kink; `wing_arm_l/r` the neck, post and head with its bolt; `wing_knuckle_l/r` the pad and lugs on the wing. The plates and barrel are the first telescoping stage, the rod and neck the second, so the motion is still one straight slide. On the real car the lower link probably turns about its base while the actuator pushes it; ours telescopes, because a turning link cannot follow a straight slide.

**The pivot moved** to the bolt in the head, 9 cm behind where it was, so the slide line changed a little to leave the raised wing where it was: 27.8° and 0.447 m (was 25.6° and 0.439 m). `deploy_m` is 0.2359 and 0.2114. The post is as tall as the space under the well floor allows, about 11 cm.

**Checked.** Rendered from the photo's angle, and the slide at 0, 33, 66 and 100 % and in the three deployed positions. Nothing shows stowed. At the air-brake angle the wing's leading edge meets the top of the post under the wing; it is hidden from behind. 95 nodes, same names.

## 2026-12-06 (third pass): the wing slides out, it does not swing

The owner: "the way the wing opens is wrong. it doesnt swing open like a door. Rather the arms push the wing up and out".

The arms used to turn 115° about pins on the tail edge, carrying the wing over on an arc. Now two telescoping struts each side push the wing along one straight line, 25.6° above horizontal, 0.439 m. The raised wing ends exactly where it did before, so the comparison with the Petersen and press side photos still holds; only the path changed. This is the inclined linear actuator layout of the patent's FIG. 4A to 4C, and it matches the shallow black struts under the wing in `wing_side-raised-door-open.jpeg`.

**Nodes.** `wing_arm_hinge` is gone. New: `wing_strut_slide` (first stage, `deploy_m` 0.2193, `deploy_axis` "-Y") with the tubes `wing_strut_l/r`, and its child `wing_rod_slide` (second stage, `deploy_m` 0.2199) with the rods `wing_rod_l/r`, the arms `wing_arm_l/r` and `wing_pivot`. `wing_pivot` now holds only the pitch: `open_deg` -12, `low_drag_deg` 0, `air_brake_deg` -72. The arms no longer move on their own: they are the beams under the wing between the rod tops and the pivot.

**Two stages, because of space.** Stowed, the struts have to hide under the well floor, and the trunk liner is 0.28 m down the slide line. One 0.44 m rod would come through into the trunk. Two 0.258 m stages fit with 13 mm to spare.

**Low drag** is now the wing fully out and flat. It used to sit 7 cm lower and further back on a second arm angle; a single slide line cannot do that.

**`pose()`** in `rd_tools.py` now also moves parts that slide (`deploy_m`): keys `wing`, `thruster`, `skirt`.

**Checked.** Rendered at 0, 33, 66 and 100 % and in all three deployed positions, from the side and the rear three-quarter: nothing clips, and nothing shows when stowed. 95 nodes, 245,124 triangles.

## 2026-12-06 (second pass): wing to the tail edge, bucket seats, wheels, tint, thruster pipes

From the owner's notes on the first export and the game side's in-game renders.

**Wing.** A strip of body colour stayed behind when the wing lifted. The real wing is the whole top of the tail (Instagram photo of the raised wing, `wing_event-rear34R-raised-high.jpg`). The 10 cm shelf from the deck edge to the light bar and the upper corner returns are now part of `wing_main`, with thickness. The light bar, its black surround and the white band under it stay on the body. Same nodes; the hinge is 2 mm lower and the angles moved by 0.4° (`open_deg` 115.16 / -127.16, `low_drag_deg` 137.16 / -137.16, `air_brake_deg` 115.16 / -187.16).

**Front thrusters: a correction.** The first pass moved them inside the sill and deleted `thruster_fairing_f`, on the belief that no photo of them existed. One does (`to_Tesla-Roadster-Rocket-Nozzles_Max-Power_beffjezos.jpg`): a body-colour bullet fairing on the body side behind the front wheel with the nozzle below it. That is restored: `thruster_fairing_f` is back as an ogive, the bells stow inside it, `deploy_m` is 0.1121, and the sill ports and footwell boxes are gone.

**Rear thruster pipes.** The feed lines came out of the body and curved down into each nozzle as a chrome elbow. On the real car (Tesla's rear launch image) a black pipe runs straight up from each nozzle through the carbon shelf into the white body. Now a fixed black riser does that, with collars at the shelf; the nozzle's own pipe slides inside it when it drops, and the feed line joins the riser inside the body. `deploy_m` is unchanged at 0.1423.

**Seats.** Rebuilt as one-piece carbon buckets against `em_tesla-roadster-gallery-65-1920.jpg`, `cb_2028-tesla-roadster-interior-7.jpg`, `tes_seats.jpg` and `ae_New_Tesla_Roadster-7.jpg`: a carbon shell with a proud rim, deep side bolsters and shoulder wings in grey suede, a white centre lane, and a faceted head pad standing off the shell above the badge. Same nodes and trim extras.

**Wheels.** The spokes were flat twisted blades. They are now ridges, /\ in section, low at the rim and rising to a proud hub, so the six together read as a star. The spokes are also wider and nearly parallel, the silver edge strips are thinner and brighter, and the face is flatter. The hub is a round black cap.

**Glass.** The first tint (alpha 0.58 with a mid copper base colour) read as milky orange in the game's daylight, and the owner asked for a heavy tint. The base is now dark and almost fully metallic, so it has next to no diffuse colour and the gold comes from reflection: `glass` (0.125, 0.068, 0.030), metallic 0.92, alpha 0.90; `glass_ws` (0.11, 0.062, 0.030), metallic 0.88, alpha 0.60. Not yet checked in the game.

**Cabin, from the in-game cockpit view.** The pillar, cant rail, header, spine, hoop and B-pillar trims were hard-edged slabs in mid grey. They now have a fully rounded section, twice the samples along their length, and a dark suede (`pillar_suede` 0.036, `headliner` 0.046). The centre screen was a blank dark red: it now shows a dark map with a route, a car panel and a dock (`textures/screen_ui.png`, material `screen_ui`, base colour and emission). The gauge faces (`screen`) are near-black glass.

**Checks.** Shell check: two interior vertices are 2 mm outside the skin at the cant rail (was one at 9 mm); the rest are `body_under` flanges as before. Wing rendered in all four positions. Thrusters rendered stowed and dropped.

**Export.** 90 nodes (adds `thruster_fairing_f` back, removes none), 244,404 triangles, 8.2 MB. New material `screen_ui` and image `screen_ui`.

## 2026-12-06: interior rebuild, wing kinematics, real scale

Target: the 2026 production Roadster, Rocket trim.

**Scale.** The model was 2.6% too big (wheelbase 2.8986 against the real 2.825). The build now ends with `rd_scale.apply()`, which scales everything by 0.9746 about the ground origin. Wheelbase 2.825, track 1.6325 / 1.6763, wheel radius 0.3425 / 0.3670, tyre width 0.2875 / 0.3509, axle midpoint y -0.0707, body 4.637 × 2.068 × 1.193. Driver eye (-0.409, -0.458, 0.994).

**Cabin.** Rebuilt in `rd_cabin.py`. The pillars, cant rails, windscreen header, roof spine, hoop and B-pillar trims are solid sections that follow the shell (the build ray-casts the body and glass to place them). New: toe board, kick panels and quarter panels, suede bulkhead, a dark glass partition between cabin and trunk, a carbon trunk liner that wraps the wheel-arch tubs and the drive unit, door cards to the full door length with a liner up to the glass, seat belts, pedals further back, and a new yoke (squircle rim, shield pad, no logo, no paddles) with `lock_to_lock_deg = 180`. A last pass pulls any trim vertex that reaches the outer skin back inside it. Build order changed so the cabin is built after the floor and drive unit and can see them.

Checked by ray sweeps from the driver's eye (about 14,000 rays): looking up and down nothing but cabin is visible. To the sides and rear about 70 rays still reach the bare inside of the shell or the door edge behind the B-pillar, 4 reach the floor pan in the footwell, and 2 slip through hairline gaps at the front of the doors. None reaches the ground or the drive unit.

**Tanks.** Both rebuilt in `rd_interior.py` with a filament-wound surface (generated textures in `textures/`), aluminium polar bosses, saddles, straps, valves and thicker lines. The 400 L cabin tank lies fore-aft in the passenger seat position on two saddles and no longer cuts the dash. The trunk tank is transverse, fills the trunk, and feeds the four rear thrusters through one actuated valve and a manifold.

**Thrusters.** The four down-thrusters stow out of sight and carry `deploy_m` and `deploy_axis`. The front pair moved from the fender (where they needed a paint blister, `thruster_fairing_f`, now gone) to inside the sill between the wheel arch and the door, with a port underneath and a carbon box over each in the footwell corner. The rear pair sit above the blade and drop through ports in it.

**Wing.** The arms used to lean forward. They now swing up and over to lean back 58°, carrying the wing up and behind the tail, matching the Petersen and cut-out photos. Three positions besides stowed: high downforce, low drag (arms at 36°, wing flat) and air brake (wing at -72°). One `wing_arm_hinge` replaces `wing_arm_hinge_l/_r` and `wing_arm_base_l/_r`; `wing_pivot` is now its child and `raise_m` is 0.

**Glass.** Gold Glazed tint, from Tesla's own top-down press image: a warm copper see-through tint with a slight metallic sheen. `glass` is base colour (0.27, 0.15, 0.075), alpha 0.58, metallic 0.35; the windscreen (`glass_ws`) is (0.26, 0.15, 0.08), alpha 0.40, metallic 0.25. It was a near-opaque dark brown before.

**Removed at the owner's request.** The diagonal braces at the windscreen corners and the logo on the yoke.

**Export.** 89 nodes, 239,986 triangles (was 93 nodes, 156,718), 8.0 MB. The growth is the cabin: seats +26,000, tanks +23,000, tub +10,500, door cards +8,500, yoke +6,300.

**Render against photo.** Interior judged against `evd_1.webp`, `tes_steering-yoke.jpg` and the `cb_…interior` set; wing against `wing_petersen-photo-side-raised.jpeg` and `dtc_rear34-doors-open-wing-up-cutout.jpg`. Photo overlays for the front, rear and top were not redone at the new scale; the side overlay camera in `out/cams_side.json` is in design units.

**Not done.** See Open items in the README: paint and cabin materials, T-tops, wheel faces, overlays at the new scale.
