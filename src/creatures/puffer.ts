// Pufferfish: a common toadfish ("toado") and a clown toby. They hang a
// little above the rock on quick flutters of the small dorsal and anal fins,
// pectorals buzzing and tail folded, each eye swivelling on its own; peck at
// the rock; come to look at a still hand; dash off, tail sweeping, from a
// fast one; and, touched or pestered, gulp water into a prickly ball, hold it
// a few seconds, then shudder, let it out and swim off. At night they rest
// on the bottom.

import { COUNTS } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, smoothstep, wrapAngle } from '../math';
import code from '../shaders/puffer.wgsl?raw';
import { clearOf } from './footprints';
import { MOUTH, type Habitat, type Point, type Senses, type Species } from './habitat';
import type { SpeciesDef } from './registry';

type Mode = 'cruise' | 'hover' | 'peck' | 'curious' | 'flee' | 'puff' | 'rest';

interface Eye {
  yaw: number;
  pitch: number;
  wantYaw: number;
  wantPitch: number;
  timer: number;
}

interface Puffer {
  x: number;
  y: number;
  z: number;
  heading: number;
  pitch: number;
  roll: number;
  /** Snout to the tip of the tail. */
  L: number;
  /** Snout to the base of the tail. */
  len: number;
  variety: number;
  seed: number;
  /** How deep the water must be for it to swim there, puffed up or not. */
  need: number;
  mode: Mode;
  timer: number;
  target: Point;
  threat: Point;
  face: number;
  speed: number;
  vx: number;
  vz: number;
  turn: number;
  near: boolean;
  fleeAge: number;
  scared: number;
  hurry: number;
  upstream: number;
  swept: number;
  // Puffing up: gulping, holding, letting go.
  inflate: number;
  stage: number;
  stageAge: number;
  holdFor: number;
  spin: number;
  gulp: number;
  mouth: number;
  shudder: number;
  peck: number;
  peckTimer: number;
  // Fins, breathing and the rest of the look.
  scull: number;
  scullAmp: number;
  pect: number;
  pectAmp: number;
  tail: number;
  tailAmp: number;
  spread: number;
  fold: number;
  breathe: number;
  pant: number;
  bend: number;
  rock: number;
  rockPhase: number;
  right: Eye;
  left: Eye;
  // Fast passes of a hand: the times of the last three.
  passes: [number, number, number];
  pass: number;
  handNear: boolean;
  lastPass: number;
  dropTimer: number;
}

const FLOATS = 28;
const BODY = 0.8;
const SPINES = 72;
const TAU = Math.PI * 2;
const GULP = 0.135;
const GULPS = 4;

/**
 * How far each fish reaches below its axis at points along it (body lengths
 * ahead of the centre), slim and as a ball (prickles included), and above:
 * what keeps it off the rock and under the surface.
 */
const BUILD = [
  {
    slimA: [0.36, 0.2, 0, -0.3, -0.6, -0.82],
    slimBelow: [0.075, 0.14, 0.13, 0.15, 0.06, 0.08],
    ballA: [0.24, 0.12, 0, -0.12, -0.24, -0.5],
    ballBelow: [0.25, 0.35, 0.39, 0.35, 0.25, 0.07],
    slimAbove: 0.18,
    ballAbove: 0.36,
    width: 0.15,
    ball: 0.29,
  },
  {
    slimA: [0.36, 0.2, 0, -0.3, -0.6, -0.82],
    slimBelow: [0.04, 0.14, 0.19, 0.17, 0.06, 0.08],
    ballA: [0.22, 0.11, 0, -0.11, -0.22, -0.48],
    ballBelow: [0.22, 0.31, 0.34, 0.31, 0.22, 0.07],
    slimAbove: 0.23,
    ballAbove: 0.33,
    width: 0.1,
    ball: 0.27,
  },
];

function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 48, 28, true);
  gridPart(v, i, 1, 6, 8);
  for (let k = 2; k <= 5; k++) gridPart(v, i, k, 5, 6);
  gridPart(v, i, 6, 8, 12, true);
  gridPart(v, i, 7, 8, 12, true);
  for (let k = 0; k < SPINES; k++) gridPart(v, i, 10 + k, 1, 3, true);
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

const eye = (): Eye => ({ yaw: 1.1, pitch: 0.1, wantYaw: 1.1, wantPitch: 0.1, timer: 0 });

