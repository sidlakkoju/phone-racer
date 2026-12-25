// End-to-end test of the web build's phone link: the game in one tab, a fake
// iPhone (fake_phone.html) in another, paired through the signalling server.
//
//   tools/build_web.sh
//   python3 tools/web/serve.py build/web 8060 &
//   (cd web/signal && npx wrangler dev --port 8787) &
//   node tools/web/test_phone_link.mjs [http://localhost:8060] [ws://127.0.0.1:8787] [chrome|firefox]
import { chromium, firefox } from 'playwright';

const site = process.argv[2] || 'http://localhost:8060';
const signal = process.argv[3] || 'ws://127.0.0.1:8787';
const which = process.argv[4] || 'chrome';
let failures = 0;
const check = (ok, what) => { console.log((ok ? 'PASS  ' : 'FAIL  ') + what); if (!ok) failures++; };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = which === 'firefox'
  ? await firefox.launch({ headless: false, firefoxUserPrefs: { 'media.peerconnection.ice.loopback': true } })
  : await chromium.launch({ headless: false, channel: 'chrome', args: ['--ozone-platform=wayland', '--autoplay-policy=no-user-gesture-required'] });
const context = await browser.newContext({ viewport: { width: 1280, height: 720 } });
const game = await context.newPage();
const errors = [];
game.on('pageerror', (e) => errors.push(e.message));
game.on('console', (m) => { if (m.type() === 'error' && !/WebGL|GPU stall/.test(m.text())) errors.push(m.text()); });
await game.goto(`${site}/?touch=0&signal=${encodeURIComponent(signal)}`);
await game.waitForFunction(() => window.phoneRacer && window.phoneRacer.gameReady && window.phoneRacer.room, null, { timeout: 120000 });
const room = await game.evaluate(() => window.phoneRacer.room);
check(/^[a-z0-9]{10}$/.test(room), `game joined room ${room}`);

// The phone gets a browser of its own: a second tab would push the game into
// the background, where the browser throttles it.
const phoneBrowser = await chromium.launch({ headless: true, channel: 'chrome' });
const phones = await phoneBrowser.newContext();
const phone = await phones.newPage();
// Loaded from disk, so the export folder doesn't need a copy.
const fakePhone = new URL('fake_phone.html', import.meta.url);
await phone.goto(`${fakePhone}?room=${room}&signal=${encodeURIComponent(signal)}`);
const opened = await phone.waitForFunction(() => window.fake.open, null, { timeout: 30000 }).then(() => true, () => false);
check(opened, 'data channel opened');
await sleep(2000);
let s = await phone.evaluate(() => ({ received: window.fake.received, sent: window.fake.sent, rtt: window.fake.rtt.slice(-200) }));
check((s.received.echo || 0) > 50, `echoes come back (${s.received.echo || 0} for ${s.sent} inputs)`);
const rtt = s.rtt.sort((a, b) => a - b);
console.log(`      round trip median ${rtt[Math.floor(rtt.length / 2)]?.toFixed(1)} ms, p95 ${rtt[Math.floor(rtt.length * 0.95)]?.toFixed(1)} ms`);
check((s.received.state || 0) > 0, `state packets arrive (${s.received.state || 0})`);

await phone.evaluate(() => window.fake.command({ op: 'menu_screen', to: 'track' }));
const menu = await phone.waitForFunction(() => window.fake.last.menu && window.fake.last.menu.screen === 'track', null, { timeout: 5000 }).then(() => true, () => false);
check(menu, 'menu_screen track answered with a menu packet');
await phone.evaluate(() => window.fake.command({ op: 'menu_set', key: 'mode', value: 'track' }));
await phone.evaluate(() => window.fake.command({ op: 'menu_start' }));
const driving = await phone.waitForFunction(() => window.fake.last.menu && window.fake.last.menu.screen === '', null, { timeout: 30000 }).then(() => true, () => false);
check(driving, 'menu_start leaves the menu');
await phone.evaluate(() => { window.fake.throttle = 1; window.fake.steer = 0.2; });
await sleep(4000);
s = await phone.evaluate(() => ({ received: window.fake.received, state: window.fake.last.state }));
check((s.received.haptics || 0) > 30, `haptics stream while driving (${s.received.haptics || 0})`);
check(s.state && s.state.menu === '', `state says driving (${JSON.stringify(s.state).slice(0, 120)})`);
await game.screenshot({ path: process.env.SHOT || '/tmp/phone_link.png' });

// Only the phone's socket to the pairing server reconnects, as after a deploy:
// the link that carries the input must stay up.
await phone.evaluate(async () => {
  window.linkBefore = dc;
  const { url, onmessage } = ws;
  ws.close();
  await new Promise((r) => setTimeout(r, 500));
  ws = new WebSocket(url);
  ws.onmessage = onmessage;
});
await sleep(3000);
const kept = await phone.evaluate(() => dc === window.linkBefore && dc.readyState === 'open');
check(kept, 'the link outlives a signalling reconnect');

// The phone drops out and comes back, as when the app is backgrounded.
await phone.close();
await sleep(1500);
const again = await phones.newPage();
await again.goto(`${fakePhone}?room=${room}&signal=${encodeURIComponent(signal)}`);
const reopened = await again.waitForFunction(() => window.fake.open, null, { timeout: 30000 }).then(() => true, () => false);
check(reopened, 'a returning phone reconnects to the same room');

check(errors.length === 0, `no page errors${errors.length ? ': ' + errors.slice(0, 3).join(' | ') : ''}`);
await phoneBrowser.close();
await browser.close();
console.log(failures === 0 ? 'all passed' : `${failures} failed`);
process.exit(failures === 0 ? 0 : 1);
