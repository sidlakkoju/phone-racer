# 911 GT3 RS handling and active aero

The 992 GT3 RS uses one actuator in the [Rust simulation](../../sim/core/src/aero.rs). Every physics tick it moves the front flaps and upper rear wing together. The renderer uses the same position as the force calculation. The main wing stays fixed. Rewind captures the actuator in mid-stroke.

## Driving in Auto

- **Accelerate down a straight.** DRS opens above 100 km/h, 95% throttle and 5,500 rpm, with no brake input, less than 0.9 g of lateral acceleration and less than 10% steering input. The flat wing trades tyre load for lower drag.
- **Lift or turn in.** The flaps return to high downforce. Steering can close DRS before yaw builds up. The controller also checks both lateral force per unit mass and speed times yaw rate.
- **Brake hard.** Above 100 km/h, more than 65% brake input calls for maximum angle. The surfaces pass through high downforce on their way to the air brake. Releasing the brake can reverse the stroke immediately.
- **Slow down.** The surfaces flatten below 60 km/h. They deploy above 80 km/h, or earlier above 60 km/h if braking at more than half pedal. This gap prevents repeated opening and closing at one speed.

The [Porsche press kit, pp. 8–9](https://newsroom.porsche.com/dam/jcr%3A46a23375-e7ee-4507-a577-d9761b784d33/992%20911%20GT3%20RS%20Press%20Kit%201.pdf#page=8) describes the linked surfaces, automatic DRS and emergency air brake. [Excellence](https://www.excellence-mag.com/issues/299/articles/992-gt3-gt3-rs-aero-tech) reports the RPM and lateral acceleration thresholds. The steering guard, braking thresholds, low-speed behaviour and 0.30 s full stroke are simulation choices. The rig reaches high downforce 19° into its 34° stroke.

The car controls also let you hold any position for comparison. With **Low drag** locked, even a hard stop keeps the flaps flat. Select **Auto** to restore automatic braking and cornering behaviour. The parked preview moves the mechanism without stepping the car.

## Calibration

[Porsche specifies](https://newsroom.porsche.com/en/2022/products/porsche-911-gt3-rs-world-premiere-29177.html) 409 kgf of downforce at 200 km/h and 860 kgf at 285 km/h. The tuning panel sets the high-downforce reference at 200 km/h. The default 123 kgf front and 286 kgf rear approximate the [reported 30/70 balance](https://www.pistonheads.com/news/ph-driven/2023-porsche-911-gt3-rs-992--ph-review/46281).

Both axle forces scale with speed squared. Ride height, pitch and traffic wake affect each axle separately. The controller trims total load to 860 kgf at stock settings, preserving the resulting balance. Changing the reference load scales the ceiling proportionally. The forces act at the axles, so the suspension and tyres determine the change in grip. Drag and downforce interpolate with actual flap travel.

| Position | Load relative to high | Approximate drag area at stock settings |
| --- | ---: | ---: |
| Flat | 36% | 0.87 m² |
| High downforce | 100% | 1.02 m² |
| Air brake | 100% | 1.30 m² |

These are estimates. The model treats the 306 kgf low-drag figure in [Excellence](https://www.excellence-mag.com/issues/299/articles/992-gt3-gt3-rs-aero-tech) as comparable to 860 kgf at peak load. The article does not give a reference speed. The flat drag area is close to Porsche's 0.862 m². The high setting adds 42% of the wing contribution to drag, calibrated against [Car and Driver's 177 mph high and 183 mph low figures](https://www.caranddriver.com/reviews/a44903120/2023-porsche-911-gt3-rs-test/). The air brake adds a further 80% of that original wing contribution while retaining high downforce. No factory air-brake drag map was available.

The [technical data sheet](https://newsroom.porsche.com/dam/jcr%3A1d390f77-93c3-49c0-89c7-634f5f02b26a/S22_3515_en.pdf) gives 465 Nm at 6,300 rpm, 386 kW at 8,500 rpm and a 9,000 rpm limit. The existing seven PDK ratios, 4.27 final drive and 1,450 kg DIN mass match that sheet. The torque table approximates the shape of the [stock Akrapovič dyno trace](https://www.rsm-performance.cz/data/katalog/produkty/893_performance_graph_cz.pdf#page=1), scaled to the factory peaks with extrapolated ends. Keep the Rust and Godot tables in sync.

## Verification

Run `cargo test -p racer_core --test gt3rs -- --nocapture` from `sim/`. The 120 Hz flat-road tests settle the suspension, check wake and axle loads, hold 200 km/h during a steering sweep, and compare stops beginning with the wing flat. The full-throttle test runs for 100 seconds. The [Godot test](../../game/tests/gt3rs_test.gd) checks the native bridge, the actual hinges, manual overrides and rewind with ride sensitivity disabled to isolate the mechanism.

The AI uses the same moving aero as the player. The line planner estimates steady full-throttle drag by speed and gear. It budgets for high downforce during braking because the air brake takes time to deploy. Recheck the GT3 RS racing line and grip table after changing the calibration.