class Puffers implements Species {
  private all: Puffer[] = [];
  private answering: Puffer | null = null;

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    for (let k = 0; k < kind.capacity; k++) {
      const variety = k % 2;
      const L = variety === 0 ? lerp(0.2, 0.26, h.random()) : lerp(0.14, 0.18, h.random());
      const len = L * BODY;
      const b = BUILD[variety];
      const need = (b.ballBelow[2] + b.ballAbove) * len * 0.85 + 0.015;
      const at = this.spawnPoint(Math.max(0.12, need + 0.03));
      const f: Puffer = {
        x: at[0],
        y: 0,
        z: at[1],
        heading: h.random() * TAU,
        pitch: 0,
        roll: 0,
        L,
        len,
        variety,
        seed: h.random() * 50,
        need,
        mode: 'hover',
        timer: 1 + h.random() * 3,
        target: at,
        threat: [at[0], at[1]],
        face: 0,
        speed: 0,
        vx: 0,
        vz: 0,
        turn: 0,
        near: false,
        fleeAge: 0,
        scared: 0,
        hurry: 0,
        upstream: 0,
        swept: 0,
        inflate: 0,
        stage: 0,
        stageAge: 0,
        holdFor: 6,
        spin: 0.3,
        gulp: 0,
        mouth: 0,
        shudder: 0,
        peck: 0,
        peckTimer: 0,
        scull: h.random() * TAU,
        scullAmp: 0.5,
        pect: h.random() * TAU,
        pectAmp: 0.5,
        tail: 0,
        tailAmp: 0,
        spread: 0.1,
        fold: 0,
        breathe: h.random() * TAU,
        pant: 0,
        bend: 0,
        rock: 0,
        rockPhase: h.random() * TAU,
        right: eye(),
        left: eye(),
        passes: [-100, -100, -100],
        pass: 0,
        handNear: false,
        lastPass: -100,
        dropTimer: 0,
      };
      f.face = f.heading;
      f.y = Math.min(this.floorAt(f, f.x, f.z) + 0.3 * len, this.ceiling(f));
      this.all.push(f);
    }
  }

  get curious() {
    return this.all.some((f) => f.mode === 'curious' && f.near);
  }

  touch(at: Point, strength: number) {
    for (const f of this.all) {
      const d = Math.hypot(f.x - at[0], f.z - at[1]);
      if (d < 0.35 * Math.max(strength, 0.6) + f.len * 0.3) this.puff(f, at);
      else if (d < 0.7 * strength && f.mode !== 'puff' && f.mode !== 'flee') this.flee(f, at);
    }
  }

  onSurge(size: number) {
    // The wash pours in from the sea and on across the pool: each is swept
    // along with it, rocking and flailing, then turns to face into it.
    for (const f of this.all) {
      const d = Math.hypot(f.x - MOUTH[0], f.z - MOUTH[1]) || 1;
      const dx = ((f.x - MOUTH[0]) / d) * 0.5;
      const dz = ((f.z - MOUTH[1]) / d) * 0.5 + 0.5;
      const l = Math.hypot(dx, dz) || 1;
      const push = size * 0.45 * clamp(1.3 - d / 2.5, 0.35, 1) * (1 + 0.6 * f.inflate);
      f.vx += (dx / l) * push;
      f.vz += (dz / l) * push;
      f.rock = Math.min(1.3, f.rock + size * 0.9);
      f.swept = 1.1 + 0.4 * this.h.random();
      f.upstream = 4.5;
    }
  }

  update(dt: number, senses: Senses) {
    const h = this.h;
    const p = senses.pointer;
    // The nearest calm puffer comes to look at a still hand, and keeps
    // following it while it moves slowly.
    const prev = this.answering;
    this.answering = null;
    if (p && h.ground.height(p[0], p[1]) < -0.06) {
      if (prev && prev.mode === 'curious' && senses.speed < 0.3 && Math.hypot(prev.x - p[0], prev.z - p[1]) < 1.1) {
        this.answering = prev;
      } else if (senses.stillFor > 1) {
        let best = senses.night > 0.6 ? 0.5 : 0.9;
        for (const f of this.all) {
          if (f.mode === 'flee' || f.mode === 'puff' || f.scared > 0) continue;
          const d = Math.hypot(f.x - p[0], f.z - p[1]);
          if (d < best) {
            best = d;
            this.answering = f;
          }
        }
      }
    }
    for (const f of this.all) this.step(f, dt, senses);
    this.separate(dt);
    this.pack();
  }

  private step(f: Puffer, dt: number, senses: Senses) {
    const h = this.h;
    const g = h.ground;
    const p = senses.pointer;
    const night = senses.night;
    f.scared = Math.max(0, f.scared - dt);
    f.hurry = Math.max(0, f.hurry - dt);
    f.upstream = Math.max(0, f.upstream - dt);
    f.swept = Math.max(0, f.swept - dt);

    // A hand dashing past: it flees, and if pestered, puffs up.
    const near = !!p && senses.speed > 0.6 && Math.hypot(f.x - p[0], f.z - p[1]) < 0.45 + 0.1 * senses.speed;
    if (near && (!f.handNear || h.time - f.lastPass > 1)) {
      f.passes[f.pass++ % 3] = h.time;
      f.lastPass = h.time;
    }
    f.handNear = near;
    if (near) {
      const pestered = Math.min(f.passes[0], f.passes[1], f.passes[2]) > h.time - 6;
      if (f.mode === 'puff') {
        if (f.stage === 1) f.holdFor = Math.max(f.holdFor, f.stageAge + 2.5);
      } else if (pestered) this.puff(f, p!);
      else if (f.mode !== 'flee') this.flee(f, p!);
    }
    // An octopus on the prowl.
    if (f.mode !== 'puff' && f.mode !== 'flee') {
      const o = h.hunterNear(f.x, f.z, f.L * 0.6);
      if (o) this.flee(f, [o.x, o.z]);
    }

    if (f === this.answering && f.mode !== 'curious' && f.mode !== 'flee' && f.mode !== 'puff') {
      f.mode = 'curious';
    } else if (f.mode === 'curious' && f !== this.answering) {
      f.mode = 'hover';
      f.timer = 1 + h.random() * 2;
      f.face = f.heading;
    }
    if (f.mode !== 'curious') f.near = false;

    let speed = 0;
    let want = f.heading;
    let turnRate = 1.4;
    let lift = 0.3;
    let yWant = NaN;
    let pitch = 0;
    let scullHz = 3.5;
    let scullAmp = 0.45;
    let pectHz = 3;
    let pectAmp = 0.55;
    let tailHz = 2.5;
    let tailAmp = 0;
    let spread = 0.1;
    let fold = 0;
    let mouth = 0;
    let shudder = 0;
    let gulp = 0;
    let inflate = 0;
    let inflateRate = 3;
    let glance = 1;
    let watch: Point | null = null;
    const toTarget = Math.atan2(f.target[1] - f.z, f.target[0] - f.x);
    const dist = Math.hypot(f.target[0] - f.x, f.target[1] - f.z);
    const look = 0.15 + f.L * 0.5;

    switch (f.mode) {
      case 'cruise':
        speed = (0.05 + f.L * 0.1) * (f.hurry > 0 ? 2.2 : 1) * (night > 0.6 ? 0.5 : 1);
        want = h.clearWay(f.x, f.z, toTarget, look, f.need);
        lift = 0.35;
        scullHz = f.hurry > 0 ? 7 : 5.5;
        scullAmp = 0.85;
        pectHz = 4;
        pectAmp = 0.7;
        tailHz = 3;
        tailAmp = f.hurry > 0 ? 0.45 : 0.04;
        spread = f.hurry > 0 ? 0.6 : 0.15;
        f.timer -= dt;
        if (dist < 0.06 || f.timer <= 0) this.next(f, night);
        break;
      case 'hover':
        want = f.face;
        turnRate = 0.9;
        glance = f.scared > 0 ? 0.4 : 1;
        scullAmp = f.scared > 0 ? 0.6 : 0.45;
        f.timer -= dt;
        if (f.timer <= 0) this.next(f, night);
        break;
      case 'peck': {
        // Head down to the rock, nipping at it.
        want = f.face;
        lift = 0;
        f.peckTimer -= dt;
        if (f.peckTimer <= 0) {
          f.peckTimer = 0.35 + h.random() * 0.9;
          f.peck = 1;
        }
        f.peck = Math.max(0, f.peck - dt * 5);
        const nip = Math.sin(Math.PI * (1 - f.peck));
        pitch = -0.45 - 0.22 * nip;
        mouth = 0.7 * nip;
        speed = 0.05 * nip;
        scullHz = 4.5;
        scullAmp = 0.6;
        pectAmp = 0.7;
        f.timer -= dt;
        if (f.timer <= 0) this.next(f, night);
        break;
      }
      case 'curious': {
        const hx = p![0];
        const hz = p![1];
        const dh = Math.hypot(hx - f.x, hz - f.z);
        const stand = 0.15 + f.len * 0.3;
        want = Math.atan2(hz - f.z, hx - f.x);
        turnRate = 2.2;
        // It closes in, and backs off a little if the hand comes too close.
        speed = dh > stand + 0.02 ? clamp((dh - stand) * 1.2, 0.02, 0.1) : dh < stand - 0.04 ? -0.03 : 0;
        yWant = -0.1;
        pitch = clamp(Math.atan2(-f.y, dh) * 0.35, -0.1, 0.3);
        watch = p;
        scullHz = 4.5;
        scullAmp = 0.6;
        pectHz = 3.5;
        pectAmp = 0.65;
        f.near = dh < stand + 0.12;
        break;
      }
      case 'flee': {
        // A dash: the tail fans out and sweeps hard, then it coasts.
        f.fleeAge += dt;
        const a = f.fleeAge;
        speed = 0.75 * Math.exp(-a / 0.5) + 0.12;
        want = h.clearWay(f.x, f.z, toTarget, look, f.need);
        turnRate = 9;
        lift = 0.4;
        tailHz = 3.4;
        tailAmp = clamp(1.3 - a * 0.55, 0.2, 1);
        spread = 1;
        scullHz = 6;
        scullAmp = 0.5;
        pectHz = 5;
        pectAmp = 0.35;
        glance = 0.5;
        if (dist < 0.06 || a > 1.8) {
          f.mode = 'hover';
          f.timer = 2 + h.random() * 2;
          f.face = f.heading;
        }
        break;
      }
      case 'puff': {
        f.stageAge += dt;
        const t = f.stageAge;
        lift = 0.15;
        if (f.stage === 0) {
          // Quick gulps of water, each swelling it further.
          const n = Math.min(Math.floor(t / GULP), GULPS - 1);
          const ph = clamp(t / GULP - n, 0, 1);
          inflate = (n + smoothstep(0.15, 0.85, ph)) / GULPS;
          inflateRate = 30;
          gulp = Math.sin(Math.PI * ph);
          mouth = 0.75 * (1 - ph);
          scullHz = 8;
          scullAmp = 0.9;
          pectHz = 7;
          pectAmp = 1;
          if (t >= GULP * GULPS) {
            f.stage = 1;
            f.stageAge = 0;
          }
        } else if (f.stage === 1) {
          // Holding: a prickly ball, fins whirring, turning slowly.
          inflate = 1;
          inflateRate = 8;
          mouth = 0.22;
          f.heading = wrapAngle(f.heading + f.spin * dt);
          want = f.heading;
          scullHz = 9;
          scullAmp = 1;
          pectHz = 8;
          pectAmp = 1;
          tailHz = 6;
          tailAmp = 0.15;
          spread = 0.7;
          glance = 0.5;
          if (t >= f.holdFor) {
            f.stage = 2;
            f.stageAge = 0;
          }
        } else {
          // Letting the water out through the mouth, with a shudder.
          const u = t / 2.5;
          inflate = 1 - smoothstep(0, 1, u);
          inflateRate = 12;
          shudder = clamp(1.2 - u * 1.4, 0, 1);
          mouth = 0.55 * Math.sin(Math.PI * Math.min(u * 1.1, 1));
          f.heading = wrapAngle(f.heading + f.spin * 0.4 * dt);
          want = f.heading;
          scullHz = 6;
          scullAmp = 0.8;
          pectHz = 5;
          pectAmp = 0.8;
          if (u >= 1) {
            // Off it goes, away from whatever bothered it.
            f.mode = 'cruise';
            f.target = this.getaway(f, f.threat, 0.3, 0.8);
            f.timer = 8;
            f.hurry = 2.5;
            f.scared = 4;
            f.pant = 1;
          }
        }
        break;
      }
      case 'rest':
        // Settled on the bottom, fins folded, barely fanning.
        lift = 0;
        fold = 0.85;
        scullHz = 1.2;
        scullAmp = 0.12;
        pectHz = 1.2;
        pectAmp = 0.22;
        glance = 3;
        f.timer -= dt;
        if (night < 0.3) this.next(f, night);
        else if (f.timer <= 0) {
          // Now and then a slow drift somewhere close, then down again.
          f.mode = 'cruise';
          f.target = this.wander(f, 0.15, 0.45);
          f.timer = 10;
        }
        break;
    }

    // Caught by a surge: tumbled along with it, fins flailing, then turning
    // to face into it and swimming hard against it.
    const drift = Math.hypot(f.vx, f.vz);
    if (f.swept > 0 && f.mode !== 'puff') {
      speed = 0;
      want = f.heading + Math.sin(f.rockPhase * 1.3) * 0.8;
      turnRate = 3;
      scullAmp = 1;
      pectAmp = 1;
      scullHz = 6;
      pectHz = 5;
      spread = Math.max(spread, 0.6);
      fold = 0;
    } else if (f.upstream > 0 && drift > 0.03 && f.mode !== 'flee' && f.mode !== 'puff') {
      want = Math.atan2(-f.vz, -f.vx);
      speed = Math.max(speed, Math.min(drift * 0.8, 0.12));
      turnRate = 2.5;
      scullAmp = Math.max(scullAmp, 0.9);
      pectAmp = Math.max(pectAmp, 0.9);
    }

    // Steering and moving.
    const turning = wrapAngle(want - f.heading);
    const before = f.heading;
    f.heading = wrapAngle(f.heading + clamp(turning, -turnRate * dt, turnRate * dt));
    f.turn = lerp(f.turn, wrapAngle(f.heading - before) / Math.max(dt, 1e-4), damp(8, dt));
    f.speed = lerp(f.speed, speed, damp(f.mode === 'flee' ? 14 : 2.5, dt));
    const go = f.mode === 'flee' ? clamp(1 - Math.abs(turning) / 1.5, 0.15, 1) : clamp(1 - Math.abs(turning) / 2.2, 0.25, 1);
    const step = f.speed * go * dt;
    const moved = this.move(f, Math.cos(f.heading) * step + f.vx * dt, Math.sin(f.heading) * step + f.vz * dt);
    if (!moved && f.mode === 'cruise' && f.speed > 0.02) f.target = this.wander(f);
    // A surge keeps shoving while it pours past; the shove dies away after.
    if (senses.surge > 0) {
      const d = Math.hypot(f.x - MOUTH[0], f.z - MOUTH[1]) || 1;
      const dx = ((f.x - MOUTH[0]) / d) * 0.5;
      const dz = ((f.z - MOUTH[1]) / d) * 0.5 + 0.5;
      const l = Math.hypot(dx, dz) || 1;
      const push = senses.surge * 0.22 * dt * (1 + 0.6 * f.inflate);
      f.vx += (dx / l) * push;
      f.vz += (dz / l) * push;
      f.rock = Math.max(f.rock, senses.surge * 0.7);
    }
    const fade = Math.exp(-1.1 * dt);
    f.vx *= fade;
    f.vz *= fade;

    f.inflate = clamp(lerp(f.inflate, inflate, damp(inflateRate, dt)), 0, 1);
    f.gulp = lerp(f.gulp, gulp, damp(f.stage === 0 && f.mode === 'puff' ? 40 : 6, dt));
    f.mouth = lerp(f.mouth, mouth, damp(14, dt));
    f.shudder = lerp(f.shudder, shudder, damp(6, dt));

    // Height: a little off the rock everywhere along it and under the surface.
    const floor = this.floorAt(f, f.x, f.z);
    const ceiling = this.ceiling(f);
    let y = Number.isNaN(yWant) ? floor + lift * f.len : clamp(yWant, floor + 0.01, ceiling);
    if (f.mode === 'puff') y += Math.sin(h.time * 2.3 + f.seed) * 0.006 * f.inflate;
    const oldY = f.y;
    f.y = lerp(f.y, Math.min(y, ceiling), damp(f.mode === 'flee' ? 5 : 2, dt));
    f.y = Math.max(Math.min(f.y, ceiling), floor);
    if (floor > ceiling) {
      // Wedged between the rock and the surface: ease off toward deeper water.
      const n = g.normal(f.x, f.z, 0.1);
      f.vx += n[0] * 0.3 * dt;
      f.vz += n[2] * 0.3 * dt;
    }

    // Pitch: nosing up or down as it climbs or sinks, down to peck, up to
    // look at a hand; the ball sits level. Rocking in a surge.
    f.rock = Math.max(0, f.rock - dt * 0.3);
    f.rockPhase += dt * 2.6;
    const vy = (f.y - oldY) / Math.max(dt, 1e-4);
    const climb = f.mode === 'cruise' || f.mode === 'flee' ? clamp(vy * 3, -0.3, 0.3) * smoothstep(0.02, 0.08, f.speed) : 0;
    const rocking = f.rock * (0.3 + 0.2 * f.inflate);
    f.pitch = lerp(f.pitch, (pitch + climb) * (1 - f.inflate) + rocking * 0.6 * Math.cos(f.rockPhase * 0.8), damp(f.mode === 'peck' ? 10 : 3, dt));
    f.roll = lerp(f.roll, clamp(-f.turn * 0.08, -0.3, 0.3) * (1 - f.inflate) + rocking * Math.sin(f.rockPhase), damp(4, dt));
    f.bend = lerp(f.bend, clamp(f.turn * 0.35, -0.9, 0.9), damp(6, dt));

    // Fins.
    f.scull = (f.scull + dt * scullHz * TAU) % TAU;
    f.pect = (f.pect + dt * pectHz * TAU) % TAU;
    f.tail = (f.tail + dt * tailHz * TAU) % TAU;
    f.scullAmp = lerp(f.scullAmp, scullAmp, damp(4, dt));
    f.pectAmp = lerp(f.pectAmp, pectAmp, damp(4, dt));
    f.tailAmp = lerp(f.tailAmp, tailAmp, damp(tailAmp > f.tailAmp ? 12 : 2, dt));
    f.spread = lerp(f.spread, spread, damp(spread > f.spread ? 10 : 1.5, dt));
    f.fold = lerp(f.fold, fold, damp(1.5, dt));
    f.pant = Math.max(0, f.pant - dt * 0.12);
    f.breathe = (f.breathe + dt * TAU * (0.7 + f.pant * 1.6)) % TAU;

    this.eyes(f, dt, p, watch, glance);

    // A wake when it dashes along near the top.
    f.dropTimer -= dt;
    if (f.y > -0.07 && f.speed > 0.3 && f.dropTimer <= 0) {
      f.dropTimer = 0.1;
      h.drops.push([f.x, f.z, 0.025, 0.0006 * f.speed]);
    }
  }

  /** What to do next after cruising, hovering or pecking. */
  private next(f: Puffer, night: number) {
    const h = this.h;
    const was = f.mode;
    const r = h.random();
    if (night > 0.6 && r < 0.8) {
      if (clearOf(h, f.x, f.z, f.L * 0.5)) {
        f.mode = 'rest';
        f.timer = 15 + h.random() * 25;
      } else {
        // Never down among an anemone's tentacles: a short swim to clear ground first.
        f.mode = 'cruise';
        f.target = this.wander(f, 0.15, 0.45);
        f.timer = 10;
      }
    } else if (was !== 'cruise' && r < 0.7) {
      f.mode = 'cruise';
      f.target = this.wander(f);
      f.timer = 12;
    } else if (r < 0.5) {
      f.mode = 'hover';
      f.timer = 1.5 + h.random() * 3.5;
      f.face = f.heading + (h.random() - 0.5) * 1.6;
    } else if (r < 0.85) {
      f.mode = 'peck';
      f.timer = 2.5 + h.random() * 3;
      f.peckTimer = 0.4;
      f.face = this.upSlope(f);
    } else {
      f.mode = 'cruise';
      f.target = this.wander(f);
      f.timer = 12;
    }
  }

  private flee(f: Puffer, from: Point) {
    f.mode = 'flee';
    f.fleeAge = 0;
    f.scared = 5;
    f.pant = Math.max(f.pant, 0.7);
    f.threat[0] = from[0];
    f.threat[1] = from[1];
    f.target = this.getaway(f, from, 0.4, 0.9);
  }

  /** Away from a threat, by open water clear of the shallow edges if it can. */
  private getaway(f: Puffer, from: Point, min: number, max: number): Point {
    const h = this.h;
    const deep = h.escape(f.x, f.z, from, Math.max(0.22, f.need), min, max);
    if (Math.hypot(deep[0] - f.x, deep[1] - f.z) > min * 0.6) return deep;
    return h.escape(f.x, f.z, from, f.need, min, max);
  }

  private puff(f: Puffer, from: Point) {
    const h = this.h;
    f.threat[0] = from[0];
    f.threat[1] = from[1];
    f.passes[0] = f.passes[1] = f.passes[2] = -100;
    if (f.mode === 'puff') {
      // Poked again: it holds on longer, or swells back up.
      if (f.stage === 1) f.holdFor = Math.min(f.holdFor + 2, f.stageAge + 7);
      else if (f.stage === 2) {
        f.stage = 0;
        f.stageAge = f.inflate * GULPS * GULP;
      }
      return;
    }
    f.mode = 'puff';
    f.stage = 0;
    f.stageAge = f.inflate * GULPS * GULP;
    f.holdFor = 5 + h.random() * 2;
    f.spin = (h.random() < 0.5 ? -1 : 1) * (0.25 + 0.2 * h.random());
    f.pant = 1;
    f.speed *= 0.3;
  }

  /** Each eye flicks about on its own; the one on the hand's side keeps on it. */
  private eyes(f: Puffer, dt: number, hand: Point | null, watch: Point | null, glance: number) {
    const ch = Math.cos(f.heading);
    const sh = Math.sin(f.heading);
    const cp = Math.cos(f.pitch);
    const sp = Math.sin(f.pitch);
    const seen = watch ?? (hand && Math.hypot(hand[0] - f.x, hand[1] - f.z) < 1.2 ? hand : null);
    let lf = 0;
    let ls = 0;
    let lu = 0;
    if (seen) {
      const dx = seen[0] - (f.x + ch * cp * 0.22 * f.len);
      const dy = 0.01 - (f.y + 0.06 * f.len);
      const dz = seen[1] - (f.z + sh * cp * 0.22 * f.len);
      lf = dx * ch * cp + dy * sp + dz * sh * cp;
      ls = -dx * sh + dz * ch;
      lu = -dx * ch * sp + dy * cp - dz * sh * sp;
    }
    this.eye(f.right, 1, dt, !!seen && (!!watch || ls > 0), lf, ls, lu, glance);
    this.eye(f.left, -1, dt, !!seen && (!!watch || ls < 0), lf, ls, lu, glance);
  }

  private eye(e: Eye, sg: number, dt: number, track: boolean, lf: number, ls: number, lu: number, glance: number) {
    const h = this.h;
    if (track) {
      e.wantYaw = clamp(Math.atan2(ls * sg, lf), -0.35, 2.3);
      e.wantPitch = clamp(Math.atan2(lu, Math.hypot(lf, ls)), -0.7, 1.1);
      e.timer = 0.4;
    } else {
      e.timer -= dt;
      if (e.timer <= 0) {
        e.timer = lerp(0.4, 2.6, h.random()) * glance;
        e.wantYaw = lerp(0.35, 2.0, h.random());
        e.wantPitch = lerp(-0.35, 0.7, h.random());
      }
    }
    const k = damp(track ? 10 : 22, dt);
    e.yaw = lerp(e.yaw, e.wantYaw, k);
    e.pitch = lerp(e.pitch, e.wantPitch, k);
  }

  /** Moves it if there is room, sliding along a wall if not. */
  private move(f: Puffer, mx: number, mz: number) {
    const nx = f.x + mx;
    const nz = f.z + mz;
    if (this.swimmable(f, nx, nz)) {
      f.x = nx;
      f.z = nz;
      return true;
    }
    if (this.swimmable(f, nx, f.z)) {
      f.x = nx;
      f.vz *= 0.5;
    } else if (this.swimmable(f, f.x, nz)) {
      f.z = nz;
      f.vx *= 0.5;
    } else {
      f.vx *= 0.3;
      f.vz *= 0.3;
    }
    return false;
  }

  private swimmable(f: Puffer, x: number, z: number) {
    const g = this.h.ground;
    if (g.inPool(x, z, f.need)) return true;
    // Somewhere too shallow already: any way deeper will do.
    return !g.inPool(f.x, f.z, f.need) && g.inPool(x, z, 0.03) && g.height(x, z) < g.height(f.x, f.z);
  }

  /** The lowest its centre can go here without any of it touching the rock. */
  private floorAt(f: Puffer, x: number, z: number) {
    const g = this.h.ground;
    const b = BUILD[f.variety];
    const e = f.inflate;
    const ch = Math.cos(f.heading);
    const sh = Math.sin(f.heading);
    const cp = Math.cos(f.pitch);
    const sp = Math.sin(f.pitch);
    let floor = -Infinity;
    for (let i = 0; i < 6; i++) {
      const a = lerp(b.slimA[i], b.ballA[i], e);
      let below = lerp(b.slimBelow[i], b.ballBelow[i], e);
      if (i === 3) below -= f.fold * 0.03 * (1 - e);
      if (i >= 4) below += f.spread * 0.1 * (1 - e);
      const need = g.height(x + ch * a * cp * f.len, z + sh * a * cp * f.len) + (below * cp - sp * a) * f.len;
      floor = Math.max(floor, need);
    }
    // And out to the sides.
    const w = lerp(b.width, b.ball, e) * f.len;
    const below = lerp(0.06, 0.22, e) * f.len;
    for (let sg = -1; sg <= 1; sg += 2) floor = Math.max(floor, g.height(x - sh * w * sg, z + ch * w * sg) + below);
    return floor + 0.006;
  }

  /** The highest its centre can go and stay under the surface. */
  private ceiling(f: Puffer) {
    const b = BUILD[f.variety];
    const above = lerp(b.slimAbove, b.ballAbove, f.inflate);
    return -0.014 - (above * Math.cos(f.pitch) + Math.abs(Math.sin(f.pitch)) * 0.45 * (1 - f.inflate)) * f.len;
  }

  /** Facing up the slope of the rock here, or as it is if the rock is flat. */
  private upSlope(f: Puffer) {
    const n = this.h.ground.normal(f.x, f.z, 0.12);
    return Math.hypot(n[0], n[2]) > 0.12 ? Math.atan2(-n[2], -n[0]) : f.heading;
  }

  /** Somewhere to swim to with open water all the way. */
  private wander(f: Puffer, min = 0.25, max = 0.85): Point {
    const h = this.h;
    for (let t = 0; t < 24; t++) {
      const a = h.random() * TAU;
      const r = lerp(min, max, h.random());
      const x = f.x + Math.cos(a) * r;
      const z = f.z + Math.sin(a) * r;
      // Open water first, off the shallow edges where the anemones sit.
      if (!h.ground.inPool(x, z, t < 16 ? Math.max(0.22, f.need + 0.015) : f.need + 0.015)) continue;
      if (h.clearRun(f.x, f.z, a, r, f.need) < r - 0.05) continue;
      if (h.hunterNear(x, z, 0.25)) continue;
      if (t < 20 && !clearOf(h, x, z, f.L * 0.5)) continue;
      return [x, z];
    }
    return [f.x, f.z];
  }

  /** Room to swim, well apart from the others. */
  private spawnPoint(depth: number): Point {
    const h = this.h;
    let fallback: Point | null = null;
    for (let t = 0; t < 60; t++) {
      const p = h.poolPoint(depth, 1, 50);
      if (!p) continue;
      fallback ??= p;
      if (h.walls(p[0], p[1], 0.25) > 2) continue;
      let open = 0;
      for (let a = 0; a < 4; a++) open += h.clearRun(p[0], p[1], (a / 4) * TAU, 0.4, depth * 0.8);
      if (open < 0.9) continue;
      if (this.all.some((o) => Math.hypot(o.x - p[0], o.z - p[1]) < 0.9)) continue;
      return p;
    }
    return fallback ?? h.poolPoint(0.08) ?? [0, 0.5];
  }

  /** Two that drift together nudge apart. */
  private separate(dt: number) {
    const all = this.all;
    for (let i = 0; i < all.length; i++) {
      for (let j = i + 1; j < all.length; j++) {
        const a = all[i];
        const b = all[j];
        const dx = b.x - a.x;
        const dz = b.z - a.z;
        const d = Math.hypot(dx, dz);
        const min = (a.L + b.L) * 0.6;
        if (d < min && d > 1e-4) {
          const push = ((min - d) * 0.8 * dt) / d;
          a.vx -= dx * push;
          a.vz -= dz * push;
          b.vx += dx * push;
          b.vz += dz * push;
        }
      }
    }
  }

  private pack() {
    const out = this.kind.data;
    for (let i = 0; i < this.all.length; i++) {
      const f = this.all[i];
      const o = i * FLOATS;
      out[o] = f.x;
      out[o + 1] = f.y;
      out[o + 2] = f.z;
      out[o + 3] = f.heading;
      out[o + 4] = f.L;
      out[o + 5] = f.pitch;
      out[o + 6] = f.roll;
      out[o + 7] = f.inflate;
      out[o + 8] = f.variety;
      out[o + 9] = f.seed;
      out[o + 10] = f.scull;
      out[o + 11] = f.scullAmp;
      out[o + 12] = f.pect;
      out[o + 13] = f.tail;
      out[o + 14] = f.tailAmp;
      out[o + 15] = f.spread;
      out[o + 16] = f.right.yaw;
      out[o + 17] = f.right.pitch;
      out[o + 18] = f.left.yaw;
      out[o + 19] = f.left.pitch;
      out[o + 20] = f.breathe;
      out[o + 21] = f.bend;
      out[o + 22] = f.shudder;
      out[o + 23] = f.mouth;
      out[o + 24] = f.pectAmp;
      out[o + 25] = f.gulp;
      out[o + 26] = f.fold;
      out[o + 27] = 0;
    }
  }
}

export const puffer: SpeciesDef = {
  label: 'puffers',
  code,
  mesh,
  count: COUNTS.puffers,
  floats: FLOATS,
  make: (kind, habitat) => new Puffers(kind, habitat),
};
