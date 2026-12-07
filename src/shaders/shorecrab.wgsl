// Shore crabs: grapsid rock crabs of the waterline (the purple rock crab and
// the Sally Lightfoot) and the green shore crab. A flat, squarish carapace
// slung between eight legs splayed out to the sides, knees up, each foot set
// on the rock under it; two claws that pick at the rock and feed, eyestalks
// that stand up or fold into their sockets, and mouthparts that flutter
// while it eats. Out of the water they glisten.

struct ShoreCrab {
  a: vec4f, // centre of the carapace's rim xyz, heading
  b: vec4f, // up xyz, carapace width
  c: vec4f, // seed, variety, gait phase, stride (widths)
  d: vec4f, // walking velocity forward and to its right (widths/s), turn rate, stepping 0..1
  e: vec4f, // threat 0..1, flatten 0..1, eyes 0 folded..1 up, eye swivel
  f: vec4f, // feeding phase, feeding 0..1, shake 0..1, dash 0..1
}

@group(2) @binding(0) var<storage, read> shoreCrabs: array<ShoreCrab>;

const SHELL_RINGS: i32 = 12;
const SHELL_AROUND: i32 = 64;

struct Body {
  o: vec3f,
  fwd: vec3f,
  up: vec3f,
  side: vec3f, // the crab's right
  // The frame on the ground, without the body's rearing and shivering.
  gfwd: vec3f,
  gside: vec3f,
  w: f32,
}

fn bodyOf(c: ShoreCrab) -> Body {
  let t = frame.camera.w;
  let up0 = normalize(c.b.xyz);
  let h = vec3f(cos(c.a.w), 0.0, sin(c.a.w));
  let fwd0 = normalize(h - up0 * dot(h, up0));
  let side0 = normalize(cross(fwd0, up0));
  // Threatened, it rears its front; shaking off a wave, it shivers.
  let pitch = c.e.x * 0.24;
  let roll = c.f.z * 0.1 * sin(t * 41.0);
  let up1 = up0 * cos(pitch) - fwd0 * sin(pitch);
  var b: Body;
  b.fwd = fwd0 * cos(pitch) + up0 * sin(pitch);
  b.up = up1 * cos(roll) + side0 * sin(roll);
  b.side = side0 * cos(roll) - up1 * sin(roll);
  b.gfwd = fwd0;
  b.gside = side0;
  b.w = c.b.w;
  // A little bob with each step.
  b.o = c.a.xyz + up0 * b.w * 0.014 * c.d.w * sin(c.c.z * TAU * 2.0);
  return b;
}

// Crab space, in carapace widths: x forward, y up, z to its right.
fn atBody(b: Body, p: vec3f) -> vec3f {
  return b.o + (b.fwd * p.x + b.up * p.y + b.side * p.z) * b.w;
}

fn dirBody(b: Body, d: vec3f) -> vec3f {
  return b.fwd * d.x + b.up * d.y + b.side * d.z;
}

// ------------------------------------------------------------ carapace

// Teeth along the front of the carapace, outward from its rounded outline,
// by sample around the rim (0 straight ahead).
fn tooth(v: i32, j: i32) -> f32 {
  let k = min(j, SHELL_AROUND - j);
  if (v == 1) {
    // Green shore crab: three lobes between the eyes and five teeth behind
    // each.
    var t = array<f32, 14>(0.022, -0.016, 0.016, -0.016, -0.04, 0.06, -0.016, 0.062, -0.016, 0.06, -0.014, 0.056, -0.01, 0.048);
    if (k < 14) {
      return t[k];
    }
    return 0.0;
  }
  // Grapsids: a broad, straight brow, a deep socket for each eye with a sharp
  // tooth outside it, and a smaller tooth behind that.
  var t = array<f32, 10>(-0.006, 0.0, 0.0, 0.0, 0.0, 0.0, -0.042, 0.028, -0.008, 0.016);
  if (k < 10) {
    return t[k];
  }
  return 0.0;
}

// The rim of the carapace seen from above: a squarish superellipse for the
// grapsids, a fan wider in front for the green crab.
fn outline(v: i32, j: i32, teeth: f32) -> vec2f {
  let th = -f32(j) / f32(SHELL_AROUND) * TAU;
  let c = cos(th);
  let s = sin(th);
  var a = select(0.44, 0.455, v == 2);
  var n = 3.0;
  var taper = 0.06;
  if (v == 1) {
    a = 0.39;
    n = select(1.9, 2.3, c > 0.0);
    taper = 0.07;
  }
  let r = pow(pow(max(abs(c) / a, 1e-5), n) + pow(max(abs(s) * 2.0, 1e-5), n), -1.0 / n);
  var p = vec2f(c, s) * r;
  p.y *= 1.0 + taper * p.x / a;
  if (v == 1) {
    p.x = max(p.x, -0.35);
  }
  return p + normalize(p) * tooth(v, j) * teeth;
}

// Low swellings between the grooves: the gastric region in front, the cardiac
// behind it and the branchial regions to either side.
fn regions(p: vec2f) -> f32 {
  let g = p - vec2f(0.1, 0.0);
  let cd = p - vec2f(-0.14, 0.0);
  let br = vec2f(p.x + 0.04, abs(p.y) - 0.25);
  return 0.012 * exp(-dot(g, g) / 0.014) + 0.008 * exp(-dot(cd, cd) / 0.006) + 0.012 * exp(-dot(br, br) / 0.016);
}

