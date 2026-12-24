// node tools/web/test_boot_delivery.mjs — no browser, network or game export needed.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runInNewContext } from 'node:vm';
import { gzipSync, gunzipSync } from 'node:zlib';

const names = fileURLToPath(new URL('hash_names.py', import.meta.url));
const worker = readFileSync(new URL('../../game/web/sw.js', import.meta.url), 'utf8');
const scope = 'https://example.test/phone-racer/';
const site = mkdtempSync(join(tmpdir(), 'racer-boot-'));
const read = name => readFileSync(join(site, name));
const write = (name, data) => writeFileSync(join(site, name), data);

function build() {
	const lib = 'racer_godot.1234567890abcdef.wasm';
	for (const file of ['index.wasm', 'index.side.wasm', lib]) write(file, '\0asm' + file);
	for (const file of ['index.pck', 'index.mobile.pck']) write(file, 'GDPC' + file);
	for (const file of ['index.js', 'index.audio.worklet.js', 'index.audio.position.worklet.js']) write(file, file);
	mkdirSync(join(site, 'fonts'));
	const pageFiles = ['fonts/RoadsterDisplay.ttf', 'fonts/InterTight.ttf', 'fonts/JetBrainsMono.ttf', 'roadster.png'];
	for (const file of pageFiles) write(file, file);
	write('index.html', [
		'<script src="index.js"></script><script src="config.js"></script>',
		'const GODOT_CONFIG = ' + JSON.stringify({ gdextensionLibs: [lib] }) + ';',
		JSON.stringify(pageFiles),
	].join('\n'));
	const extra = 'index.drive.1234567890abcdef.pck';
	write(extra, 'GDPCextra');
	execFileSync('python3', [names, 'finish', site, '']);
	const boot = readdirSync(site).filter(name => /\.(pck|wasm)$/.test(name) && name !== extra);
	assert.equal(boot.length, 5);
	const packed = boot.map(name => read(name + '.gz.bin'));
	assert.equal(readdirSync(site).filter(name => name.endsWith('.gz.bin')).length, 5);
	execFileSync('python3', [names, 'gzip', site]);
	for (const [i, name] of boot.entries()) {
		assert.deepEqual(read(name + '.gz.bin'), packed[i]);
		assert.deepEqual(gunzipSync(packed[i]), read(name));
	}
	return { boot, extra, lib };
}

// Use real web streams and exercise the worker's registered fetch handler. Cache
// writes consume the response, just as CacheStorage does in the browser.
function session({ storage = new Map(), decode = true, quota = false, get = name => new Response(read(name)) } = {}) {
	const handlers = {}, requests = [];
	const cache = {
		match: async url => storage.get(url)?.clone(),
		put: async (url, response) => {
			if (quota) throw new Error('quota exceeded');
			storage.set(url, new Response(await response.blob(), { headers: response.headers }));
		},
		keys: async () => [...storage.keys()].map(url => new Request(url)),
		delete: async request => storage.delete(request.url),
	};
	runInNewContext(worker, {
		URL, Response, Request, DecompressionStream: decode ? DecompressionStream : undefined,
		self: { location: new URL(scope), registration: { scope }, addEventListener: (type, fn) => { handlers[type] = fn; } },
		caches: { open: async key => { assert.equal(key, 'phone-racer-v1'); return cache; } },
		fetch: async req => {
			const name = (req.url ?? req).slice(scope.length);
			requests.push(name);
			return get(name);
		},
	});
	async function load(name) {
		const tasks = [];
		let response;
		handlers.fetch({ request: new Request(scope + name), respondWith: p => { response = p; }, waitUntil: p => tasks.push(p) });
		try {
			const r = await response;
			assert.equal(r.status, 200);
			if (name.endsWith('.wasm')) assert.equal(r.headers.get('Content-Type'), 'application/wasm');
			assert.deepEqual(Buffer.from(await r.arrayBuffer()), read(name));
		} finally {
			await Promise.all(tasks);
		}
	}
	return { storage, requests, load };
}

try {
	const { boot, extra, lib } = build();
	const cold = session();
	for (const name of boot) {
		await Promise.all([cold.load(name), cold.load(name)]);
		const cached = cold.storage.get(scope + name);
		assert.equal(cached.headers.get('Content-Type'), name.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream');
		assert.equal(cached.headers.get('Content-Length'), String(read(name).length));
	}
	assert.deepEqual(cold.requests, boot.map(name => name + '.gz.bin'));
	const warm = session({ storage: cold.storage });
	for (const name of boot) await warm.load(name);
	assert.deepEqual(warm.requests, []);
	await warm.load(extra);
	assert.deepEqual(warm.requests, [extra]);

	const old = session({ decode: false });
	await old.load(lib);
	assert.deepEqual(old.requests, [lib]);
	const full = session({ quota: true });
	await full.load(lib);
	assert.equal(full.storage.size, 0);
	assert.deepEqual(full.requests, [lib + '.gz.bin']);

	const corrupt = read(lib + '.gz.bin');
	corrupt[corrupt.length - 8] ^= 1; // Valid prefix, bad trailer CRC.
	for (const bad of [() => new Response('', { status: 404 }), () => new Response(corrupt),
		() => new Response(gzipSync('HTML error')), () => { throw new Error('connection reset'); }]) {
		const fallback = session({ get: name => name === lib ? new Response(read(lib)) : bad() });
		await Promise.all([fallback.load(lib), fallback.load(lib)]);
		await fallback.load(lib);
		assert.deepEqual(fallback.requests, [lib + '.gz.bin', lib]);
	}
	const broken = session({ get: () => new Response('HTML error') });
	await assert.rejects(broken.load(lib), /Invalid boot file/);
	assert.equal(broken.storage.size, 0);
	console.log('PASS deterministic boot compression, decoded bytes and MIME, shared requests, cache reuse, optional packs and fallbacks');
} finally {
	rmSync(site, { recursive: true, force: true });
}
