import assert from 'node:assert/strict';
import { readFileSync, statSync } from 'node:fs';
import { resolve } from 'node:path';

const pages = resolve('build/pages');
const root = '/roadster-racing/';
const play = root + 'play/';
const read = path => readFileSync(resolve(pages, '.' + path), 'utf8');
const landing = read(root + 'index.html');
assert.ok(landing.includes('href="' + play + '"'), 'Missing Play link');
for (const [, src] of landing.matchAll(/<script[^>]* src="([^"]+)"/g)) {
	assert.ok(src.startsWith(root), src);
	assert.ok(read(src).length > 0, src);
}

const game = read(play + 'index.html');
assert.match(game, /<canvas\b/);
assert.match(game, /href="manifest.webmanifest"/);
const manifest = JSON.parse(read(play + 'manifest.webmanifest'));
assert.equal(manifest.start_url, './');
assert.equal(manifest.scope, './');
for (const resource of ['sw.js', ...manifest.icons.map(icon => icon.src)]) {
	assert.ok(statSync(resolve(pages, '.' + play, resource)).size > 0, resource);
}
console.log('PASS  Landing page, Play route and installed game share one Pages artifact');
