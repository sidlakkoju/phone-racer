# Roadster model log

Newest first. Dimensions are metres at real scale.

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
