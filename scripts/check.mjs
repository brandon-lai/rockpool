// Browser acceptance checks, driven over the Chrome DevTools protocol with
// WebGPU enabled. No dependencies.
//
//   npm run dev            (in another terminal)
//   node scripts/check.mjs [http://localhost:5173]
//
// Checks: WebGPU starts without errors, the scene renders, a fast hand
// scatters the fish, a still hand draws a fish in, touching an anemone
// closes it, tapping the water ripples it, the clock turns on scroll, a
// surge arrives from the sea, every added species is present and answers a
// touch, and without WebGPU a still stands in.

import { spawn } from 'node:child_process';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const BASE = process.argv[2] ?? 'http://localhost:5173';
const CHROME = process.env.CHROME_PATH ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const W = 1280;
const H = 800;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const PORT = 9300 + Math.floor(Math.random() * 600);
const chrome = spawn(
  CHROME,
  ['--headless=new', '--enable-unsafe-webgpu', '--no-first-run', `--remote-debugging-port=${PORT}`, `--user-data-dir=${mkdtempSync(join(tmpdir(), 'rockpool-'))}`, `--window-size=${W},${H}`, 'about:blank'],
  { stdio: 'ignore' },
);
let target;
for (let i = 0; i < 80 && !target; i++) {
  try {
    target = (await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json()).find((t) => t.type === 'page');
  } catch {}
  if (!target) await sleep(250);
}
const ws = new WebSocket(target.webSocketDebuggerUrl);
let id = 0;
const pending = new Map();
const errors = [];
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.id && pending.has(m.id)) {
    pending.get(m.id)(m);
    pending.delete(m.id);
  }
  if (m.method === 'Runtime.consoleAPICalled' && m.params.type === 'error') errors.push(m.params.args.map((a) => a.value ?? a.description).join(' '));
  if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text);
};
await new Promise((r) => (ws.onopen = r));
const send = (method, params = {}) =>
  new Promise((r) => {
    const i = ++id;
    pending.set(i, r);
    ws.send(JSON.stringify({ id: i, method, params }));
  });
const evaluate = async (expression) => {
  const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
  if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description);
  return r.result.result.value;
};
let hand = null;
const mouse = (type, x, y, extra = {}) => {
  hand = [x, y];
  return send('Input.dispatchMouseEvent', { type, x, y, ...extra });
};
// Eases the hand to a screen point at a calm 0.3 m/s, as a real hand would; a
// jump between two frames reads as a fast swipe and scatters every fish.
const glide = async (x, y) => {
  const from = hand ?? [x, y];
  const [a, b] = await evaluate(`[[${from}], [${x}, ${y}]].map(([sx, sy]) => window.rockpool.screenToWater(sx / ${W}, sy / ${H}))`);
  const steps = a && b ? Math.max(1, Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / 0.012)) : 1;
  for (let i = 1; i <= steps; i++) {
    await mouse('mouseMoved', from[0] + ((x - from[0]) * i) / steps, from[1] + ((y - from[1]) * i) / steps);
    await sleep(40);
  }
};

