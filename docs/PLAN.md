# Phone Racer plan

A sim-cade racing game for the Mac (M1 Max) with an iPhone 18 Pro Max as the controller.

## Decisions so far

- Engine: Godot 4.7 (GDScript, Jolt physics, 120 Hz physics tick).
- Controller: native Swift app, UDP over Wi-Fi, full state in every packet.
- Gears: automatic only for now. Both thumbs are on throttle and brake, so there is nothing free for paddles.
- Art style: decided after the driving feels good. Until then the car is a grey box with visible wheels, and the visual mesh stays separate from the physics body.
- Races and AI opponents: after physics and controller feel are solid.
- Signing: free Apple ID signing (builds expire after 7 days).

## Build order

0. Controller spike: phone sends tilt, throttle and brake; Godot shows steering and latency/jitter. Done.
1. Raycast car, chase camera, debug HUD and reset, tuned with the phone. In progress: sandbox built, needs tuning by feel. Automatic gearbox and assists landed early.
2. Engine audio, assist tuning (stability control), tire marks.
3. Haptics feedback channel.
4. Grey-box track and lap timing.
5. Solo skill chains: drift, airtime, speed traps.
6. Traffic, then near-miss and overtake scoring.
7. One polished track and visual polish.

## Later ideas

- USB link via usbmuxd (TCP over the cable) if Wi-Fi jitter is a problem.
- Manual shifting with a gesture that does not lift a thumb off the pedals.
