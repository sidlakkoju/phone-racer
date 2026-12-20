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
	const page = await browser.newPage({ viewport: { width: 800, height: 450 } });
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
} finally {
	await browser.close();
}
