// node tools/web/test_boot_delivery.mjs — no browser, network or game export needed.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash, webcrypto } from 'node:crypto';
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

// Bytes that look the same on every run and hardly compress.
function noise(size, seed) {
	const out = Buffer.alloc(size);
	for (let i = 0, x = seed; i < size; i++) out[i] = (x = Math.imul(x, 1103515245) + 12345 >>> 0) >>> 16;
	return out;
}

// A Godot pack (version 4, offsets from the file base), as split_pck.py writes them.
function pack(files) {
	const base = 112, body = [], directory = [];
	const u32 = n => { const b = Buffer.alloc(4); b.writeUInt32LE(n); return b; };
	const u64 = n => { const b = Buffer.alloc(8); b.writeBigUInt64LE(BigInt(n)); return b; };
	const padded = (b, to) => Buffer.concat([b, Buffer.alloc((to - b.length % to) % to)]);
	let at = 0;
	for (const [name, bytes] of Object.entries(files)) {
		const path = padded(Buffer.from(name), 4), blob = padded(Buffer.from(bytes), 16);
		directory.push(u32(path.length), path, u64(at), u64(bytes.length), createHash('md5').update(bytes).digest(), u32(0));
		body.push(blob);
		at += blob.length;
	}
	const head = Buffer.concat([Buffer.from('GDPC'), ...[4, 4, 8, 0, 2].map(u32), u64(base), u64(base + at)]);
	return Buffer.concat([head, Buffer.alloc(base - head.length), ...body, u32(body.length), ...directory]);
}

// Large files are parts of their own; a and b share one.
const files = {
	'a.gd': 'extends Node\n'.repeat(20), 'b.gd': 'extends Node3D\n'.repeat(30),
	'car.scn': noise(90000, 1), 'track.scn': noise(70000, 2), 'c.gd': 'extends Car\n'.repeat(40),
	'sky.ctex': noise(120000, 3), 'tree.ctex': noise(50000, 4), 'rock.ctex': noise(40000, 5), 'z.gd': 'extends Tree\n'.repeat(50),
};

function build() {
	const lib = 'racer_godot.1234567890abcdef.wasm';
	for (const file of ['index.wasm', 'index.side.wasm', lib]) write(file, '\0asm' + file);
	write('index.pck', pack(files));
	write('index.mobile.pck', pack({ ...files, 'sky.ctex': noise(90000, 6) }));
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
	const lists = boot.filter(name => name.endsWith('.pck')).map(name => name + '.parts.json');
	assert.deepEqual(readdirSync(site).filter(name => name.endsWith('.parts.json')).sort(), [...lists].sort());
	const listed = lists.map(read);
	assert.equal(readdirSync(site).filter(name => name.endsWith('.gz.bin')).length, 5);
	execFileSync('python3', [names, 'gzip', site]);
	for (const [i, name] of boot.entries()) {
		assert.deepEqual(read(name + '.gz.bin'), packed[i]);
		assert.deepEqual(gunzipSync(packed[i]), read(name));
	}
	assert.deepEqual(lists.map(read), listed);
	return { boot, extra, lib };
}

// Another build's core pack, with its companions.
function deploy(contents, stem = 'index') {
	const data = pack(contents);
	const name = stem + '.' + createHash('sha256').update(data).digest('hex').slice(0, 16) + '.pck';
	write(name, data);
	execFileSync('python3', [names, 'gzip', site]);
	assert.deepEqual(gunzipSync(read(name + '.gz.bin')), data);
	return name;
}
const list = name => JSON.parse(read(name + '.parts.json'));

// A static server that supports Range, as GitHub Pages does.
function serve(name, headers) {
	let data;
	try { data = read(name); } catch (e) { return new Response('Not found', { status: 404 }); }
	const range = /^bytes=(\d+)-(\d+)$/.exec(headers.get('Range') || '');
	if (!range) return new Response(data);
	const [from, to] = [+range[1], +range[2]];
	return new Response(data.subarray(from, to + 1), { status: 206, headers: { 'Content-Range': `bytes ${from}-${to}/${data.length}` } });
}