// Rings from the top of the carapace (0) out to the rim (7) and back in
// underneath (12).
fn shellPoint(v: i32, i: i32, jj: i32) -> vec3f {
  let j = (jj + SHELL_AROUND) % SHELL_AROUND;
  var rhos = array<f32, 13>(0.0, 0.2, 0.4, 0.58, 0.74, 0.87, 0.95, 1.0, 0.97, 0.9, 0.74, 0.42, 0.0);
  var under = array<f32, 5>(0.035, 0.08, 0.145, 0.19, 0.2);
  let k = clamp(i, 0, SHELL_RINGS);
  let r = rhos[k];
  var teeth = 0.0;
  if (k == 7) {
    teeth = 1.0;
  } else if (k == 6 || k == 8) {
    teeth = 0.4;
  }
  let p = outline(v, j, teeth) * r;
  // The rim dips in front, where the brow turns down, and a little behind.
  var y = -0.022 * smoothstep(0.12, 0.42, p.x) - 0.016 * smoothstep(-0.12, -0.4, p.x);
  if (k <= 7) {
    // Grapsids are flat on top with a crisp edge; the green crab is more
    // domed.
    let hgt = select(0.09, 0.13, v == 1);
    let shape = select(vec2f(4.0, 0.35), vec2f(2.6, 0.5), v == 1);
    let dome = hgt * pow(max(1.0 - pow(max(r, 1e-4), shape.x), 0.0), shape.y);
    y += dome * (1.0 - 0.4 * smoothstep(0.0, 0.42, p.x)) + regions(p) * (1.0 - smoothstep(0.75, 0.95, r));
  } else {
    y -= under[k - 8];
  }
  return vec3f(p.x, y, p.y);
}

fn shellNormal(v: i32, i: i32, j: i32) -> vec3f {
  if (i == 0) {
    return vec3f(0.0, 1.0, 0.0);
  }
  if (i == SHELL_RINGS) {
    return vec3f(0.0, -1.0, 0.0);
  }
  let di = shellPoint(v, i + 1, j) - shellPoint(v, i - 1, j);
  let dj = shellPoint(v, i, j + 1) - shellPoint(v, i, j - 1);
  return normalize(cross(di, dj));
}

// ------------------------------------------------------------ legs

// Two bones from `a` toward `target`, the joint between them bent toward
// `pole`. Returns the joint and the end, short of the goal when it is out of
// reach.
fn ik(a: vec3f, goal: vec3f, l1: f32, l2: f32, pole: vec3f) -> array<vec3f, 2> {
  let d = goal - a;
  let len = max(length(d), 1e-6);
  let dn = d / len;
  let reach = clamp(len, abs(l1 - l2) + 1e-5, (l1 + l2) * 0.999);
  let x = (l1 * l1 - l2 * l2 + reach * reach) / (2.0 * reach);
  let hgt = sqrt(max(l1 * l1 - x * x, 0.0));
  var bend = pole - dn * dot(pole, dn);
  if (dot(bend, bend) < 1e-10) {
    bend = vec3f(0.0, 1.0, 0.0) - dn * dn.y;
  }
  return array<vec3f, 2>(a + dn * x + normalize(bend) * hgt, a + dn * reach);
}

fn legScale(v: i32) -> f32 {
  return select(select(1.0, 1.06, v == 2), 0.8, v == 1);
}

// The stepping foot's offset from where it rests (x, z in widths) and how
// high it is lifted (y, 0..1). Legs go in two alternating sets of four: the
// first and third on one side with the second and fourth on the other.
fn footStep(c: ShoreCrab, k: i32, rest: vec2f) -> vec3f {
  let j = k % 4;
  let team = (j + select(1, 0, k < 4)) % 2;
  let phase = fract(c.c.z + 0.5 * f32(team) + 0.06 * f32(j));
  let duty = 0.55;
  // Turning sweeps each foot round the body as well as along.
  let vel = c.d.xy + c.d.z * vec2f(-rest.y, rest.x);
  let motion = max(max(length(c.d.xy), abs(c.d.z) * 0.9), 1e-4);
  let speed = length(vel);
  let stride = c.c.w * min(speed / motion, 1.5);
  let dir = vel / max(speed, 1e-5);
  var along = 0.0;
  var lift = 0.0;
  if (phase < duty) {
    along = 0.5 - phase / duty;
  } else {
    let q = (phase - duty) / (1.0 - duty);
    along = -0.5 + smoothstep(0.0, 1.0, q);
    lift = sin(PI * q);
  }
  let st = c.d.w;
  return vec3f(dir.x * along * stride * st, lift * st, dir.y * along * stride * st);
}

