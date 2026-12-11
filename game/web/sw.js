// The web version's service worker (registered by shell.html), so a visit after the
// first loads the game from this device instead of downloading it again.
//
// tools/build_web.sh names the big files after their content (index.<hash>.pck,
// index.<hash>.wasm, racer_godot.<hash>.wasm...), so a name always means the same
// bytes: those come from the cache when it has them and are fetched and kept when
// it doesn't. Everything else (the page, the manifest, icons) goes to the network
// first, revalidating past the HTTP cache, so a new deploy shows on the next load;
// the cache only answers for those when the network can't.
//
// Keeping a hashed file drops the older copies of the same file (index.<old>.pck),
// so the cache holds one build. Changing how this worker caches? Bump VERSION:
// the next activation deletes the caches of older versions.
const VERSION = 1;
const CACHE = 'phone-racer-v' + VERSION;
// Caches are per origin, and other projects may share this one (github.io): only
// touch our own.
const PREFIX = 'phone-racer-v';
const HASHED = /\.[0-9a-f]{16}\./;

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('activate', (event) => {
	event.waitUntil((async () => {
		for (const name of await caches.keys()) {
			if (name.startsWith(PREFIX) && name !== CACHE) await caches.delete(name);
		}
		await self.clients.claim();
	})());
});

// index.<hash>.side.wasm -> index.side.wasm: the file a hashed name is a version of.
// The texture packs (index.pck, index.mobile.pck, index.etc2.pck) are one family: a
// device uses one of them, so keeping a pack drops any other (a device that moves
// to another pack would otherwise keep the old one's 100+ MB).
function family(url) {
	const path = new URL(url).pathname;
	const slash = path.lastIndexOf('/') + 1;
	const name = path.slice(slash).replace(HASHED, '.');
	return path.slice(0, slash) + (/^index\.(mobile\.|etc2\.)?pck$/.test(name) ? 'index.pck' : name);
}

async function keep(cache, url, response) {
	try {
		await cache.put(url, response);
	} catch (e) {
		return; // out of space, or the download broke off: the older copies stay
	}
	if (!HASHED.test(new URL(url).pathname)) return;
	const mine = family(url);
	for (const old of await cache.keys()) {
		if (old.url !== url && HASHED.test(new URL(old.url).pathname) && family(old.url) === mine) await cache.delete(old);
	}
}

async function cacheFirst(event) {
	const url = event.request.url;
	const cache = await caches.open(CACHE);
	const hit = await cache.match(url, { ignoreVary: true });
	if (hit) return hit;
	const response = await fetch(event.request);
	if (response.status === 200) event.waitUntil(keep(cache, url, response.clone()));
	return response;
}

async function networkFirst(event) {
	const request = event.request;
	const cache = await caches.open(CACHE);
	// The page is kept under its address without the query (?pack=, ?touch=).
	const key = request.mode === 'navigate' ? request.url.split(/[?#]/)[0] : request.url;
	try {
		const response = await fetch(new Request(request, { cache: 'no-cache' }));
		if (response.status === 200) event.waitUntil(keep(cache, key, response.clone()));
		return response;
	} catch (e) {
		const hit = await cache.match(key, { ignoreVary: true, ignoreSearch: request.mode === 'navigate' });
		if (hit) return hit;
		throw e;
	}
}

self.addEventListener('fetch', (event) => {
	const request = event.request;
	if (request.method !== 'GET' || request.headers.has('range')) return;
	const url = new URL(request.url);
	if (url.origin !== self.location.origin || !url.pathname.startsWith(new URL(self.registration.scope).pathname)) return;
	if (url.pathname.endsWith('/sw.js')) return;
	event.respondWith(HASHED.test(url.pathname) && !url.search ? cacheFirst(event) : networkFirst(event));
});
