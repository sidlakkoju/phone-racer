// Plays the web build once through: boots to the menu, steps through it to a race,
// drives, and checks that sound reaches the speakers and nothing logs an error.
// Run it after changing the web engine (tools/web/build_engine.sh), in Chrome and
// WebKit at least.
//
//   python3 tools/web/serve.py build/web 8060 &
//   node tools/web/test_smoke.mjs [http://localhost:8060] [chrome|webkit|firefox] [screenshot prefix]
import { chromium, firefox, webkit } from 'playwright';

const site = process.argv[2] || 'http://localhost:8060';
const which = process.argv[3] || 'chrome';
const shots = process.argv[4];
let failures = 0;
const check = (ok, what) => { console.log((ok ? 'PASS  ' : 'FAIL  ') + what); if (!ok) failures++; };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = which === 'webkit' ? await webkit.launch({ headless: false, executablePath: process.env.WEBKIT_EXECUTABLE })
	: which === 'firefox' ? await firefox.launch({ headless: false })
	: await chromium.launch({ headless: false, channel: 'chrome', args: ['--ozone-platform=wayland'] });
const page = await (await browser.newContext({ viewport: { width: 1600, height: 900 } })).newPage();
// Taps everything the engine sends to the speakers, to measure its level.
await page.addInitScript(() => {
	window.__level = { peak: 0 };
	const connect = AudioNode.prototype.connect;
	AudioNode.prototype.connect = function (target, ...rest) {
		if (target instanceof AudioDestinationNode && !this.__tapped) {
			this.__tapped = true;
			const analyser = this.context.createAnalyser();
			analyser.fftSize = 2048;
			connect.call(this, analyser);
			const buf = new Float32Array(analyser.fftSize);
			setInterval(() => {
				analyser.getFloatTimeDomainData(buf);
				let sum = 0;
				for (const v of buf) sum += v * v;
				window.__level.peak = Math.max(window.__level.peak, Math.sqrt(sum / buf.length));
			}, 100);
		}
		return connect.call(this, target, ...rest);
	};
});
const errors = [];
page.on('console', (m) => {
	const text = m.text();
	if (m.type() === 'error' || /SCRIPT ERROR|^ERROR:|Parse Error|USER ERROR|panicked/.test(text)) errors.push(text.split('\n')[0]);
});
page.on('pageerror', (e) => errors.push(String(e)));

await page.goto(`${site}/?touch=0&sw=0`);
await page.waitForFunction(() => window.phoneRacer && window.phoneRacer.gameReady, null, { timeout: 300000 });
check(true, 'boots to the menu');
await sleep(2500);
if (shots) await page.screenshot({ path: `${shots}_menu.png` });
const level = () => page.evaluate(() => { const l = window.__level.peak; window.__level.peak = 0; return l; });
const next = async () => { await page.mouse.click(1414, 822); await sleep(2500); };
await next(); // the track screen
if (shots) await page.screenshot({ path: `${shots}_track.png` });
await next(); // the mode screen
if (shots) await page.screenshot({ path: `${shots}_mode.png` });
await next(); // start
await sleep(12000);
await level();
await page.keyboard.down('ArrowUp');
await sleep(6000);
if (shots) await page.screenshot({ path: `${shots}_race.png` });
const driving = await level();
await page.keyboard.up('ArrowUp');
await sleep(1000);
check(driving > 0.003, `sound while driving (level ${driving.toFixed(4)})`);
check(errors.length === 0, 'no errors in the console' + (errors.length ? `: ${errors.slice(0, 5).join(' | ')}` : ''));
await browser.close();
console.log(failures ? `${failures} failed` : 'all passed');
process.exit(failures ? 1 : 0);