// Joints of a walking leg: inside the body, the base, the knee, the
// carpus-propodus joint, the dactyl's joint and the dactyl's tip.
fn legJoints(c: ShoreCrab, b: Body, k: i32) -> array<vec3f, 6> {
  let v = i32(c.c.y + 0.5);
  let j = k % 4;
  let s = select(-1.0, 1.0, k < 4);
  var rootX = array<f32, 4>(0.17, 0.05, -0.08, -0.2);
  var angle = array<f32, 4>(0.98, 1.32, 1.72, 2.15);
  var reach = array<f32, 4>(0.83, 0.98, 1.0, 0.89);
  var merus = array<f32, 4>(0.46, 0.55, 0.56, 0.5);
  var carpus = array<f32, 4>(0.15, 0.17, 0.17, 0.15);
  var propodus = array<f32, 4>(0.25, 0.29, 0.3, 0.27);
  var dactyl = array<f32, 4>(0.2, 0.23, 0.23, 0.21);
  let ls = legScale(v);
  let flat = c.e.y;
  let threat = c.e.x;
  let narrow = select(0.0, 0.035 * f32(j), v == 1);
  // Low under the rim, so the legs come out from beneath its edge.
  let root = vec3f(rootX[j], -0.14, s * (0.34 - narrow));
  // Where the foot rests: splayed wider when it clamps down.
  let a = angle[j] + flat * 0.1 * (f32(j) - 1.5);
  let rest = root.xz + vec2f(cos(a), s * sin(a)) * reach[j] * ls * (1.0 + 0.14 * flat - 0.04 * threat);
  let stepOff = footStep(c, k, rest);
  let foot = rest + stepOff.xz;
  let w = b.w;
  var tip = c.a.xyz + (b.gfwd * foot.x + b.gside * foot.y) * w;
  tip.y = terrainHeight(tip.xz) + w * (0.012 + stepOff.y * (0.2 + 0.12 * c.f.w));

  let base = atBody(b, root);
  var out = tip - base;
  out -= b.up * dot(out, b.up);
  let outn = normalize(out + b.side * s * 1e-4);
  let dl = dactyl[j] * ls * w;
  let l1 = merus[j] * ls * w;
  let l2 = (carpus[j] + propodus[j]) * ls * w;
  // The dactyl comes down steeply to its point.
  let claw = (b.up * 0.82 - outn * 0.57) * dl;
  var p = tip + claw;
  // Out of reach, the foot is set down nearer in rather than left hanging.
  let dv = p - base;
  let vert = dot(dv, b.up);
  let horiz = dv - b.up * vert;
  let most = (l1 + l2) * 0.985;
  if (dot(dv, dv) > most * most) {
    let hl = max(length(horiz), 1e-6);
    let keep = sqrt(max(most * most - vert * vert, 0.0));
    tip -= horiz * (1.0 - keep / hl);
    tip.y = terrainHeight(tip.xz) + w * (0.012 + stepOff.y * (0.2 + 0.12 * c.f.w));
    p = tip + claw;
  }
  let kp = ik(base, p, l1, l2, b.up + outn * 0.3);
  let knee = kp[0];
  let pe = kp[1];
  let end = pe + normalize(tip - pe + b.up * 1e-6) * dl;
  let cj = mix(knee, pe, carpus[j] / (carpus[j] + propodus[j])) + (b.up * 0.8 + outn * 0.6) * w * 0.04 * ls;
  let inner = atBody(b, vec3f(root.x, -0.07, root.z * 0.55));
  return array<vec3f, 6>(inner, base, knee, cj, pe, end);
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  uv: vec2f,
  local: vec3f,
}

// A ring around a limb: `e1` level and `e2` its upper side, the section
// `flat` times as deep as it is wide.
fn ring(center: vec3f, e1: vec3f, e2: vec3f, theta: f32, r: f32, flat: f32) -> Placed {
  var o: Placed;
  o.world = center + e1 * cos(theta) * r + e2 * sin(theta) * r * flat;
  o.normal = normalize(e1 * cos(theta) * flat + e2 * sin(theta));
  return o;
}

fn legPlace(c: ShoreCrab, b: Body, k: i32, i: i32, theta: f32) -> Placed {
  var segA = array<i32, 15>(0, 1, 1, 1, 1, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4);
  var segT = array<f32, 15>(0.0, 0.0, 0.18, 0.55, 0.9, 0.0, 0.5, 0.0, 0.3, 0.65, 0.94, 0.0, 0.4, 0.75, 1.0);
  var rad = array<f32, 15>(0.05, 0.055, 0.072, 0.08, 0.07, 0.05, 0.06, 0.044, 0.052, 0.048, 0.04, 0.032, 0.025, 0.014, 0.002);
  var flats = array<f32, 15>(0.6, 0.6, 0.46, 0.44, 0.5, 0.8, 0.7, 0.75, 0.56, 0.56, 0.62, 0.8, 0.82, 0.88, 1.0);
  let v = i32(c.c.y + 0.5);
  var J = legJoints(c, b, k);
  let a = segA[i];
  let t = segT[i];
  let center = mix(J[a], J[a + 1], t);
  var tg = normalize(J[a + 1] - J[a] + vec3f(1e-7, 0.0, 0.0));
  if (t == 0.0 && a > 0) {
    tg = normalize(tg + normalize(J[a] - J[a - 1] + vec3f(1e-7, 0.0, 0.0)));
  }
  let rb = ringBasis(tg);
  let thick = select(1.0, 0.85, v == 1);
  let r = atLeastPixel(rad[i] * thick * b.w, center);
  var o = ring(center, rb[0], rb[1], theta, r, flats[i]);
  // Round off the dactyl's point.
  o.normal = normalize(mix(o.normal, tg, smoothstep(12.0, 14.0, f32(i)) * 0.8));
  return o;
}

