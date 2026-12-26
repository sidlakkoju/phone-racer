// Torn foam on the thin wash. The sea and the wet sand both draw it, so the waterline
// between them doesn't show. `fine` is the noise map at p * 0.05.
float wash_foam(vec4 fine) {
	return 0.05 + 0.30 * smoothstep(0.25, 1.0, 1.0 - abs((fine.a * 0.6 + fine.b * 0.4) * 2.0 - 1.0)) * smoothstep(0.40, 0.72, fine.g);
}