// Use real web streams and exercise the worker's registered fetch handler. Cache
// writes consume the response, just as CacheStorage does in the browser.
function session({ storage = new Map(), decode = true, quota = false, get = serve, http, RequestClass = Request } = {}) {
	const handlers = {}, requests = [], ranges = [], probes = [];
	const decoder = decode === true ? DecompressionStream : decode || undefined;
	const cache = {
		match: async url => storage.get(url)?.clone(),
		put: async (url, response) => {
			// A small part list can still fit when a pack doesn't.
			if (quota && !url.endsWith('.json')) throw new Error('quota exceeded');
			storage.set(url, new Response(await response.blob(), { headers: response.headers }));
		},
		keys: async () => [...storage.keys()].map(url => new Request(url)),
		delete: async request => storage.delete(request.url),
	};
	runInNewContext(worker, {
		URL, Response, Request: RequestClass, Blob, AbortController, crypto: webcrypto, DecompressionStream: decoder,
		self: { location: new URL(scope), registration: { scope }, addEventListener: (type, fn) => { handlers[type] = fn; } },
		caches: { open: async key => { assert.equal(key, 'phone-racer-v1'); return cache; } },
		fetch: async (req, options = {}) => {
			const name = (req.url ?? req).slice(scope.length);
			if (req.cache === 'only-if-cached') {
				probes.push(name);
				assert.equal(req.mode, 'same-origin');
				assert.equal(req.redirect, 'error');
				if (!http) throw new TypeError('HTTP cache miss');
				return http(name);
			}
			const headers = new Headers(options.headers ?? req.headers);
			requests.push(name);
			if (headers.has('Range')) ranges.push(headers.get('Range'));
			return get(name, headers);
		},
	});
	async function load(name, delivered = () => {}) {
		const tasks = [];
		let response;
		handlers.fetch({ request: new Request(scope + name), respondWith: p => { response = p; }, waitUntil: p => tasks.push(p) });
		try {
			const r = await response;
			assert.equal(r.status, 200);
			if (name.endsWith('.wasm')) assert.equal(r.headers.get('Content-Type'), 'application/wasm');
			assert.deepEqual(Buffer.from(await r.arrayBuffer()), read(name));
			delivered();
		} finally {
			await Promise.all(tasks);
		}
	}
	return { storage, requests, ranges, probes, load };
}

// Constructed responses have no URL. A browser HTTP cache hit has the original URL.
const raw = (name, body = read(name), init) => Object.defineProperty(new Response(body, init), 'url', { value: scope + name });