// ------------------------------------------------------------ claws

struct Claw {
  base: vec3f,
  elbow: vec3f,
  wrist: vec3f,
  dir: vec3f,   // along the palm toward the fingers
  up: vec3f,    // the palm's upper edge, where the moving finger hinges
  lat: vec3f,   // dir x up
  gape: f32,
  size: f32,    // palm and fingers, in world units per width
}

// Where the wrist is (crab space) and which way the palm points, blended from
// rest, picking at the rock and feeding, the threat display and clamping
// down. Built for the right claw and mirrored for the left.
fn clawOf(c: ShoreCrab, b: Body, s: f32) -> Claw {
  let v = i32(c.c.y + 0.5);
  let seed = c.c.x;
  let t = frame.camera.w;
  let threat = c.e.x;
  let flat = c.e.y;
  let feed = c.f.y;
  // Robust on the green crab, small and neat on the Sally Lightfoot.
  var sizes = array<f32, 3>(1.1, 1.16, 0.9);
  let size = sizes[v];
  let span = 0.5 * size;
  var wrist = vec3f(0.5, -0.05, 0.26);
  var dir = normalize(vec3f(0.62, -0.32, -0.72));
  var gape = 0.1 + 0.06 * sin(t * 0.7 + seed + s);
  if (feed > 0.001) {
    let ph = c.f.x + select(0.5, 0.0, s > 0.0);
    let q = fract(ph);
    let n = floor(ph + 0.3);
    let h1 = hash1(n * 1.37 + seed + s * 3.1);
    let h2 = hash1(n * 2.11 + seed * 1.3 + s);
    // Picking at the rock ahead, the fingertips scrape back toward it.
    let scrape = clamp(q / 0.35, 0.0, 1.0);
    var tipL = vec3f(0.7 + 0.14 * h1 - 0.08 * scrape, 0.0, 0.26 + 0.16 * h2);
    let tipW = c.a.xyz + (b.gfwd * tipL.x + b.gside * tipL.z * s) * b.w;
    tipL.y = (terrainHeight(tipW.xz) - b.o.y) / b.w + 0.02;
    let pickDir = normalize(vec3f(0.45, -0.8, -0.35));
    let pickWrist = tipL - pickDir * span;
    // At the mouth, the fingers held to it from the side.
    let mouthDir = normalize(vec3f(-0.15, -0.3, -1.0));
    let mouthWrist = vec3f(0.46, -0.1, 0.03) - mouthDir * span;
    let up = smoothstep(0.35, 0.55, q) * (1.0 - smoothstep(0.85, 1.0, q));
    let jig = 0.012 * sin(t * 13.0 + s) * up;
    let fw = mix(pickWrist, mouthWrist, up) + vec3f(0.0, jig, 0.0);
    let fd = normalize(mix(pickDir, mouthDir, up));
    let fg = mix(0.45 * (1.0 - smoothstep(0.05, 0.3, q)) + 0.45 * smoothstep(0.85, 1.0, q), 0.04, up);
    wrist = mix(wrist, fw, feed);
    dir = normalize(mix(dir, fd, feed));
    gape = mix(gape, fg, feed);
  }
  // Clamped down against a wave: tucked in low.
  let tuck = flat * (1.0 - threat);
  wrist = mix(wrist, vec3f(0.44, -0.15, 0.27), tuck);
  dir = normalize(mix(dir, normalize(vec3f(0.55, -0.42, -0.7)), tuck));
  gape = mix(gape, 0.0, tuck);
  // Threat display: raised high, spread wide, open.
  let sway = 0.025 * sin(t * 1.7 + s * 2.0 + seed);
  wrist = mix(wrist, vec3f(0.5, 0.28 + sway, 0.58), threat);
  dir = normalize(mix(dir, normalize(vec3f(0.5, 0.62, 0.6)), threat));
  gape = mix(gape, 0.85, threat);
  wrist.z *= s;
  dir.z *= s;

  var o: Claw;
  o.size = size * b.w;
  o.base = atBody(b, vec3f(0.3, -0.1, s * 0.18));
  let goal = atBody(b, wrist);
  // The elbow tucks out and down under the front of the carapace, and lifts
  // with the claws in a display.
  let pole = mix(vec3f(0.25, -0.3, s), vec3f(0.15, 0.55, s), threat);
  let e = ik(o.base, goal, 0.4 * b.w, 0.22 * b.w, dirBody(b, pole));
  o.elbow = e[0];
  o.wrist = e[1];
  o.dir = normalize(dirBody(b, dir));
  var up = b.up - o.dir * dot(b.up, o.dir);
  if (dot(up, up) < 1e-4) {
    up = b.fwd - o.dir * dot(b.fwd, o.dir);
  }
  o.up = normalize(up);
  o.lat = cross(o.dir, o.up);
  o.gape = gape;
  return o;
}

const PALM: f32 = 0.28;
const FINGER: f32 = 0.22;

