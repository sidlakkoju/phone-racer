// Run against tools/web/serve.py after building the web export.
// node tools/web/test_touch_start.mjs [http://localhost:8060]
import assert from 'node:assert/strict';
import { webkit } from 'playwright';

const site = process.argv[2] || 'http://localhost:8060';
const browser = await webkit.launch();
const errors = [];

async function launch(guard, early) {
	const page = await browser.newPage({
		viewport: { width: 852, height: 336 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true,
	});
	page.on('pageerror', (err) => errors.push(err.message));
	page.on('console', (msg) => {
		if (/SCRIPT ERROR|Parse Error|Invalid call/.test(msg.text())) errors.push(msg.text());
	});
	await page.goto(`${site}/?touch=1&pack=mobile&packs=hold&GFX_GUARD=${guard}`);
	// Simulate an available sensor. Permission handling needs a real phone.
	await page.evaluate(() => { window.phoneRacer.tilt.ok = true; });
	if (early) await page.locator('#loading #go').tap();
	await page.waitForFunction(() => window.phoneRacer.gameReady, null, { timeout: 120000 });
	if (!early) await page.locator('#ready #go').tap();
	const result = await page.evaluate(() => {
		const pr = window.phoneRacer;
		const canvas = document.querySelector('#canvas');
		return {
			ms: performance.getEntriesByName('phone-racer-menu')[0].startTime,
			canvas: [canvas.width, canvas.height], world: pr.world.split('x').map(Number),
			hidden: ['ready', 'loading', 'failed'].every((id) => document.getElementById(id).hidden),
			porsche: JSON.parse(pr.packState())['car-gt3rs'][2],
		};
	});
	console.log(`Guard ${guard}, menu at ${Math.round(result.ms)} ms, world ${result.world.join('x')}`);
	assert.equal(result.hidden, true);
	assert.equal(result.porsche, 'waiting');
	assert.deepEqual(result.canvas, [2556, 1008]);
	const scale = Math.sqrt(1920 * 1080 / (2556 * 1008)) * (guard ? 0.75 : 1);
	assert.deepEqual(result.world, result.canvas.map((n) => Math.round(n * scale)));
	assert.deepEqual(errors, []);
	await page.close();
}

try {
	await launch(0, true);
	await launch(4, false);
} finally {
	await browser.close();
}
