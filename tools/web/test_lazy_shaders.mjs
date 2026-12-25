// The page puts off building shader programs the engine makes but doesn't draw with
// ("When a material loads" in shell.html). One that is needed after all must come out
// exactly as if it had been built at once, or it draws nothing. This boots the game
// three times:
//   normal  nothing put off, for comparison
//   lazy    as shipped, then builds every program that was put off and compares each
//           one's textures, uniform blocks and uniform locations with normal's
//   all     every program of the 3D shader put off, so the scene is drawn by ones
//           built on use
//
//   tools/build_web.sh
//   python3 tools/web/serve.py build/web 8060 &
//   node tools/web/test_lazy_shaders.mjs [http://localhost:8060]
//
// SOFTWARE=1 draws without a GPU, as CI does. SHOT=<path> saves a picture of each.
import assert from 'node:assert/strict';
import { chromium } from 'playwright';

const site = process.argv[2] || 'http://localhost:8060';
const RULE = "return defines.includes('#define BASE_PASS";
const browser = await chromium.launch({
	channel: 'chrome',
	args: process.env.SOFTWARE ? ['--enable-unsafe-swiftshader', '--use-angle=swiftshader'] : ['--ignore-gpu-blocklist', '--use-angle=vulkan', '--enable-features=Vulkan'],
});

// Runs under the page's own WebGL code, so it sees what really reaches WebGL.
function watch() {
	const P = WebGL2RenderingContext.prototype;
	const real = {};
	const wrap = (name, before) => {
		const f = real[name] = P[name];
		P[name] = function () { before.apply(this, arguments); return f.apply(this, arguments); };
	};
	const sources = new Map();
	const programs = new Map(); // program -> its sources
	const linked = new Set();
	const drawn = new Set();
	let current = null, gl = null;
	wrap('shaderSource', (shader, source) => sources.set(shader, source));
	wrap('attachShader', function (program, shader) { gl = this; programs.set(program, (programs.get(program) || '') + sources.get(shader)); });
	wrap('linkProgram', (program) => linked.add(program));
	wrap('useProgram', (program) => { current = program; });
	for (const name of ['drawArrays', 'drawElements', 'drawArraysInstanced', 'drawElementsInstanced']) wrap(name, () => drawn.add(current));
	real.getProgramParameter = P.getProgramParameter;
	real.getUniformLocation = P.getUniformLocation;
	window.__shaders = {
		counts: () => ({ made: programs.size, linked: linked.size, drawn: drawn.size, unlinked: [...drawn].filter((p) => !linked.has(p)).length }),
		// Uses each unlinked program, which builds it, and describes all the generic ones.
		describe() {
			const out = [];
			for (const [program, source] of programs) {
				const head = source.slice(0, 2000);
				if (!head.includes('#define BASE_PASS\n') || head.includes('#define DISABLE_LIGHT')) continue;
				if (!linked.has(program)) { gl.useProgram(program); gl.useProgram(null); }
				const about = { source, ok: real.getProgramParameter.call(gl, program, gl.LINK_STATUS), uniforms: [], blocks: [], located: [] };
				for (let i = 0; i < real.getProgramParameter.call(gl, program, gl.ACTIVE_UNIFORMS); i++) {
					const u = gl.getActiveUniform(program, i);
					const values = [];
					// Outside a block. The samplers hold the units the engine gave them.
					for (let k = 0; k < u.size; k++) {
						const at = real.getUniformLocation.call(gl, program, u.name.replace('[0]', '[' + k + ']'));
						if (at) values.push(String(gl.getUniform(program, at)));
					}
					about.uniforms.push([u.name, u.type, u.size, values]);
				}
				for (let i = 0; i < real.getProgramParameter.call(gl, program, gl.ACTIVE_UNIFORM_BLOCKS); i++) {
					about.blocks.push([gl.getActiveUniformBlockName(program, i), gl.getActiveUniformBlockParameter(program, i, gl.UNIFORM_BLOCK_BINDING)]);
				}
				// What the engine's numbers for the uniforms now lead to.
				for (const [name, [, id]] of Object.entries(program.uniformSizeAndIdsByName)) {
					const at = program.uniformLocsById[id];
					if (at && typeof at === 'object') about.located.push([name, String(gl.getUniform(program, at))]);
				}
				about.located.sort();
				out.push(about);
			}
			return out.sort((a, b) => (a.source < b.source ? -1 : a.source > b.source ? 1 : 0));
		},
	};
}

async function boot(mode) {
	const context = await browser.newContext({ viewport: { width: 480, height: 270 }, serviceWorkers: 'block' });
	const page = await context.newPage();
	await page.addInitScript(watch);
	await page.route((url) => url.pathname.endsWith('/'), async (route) => {
		const response = await route.fetch();
		const html = await response.text();
		assert.equal(html.split(RULE).length, 2, 'the rule in shell.html has changed: update RULE');
		const change = { normal: RULE.replace('return', 'return false &&'), lazy: RULE, all: RULE.replace('return', "return source.includes('uniform SceneDataBlock') ||") };
		await route.fulfill({ response, body: html.replace(RULE, change[mode]) });
	});
	const warmed = page.waitForEvent('console', { predicate: (m) => m.text().startsWith('Shader warm-up:'), timeout: 240000 });
	const bad = [];
	page.on('pageerror', (e) => bad.push(String(e)));
	page.on('console', (m) => { if (/SCRIPT ERROR|SHADER ERROR|failed to build|INVALID_|RuntimeError|Aborted\(/.test(m.text())) bad.push(m.text()); });
	await page.goto(site + '/?touch=0');
	await page.waitForFunction(() => window.phoneRacer?.gameReady || !document.getElementById('failed').hidden, null, { timeout: 180000 });
	await warmed;
	await page.waitForTimeout(1000);
	const lazy = await page.evaluate(() => ({ ...window.phoneRacer.lazyShaders }));
	const counts = await page.evaluate(() => window.__shaders.counts());
	if (process.env.SHOT) await page.screenshot({ path: `${process.env.SHOT}_${mode}.png` });
	const programs = mode === 'all' ? [] : await page.evaluate(() => window.__shaders.describe());
	console.log(`${mode}: ${counts.made} programs made, ${counts.linked} built, ${counts.drawn} drawn; put off ${lazy.skipped}, of which ${lazy.built} built on use`);
	assert.deepEqual(bad, [], mode + ': errors on the page');
	assert.equal(counts.unlinked, 0, mode + ': drew with a program that was never built');
	await context.close();
	return { lazy, counts, programs };
}

try {
	const normal = await boot('normal');
	assert.equal(normal.lazy.skipped, 0);

	const lazy = await boot('lazy');
	assert.ok(lazy.lazy.skipped >= 100, 'the page no longer puts off the programs built for each material');
	assert.ok(lazy.lazy.built <= 1, 'a program was put off and then needed (the engine tries its default one at start)');
	assert.ok(lazy.counts.linked <= normal.counts.linked - 100);
	assert.equal(lazy.programs.length, normal.programs.length);
	assert.ok(lazy.programs.every((p) => p.ok), 'a program built late failed');
	assert.deepEqual(lazy.programs, normal.programs);
	console.log(`PASS  ${lazy.programs.length} programs built late match those built at once`);

	const all = await boot('all');
	assert.ok(all.lazy.built > 50, 'drew too little to tell');
	assert.equal(all.counts.drawn, normal.counts.drawn);
	console.log(`PASS  The cars and the garage draw with ${all.lazy.built} programs built on first use`);
	process.exit(0);
} finally {
	await browser.close();
}
