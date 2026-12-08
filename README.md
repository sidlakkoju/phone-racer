# Evidence for claude/tunnel-audio

Each `clips/*_ab.mp3` is the same moment twice: tunnel sound off (before), 0.6 s of silence, then on (after).
`*_before.mp3` and `*_after.mp3` are the halves. `spec/*.png` are spectrograms of the `_ab` clips on one shared scale.

| Clip | Source | Where the structure is |
|---|---|---|
| own_chase_figure8_tunnel | offline lap render, chase view, figure-eight (32 m tunnel, ~195 km/h) | ~3.5-4.2 s |
| own_cockpit_figure8_tunnel | same, cockpit view | ~3.5-4.2 s |
| own_chase_trefoil_tunnel1 | offline lap render, trefoil, first tunnel | ~3.0-3.9 s |
| own_cockpit_trefoil_tunnel1 | same, cockpit view | ~3.0-3.9 s |
| own_chase_trefoil_bridge | offline lap render, trefoil, arch bridge (subtle: ~+2 dB at 2-8 kHz for ~0.4 s) | ~3.2-3.5 s |
| own_chase_trefoil_tunnel2 | offline lap render, trefoil, second tunnel | ~3.0-4.2 s |
| live_chase_with_opponents | live real-time capture of the Master bus, chase view, 5 AI opponents | tunnel at ~3.5-4.2 s |
| live_cockpit_with_opponents | same, cockpit view | ~3.5-4.2 s |
| opponent_in_tunnel_heard_outside | live capture of the Opponents bus while an opponent drives through the tunnel and the player is outside | ~3.3-4.0 s |

Live captures are two separate real-time runs, so the opponents' positions differ slightly between before and after.
`bands_reference_vs_game.png` compares the octave-band change in real recordings (inside minus outside) with the game (on minus off).
