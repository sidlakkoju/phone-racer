// Measures what loading the web build costs the browser, for before-and-after
// numbers when the engine changes (tools/web/build_engine.sh). Two modes:
//
//   load     opens the game with ?sw=0, as a first visit, and reports the time to
//            the menu (phoneRacer.gameReady), how long each WebAssembly module
//            took to instantiate, and the page process's peak memory.
//   compile  only fetches the engine (index.<hash>.side.wasm) and compiles it with
//            WebAssembly.compile, and reports that time and the peak memory.
//
//   python3 tools/web/serve.py build/web 8060 &
//   node tools/web/measure_load.mjs [http://localhost:8060] [chrome|webkit] [runs] [load|compile]
//
// EAGER=1 turns off Chrome's lazy compilation, so a compile covers every function,
// as it does by the time the game has run them all. Prints one line per run and
// then the medians. Peak memory is the content process's VmHWM (Linux): WebKit
// compiles in its web process, so that stands in for Safari's peak.
import { chromium, webkit } from 'playwright';
import { readFileSync, readdirSync } from 'node:fs';

const site = process.argv[2] || 'http://localhost:8060';
const which = process.argv[3] || 'chrome';
const runs = Number(process.argv[4] || 5);
const mode = process.argv[5] || 'load';

function processes() {
	const out = [];
	for (const pid of readdirSync('/proc').filter((p) => /^\d+$/.test(p))) {
		try {
			const status = readFileSync(`/proc/${pid}/status`, 'utf8');
			const cmd = readFileSync(`/proc/${pid}/cmdline`, 'utf8');
			out.push({ pid, cmd, hwm: Number((status.match(/VmHWM:\s+(\d+)/) || [])[1] || 0) });
		} catch { /* gone */ }
	}
	return out;
}

function contentPeakMB(before) {
	const pattern = which === 'webkit' ? /WebKitWebProcess|WPEWebProcess/ : /--type=renderer/;
	const peaks = processes().filter((p) => pattern.test(p.cmd) && !before.has(p.pid)).map((p) => p.hwm);
	return peaks.length ? Math.round(Math.max(...peaks) / 1024) : null;
}

async function launch() {
	if (which === 'webkit') return webkit.launch({ headless: false, executablePath: process.env.WEBKIT_EXECUTABLE });
	const args = ['--ozone-platform=wayland'];
	if (process.env.EAGER) args.push('--js-flags=--no-wasm-lazy-compilation');
	return chromium.launch({ headless: false, channel: 'chrome', args });
}

async function loadRun(page) {
	await page.addInitScript(() => {
		const log = (window.__wasm = []);
		const W = WebAssembly;
		const instantiate = W.instantiate;
		W.instantiate = async function (source, imports) {
			const t0 = performance.now();
			const r = await instantiate.call(this, source, imports);
			if (!(source instanceof W.Module)) log.push({ bytes: source.byteLength, ms: performance.now() - t0 });
			return r;
		};
	});
	const errors = [];
	page.on('pageerror', (e) => errors.push(String(e)));
	const t0 = Date.now();
	await page.goto(`${site}/?sw=0&touch=0`);
	await page.waitForFunction(() => window.phoneRacer && window.phoneRacer.gameReady, null, { timeout: 300000, polling: 50 });
	const ready = Date.now() - t0;
	const side = (await page.evaluate(() => window.__wasm)).sort((a, b) => b.bytes - a.bytes)[0];
	return { ready_ms: ready, side_mb: +(side.bytes / 1e6).toFixed(2), side_ms: Math.round(side.ms), errors: errors.length };
}

async function compileRun(page) {
	await page.goto(`${site}/manifest.webmanifest`);
	return page.evaluate(async () => {
		const html = await (await fetch('index.html', { cache: 'no-store' })).text();
		const name = html.match(/"executable":"([^"]+)"/)[1] + '.side.wasm';
		const bytes = await (await fetch(name, { cache: 'no-store' })).arrayBuffer();
		const t0 = performance.now();
		const module = await WebAssembly.compile(bytes);
		const ms = performance.now() - t0;
		window.__keep = module;
		return { side_mb: +(bytes.byteLength / 1e6).toFixed(2), side_ms: Math.round(ms) };
	});
}

const median = (xs) => { const s = xs.filter((x) => x != null).sort((a, b) => a - b); return s.length ? s[Math.floor(s.length / 2)] : null; };
const results = [];
for (let i = 0; i < runs; i++) {
	const before = new Set(processes().map((p) => p.pid));
	const browser = await launch();
	const page = await (await browser.newContext({ viewport: { width: 1600, height: 900 } })).newPage();
	const r = mode === 'compile' ? await compileRun(page) : await loadRun(page);
	if (mode === 'compile') await new Promise((done) => setTimeout(done, 500));
	r.peak_mb = contentPeakMB(before);
	await browser.close();
	console.log(JSON.stringify({ run: i + 1, ...r }));
	results.push(r);
}
const summary = { browser: which + (process.env.EAGER ? ' eager' : ''), mode, runs };
for (const k of Object.keys(results[0])) summary[k] = median(results.map((r) => r[k]));
console.log('median ' + JSON.stringify(summary));