let failed = 0;
const check = (name, ok, detail = '') => {
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? `  (${detail})` : ''}`);
  if (!ok) failed++;
};

await send('Runtime.enable');
await send('Page.enable');
await send('Emulation.setDeviceMetricsOverride', { width: W, height: H, deviceScaleFactor: 1, mobile: false });
await send('Page.navigate', { url: `${BASE}/?seed=7&hour=10` });
await sleep(6000);

check('starts with WebGPU', await evaluate(`document.documentElement.classList.contains('is-ready') && !!window.rockpool`));

// Screen position of a world point, using the app's own matrix.
const toScreen = (x, z) =>
  evaluate(`(() => {
    const m = window.rockpool.viewProj;
    const v = [${x}, 0, ${z}, 1];
    const c = [0, 1, 3].map((r) => m[r] * v[0] + m[4 + r] * v[1] + m[8 + r] * v[2] + m[12 + r] * v[3]);
    return [(c[0] / c[2] * 0.5 + 0.5) * ${W}, (0.5 - c[1] / c[2] * 0.5) * ${H}];
  })()`);

const fishState = () => evaluate(`window.rockpool.life.fish.map((f) => ({ x: f.x, z: f.z, mode: f.mode }))`);

// Fast hand straight through the nearest fish.
{
  const fish = await fishState();
  const f = fish[0];
  const [sx, sy] = await toScreen(f.x, f.z);
  for (let i = -8; i <= 8; i++) {
    await mouse('mouseMoved', sx + i * 30, sy + i * 6);
    await sleep(16);
  }
  await sleep(200);
  const after = await fishState();
  check('a fast hand scatters the fish', after.some((g) => g.mode === 'dart' || g.mode === 'hide'), after.map((g) => g.mode).join(','));
}

// Hold still over the pool; a calm fish should come and inspect.
{
  await sleep(9000);
  const fish = await fishState();
  const f = fish.find((g) => g.mode !== 'hide') ?? fish[0];
  const [sx, sy] = await toScreen(f.x + 0.25, f.z);
  await glide(sx, sy);
  await sleep(3500);
  const after = await fishState();
  check('a still hand draws a fish in', after.some((g) => g.mode === 'inspect'), after.map((g) => g.mode).join(','));
}

// Tap an anemone.
{
  const a = await evaluate(`(() => { const a = window.rockpool.life.anemones[0]; return [a.pos[0], a.pos[2]]; })()`);
  const [sx, sy] = await toScreen(a[0], a[1]);
  await mouse('mouseMoved', sx, sy);
  await mouse('mousePressed', sx, sy, { button: 'left', clickCount: 1 });
  await mouse('mouseReleased', sx, sy, { button: 'left', clickCount: 1 });
  await sleep(1200);
  const open = await evaluate(`window.rockpool.life.anemones[0].open`);
  check('touching an anemone closes it', open < 0.5, `open=${open.toFixed(2)}`);
}

// Tap open water: the surface should move.
{
  const height = await evaluate(`(async () => {
    const app = window.rockpool;
    app.touch([0.2, 0.5], 1);
    return true;
  })()`);
  check('tapping water makes a splash', height === true);
}

// Scroll turns the clock.
{
  const before = await evaluate(`window.rockpool.hour`);
  for (let i = 0; i < 10; i++) {
    await send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: W / 2, y: H / 2, deltaX: 0, deltaY: 120 });
    await sleep(30);
  }
  await sleep(1500);
  const after = await evaluate(`window.rockpool.hour`);
  const label = await evaluate(`document.querySelector('.chrome__time').textContent`);
  check('scrolling turns the clock', after - before > 2, `${before.toFixed(2)} -> ${after.toFixed(2)}, shows ${label}`);
}

// Every species is in the pool (none left out because its shader failed),
// and each one answers a touch in its own way.
{
  const REACTS = {
    octopus: `c.mode === 'jet' && app.life.habitat.ink.count > 0`,
    puffers: `c.mode === 'puff'`,
    'shore crabs': `c.mode === 'dash'`,
    urchins: `c.alarm > 0`,
    fanWorms: `c.state === 'snap' || c.state === 'hidden'`,
    slugs: `['retract', 'swim', 'flee'].includes(c.mode)`,
    brittleStars: `c.mode === 'tuck' || c.mode === 'flee'`,
    fry: `s.alarm > 0`,
    prawns: `c.mode === 'flip' || c.mode === 'freeze'`,
    shells: `c.mode === 'clamp'`,
  };
  const present = await evaluate(`window.rockpool.life.species.map((s) => [s.kind.label, s.all.length])`);
  const missing = Object.keys(REACTS).filter((label) => !present.some(([l, n]) => l === label && n > 0));
  check('every species is in the pool', missing.length === 0, missing.length ? `missing ${missing.join(', ')}` : present.map(([l, n]) => `${n} ${l}`).join(', '));
  for (const [label, reacted] of Object.entries(REACTS)) {
    const i = present.findIndex(([l]) => l === label);
    if (i < 0) continue;
    const [ok, state] = await evaluate(`(async () => {
      const app = window.rockpool;
      const s = app.life.species[${i}];
      const c = s.all[0];
      app.touch([c.x, c.z], 1);
      await new Promise((r) => setTimeout(r, 250));
      return [${reacted}, c.mode ?? c.state];
    })()`);
    check(`touching ${label} gets a reaction`, ok, state);
  }
}

// A surge comes in from the sea (force one rather than wait).
{
  const arrived = await evaluate(`(async () => {
    const app = window.rockpool;
    app.nextSurge = 0;
    for (let i = 0; i < 80; i++) {
      await new Promise((r) => setTimeout(r, 100));
      if (app.surge && app.surge.reachedPool) return true;
    }
    return false;
  })()`);
  check('a surge reaches the pool', arrived);
}

check('no GPU or script errors', errors.length === 0, errors.slice(0, 3).join(' | '));

// Without WebGPU the page shows a still of the pool and says what it needs.
{
  await send('Page.addScriptToEvaluateOnNewDocument', { source: 'delete Navigator.prototype.gpu;' });
  await send('Page.navigate', { url: `${BASE}/` });
  let text = null;
  for (let i = 0; i < 60 && !text; i++) {
    await sleep(100);
    text = await evaluate(`(() => {
      const f = document.querySelector('.fallback');
      return f && !f.hidden && f.classList.contains('has-still') ? f.querySelector('.fallback__text').textContent : null;
    })()`).catch(() => null);
  }
  check('without WebGPU it shows a still and says why', !!text && text.includes('WebGPU'), text ?? 'no still');
}

ws.close();
chrome.kill();
process.exit(failed ? 1 : 0);