try {
	const { boot, extra, lib } = build();
	const cold = session();
	for (const name of boot) {
		await Promise.all([cold.load(name), cold.load(name)]);
		const cached = cold.storage.get(scope + name);
		assert.equal(cached.headers.get('Content-Type'), name.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream');
		assert.equal(cached.headers.get('Content-Length'), String(read(name).length));
	}
	// The core packs' part lists come after the packs are kept, one request each.
	assert.deepEqual(cold.requests, boot.flatMap(name => name.endsWith('.pck') ? [name + '.gz.bin', name + '.parts.json'] : [name + '.gz.bin']));
	assert.deepEqual(cold.probes, boot);
	assert.deepEqual(cold.ranges, []);
	const warm = session({ storage: cold.storage });
	for (const name of boot) await warm.load(name);
	assert.deepEqual(warm.requests, []);
	await warm.load(extra);
	assert.deepEqual(warm.requests, [extra]);
	assert.deepEqual(warm.probes, []);

	// The first page fetched the originals before the worker claimed it. The
	// repeat should only need the part lists, even for simultaneous requests.
	const late = session({ http: name => raw(name, read(name), { headers: { 'Content-Encoding': 'gzip', 'Content-Length': '123' } }) });
	for (const name of boot) {
		await Promise.all([late.load(name), late.load(name)]);
		const cached = late.storage.get(scope + name);
		assert.equal(cached.headers.get('Content-Length'), String(read(name).length));
		assert.equal(cached.headers.has('Content-Encoding'), false);
		await late.load(name);
	}
	assert.deepEqual(late.probes, boot);
	assert.deepEqual(late.requests, boot.filter(name => name.endsWith('.pck')).map(name => name + '.parts.json'));

	// A miss can reject or return 504. Reject partial, wrong-version and corrupt
	// hits too, so the usual gzip download still gets and keeps the right bytes.
	for (const http of [
		() => raw(lib, '', { status: 504 }),
		() => raw(lib, read(lib).subarray(0, 5), { status: 206 }),
		() => raw('racer_godot.0000000000000000.wasm', '\0asmold'),
		() => raw(lib, 'HTML error'),
		() => raw(lib, new ReadableStream({ start(c) { c.error(new Error('unreadable')); } })),
	]) {
		const retry = session({ http });
		await retry.load(lib);
		await retry.load(lib);
		assert.deepEqual(retry.probes, [lib]);
		assert.deepEqual(retry.requests, [lib + '.gz.bin']);
	}

	// Some browsers ignore an unknown option instead of throwing. A probe
	// there would send a real request ahead of the compact file.
	const unsupported = session({ RequestClass: class extends Request { get cache() { return undefined; } } });
	await unsupported.load(lib);
	assert.deepEqual(unsupported.probes, []);
	assert.deepEqual(unsupported.requests, [lib + '.gz.bin']);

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

	// A deploy that changes two scripts (one part each, with their neighbours), two
	// textures side by side and the directory at the end.
	const before = deploy(files);
	const changed = { ...files, 'b.gd': 'extends Node2D\n'.repeat(31), 'tree.ctex': noise(52000, 7), 'rock.ctex': noise(41000, 8) };
	const after = deploy(changed);
	const cached = async (name = before) => {
		const first = session();
		await first.load(name);
		return first.storage;
	};
	const kept = storage => [...storage.keys()].map(url => url.slice(scope.length)).sort();
	const both = name => [name, name + '.parts.json'];
	const whole = [after + '.gz.bin'];
	const hashes = new Set(list(before).parts.map(part => part[2]));
	const expected = [];
	let at = 10, end;
	for (const [, size, hash] of list(after).parts) {
		if (!hashes.has(hash)) {
			if (end === at) expected.pop();
			else expected.from = at;
			end = at + size;
			expected.push(`bytes=${expected.from}-${end - 1}`);
		}
		at += size;
	}
	assert.equal(expected.length, 2);
	assert.equal(at + 10, read(after + '.gz.bin').length);

	const update = session({ storage: await cached() });
	await Promise.all([update.load(after), update.load(after)]);
	assert.deepEqual(update.requests, [after + '.parts.json', after + '.gz.bin', after + '.gz.bin']);
	assert.deepEqual(update.ranges, [...expected]);
	assert.deepEqual(kept(update.storage), both(after));
	assert.deepEqual(Buffer.from(await update.storage.get(scope + after).clone().arrayBuffer()), read(after));
	assert.deepEqual(await update.storage.get(scope + after + '.parts.json').clone().json(), list(after));
	const again = session({ storage: update.storage });
	await again.load(after);
	assert.deepEqual(again.requests, []);

	// The mobile pack is another file: neither replaces the other.
	const mobile = boot.find(name => name.startsWith('index.mobile.'));
	const two = session({ storage: update.storage });
	await two.load(mobile);
	assert.deepEqual(two.ranges, []);
	assert.deepEqual(kept(two.storage), [...both(after), ...both(mobile)].sort());

	// Most of the pack changed: one request for all of it.
	const rebuilt = deploy({ ...changed, 'car.scn': noise(90000, 9), 'sky.ctex': noise(120000, 10) });
	const most = session({ storage: await cached() });
	await most.load(rebuilt);
	assert.deepEqual(most.ranges, []);
	assert.deepEqual(most.requests, [rebuilt + '.parts.json', rebuilt + '.gz.bin', rebuilt + '.parts.json']);
	assert.deepEqual(kept(most.storage), both(rebuilt));

	// Out of space: the game loads, and what was kept stays.
	const noSpace = session({ storage: await cached(), quota: true });
	await noSpace.load(after);
	assert.deepEqual(noSpace.ranges, [...expected]);
	assert.deepEqual(kept(noSpace.storage), both(before));

	// Whatever is wrong with the parts, the page gets the right bytes from the whole
	// file, and only those are kept.
	const isList = name => name === after + '.parts.json';
	const onRange = make => (name, headers) => headers.has('Range') ? make(serve(name, headers), name, headers) : serve(name, headers);
	const onList = make => (name, headers) => isList(name) ? make() : serve(name, headers);
	const altered = change => onList(() => { const l = list(after); change(l); return new Response(JSON.stringify(l)); });
	const body = async (response, change, headers = response.headers) => new Response(change(Buffer.from(await response.arrayBuffer())), { status: 206, headers });
	const flip = b => { b[b.length >> 1] ^= 1; return b; };
	const twice = gzipSync(read(after + '.gz.bin')); // what Pages sends clients that accept gzip
	const bad = {
		'missing list': onList(() => new Response('', { status: 404 })),
		'list error': onList(() => new Response('', { status: 503 })),
		'list is a page': onList(() => new Response('<html>')),
		'truncated list': onList(() => new Response(read(after + '.parts.json').subarray(0, 300))),
		'empty list': onList(() => new Response('{"size":0,"parts":[]}')),
		'list with a wrong total': altered(l => { l.size++; }),
		'list with a wrong hash': altered(l => { l.parts[0][2] = '0'.repeat(32); }),
		'list with a wrong raw size': altered(l => { l.parts[0][0] += 16; l.size += 16; }),
		'list with a wrong packed size': altered(l => { l.parts[0][1]++; }),
		'list missing a part': altered(l => { l.size -= l.parts.splice(1, 1)[0][0]; }),
		'404 range': onRange(() => new Response('', { status: 404 })),
		'one range fails': onRange((r, name, headers) => headers.get('Range') === expected[1] ? new Response('', { status: 503 }) : r),
		'connection reset': onRange(() => { throw new Error('connection reset'); }),
		'truncated range': onRange(r => body(r, b => b.subarray(0, -9))),
		'altered range': onRange(r => body(r, flip)),
		'zeros for a range': onRange(r => body(r, b => b.fill(0))),
		'200 for a range': onRange((r, name) => new Response(read(name))),
		'no Content-Range': onRange(r => body(r, b => b, {})),
		'another Content-Range': onRange(r => body(r, b => b, { 'Content-Range': 'bytes 0-99/100' })),
		'range of a gzipped gzip': onRange((r, name, headers) => {
			const [from, to] = headers.get('Range').slice(6).split('-').map(Number);
			return new Response(twice.subarray(from, to + 1), { status: 206, headers: { 'Content-Range': `bytes ${from}-${to}/${twice.length}` } });
		}),
		'range of a gzipped gzip with the plain Content-Range': onRange((r, name, headers) => {
			const [from, to] = headers.get('Range').slice(6).split('-').map(Number);
			return body(r, () => twice.subarray(from, to + 1));
		}),
	};
	for (const [what, get] of Object.entries(bad)) {
		const s = session({ storage: await cached(), get });
		await Promise.all([s.load(after), s.load(after)]).catch(e => { throw new Error(what, { cause: e }); });
		assert.equal(s.requests.length - s.ranges.length - s.requests.filter(isList).length, 1, what); // one whole file
		assert.deepEqual(Buffer.from(await s.storage.get(scope + after).clone().arrayBuffer()), read(after), what);
		assert.deepEqual(kept(s.storage).filter(name => name !== after + '.parts.json'), [after], what);
		// A list that is wrong, or was never there, costs the next deploy a whole file and nothing else.
		const next = session({ storage: s.storage });
		await next.load(rebuilt);
		assert.deepEqual(kept(next.storage), both(rebuilt), what);
	}

	// The same for what is wrong on this device.
	async function local(change, { decode, ranges = [] } = {}) {
		const storage = await cached();
		await change(storage);
		const s = session({ storage, decode });
		await s.load(after);
		assert.deepEqual(s.ranges, ranges);
		assert.deepEqual(s.requests.filter(name => !isList(name)).slice(ranges.length), whole);
		assert.deepEqual(kept(storage), both(after));
	}
	const replace = (name, bytes) => storage => storage.set(scope + name, new Response(bytes));
	await local(replace(before, flip(read(before))), { ranges: expected.slice() });
	await local(replace(before, read(before).subarray(0, -16)));
	await local(replace(before + '.parts.json', '{'));
	await local(replace(before + '.parts.json', '{}'));
	await local(storage => storage.delete(scope + before + '.parts.json'));
	await local(storage => storage.delete(scope + before));
	await local(() => {}, { decode: class { constructor(format) { if (format !== 'gzip') throw new TypeError(format); return new DecompressionStream(format); } } });
	// Without any decompression, the raw file, as before.
	const plain = session({ storage: await cached(), decode: false });
	await plain.load(after);
	assert.deepEqual(plain.requests.filter(name => !isList(name)), [after]);

	// The pack doesn't wait for its list, and a visit that finds the pack asks for nothing.
	const storage = new Map();
	let answer, done;
	const slow = session({ storage, get: (name, headers) => isList(name) ? new Promise(resolve => { answer = resolve; }) : serve(name, headers) });
	const loaded = slow.load(after, () => { done = true; });
	while (!answer || !done) await new Promise(resolve => setTimeout(resolve, 5));
	answer(new Response('', { status: 404 })); // as from an older deployment
	await loaded;
	assert.deepEqual(kept(storage), [after]);
	const noList = session({ storage });
	await noList.load(after);
	assert.deepEqual(noList.requests, []);
	console.log('PASS deterministic boot compression, decoded bytes and MIME, shared requests, cache reuse, optional packs, changed parts only and fallbacks');
} finally {
	rmSync(site, { recursive: true, force: true });
}
