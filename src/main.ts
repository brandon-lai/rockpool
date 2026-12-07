import { App, type Discovery, type HourInfo } from './app';
import { EMBED } from './config';
import { Sound } from './sound';

const root = document.documentElement;
const params = new URLSearchParams(location.search);
if (params.has('clean') || EMBED) root.classList.add('is-clean');
if (EMBED) root.classList.add('is-embed');

const canvas = document.querySelector<HTMLCanvasElement>('.canvas')!;
const sound = new Sound();
let app: App | null = null;
let restarts = 0;

// ------------------------------------------------------------ when it can't draw

type Trouble = 'unsupported' | 'failed' | 'lost';
const TROUBLE: Record<Trouble, [text: string, action: string]> = {
  unsupported: ['Tidepool needs WebGPU. Try a recent Chrome, Edge or Safari.', 'Copy link'],
  failed: ['Tidepool couldn’t start on this graphics card. Try a recent Chrome, Edge or Safari.', 'Copy link'],
  lost: ['The graphics card stopped responding, so the pool went still.', 'Reload'],
};

function fail(trouble: Trouble, reason?: unknown) {
  if (reason) console.error(reason);
  app?.dispose();
  app = null;
  if (sound.enabled) sound.toggle();
  root.classList.remove('is-ready', 'is-live');
  root.classList.add('is-unsupported');
  const fallback = document.querySelector<HTMLElement>('.fallback');
  if (!fallback) return;
  const [text, action] = TROUBLE[trouble];
  fallback.querySelector('.fallback__text')!.textContent = text;
  const button = fallback.querySelector<HTMLButtonElement>('.fallback__action')!;
  button.textContent = action;
  button.onclick = trouble === 'lost' ? () => location.reload() : () => copyLink(button);
  fallback.hidden = false;
  // The still is only fetched here, so the live pool stays free of assets.
  if (!EMBED && !fallback.querySelector('img')) {
    const picture = document.createElement('picture');
    picture.className = 'fallback__still';
    picture.innerHTML = '<source media="(max-aspect-ratio: 9/10)" srcset="/still-tall.jpg" />';
    const img = new Image();
    img.alt = 'A still of the tide pool from above: clear water over pink and green rock, with anemones, urchins, sea stars, fish, crabs and an octopus.';
    img.decoding = 'async';
    img.onload = () => fallback.classList.add('has-still');
    img.sizes = '(max-aspect-ratio: 16/10) 160vh, 100vw';
    img.srcset = '/still.jpg 1600w, /still-2x.jpg 2880w';
    img.src = '/still.jpg';
    picture.append(img);
    fallback.prepend(picture);
  }
}