// The cheliped: merus, carpus, then the tall palm running out into the fixed
// finger.
fn clawPlace(c: ShoreCrab, b: Body, s: f32, i: i32, theta: f32) -> Placed {
  var segA = array<i32, 14>(0, 0, 0, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 3);
  var segT = array<f32, 14>(0.0, 0.33, 0.7, 0.0, 0.5, 0.0, 0.22, 0.55, 0.88, 0.0, 0.3, 0.6, 0.85, 1.0);
  var rad = array<f32, 14>(0.05, 0.064, 0.06, 0.05, 0.066, 0.064, 0.108, 0.124, 0.12, 0.072, 0.05, 0.035, 0.02, 0.004);
  let cl = clawOf(c, b, s);
  let palmEnd = cl.wrist + cl.dir * PALM * cl.size - cl.up * 0.03 * cl.size;
  let fixedTip = palmEnd + normalize(cl.dir + cl.up * 0.1) * FINGER * cl.size;
  var J = array<vec3f, 5>(cl.base, cl.elbow, cl.wrist, palmEnd, fixedTip);
  let a = segA[i];
  let t = segT[i];
  let center = mix(J[a], J[a + 1], t);
  let r = atLeastPixel(rad[i] * cl.size, center);
  var o: Placed;
  if (i < 5) {
    var tg = normalize(J[a + 1] - J[a] + vec3f(1e-7, 0.0, 0.0));
    if (t == 0.0 && a > 0) {
      tg = normalize(tg + normalize(J[a] - J[a - 1] + vec3f(1e-7, 0.0, 0.0)));
    }
    let rb = ringBasis(tg);
    o = ring(center, rb[0], rb[1], theta, r, 0.8);
  } else {
    // Flat-sided and deep, the moving finger hinged at its upper edge.
    let lat = 0.62;
    o.world = center + cl.lat * cos(theta) * r * lat + cl.up * sin(theta) * r;
    o.normal = normalize(cl.lat * cos(theta) + cl.up * sin(theta) * lat);
    o.normal = normalize(mix(o.normal, cl.dir, smoothstep(11.0, 13.0, f32(i)) * 0.8));
  }
  return o;
}

// The moving finger (dactyl), hinged at the top of the palm's end.
fn fingerPlace(c: ShoreCrab, b: Body, s: f32, i: i32, theta: f32) -> Placed {
  var rad = array<f32, 7>(0.05, 0.046, 0.04, 0.032, 0.022, 0.012, 0.003);
  let cl = clawOf(c, b, s);
  let hinge = cl.wrist + cl.dir * PALM * 0.94 * cl.size + cl.up * 0.062 * cl.size;
  let ang = cl.gape - 0.26;
  let d = cl.dir * cos(ang) + cl.up * sin(ang);
  let nrm = cl.up * cos(ang) - cl.dir * sin(ang);
  let u = f32(i) / 6.0;
  let len = FINGER * 1.04 * cl.size;
  // Hooked a little at the tip, toward the fixed finger.
  let center = hinge + d * len * u - nrm * len * 0.14 * u * u;
  let tg = normalize(d - nrm * 0.28 * u);
  let side = cross(tg, cl.lat);
  let r = atLeastPixel(rad[i] * cl.size, center);
  var o: Placed;
  o.world = center + cl.lat * cos(theta) * r * 0.62 - side * sin(theta) * r;
  o.normal = normalize(cl.lat * cos(theta) - side * sin(theta) * 0.62);
  o.normal = normalize(mix(o.normal, tg, smoothstep(4.0, 6.0, f32(i)) * 0.8));
  return o;
}

// ------------------------------------------------------------ eyes, mouthparts, antennae

fn eyePlace(c: ShoreCrab, b: Body, s: f32, i: i32, theta: f32) -> Placed {
  // A slim stalk, then the cornea: a rounded bulb wrapped over its end.
  var along = array<f32, 7>(0.0, 0.3, 0.593, 0.717, 0.888, 0.979, 1.0);
  var rad = array<f32, 7>(0.028, 0.026, 0.028, 0.046, 0.042, 0.02, 0.0);
  var bend = array<f32, 7>(0.0, 0.0, -0.5, -0.26, 0.52, 1.13, 1.57);
  let v = i32(c.c.y + 0.5);
  let socket = select(6, 4, v == 1);
  let jj = select(socket, SHELL_AROUND - socket, s > 0.0);
  let o2 = outline(v, jj, 0.0) * 0.92;
  let base = vec3f(o2.x, -0.012, o2.y);
  // Standing up and looking about, or folded down sideways into its socket.
  let eyes = c.e.z;
  var d = normalize(mix(vec3f(0.3, 0.04, s), vec3f(0.22, 1.0, s * 0.3), eyes));
  let sw = c.e.w * eyes + 0.08 * s * eyes;
  d = vec3f(d.x * cos(sw) - d.z * sin(sw), d.y, d.x * sin(sw) + d.z * cos(sw));
  let len = select(0.155, 0.12, v == 1);
  let center = atBody(b, base + d * len * along[i]);
  let tg = dirBody(b, d);
  let rb = ringBasis(tg);
  let r = rad[i] * b.w;
  var o = ring(center, rb[0], rb[1], theta, r, 1.0);
  o.normal = normalize(o.normal * cos(bend[i]) + tg * sin(bend[i]));
  return o;
}

