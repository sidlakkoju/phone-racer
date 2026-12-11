// Writes the class list of a web engine build to tools/web/engine_classes.txt, which
// tools/build_web.sh checks the game against (class_census.gd). Exports the probe
// project (engine_probe/) with the template and reads what it prints in Chrome.
//
//   node tools/web/engine_classes.mjs <web_dlink_nothreads_release.zip>
//
// tools/web/build_engine.sh runs it after a build.
import { chromium } from 'playwright';
import { execFileSync } from 'node:child_process';
import { cpSync, mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { dirname, join, resolve, extname } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const template = resolve(process.argv[2] || '');
const work = mkdtempSync(join(tmpdir(), 'engine-probe-'));
try {
	const project = join(work, 'project');
	cpSync(join(here, 'engine_probe'), project, { recursive: true });
	const presets = join(project, 'export_presets.cfg');
	writeFileSync(presets, readFileSync(presets, 'utf8').replace('custom_template/release=""', `custom_template/release="${template}"`));
	const site = join(work, 'site');
	execFileSync('mkdir', ['-p', site]);
	execFileSync('godot', ['--headless', '--path', project, '--import'], { stdio: 'ignore' });
	execFileSync('godot', ['--headless', '--path', project, '--export-release', 'Web', join(site, 'index.html')], { stdio: 'ignore' });

	const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm' };
	const server = createServer((req, res) => {
		try {
			const body = readFileSync(join(site, decodeURIComponent(req.url.split('?')[0]).replace(/^\/$/, '/index.html')));
			res.writeHead(200, { 'Content-Type': types[extname(req.url.split('?')[0])] || 'application/octet-stream' });
			res.end(body);
		} catch {
			res.writeHead(404);
			res.end();
		}
	}).listen(0);
	const port = server.address().port;

	const browser = await chromium.launch({ channel: 'chrome', args: ['--enable-unsafe-swiftshader'] });
	const page = await browser.newPage();
	const classes = new Promise((done) => page.on('console', (m) => {
		const text = m.text();
		if (text.startsWith('ENGINE_CLASSES ')) done(text.slice(15).split(','));
	}));
	await page.goto(`http://localhost:${port}/index.html`);
	const names = await Promise.race([classes, new Promise((_, fail) => setTimeout(() => fail(new Error('the probe printed nothing')), 120000))]);
	await browser.close();
	server.close();
	writeFileSync(join(here, 'engine_classes.txt'), names.join('\n') + '\n');
	console.log(`engine_classes.txt: ${names.length} classes`);
} finally {
	rmSync(work, { recursive: true, force: true });
}
