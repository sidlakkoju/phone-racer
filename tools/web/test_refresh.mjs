// Exercise the shipping frame sampler without loading an engine or a driver.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const html = readFileSync(new URL('../../game/web/shell.html', import.meta.url), 'utf8');
const script = html.split('<script>').find(s => s.includes('pr.setFrameRate =')).split('</script>')[0];

function measure(gaps, limit) {
	const queue = [];
	const window = {
		phoneRacer: {},
		requestAnimationFrame(cb) { return queue.push(cb); },
		cancelAnimationFrame() {},
	};
	runInNewContext(script, { window });
	const pr = window.phoneRacer;
	pr.setFrameRate(limit);
	let t = 10;
	queue.shift()(t);
	for (const gap of gaps) queue.shift()(t += gap);
	assert.equal(queue.length, 0);
	return [pr.displayHz, pr.frameDivisor];
}

const frames = (n, hz) => Array(n).fill(1000 / hz);
assert.deepEqual(measure([...frames(15, 60), ...frames(75, 16)], 60), [60, 1]);
assert.deepEqual(measure([...frames(30, 20), ...frames(60, 120)], 60), [120, 2]);
assert.deepEqual(measure(frames(90, 120), 120), [120, 1]);
assert.deepEqual(measure([1, ...frames(89, 30)], 60), [30, 1]);
console.log('PASS early and late stalls, 120 Hz frame pacing and low power');
