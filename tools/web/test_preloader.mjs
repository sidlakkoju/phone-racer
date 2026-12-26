// Exercise the exported Godot pack loader without starting WebAssembly.
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { runInNewContext } from 'node:vm';

const dir = process.argv[2] || 'build/web';
const script = readdirSync(dir).find(name => /^index\.[0-9a-f]{16}\.js$/.test(name));
assert.ok(script, 'Missing exported engine script');
const source = readFileSync(join(dir, script), 'utf8');

async function download(drops) {
	const window = {};
	const reset = new TypeError('connection reset');
	let attempts = 0;
	async function fetch() {
		if (++attempts > drops) return new Response('complete pack');
		return new Response(new ReadableStream({
			start(controller) { controller.enqueue(Uint8Array.of(1)); },
			pull(controller) { controller.error(reset); },
		}));
	}
	// Keep Godot's retry logic, skipping just the delay between attempts.
	runInNewContext(source, { window, fetch, Response, ReadableStream, setTimeout: setImmediate });
	const loading = new window.Engine().preloadFile('game.pck');
	if (drops < 4) await loading;
	else await assert.rejects(loading, error => error === reset);
	return attempts;
}

assert.equal(await download(0), 1);
assert.equal(await download(1), 2);
assert.equal(await download(3), 4);
assert.equal(await download(4), 4);
console.log('PASS  The exported pack loader recovers after a reset and gives up after four failures');