// The third maxillipeds: two plates over the mouth that flutter as it eats.
fn mouthPlace(c: ShoreCrab, b: Body, s: f32, u: f32, w: f32) -> Placed {
  let t = frame.camera.w;
  let flutter = c.f.y * (0.5 + 0.5 * sin(t * 15.0 + s * 1.4)) + 0.15 * (0.5 + 0.5 * sin(t * 1.3 + s));
  let x = mix(0.37, 0.25, u) + 0.03 * (1.0 - w) * flutter * (1.0 - 0.5 * u);
  let y = mix(-0.08, -0.17, u);
  let z = s * mix(0.01, 0.085, w);
  var o: Placed;
  o.world = atBody(b, vec3f(x, y, z));
  o.normal = dirBody(b, normalize(vec3f(0.65, -0.76, 0.0)));
  return o;
}

fn antennaPlace(c: ShoreCrab, b: Body, s: f32, i: i32, theta: f32) -> Placed {
  let t = frame.camera.w;
  let u = f32(i) / 4.0;
  let flick = 0.12 * sin(t * 3.1 + s * 2.0 + c.c.x);
  let d = normalize(vec3f(0.75, 0.3 + flick, s * 0.55));
  let base = vec3f(0.42, -0.03, s * 0.05);
  let center = atBody(b, base + d * 0.11 * u);
  let tg = dirBody(b, d);
  let rb = ringBasis(tg);
  let r = atLeastPixel(0.007 * (1.0 - 0.6 * u) * b.w, center);
  return ring(center, rb[0], rb[1], theta, r, 1.0);
}

fn place(vertex: vec4f, c: ShoreCrab) -> Placed {
  let b = bodyOf(c);
  let part = i32(vertex.x + 0.5);
  let v = i32(c.c.y + 0.5);
  var o: Placed;
  if (part == 0) {
    let i = i32(round(vertex.y * f32(SHELL_RINGS)));
    let j = i32(round(vertex.z * f32(SHELL_AROUND))) % SHELL_AROUND;
    let p = shellPoint(v, i, j);
    o.world = atBody(b, p);
    o.normal = dirBody(b, shellNormal(v, i, j));
    o.local = p;
  } else if (part <= 8) {
    o = legPlace(c, b, part - 1, i32(round(vertex.y * 14.0)), vertex.z * TAU);
  } else if (part <= 10) {
    o = clawPlace(c, b, select(-1.0, 1.0, part == 9), i32(round(vertex.y * 13.0)), vertex.z * TAU);
  } else if (part <= 12) {
    o = fingerPlace(c, b, select(-1.0, 1.0, part == 11), i32(round(vertex.y * 6.0)), vertex.z * TAU);
  } else if (part <= 14) {
    o = eyePlace(c, b, select(-1.0, 1.0, part == 13), i32(round(vertex.y * 6.0)), vertex.z * TAU);
  } else if (part <= 16) {
    o = mouthPlace(c, b, select(-1.0, 1.0, part == 15), vertex.y, vertex.z);
  } else {
    o = antennaPlace(c, b, select(-1.0, 1.0, part == 17), i32(round(vertex.y * 4.0)), vertex.z * TAU);
  }
  o.uv = vertex.yz;
  return o;
}

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) uv: vec2f,
  @location(3) local: vec3f,
  @location(4) @interpolate(flat) id: u32,
  @location(5) @interpolate(flat) part: f32,
}

