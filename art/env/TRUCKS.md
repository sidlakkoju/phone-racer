# Monkey Racing paddock transporters

`scripts/build_trucks.py` builds the cab-over race transporters used by all three
paddock sizes. `scripts/truck_cab.py` defines the high sleeper cab: squared roof,
projecting visor, bowed windshield, tiered grille, swept lamp housings and a
sculpted white bumper. Rounded door windows open onto a modelled dashboard,
steering wheel, seats and sleeper curtain. The design follows the proportions of
the supplied European cab-over reference, with an original manufacturer badge and the track’s Monkey Racing team livery.

The tractor and trailer retain five axles. The tyres have rounded shoulders,
recessed tread grooves, dual drive wheels, perforated dished rims and lug nuts.
Mirrors, wipers, access steps, fuel tanks, a fifth wheel, storage lockers, landing
legs and rear door hardware complete the vehicle.

The existing 16.2 × 2.55 × 4 m parking and collision envelope is retained.
Tyres meet the paving at Z=0.065 m. Mirrors extend beyond the body envelope;
they are cosmetic, like the previous trucks' deployed steps. No placement or
collision code changes are needed.

The authored `transporter_albedo.jpg` and `transporter_orm.jpg` atlases are
1024 × 512 pixels each. One shared `env_transporter` surface per paddock supplies
paint, rubber, alloy, cloth and lens finishes. Its furniture shader adds a clear
coat to the paint; vertex colours carry baked ambient occlusion. A second shared
`env_transporter_glass` surface provides tinted, reflective transparent glazing
at LOD0 and LOD1. LOD2 uses opaque glass and omits the interior. Parked lamps are
non-emissive. The existing track sign atlas supplies the Monkey Racing wordmark;
`bichon.py` supplies its pixel mascot. Lavender and plum match `brand_art.py`.
Team graphics remain visible at all three LODs. No downloaded assets are used.

Rebuild the three GLBs and replace only the paddock collections in the editable
`buildings.blend` and `venues.blend` sources:

```sh
blender -b --factory-startup --python-exit-code 1 --python art/env/scripts/build_trucks.py
PHONE_RACER_PORT=0 godot --headless --path game --import
```

`ENV_ASSETS=paddock` restricts the rebuild to one asset for iteration.
`build_buildings.py` and `build_venues.py` also use this truck builder and its
shared materials. Rebuilding all buildings after this command keeps the trucks.

All three LODs retain the cab silhouette, grille tiers, livery and five pairs of
wheels. LOD1 reduces curved surface segments and removes lettering, wheel bolts
and tread grooves. LOD2 removes the interior, mirrors and small hardware.
Complete paddock triangle counts, including buildings and furnishings:

| Asset | LOD0 | LOD1 | LOD2 |
| --- | ---: | ---: | ---: |
| paddock | 237,320 | 81,756 | 26,676 |
| paddock_m | 191,290 | 66,176 | 21,538 |
| paddock_s | 96,696 | 33,778 | 10,934 |

Capture matching front, cab close-up, side, rear and yard views in the actual game:

```sh
OUT=/tmp/truck-shots VENUE=L ONLY=truck WINDOWED=1 RES=1600x1000 \
  PHONE_RACER_PORT=0 PHONE_RACER_NO_SAVE=1 godot --path game \
  --script res://tests/truck_shots.gd
```

`VENUE=M` and `VENUE=S` exercise the smaller paddocks. `PRESETS=0,1,2` captures
sunny, golden and night lighting. `TRUCK_LOD=0|1|2` forces a detail level for
close inspection. Use a real window or the virtual compositor
described in `CONTRIBUTING.md`.
