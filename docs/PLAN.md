# Roadster Racing plan

A sim-cade racing game for the Mac (M1 Max) with an iPhone 18 Pro Max as the controller.

## Decisions so far

- Engine: Godot 4.8 stable (GDScript, Jolt physics, 120 Hz physics tick).
- Controller: native Swift app, UDP over Wi-Fi, full state in every packet.
- Gears: automatic only for now. Both thumbs are on throttle and brake, so there is nothing free for paddles.
- Art style: decided after the driving feels good. Until then the car is a grey box with visible wheels, and the visual mesh stays separate from the physics body.
- Races and AI opponents: built once physics, controller, sound and haptics felt right. AI drives the identical car through the same inputs, with five skill levels and no catch-up help.
- Signing: free Apple ID signing (builds expire after 7 days).

## Build order

0. Controller spike: phone sends tilt, throttle and brake; Godot shows steering and latency/jitter. Done.
1. Raycast car, chase camera, debug HUD and reset, tuned with the phone. Done.
2. Engine audio and haptics. Done.
3. Grey-box track and lap timing. Done.
4. AI racers: racing line, planner and controller, race structure, five skill levels. Done; tune by playing against them. Open: more overtaking after lap 1 (races are still somewhat processional).
5. Opponent audio, contact sounds, tire marks.
6. Solo skill chains: drift, airtime, speed traps.
7. One polished track and visual polish.

## Later ideas

- USB link via usbmuxd (TCP over the cable) if Wi-Fi jitter is a problem.
- Manual shifting with a gesture that does not lift a thumb off the pedals.