@vertex
fn vs(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> VsOut {
  let p = place(vertex, shoreCrabs[id]);
  var o: VsOut;
  o.position = frame.viewProj * vec4f(p.world, 1.0);
  o.world = p.world;
  o.normal = p.normal;
  o.uv = p.uv;
  o.local = p.local;
  o.id = id;
  o.part = vertex.x;
  return o;
}

@vertex
fn vsShadow(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> @builtin(position) vec4f {
  return frame.sunViewProj * vec4f(place(vertex, shoreCrabs[id]).world, 1.0);
}

// ------------------------------------------------------------ colour

struct Skin {
  shell: vec3f,  // carapace
  dark: vec3f,   // its darker mottling
  fleck: vec3f,  // speckles and flecks
  under: vec3f,  // underside
  leg: vec3f,
  band: vec3f,   // bands on the legs
  claw: vec3f,
  tip: vec3f,    // fingertips
}

fn skinOf(v: i32) -> Skin {
  var k: Skin;
  if (v == 1) {
    // Green shore crab: mottled olive, yellow-green beneath, dark tips.
    k.shell = vec3f(0.04, 0.05, 0.014);
    k.dark = vec3f(0.013, 0.017, 0.006);
    k.fleck = vec3f(0.13, 0.14, 0.035);
    k.under = vec3f(0.3, 0.29, 0.06);
    k.leg = vec3f(0.052, 0.062, 0.018);
    k.band = vec3f(0.12, 0.13, 0.034);
    k.claw = vec3f(0.05, 0.06, 0.018);
    k.tip = vec3f(0.015, 0.012, 0.01);
  } else if (v == 2) {
    // Sally Lightfoot: vivid red-orange with pale flecks, bluish beneath,
    // pale claws.
    k.shell = vec3f(0.6, 0.06, 0.012);
    k.dark = vec3f(0.24, 0.018, 0.006);
    k.fleck = vec3f(0.88, 0.58, 0.2);
    k.under = vec3f(0.42, 0.52, 0.62);
    k.leg = vec3f(0.55, 0.065, 0.014);
    k.band = vec3f(0.8, 0.42, 0.13);
    k.claw = vec3f(0.62, 0.3, 0.22);
    k.tip = vec3f(0.8, 0.74, 0.64);
  } else {
    // Purple rock crab: purple-black with pale speckles, legs banded
    // purple and cream, claws purple with pale tips.
    k.shell = vec3f(0.036, 0.01, 0.034);
    k.dark = vec3f(0.011, 0.004, 0.011);
    k.fleck = vec3f(0.38, 0.32, 0.33);
    k.under = vec3f(0.28, 0.22, 0.26);
    k.leg = vec3f(0.046, 0.013, 0.042);
    k.band = vec3f(0.36, 0.3, 0.25);
    k.claw = vec3f(0.056, 0.016, 0.05);
    k.tip = vec3f(0.7, 0.62, 0.52);
  }
  return k;
}

// Rounded granules over the shell, as a height in 0..1.
fn granules(q: vec2f) -> f32 {
  let g = voronoi(q * 46.0);
  let h = 1.0 - smoothstep(0.0, 0.36 + 0.14 * g.z, g.x);
  return h * h;
}

// Grooves dividing the carapace's regions: the curved cervical groove and the
// H between the gastric and cardiac regions.
fn grooves(p: vec2f) -> f32 {
  let z = abs(p.y);
  // The cervical groove arcs back from the middle toward the sides, fading
  // out as it goes.
  let cervical = abs(p.x - (0.02 - 0.9 * z * z)) / 0.022 + smoothstep(0.16, 0.3, z) * 2.0;
  // The H between the gastric and cardiac regions, faint.
  let arms = abs(z - 0.085 - 0.1 * p.x) / 0.016 + smoothstep(0.06, 0.12, abs(p.x + 0.02)) * 2.0;
  let d = min(cervical, arms * 1.4);
  return (1.0 - smoothstep(0.2, 1.0, d)) * 0.85;
}

@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let c = shoreCrabs[in.id];
  let v = i32(c.c.y + 0.5);
  let seed = c.c.x;
  let part = i32(in.part + 0.5);
  let t = frame.camera.w;
  var n = normalize(in.normal);
  if (!front) {
    n = -n;
  }
  let view = normalize(frame.camera.xyz - in.world);
  let k = skinOf(v);
  let b = bodyOf(c);
  var albedo = k.shell;
  var rough = 0.3;
  var spec = 0.7;
  var emit = vec3f(0.0);

  if (part == 0) {
    let p = in.local.xz;
    let q = vec2f(p.x, abs(p.y));
    let top = 1.0 - smoothstep(0.56, 0.63, in.uv.x);
    let mottle = fbm3(q * 7.0 + seed);
    var shell = mix(k.shell, k.dark, smoothstep(0.42, 0.72, mottle));
    var fleck = 0.0;
    if (v == 0) {
      // Pale speckles of all sizes, thickest toward the edges, and a few
      // paler clouds.
      let sp = voronoi(q * 30.0 + seed);
      let size = mix(0.05, 0.17, sp.z);
      let edge = 0.25 + 0.75 * smoothstep(0.12, 0.45, length(p));
      fleck = (1.0 - smoothstep(size * 0.6, size, sp.x)) * step(0.45, fract(sp.z * 7.3)) * edge * mix(0.5, 1.0, sp.z);
      let fine = voronoi(q * 70.0 + seed * 2.0);
      fleck = max(fleck, (1.0 - smoothstep(0.05, 0.12, fine.x)) * step(0.6, fine.z) * edge * 0.55);
      shell = mix(shell, k.shell * 1.8, smoothstep(0.5, 0.85, fbm3(q * 4.0 + seed + 3.0)) * 0.5);
    } else if (v == 2) {
      // Fine pale flecks strung along the transverse ridges, the red
      // brightest toward the edges.
      let ridge = sin((p.x * 0.85 + 0.9 * q.y * q.y) * 80.0 + vnoise(q * 9.0 + seed) * 4.0);
      let sp = vnoise(q * 45.0 + seed);
      fleck = smoothstep(0.6, 0.98, ridge) * smoothstep(0.5, 0.78, sp) * 0.85;
      let dot2 = voronoi(q * 26.0 + seed);
      fleck = max(fleck, (1.0 - smoothstep(0.05, 0.11, dot2.x)) * step(0.7, dot2.z) * 0.7);
      shell = mix(shell, k.shell * 1.3 + vec3f(0.0, 0.03, 0.0), smoothstep(0.2, 0.45, length(p)) * 0.5);
    } else {
      // Soft paler mottling, a scatter of small pale spots, and yellower
      // toward the toothed edges.
      fleck = smoothstep(0.55, 0.85, fbm3(q * 10.0 + seed)) * 0.5;
      let sp = voronoi(q * 34.0 + seed);
      fleck = max(fleck, (1.0 - smoothstep(0.06, 0.13, sp.x)) * step(0.7, sp.z) * 0.45);
      shell = mix(shell, k.fleck * 0.8, smoothstep(0.32, 0.47, length(p)) * smoothstep(-0.1, 0.2, p.x) * 0.45);
    }
    shell = mix(shell, k.fleck, fleck);
    let groove = grooves(p) * top;
    shell *= 1.0 - groove * 0.3;
    // The side walls the colour of the shell, only the underside pale.
    let wall = mix(k.shell, k.dark, 0.3) * (0.9 + 0.2 * mottle);
    let belly = mix(wall, k.under, smoothstep(0.76, 0.86, in.uv.x));
    albedo = mix(belly, shell, top);
    // Granules and the grooves in the surface (the green crab smoother).
    let e = 0.0012;
    let ga = select(0.3, 0.16, v == 1);
    let o = vec2f(seed * 3.0, seed * 1.3);
    let g0 = granules(q + o) * ga - grooves(q) * 0.3;
    let gx = granules(q + o + vec2f(e, 0.0)) * ga - grooves(q + vec2f(e, 0.0)) * 0.3 - g0;
    let gz = granules(q + o + vec2f(0.0, e)) * ga - grooves(q + vec2f(0.0, e)) * 0.3 - g0;
    let zs = select(-1.0, 1.0, p.y >= 0.0);
    n = normalize(n - (b.fwd * gx + b.side * gz * zs) / e * 0.004 * top);
  } else if (part <= 8) {
    // Legs: banded, paler underneath, pale at the joints, the dactyl's
    // point dark.
    let u = in.uv.x;
    let under = smoothstep(0.2, 0.7, -sin(in.uv.y * TAU));
    let marble = vnoise(vec2f(u * 34.0, in.uv.y * 5.0) + seed);
    var bands = 0.0;
    if (v == 0) {
      // Cream blotches, gathered into a ragged band toward the far end of
      // each segment.
      var seg = u / (5.0 / 14.0);
      if (u >= 11.0 / 14.0) {
        seg = (u - 11.0 / 14.0) / (3.0 / 14.0);
      } else if (u >= 7.0 / 14.0) {
        seg = (u - 7.0 / 14.0) / (4.0 / 14.0);
      } else if (u >= 5.0 / 14.0) {
        seg = (u - 5.0 / 14.0) / (2.0 / 14.0);
      }
      let blot = vnoise(vec2f(u * 46.0, in.uv.y * 7.0) + seed * 1.7);
      let band = 1.0 - smoothstep(0.03, 0.1, abs(seg - 0.74 + (blot - 0.5) * 0.08));
      let speck = smoothstep(0.74, 0.86, vnoise(vec2f(u * 110.0, in.uv.y * 12.0) + seed * 2.3));
      bands = max(band * smoothstep(0.2, 0.45, blot + 0.25), speck * 0.7) * 0.8;
    } else if (v == 2) {
      bands = smoothstep(0.55, 0.85, vnoise(vec2f(u * 55.0, in.uv.y * 6.0) + seed)) * 0.7;
    } else {
      bands = smoothstep(0.5, 0.85, vnoise(vec2f(u * 14.0, in.uv.y * 3.0) + seed)) * 0.4;
    }
    albedo = mix(k.leg, k.band, bands);
    albedo = mix(albedo, k.under, under * 0.55);
    // The soft joints between the segments.
    let gap = min(min(abs(u - 5.0 / 14.0), abs(u - 7.0 / 14.0)), abs(u - 11.0 / 14.0));
    let joint = 1.0 - smoothstep(0.006, 0.022, gap);
    albedo = mix(albedo, mix(k.under, k.dark, 0.35), joint * 0.6);
    albedo = mix(albedo, vec3f(0.05, 0.03, 0.018), smoothstep(0.88, 0.97, u));
  } else if (part <= 12) {
    // Claws: granular, the fingertips pale (or dark on the green crab).
    let u = in.uv.x;
    var tipMask = 0.0;
    if (part <= 10) {
      tipMask = smoothstep(0.72, 0.9, u);
      albedo = mix(k.leg, k.claw, smoothstep(0.3, 0.4, u));
    } else {
      tipMask = smoothstep(0.45, 0.75, u);
      albedo = k.claw;
    }
    let gr = vnoise(in.world.xz * 2600.0 + in.uv * 7.0);
    albedo *= 0.85 + 0.3 * gr;
    if (v == 2) {
      albedo = mix(albedo, k.leg, (1.0 - smoothstep(0.2, 0.45, u)) * select(0.0, 1.0, part <= 10));
    }
    albedo = mix(albedo, k.tip, tipMask);
  } else if (part <= 14) {
    // Eyestalks: the stalk the colour of the shell, the eye dark and glossy.
    let u = in.uv.x;
    let eye = smoothstep(0.42, 0.52, u);
    albedo = mix(mix(k.shell, k.under, 0.1), vec3f(0.012, 0.01, 0.012), eye);
    rough = mix(0.3, 0.05, eye);
    spec = mix(0.7, 1.6, eye);
    emit = vec3f(0.25, 0.3, 0.2) * eye * frame.grade.y * 0.04 * pow(max(dot(n, view), 0.0), 4.0);
  } else if (part <= 16) {
    albedo = mix(k.under, k.shell, 0.45) * 0.8;
    if (dot(n, view) < 0.0) {
      n = -n;
    }
  } else {
    albedo = mix(k.shell, k.under, 0.4);
  }

  // Wet: out of the water it glistens.
  let water = waterSurface(in.world.xz).x;
  let dry = smoothstep(-0.002, 0.004, in.world.y - water);
  rough = mix(rough, 0.12, dry);
  spec = mix(spec, 0.42, dry);

  let s = Surface(albedo, rough, spec, 1.0, 0.2);
  let color = shade(in.world, n, view, s, in.position.xy) + emit;
  return sceneOut(color, in.world);
}
