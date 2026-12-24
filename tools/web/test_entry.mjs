// Exercise the actual entry script without a browser or a Godot export.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const shell = readFileSync(new URL('../../game/web/shell.html', import.meta.url), 'utf8');
const [, script] = shell.match(/<script id="web-entry">([\s\S]*?)<\/script>/);
const game = 'https://sidlakkoju.github.io/phone-racer/';

function visit(href, { embedded = false, display = 'browser', standalone = false } = {}) {
	const window = {};
	window.top = embedded ? {} : window;
	const document = { documentElement: { hidden: false } };
	const redirects = [];
	runInNewContext(script, {
		window, document, navigator: { standalone },
		location: { href, replace: path => redirects.push(new URL(path, href).href) },
		matchMedia: query => ({ matches: query === `(display-mode: ${display})` }),
	});
	assert.equal(document.documentElement.hidden, redirects.length > 0, href);
	return redirects;
}

assert.deepEqual(visit(game), ['https://sidlakkoju.github.io/roadster-racing/']);
for (const href of [
	game + 'index.html', game + '?touch=1', game + '#race',
	game + '?signal=wss%3A%2F%2Fexample.org#pair',
	'http://localhost:8060/', 'https://example.org/phone-racer/',
]) assert.deepEqual(visit(href), [], href);
assert.deepEqual(visit(game, { embedded: true }), []);
assert.deepEqual(visit(game + 'index.html?touch=0#race', { embedded: true }), []);
assert.deepEqual(visit(game, { standalone: true }), []);
for (const display of ['fullscreen', 'standalone', 'minimal-ui']) {
	assert.deepEqual(visit(game, { display }), [], display);
}
console.log('PASS  Web entry redirects only the bare public bookmark');
