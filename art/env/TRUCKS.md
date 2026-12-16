# Paddock transporters

`scripts/build_trucks.py` builds the cab-over race transporters used by all three
paddock sizes. The tractor and trailer have five axles, a raked windshield,
rounded cab corners, wheel arches, profiled tyres, recessed rims, mirrors,
wipers, projector headlights, access steps, a fifth wheel, storage lockers,
landing legs and rear door hardware.

The existing 16.2 × 2.55 × 4 m parking and collision envelope is retained.
Tyres meet the paving at Z=0.065 m. Mirrors extend beyond the body envelope;
they are cosmetic, like the previous trucks' deployed steps. No placement or
collision code changes are needed.

The authored `transporter_albedo.jpg` and `transporter_orm.jpg` atlases are
512 × 512 pixels each. One `env_transporter` surface per paddock shares paint,
rubber, glass, alloy and lens finishes. The parked lamps are non-emissive.
Vertex colours carry baked ambient occlusion, using the existing furniture
shader and lighting. No downloaded assets are used.

Rebuild the three GLBs and replace only the paddock collections in the editable
`buildings.blend` and `venues.blend` sources:

```sh
blender -b --factory-startup --python art/env/scripts/build_trucks.py
PHONE_RACER_PORT=0 godot --headless --path game --import
```

`build_buildings.py` and `build_venues.py` also use this truck builder and its
shared material. Rebuilding all buildings after this command keeps the trucks.

All three LODs retain the cab, glazing, livery and five pairs of wheels. LOD1
reduces tyre segments and removes wheel bolts and tread grooves. LOD2 removes
small hardware while preserving the vehicle silhouette. Complete paddock
triangle counts, including the surrounding buildings and furnishings:

| Asset | LOD0 | LOD1 | LOD2 |
| --- | ---: | ---: | ---: |
| paddock | 112,120 | 38,216 | 12,616 |
| paddock_m | 91,130 | 31,344 | 10,290 |
| paddock_s | 46,616 | 16,362 | 5,310 |

Capture matching front, side, rear and yard views in the actual game:

```sh
OUT=/tmp/truck-shots VENUE=L ONLY=truck WINDOWED=1 RES=1600x1000 \
  PHONE_RACER_PORT=0 PHONE_RACER_NO_SAVE=1 godot --path game \
  --script res://tests/truck_shots.gd
```

`VENUE=M` and `VENUE=S` exercise the smaller paddocks. `PRESETS=0,1,2` captures
sunny, golden and night lighting. `TRUCK_LOD=0|1|2` forces a detail level for
close inspection. Use a real window or the virtual compositor
described in `CONTRIBUTING.md`.