async function copyLink(button: HTMLButtonElement) {
  const url = location.origin + location.pathname;
  try {
    await navigator.clipboard.writeText(url);
    button.textContent = 'Link copied';
  } catch {
    // In-app browsers often block the clipboard: show the address in the note,
    // selectable as one piece, to copy by hand.
    const text = document.querySelector('.fallback__text');
    if (!text || text.querySelector('.fallback__url')) return;
    const address = document.createElement('span');
    address.className = 'fallback__url';
    address.textContent = url.replace(/^https?:\/\//, '').replace(/\/$/, '');
    text.append(document.createElement('br'), address);
  }
}

// ------------------------------------------------------------ the pool

function showHour(info: HourInfo) {
  const tide = document.querySelector('.chrome__tide');
  const time = document.querySelector('.chrome__time');
  if (tide) tide.textContent = info.tide;
  if (time) time.textContent = info.clock;
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', info.background);
  root.style.setProperty('--bg', info.background);
}

async function start(hour: number, seed: number) {
  if (!navigator.gpu) return fail('unsupported');
  const adapter = await navigator.gpu.requestAdapter({ powerPreference: 'high-performance' });
  // After a loss the browser may withhold the GPU; that is not a missing feature.
  if (!adapter) return fail(restarts ? 'lost' : 'unsupported');
  const device = await adapter.requestDevice();
  const context = canvas.getContext('webgpu');
  if (!context) return fail('unsupported');
  const format = navigator.gpu.getPreferredCanvasFormat();
  context.configure({ device, format, alphaMode: 'opaque' });

  const pool = new App(device, context, format, canvas, showHour, hour, sound);
  app = pool;
  device.addEventListener('uncapturederror', (e) => console.error((e as GPUUncapturedErrorEvent).error.message));
  device.lost.then((info) => {
    if (info.reason === 'destroyed' || pool !== app) return;
    console.warn('GPU device lost:', info.message);
    pool.dispose();
    app = null;
    // The GPU can be reset under the page (a driver update, a laptop waking,
    // a phone reclaiming a background tab). Start a fresh pool at the same
    // hour, at most twice, before saying so.
    if (restarts++ < 2) start(pool.targetHour, seed).catch((e) => fail('lost', e));
    else fail('lost', info.message);
  });

  try {
    await pool.init(seed);
  } catch (error) {
    if (pool === app) throw error;
    return;
  }
  if (pool !== app) return;
  Object.assign(window, { rockpool: pool });
  pool.onDiscover = discover;
  root.classList.add('is-ready');
  await pool.drawn;
  if (pool !== app) return;
  root.classList.add('is-live');
  // Tell a page embedding the pool (brandonlai.me/beta) that a frame is on
  // screen, so it can swap its still for the live view; nothing else is shared.
  if (window.parent !== window) window.parent.postMessage({ rockpool: 'ready' }, '*');
}

const hourParam = Number(params.get('hour'));
const startHour = params.has('hour') && Number.isFinite(hourParam) ? hourParam : 10;
const seedParam = Number(params.get('seed'));
const seed = params.has('seed') && Number.isFinite(seedParam) ? seedParam : Math.floor(Math.random() * 1e9);
start(startHour, seed).then(
  () => {
    if (app && !root.classList.contains('is-clean')) welcome();
  },
  (error) => fail(navigator.gpu ? 'failed' : 'unsupported', error),
);

// ------------------------------------------------------------ hints

// One hint at a time after the hour: turning the tide, then the still hand.
// Each retires once the visitor has done it; with both found, only the hour stays.
const copy = document.querySelector<HTMLElement>('.chrome__copy');
const HINTS: Discovery[] = ['tide', 'still'];
const found = new Set<Discovery>();
let hint: Discovery | 'none' = 'tide';

function showHint(next: Discovery | 'none') {
  if (!copy || next === hint) return;
  hint = next;
  copy.classList.add('is-changing');
  setTimeout(() => {
    copy.dataset.hint = next;
    copy.classList.remove('is-changing');
  }, 450);
}

function nextHint() {
  const open = HINTS.filter((h) => !found.has(h));
  if (!open.length) return showHint('none');
  showHint(open[(open.indexOf(hint as Discovery) + 1) % open.length]);
}

function discover(what: Discovery) {
  found.add(what);
  if (hint === what) setTimeout(nextHint, 1200);
}

function welcome() {
  setInterval(nextHint, 14000);
  // The sound control is four quiet bars; let them lift once so they read as sound.
  setTimeout(() => {
    if (sound.enabled || !soundButton || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    soundButton.classList.add('is-inviting');
    soundButton.addEventListener('animationend', (e) => {
      if (e.target === soundButton.lastElementChild) stopInviting();
    });
  }, 3500);
}

// ------------------------------------------------------------ sound

const soundButton = document.querySelector<HTMLButtonElement>('.chrome__sound');
const stopInviting = () => soundButton?.classList.remove('is-inviting');
let switching = false;
async function toggleSound() {
  if (!app || switching) return;
  switching = true;
  stopInviting();
  const on = await sound.toggle();
  switching = false;
  soundButton?.setAttribute('aria-pressed', String(on));
  soundButton?.setAttribute('aria-label', on ? 'Turn sound off' : 'Turn sound on');
}
soundButton?.addEventListener('click', toggleSound);
addEventListener('keydown', (e) => {
  if (e.metaKey || e.ctrlKey || e.altKey || e.repeat) return;
  if (e.key === 'm' || e.key === 'M') toggleSound();
});
document.addEventListener('visibilitychange', () => sound.setHidden(document.hidden));
