// Exercise the exported engine, including bindings that only exist on WebGL.
// Run against the built site. A successful headless export alone cannot
// catch a missing Godot method or a script parse failure in the browser.
import { chromium } from 'playwright';

const site = process.argv[2] || 'http://127.0.0.1:8060';
const browser = await chromium.launch({
	channel: 'chrome',
	args: ['--enable-unsafe-swiftshader', '--use-angle=swiftshader'],
});
try {
	// Small, because CI draws it in software.
	const page = await browser.newPage({ viewport: { width: 480, height: 270 } });
	const failed = new Promise((_, reject) => {
		page.on('pageerror', reject);
		page.on('crash', () => reject(new Error('Web game crashed on startup')));
		page.on('console', message => {
			const text = message.text();
			if (/SCRIPT ERROR:|SHADER ERROR:|\[panic |Aborted\(|RuntimeError:|WebGL.*CONTEXT_LOST/i.test(text)) {
				reject(new Error(text));
			}
		});
	});
	const boot = async () => {
		await page.goto(site + '/?touch=0');
		await page.waitForFunction(() => window.phoneRacer?.gameReady, null, { timeout: 180000 });
	};
	await Promise.race([boot(), failed]);
	console.log('PASS  Exported game reached the car menu in Chrome');
	// A normal close waits 6 to 8 s for the game's frame. On exit Playwright kills Chrome.
	process.exit(0);
} finally {
	await browser.close();
}
