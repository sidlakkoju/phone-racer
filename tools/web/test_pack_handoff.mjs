// Exercise a release export's real preload queue and start sequence, without WebAssembly.
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { runInNewContext } from 'node:vm';

const dir = process.argv[2] || 'build/web';
const loader = readdirSync(dir).find(name => /^index\.[a-f0-9]{16}\.js$/.test(name));
const window = {};
const content = Uint8Array.of(71, 68, 80, 67);
let fetched;
class TrackedResponse extends Response {
	async arrayBuffer() {
		fetched = await super.arrayBuffer();
		return fetched;
	}
}
runInNewContext(readFileSync(join(dir, loader), 'utf8'), {
	window, ArrayBuffer, Uint8Array, ReadableStream, Response: TrackedResponse,
	fetch: async () => new Response(content),
});

async function boot(mainPack, exposeFS = true) {
	const events = [];
	const engine = new window.Engine({ mainPack });
	engine.init = async () => {};
	engine.config.getGodotConfig = () => ({});
	engine.rtenv = {
		initConfig() { events.push('config'); },
		callMain(args) { events.push(args[1]); },
		copyToFS(path, bytes) { events.push(['copy', path, bytes]); },
		FS: exposeFS && {
			writeFile(path, bytes, options) {
				assert.equal(options.canOwn, true);
				assert.equal(bytes.buffer, fetched);
				assert.deepEqual(bytes, content);
				events.push(['own', path]);
			},
		},
	};

	// A buffer passed by the caller must be copied even if its destination is the core pack.
	const buffer = content.slice().buffer;
	const view = content.subarray(1);
	await engine.preloadFile(buffer, mainPack);
	await engine.preloadFile(view, mainPack);
	await engine.preloadFile('other.pck');
	const other = fetched;
	await engine.preloadFile('alias.pck', mainPack);
	const alias = fetched;
	await engine.startGame();
	engine.copyToFS(mainPack, buffer);
	assert.deepEqual(events, [
		'config', ['copy', mainPack, buffer], ['copy', mainPack, view], ['copy', 'other.pck', other],
		['copy', mainPack, alias],
		exposeFS && !mainPack.includes('/') ? ['own', mainPack] : ['copy', mainPack, fetched],
		mainPack, ['copy', mainPack, buffer],
	]);
}

await boot('index.1234567890abcdef.pck');
await boot('index.mobile.1234567890abcdef.pck');
await boot('dir/game.pck');
await boot('game.pck', false);
console.log('PASS  Only the downloaded core pack gives its buffer to MEMFS before callMain');
