// Shelled molluscs: limpets, black nerites, zebra top shells, chitons and
// periwinkles. One mesh takes every shape: part 0 is the shell (a ribbed
// cone, a glossy dome, eight plates, or a tube coiled along a logarithmic
// spiral), part 1 the foot, mantle skirt or girdle, parts 2 and 3 a snail's
// tentacles and part 4 its head. Shells out of the water glisten while
// they're wet and dry pale and chalky in the sun.

struct Shell {
  a: vec4f, // x, y, z, heading
  b: vec4f, // up xyz, size
  c: vec4f, // variety + seed, out 0..1, clamped 0..1, wet 0..1
  d: vec4f, // crawl phase, moving 0..1, wary 0..1, unused
}

@group(2) @binding(0) var<storage, read> shells: array<Shell>;

const LIMPET: i32 = 0;
const NERITE: i32 = 1;
const TOP: i32 = 2;
const CHITON: i32 = 3;
const WINKLE: i32 = 4;

// The terrain grid reaches this far past the height texture (terrain.wgsl).
const ROCK_EXTEND: f32 = 1.45;

fn rockVertex(c: vec2f) -> f32 {
  let g = c / (ROCK_GRID - 1.0);
  return terrainHeight(TERRAIN_CENTER + (g * 2.0 - 1.0) * TERRAIN_HALF * ROCK_EXTEND);
}

// The rock as it is drawn, flat triangles between the terrain grid's
// vertices, so a rim meets it exactly.
fn rockAt(xz: vec2f) -> f32 {
  let g = ((xz - TERRAIN_CENTER) / (TERRAIN_HALF * ROCK_EXTEND) * 0.5 + 0.5) * (ROCK_GRID - 1.0);
  let c = floor(g);
  let f = g - c;
  let h10 = rockVertex(c + vec2f(1.0, 0.0));
  let h01 = rockVertex(c + vec2f(0.0, 1.0));
  if (f.x + f.y <= 1.0) {
    let h00 = rockVertex(c);
    return h00 + (h10 - h00) * f.x + (h01 - h00) * f.y;
  }
  let h11 = rockVertex(c + 1.0);
  return h11 + (h01 - h11) * (1.0 - f.x) + (h10 - h11) * (1.0 - f.y);
}

struct Pose {
  o: vec3f,
  up: vec3f,
  fwd: vec3f,
  left: vec3f,
  size: f32,
  variety: i32,
  seed: f32,
  ext: f32,
  grip: f32,
  wet: f32,
  phase: f32,
  moving: f32,
  wary: f32,
}

fn poseOf(s: Shell) -> Pose {
  var p: Pose;
  p.o = s.a.xyz;
  p.up = normalize(s.b.xyz);
  let h = vec3f(cos(s.a.w), 0.0, sin(s.a.w));
  var f = h - p.up * dot(h, p.up);
  if (dot(f, f) < 1e-6) {
    f = cross(vec3f(1.0, 0.0, 0.0), p.up);
  }
  p.fwd = normalize(f);
  p.left = cross(p.up, p.fwd);
  p.size = s.b.w;
  p.variety = i32(floor(s.c.x));
  p.seed = fract(s.c.x);
  p.ext = s.c.y;
  p.grip = s.c.z;
  p.wet = s.c.w;
  p.phase = s.d.x;
  p.moving = s.d.y;
  p.wary = s.d.z;
  return p;
}

// A snail's shell: a tube whose cross-section (an ellipse, squashed on the
// side toward the axis and underneath) grows by `expand` every turn while
// it winds down and out from the apex. Right-handed (dextral), as nearly all
// are: seen from the apex it turns clockwise as it grows.
struct Coil {
  e1: vec3f,
  e2: vec3f,
  e3: vec3f,
  turns: f32,
  grow: f32,
  d: f32,
  h: f32,
  ar: f32,
  az: f32,
  inner: f32,
  base: f32,
  oblique: f32,
  shift: vec3f,
  scale: f32,
}

fn coilTurns(vr: i32) -> f32 {
  if (vr == TOP) {
    return 5.6;
  }
  return 4.6;
}

fn coilOf(vr: i32) -> Coil {
  var c: Coil;
  c.turns = coilTurns(vr);
  // Periwinkle: a pointed spire and a big, rounded last whorl.
  var expand = 2.4;
  var tilt = 0.95;
  c.d = 0.45;
  c.h = 1.15;
  c.ar = 0.42;
  c.az = 0.6;
  c.inner = 0.85;
  c.base = 1.0;
  c.oblique = 0.02;
  if (vr == TOP) {
    // A broad cone of five rounded whorls on a flattish base, the opening
    // slanting under, onto the foot.
    expand = 1.75;
    tilt = 0.6;
    c.d = 0.5;
    c.h = 0.95;
    c.ar = 0.36;
    c.az = 0.42;
    c.inner = 1.0;
    c.base = 0.55;
    c.oblique = 0.05;
  }
  c.grow = c.turns * log(expand);
  // The spire leans back. The lip is on the right, as on any right-handed
  // shell, and the last whorl comes down round it onto the foot.
  c.e3 = vec3f(0.0, cos(tilt), -sin(tilt));
  c.e1 = vec3f(-1.0, 0.0, 0.0);
  c.e2 = -vec3f(0.0, sin(tilt), cos(tilt));
  // Measured over the finished surface (slanted lip included): `scale`
  // makes its longest side 1, `shift` centres it over the foot and rests its
  // lowest point on it.
  if (vr == TOP) {
    c.scale = 0.7299;
    c.shift = vec3f(0.0324, 0.895, -0.4734);
  } else {
    c.scale = 0.6831;
    c.shift = vec3f(0.1225, 0.8097, -0.7368);
  }
  return c;
}

// A point of the local mesh: where it is, a point inside the surface there
// (which side is out), and its pattern coordinates.
struct Pt {
  p: vec3f,
  c: vec3f,
  uv: vec4f,
}

fn tucked() -> Pt {
  var o: Pt;
  o.p = vec3f(0.0, 0.08, 0.0);
  o.c = vec3f(0.0, -1.0, 0.0);
  return o;
}

// Round the section, more steps on the outside, which shows, than on the
// inside, which is hidden against the turn before.
fn coilTheta(v: f32) -> f32 {
  return v * TAU - 0.45 * sin(v * TAU);
}

// u runs from the apex to the lip in steps that keep facets about the same
// size on screen; theta runs round the section (0 out from the axis, a
// quarter turn toward the apex). The lip slants back from the suture, so
// the opening faces down onto the foot rather than straight along the coil.
fn coilAt(c: Coil, u: f32, theta: f32) -> Pt {
  let tEnd = 1.0 - c.oblique * 0.5 * (1.0 - sin(theta));
  let sq = mix(exp(-0.5 * c.grow), exp(0.5 * c.grow * (tEnd - 1.0)), u);
  let g = sq * sq;
  let t = 1.0 + log(g) / c.grow;
  let ph = (t - 1.0) * c.turns * TAU;
  let r = c.e1 * cos(ph) + c.e2 * sin(ph);
  let ctr = (r * c.d - c.e3 * c.h) * g;
  let k1 = select(1.0, c.inner, cos(theta) < 0.0);
  let k2 = select(1.0, c.base, sin(theta) < 0.0);
  let p = ctr + (r * (c.ar * k1 * cos(theta)) + c.e3 * (c.az * k2 * sin(theta))) * g;
  var o: Pt;
  o.p = (p + c.shift) * c.scale;
  o.c = (ctr + c.shift) * c.scale;
  o.uv = vec4f(t, ph, cos(theta), sin(theta));
  return o;
}

// What every point of one shell needs, worked out once per vertex.
struct Ctx {
  pose: Pose,
  coil: Coil,
  footOut: f32,
  headOut: f32,
  tentOut: f32,
  footTall: f32,
  stretch: f32,
  lift: f32,
  tall: f32,
  roll: f32,
  hide: vec3f,
}

// A snail's shell rocks a little on its foot as it glides.
fn swayed(p: vec3f, x: Ctx) -> vec3f {
  let c = cos(x.roll);
  let s = sin(x.roll);
  return vec3f(p.x * c - p.y * s, p.x * s + p.y * c + x.lift, p.z);
}

fn ctxOf(s: Shell) -> Ctx {
  var x: Ctx;
  x.pose = poseOf(s);
  let ext = x.pose.ext;
  let vr = x.pose.variety;
  // Out in stages: the foot, then the head, then the tentacles, which a
  // nearby hand makes it draw in.
  x.footOut = smoothstep(0.0, 0.45, ext);
  x.headOut = smoothstep(0.25, 0.7, ext);
  x.tentOut = smoothstep(0.5, 1.0, ext) * (1.0 - 0.8 * x.pose.wary);
  if (vr == LIMPET) {
    x.tall = 0.3 + 0.12 * fract(x.pose.seed * 7.31);
    // Grazing, a limpet lifts its shell a little off the rock.
    x.lift = 0.05 * smoothstep(0.5, 1.0, ext) * (1.0 - x.pose.grip);
  } else if (vr == CHITON) {
    x.lift = 0.012 * ext * (1.0 - x.pose.grip);
  } else {
    x.footTall = 0.02 + 0.1 * x.footOut;
    x.lift = 0.002 + (x.footTall - 0.012) * x.footOut;
    x.roll = 0.05 * sin(x.pose.phase) * x.pose.moving;
    x.stretch = 1.0;
    if (vr == NERITE) {
      x.tall = 0.5 + 0.07 * fract(x.pose.seed * 7.31);
      // Its foot hides mostly under the broad shell.
      x.stretch = 0.95;
      // Where the soft parts go when it pulls in: up into the opening.
      x.hide = swayed(vec3f(-0.08, 0.08, -0.04), x);
    } else {
      x.coil = coilOf(vr);
      let c = x.coil;
      // Where the soft parts go when it pulls in: the middle of the opening.
      x.hide = swayed((c.e1 * c.d - c.e3 * c.h + c.shift) * c.scale, x);
    }
  }
  return x;
}

// The oval rim, a little uneven where it has grown to fit its scar.
fn limpetRim(th: f32, seed: f32) -> vec2f {
  let s = seed * 40.0;
  let k = 1.0 + 0.03 * sin(3.0 * th + s) + 0.02 * sin(5.0 * th + 1.7 * s) + 0.012 * sin(9.0 * th + 2.3 * s);
  return vec2f((0.4 - 0.04 * cos(th)) * sin(th), 0.5 * cos(th)) * k;
}

// A low cone on an oval rim, its apex a little forward. u runs round the
// rim from the front; v down from the apex to the rim, then back up
// underneath, out of sight.
fn limpetAt(u: f32, v: f32, x: Ctx) -> Pt {
  let th = u * TAU;
  let rim = limpetRim(th, x.pose.seed);
  let apex = vec2f(0.0, 0.1);
  let j = v * 12.0;
  let edge = vec3f(rim.x * 1.01, 0.0, rim.y * 1.01);
  let a = mix(apex, rim, 0.85);
  let b = mix(apex, rim, 0.12);
  var p: vec3f;
  if (j <= 8.0) {
    let rr = max(j, 0.0) / 8.0;
    let xz = mix(apex, rim, rr);
    p = vec3f(xz.x, 0.02 + (x.tall - 0.02) * (1.0 - rr) * (1.0 + 0.4 * rr), xz.y);
  } else if (j <= 9.0) {
    p = mix(vec3f(rim.x, 0.02, rim.y), edge, j - 8.0);
  } else if (j <= 10.0) {
    p = mix(edge, vec3f(a.x, 0.012, a.y), j - 9.0);
  } else if (j <= 11.0) {
    p = mix(vec3f(a.x, 0.012, a.y), vec3f(b.x, x.tall * 0.55, b.y), j - 10.0);
  } else {
    // Up the inside to meet the apex, well clear of the outside.
    p = mix(vec3f(b.x, x.tall * 0.55, b.y), vec3f(apex.x, x.tall, apex.y), j - 11.0);
  }
  p.y += x.lift;
  var o: Pt;
  o.p = p;
  o.c = vec3f(0.0, x.tall * 0.3 + x.lift, 0.05);
  o.uv = vec4f(u, j / 8.0, 0.0, 0.0);
  return o;
}

// Black nerite: a smooth dome, almost all last whorl, on a broad oval with
// its crown behind the middle.
const NERITE_CROWN = vec2f(0.03, -0.12);

fn neriteRim(th: f32) -> vec2f {
  return vec2f((0.45 - 0.03 * cos(th)) * sin(th), 0.5 * cos(th) - 0.06);
}

// u runs round from the front; v from the crown down over the shoulder,
// under onto the rock and in across the base, where a broad shelf on the
// left leaves a half-moon opening on the right, then up inside to the
// crown, out of sight.
fn neriteAt(u: f32, v: f32, x: Ctx) -> Pt {
  let th = u * TAU;
  let rim = neriteRim(th);
  let j = v * 12.0;
  let top = x.tall;
  // The shoulder, its widest, stands a little off the rock.
  let sh = 0.13;
  let mouth = mix(0.8, 0.36, smoothstep(-0.3, 0.7, sin(th)));
  var f = 0.0;
  var y = 0.0;
  if (j <= 7.0) {
    let a = j / 7.0 * PI * 0.5;
    f = sin(a);
    y = sh + (top - sh) * cos(a);
  } else if (j <= 9.0) {
    let b = (j - 7.0) * 0.25 * PI;
    f = 1.0 - 0.1 * (1.0 - cos(b));
    y = sh * (1.0 - sin(b));
  } else if (j <= 10.0) {
    f = mix(0.9, mouth, j - 9.0);
  } else if (j <= 11.0) {
    f = mix(mouth, mouth * 0.6, j - 10.0);
    y = (j - 10.0) * 0.12;
  } else {
    f = mix(mouth * 0.6, 0.0, j - 11.0);
    y = mix(0.12, top, j - 11.0);
  }
  let xz = mix(NERITE_CROWN, rim, f);
  var o: Pt;
  o.p = vec3f(xz.x, y, xz.y);
  o.c = vec3f(NERITE_CROWN.x, sh + 0.1, NERITE_CROWN.y);
  o.uv = vec4f(u, j / 7.0, 0.0, 0.0);
  return o;
}

// Eight plates down an oval arch. u runs head to tail, v round the arch
// from the left edge to the right and back under the sole.
fn chitonAt(u: f32, v: f32, x: Ctx) -> Pt {
  let s = 2.0 * u - 1.0;
  let z = -s * 0.39;
  let s2 = s * s;
  let w = 0.21 * sqrt(max(1.0 - s2 * s2, 0.0));
  let H = 0.13 * pow(max(1.0 - s2, 1e-5), 0.4);
  let j = v * 12.0;
  let a = clamp(j, 0.0, 7.0) / 7.0 * PI;
  let sa = max(sin(a), 0.0);
  // Valve by valve, each hind edge bowed back to a beak at the midline.
  let q = u * 8.0 - 0.32 * sa * sa;
  var p: vec3f;
  if (j <= 7.0) {
    // Each plate rises toward its back edge, which overlaps the next, and
    // carries a low ridge down the middle.
    let wv = fract(q);
    let tile = 0.02 * sa * smoothstep(0.0, 0.85, wv) * (1.0 - smoothstep(0.88, 1.0, wv));
    let keel = 0.012 * exp(-(a - PI * 0.5) * (a - PI * 0.5) * 10.0);
    p = vec3f(w * cos(a), 0.035 + H * pow(max(sa, 1e-5), 0.8) + tile + keel, z);
  } else if (j <= 8.0) {
    p = vec3f(-w * mix(1.0, 0.8, j - 7.0), mix(0.035, 0.005, j - 7.0), z);
  } else if (j <= 11.0) {
    p = vec3f(w * mix(-0.8, 0.8, (j - 8.0) / 3.0), 0.005, z);
  } else {
    p = vec3f(w * mix(0.8, 1.0, j - 11.0), mix(0.005, 0.035, j - 11.0), z);
  }
  p.y += x.lift;
  var o: Pt;
  o.p = p;
  o.c = vec3f(0.0, 0.02 + x.lift, z);
  o.uv = vec4f(u, j / 7.0, q, 0.0);
  return o;
}

// A chiton's girdle: a leathery band round the plates, its edge pressed to
// the rock. Mossy chitons wear a broader, bristly one.
fn girdleAt(u: f32, v: f32, x: Ctx) -> Pt {
  let a = v * TAU;
  let wide = step(0.5, fract(x.pose.seed * 3.3));
  let k = u * 3.0;
  let r0 = vec3f(0.26 + 0.04 * wide, 0.0, 0.46 + 0.04 * wide);
  let r1 = vec3f(0.235 + 0.025 * wide, 0.03 * (1.0 - 0.4 * x.pose.grip) + x.lift * 0.5, 0.43 + 0.02 * wide);
  let r2 = vec3f(0.2, 0.05 + x.lift, 0.37);
  let r3 = vec3f(0.12, 0.03 + x.lift, 0.25);
  var r: vec3f;
  if (k <= 1.0) {
    r = mix(r0, r1, k);
  } else if (k <= 2.0) {
    r = mix(r1, r2, k - 1.0);
  } else {
    r = mix(r2, r3, k - 2.0);
  }
  var o: Pt;
  o.p = vec3f(r.x * sin(a), r.y, r.z * cos(a));
  o.c = vec3f(0.0, -1.0, 0.0);
  o.uv = vec4f(u, v, cos(a), sin(a));
  return o;
}

// A limpet's mantle skirt, seen in the gap when it lifts its shell to graze.
fn skirtAt(u: f32, v: f32, x: Ctx) -> Pt {
  let a = v * TAU;
  let rim = limpetRim(a, x.pose.seed);
  let k = u * 3.0;
  var sc = 0.0;
  var y = 0.0;
  if (k <= 1.0) {
    sc = mix(0.975, 0.965, k);
    y = mix(0.0, 0.45, k) * x.lift;
  } else if (k <= 2.0) {
    sc = mix(0.965, 0.95, k - 1.0);
    y = mix(0.45, 0.85, k - 1.0) * x.lift;
  } else {
    sc = mix(0.95, 0.9, k - 2.0);
    y = mix(0.85 * x.lift, x.lift + 0.015, k - 2.0);
  }
  var o: Pt;
  o.p = vec3f(rim.x * sc, y, rim.y * sc);
  o.c = vec3f(0.0, y, 0.0);
  o.uv = vec4f(u, v, cos(a), sin(a));
  return o;
}

// A snail's foot: a low dome on a long oval, broad at the front and
// tapering to the tail. It shrinks into the opening as the snail pulls in.
fn footAt(u: f32, v: f32, x: Ctx) -> Pt {
  let a = v * TAU;
  let ca = cos(a);
  let len = mix(0.22, 0.52, x.footOut) * select(1.1, 1.0, ca > 0.0) * x.stretch;
  let wid = mix(0.14, 0.24, x.footOut) * (0.8 + 0.2 * ca) * x.stretch;
  let e = u * PI * 0.5;
  // Full-sided, like a muscle, rather than a lens.
  let ce = pow(cos(e), 0.6);
  let p = vec3f(wid * sin(a) * ce, x.footTall * sin(e), 0.05 + len * ca * ce);
  let show = smoothstep(0.0, 0.3, x.footOut);
  var o: Pt;
  o.p = mix(x.hide, p, show);
  o.c = mix(x.hide - vec3f(0.0, 0.1, 0.0), vec3f(0.0, -0.05, 0.05), show);
  o.uv = vec4f(u, v, ca, sin(a));
  return o;
}

fn headBase(x: Ctx) -> vec3f {
  return vec3f(0.0, x.footTall * 0.85 + 0.02, 0.28 * x.stretch);
}

// The snout reaches forward and down to the rock to graze.
fn headTip(x: Ctx) -> vec3f {
  return vec3f(0.0, 0.04, (0.34 + 0.26 * x.headOut) * x.stretch);
}

fn headAt(u: f32, v: f32, x: Ctx) -> Pt {
  let b = headBase(x);
  let t = headTip(x);
  let ctr = mix(b, t, u);
  let rb = ringBasis(normalize(t - b));
  let a = v * TAU;
  let rad = 0.075 * sqrt(max(1.0 - u * u * u * u, 0.0)) * (1.0 - 0.15 * u);
  let p = ctr + (rb[0] * cos(a) + rb[1] * (sin(a) * 0.85)) * rad;
  let show = smoothstep(0.0, 0.3, x.headOut);
  var o: Pt;
  o.p = mix(x.hide, p, show);
  o.c = mix(x.hide - vec3f(0.0, 0.1, 0.0), ctr, show);
  o.uv = vec4f(u, v, cos(a), sin(a));
  return o;
}

fn tentLength(vr: i32) -> f32 {
  if (vr == WINKLE) {
    return 0.3;
  }
  if (vr == NERITE) {
    return 0.3;
  }
  return 0.24;
}

// Two tentacles from the top of the head, out, forward and a little up,
// feeling about.
fn tentacleAt(k: i32, u: f32, v: f32, x: Ctx) -> Pt {
  let sd = select(-1.0, 1.0, k == 0);
  let root = mix(headBase(x), headTip(x), 0.55) + vec3f(0.045 * sd, 0.045, 0.0);
  let len = tentLength(x.pose.variety) * x.tentOut + 0.02;
  let sw = sin(frame.camera.w * 0.9 + x.pose.seed * 20.0 + f32(k) * 2.3) * 0.12;
  let dir = normalize(vec3f(sd * (0.42 + sw), 0.3 + sw * 0.5, 0.85));
  let mid = root + dir * (len * 0.5) + vec3f(0.0, 0.02, 0.0);
  let end = root + dir * len + vec3f(sw * 0.03, -0.05 * len / 0.3, 0.0);
  let ctr = bezier(root, mid, end, u);
  let rb = ringBasis(bezierTangent(root, mid, end, u));
  let a = v * TAU;
  let radial = rb[0] * cos(a) + rb[1] * sin(a);
  let ps = x.pose;
  let wc = ps.o + (ps.left * ctr.x + ps.up * ctr.y + ps.fwd * ctr.z) * ps.size;
  let r = atLeastPixel(0.024 * (1.0 - 0.55 * u) * ps.size, wc) / ps.size;
  let show = smoothstep(0.0, 0.3, x.headOut);
  var o: Pt;
  o.p = mix(x.hide, ctr + radial * r, show);
  o.c = mix(x.hide - vec3f(0.0, 0.1, 0.0), ctr, show);
  o.uv = vec4f(u, radial.x * sd, cos(a), sin(a));
  return o;
}

fn localAt(part: i32, u: f32, v: f32, x: Ctx) -> Pt {
  let vr = x.pose.variety;
  if (part == 0) {
    if (vr == LIMPET) {
      return limpetAt(u, v, x);
    }
    if (vr == CHITON) {
      return chitonAt(u, v, x);
    }
    var q: Pt;
    if (vr == NERITE) {
      q = neriteAt(u, v, x);
    } else {
      q = coilAt(x.coil, u, coilTheta(v));
    }
    q.p = swayed(q.p, x);
    q.c = swayed(q.c, x);
    return q;
  }
  if (part == 1) {
    if (vr == LIMPET) {
      return skirtAt(u, v, x);
    }
    if (vr == CHITON) {
      return girdleAt(u, v, x);
    }
    return footAt(u, v, x);
  }
  if (vr == LIMPET || vr == CHITON) {
    return tucked();
  }
  if (part == 4) {
    return headAt(u, v, x);
  }
  return tentacleAt(part - 2, u, v, x);
}

// Local (size units: x left, y up from the rock, z forward) to world. The
// lowest parts follow the rock exactly; higher up the shell stays rigid.
fn toWorld(x: Ctx, p: vec3f) -> vec3f {
  let ps = x.pose;
  let flat = ps.o + (ps.left * p.x + ps.fwd * p.z) * ps.size;
  let hug = 1.0 - smoothstep(0.0, 0.3, p.y);
  let drop = clamp(rockAt(flat.xz) - flat.y, -0.35 * ps.size, 0.35 * ps.size);
  var w = flat + ps.up * (p.y * ps.size);
  w.y += drop * hug;
  return w + ps.up * (0.0004 * hug);
}

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) tng: vec3f,
  @location(3) uv: vec4f,
  @location(4) local: vec3f,
  @location(5) side: f32,
  @location(6) @interpolate(flat) id: u32,
  @location(7) @interpolate(flat) part: f32,
}

@vertex
fn vs(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> VsOut {
  let x = ctxOf(shells[id]);
  let part = i32(vertex.x + 0.5);
  let u = vertex.y;
  let v = vertex.z;
  let e = 0.002;
  let q = localAt(part, u, v, x);
  // Normals by finite differences; `side` says which way is out.
  let du = localAt(part, u + e, v, x).p - localAt(part, u - e, v, x).p;
  let dv = localAt(part, u, v + e, x).p - localAt(part, u, v - e, x).p;
  var g = cross(du, dv);
  if (dot(g, g) <= 1e-24) {
    // At a pole, where a whole ring meets in one point, measure the surface
    // a step away so the normal (and which side is out) matches its
    // neighbours'.
    let v2 = v + 0.02;
    g = cross(localAt(part, u + e, v2, x).p - localAt(part, u - e, v2, x).p, dv);
  }
  var nl = vec3f(0.0, 1.0, 0.0);
  var side = 1.0;
  if (dot(g, g) > 1e-24) {
    let gn = normalize(g);
    side = select(-1.0, 1.0, dot(gn, q.p - q.c) >= 0.0);
    nl = gn * side;
  }
  var tl = vec3f(0.0, 0.0, 1.0);
  if (dot(du, du) > 1e-20) {
    tl = normalize(du);
  }
  let ps = x.pose;
  let world = toWorld(x, q.p);
  var o: VsOut;
  o.position = frame.viewProj * vec4f(world, 1.0);
  o.world = world;
  o.normal = ps.left * nl.x + ps.up * nl.y + ps.fwd * nl.z;
  o.tng = ps.left * tl.x + ps.up * tl.y + ps.fwd * tl.z;
  o.uv = q.uv;
  // Patterns are painted on the shell as it is, not as it rocks.
  var m = q.p;
  if (part == 0 && ps.variety == NERITE) {
    m = neriteAt(u, v, x).p;
  } else if (part == 0 && ps.variety != LIMPET && ps.variety != CHITON) {
    m = coilAt(x.coil, u, coilTheta(v)).p;
  }
  o.local = m;
  o.side = side;
  o.id = id;
  o.part = vertex.x;
  return o;
}

@vertex
fn vsShadow(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> @builtin(position) vec4f {
  let x = ctxOf(shells[id]);
  let q = localAt(i32(vertex.x + 0.5), vertex.y, vertex.z, x);
  return frame.sunViewProj * vec4f(toWorld(x, q.p), 1.0);
}

struct Skin {
  albedo: vec3f,
  n: vec3f,
  rough: f32,
  spec: f32,
  trans: f32,
}

fn skin(albedo: vec3f, n: vec3f, rough: f32, spec: f32) -> Skin {
  var k: Skin;
  k.albedo = albedo;
  k.n = n;
  k.rough = rough;
  k.spec = spec;
  return k;
}

// Value noise over a surface that may face any way: the plane it's taken in
// is tilted, so steep sides don't smear it into streaks.
fn vn3(p: vec3f) -> f32 {
  return vnoise(p.xz + vec2f(p.y * 0.83, -p.y * 0.61));
}

// The crease where a whorl tucks under the one before: a dark spiral line.
fn suture(uv: vec4f) -> f32 {
  return smoothstep(0.55, 0.95, uv.w) * smoothstep(0.05, 0.6, -uv.z + 0.3);
}

// Mother-of-pearl: pale, its colours shifting with the angle it's seen at.
fn nacre(n: vec3f, v: vec3f, q: vec2f) -> vec3f {
  let f = dot(n, v) * 7.0 + vnoise(q) * 3.0;
  return vec3f(0.56, 0.57, 0.55) + 0.06 * cos(f + vec3f(0.0, 2.1, 4.2));
}

// Limpet (Cellana): radiating ribs with pale crests, dark rays between them,
// fine growth lines and a chalky worn apex. Some are olive-brown all over.
fn limpetSkin(uv: vec4f, local: vec3f, seed: f32, n0: vec3f, tng: vec3f, outer: bool) -> Skin {
  let rho = uv.y;
  let th = uv.x * TAU;
  let ring = vec2f(cos(th), sin(th));
  let s7 = seed * 37.0;
  if (!outer || rho > 1.2) {
    // The inside, rarely seen: glossy orange-brown under a pale margin.
    let a = mix(vec3f(0.55, 0.5, 0.42), vec3f(0.48, 0.3, 0.13), smoothstep(1.1, 1.2, rho));
    return skin(a, n0, 0.18, 0.7);
  }
  let ribs = floor(34.0 + seed * 14.0);
  let ribPhase = th * ribs + vnoise(ring * 2.5 + s7) * 5.0;
  let crest = 0.5 + 0.5 * cos(ribPhase);
  let grow = smoothstep(0.1, 0.55, rho);
  let n = normalize(n0 + tng * (sin(ribPhase) * 0.2 * grow));
  let olive = step(0.62, fract(seed * 5.3));
  let pale = mix(vec3f(0.52, 0.42, 0.26), vec3f(0.38, 0.36, 0.22), olive);
  let dark = mix(vec3f(0.19, 0.1, 0.045), vec3f(0.09, 0.085, 0.045), olive);
  let rays = smoothstep(0.42, 0.6, vnoise(ring * 3.3 + s7 + 3.0) * 0.6 + vnoise(ring * 8.0 + s7) * 0.4);
  var a = mix(pale, dark, rays * 0.9);
  a *= mix(1.0, 0.8 + 0.32 * crest, grow);
  let lines = sin(rho * 55.0 + vnoise(local.xz * 9.0 + s7) * 4.0);
  a *= 1.0 - 0.12 * smoothstep(0.6, 1.0, lines) * grow;
  let worn = 1.0 - smoothstep(0.05, 0.17, rho + 0.06 * (vnoise(local.xz * 30.0 + s7) - 0.5));
  a = mix(a, vec3f(0.5, 0.47, 0.4) * (0.85 + 0.25 * vnoise(local.xz * 60.0)), worn);
  a *= 1.0 - 0.35 * smoothstep(0.9, 1.05, rho);
  return skin(a, n, mix(0.38, 0.7, worn), 0.45);
}

// Black nerite: glossy black, finely grooved along the coil, the low spire at
// the back worn grey with its suture winding in. Underneath, a smooth white
// shelf beside the half-moon opening, and the grey door that closes it.
fn neriteSkin(uv: vec4f, local: vec3f, n0: vec3f, ext: f32) -> Skin {
  let j = uv.y * 7.0;
  if (j > 9.02) {
    var a = mix(vec3f(0.03), vec3f(0.72, 0.7, 0.62), smoothstep(9.02, 9.2, j));
    let inside = smoothstep(9.92, 10.05, j);
    a = mix(a, mix(vec3f(0.05, 0.048, 0.045), vec3f(0.22, 0.21, 0.19), 1.0 - ext), inside);
    return skin(a, n0, mix(0.2, 0.5, inside), mix(0.7, 0.3, inside));
  }
  // Round the apex, seen from above: how many turns out along a logarithmic
  // spiral that grows about six times a turn, as the whorls do.
  let sp = local.xz - vec2f(0.1, -0.4);
  let r = max(length(sp), 1e-4);
  let turns = log(r / 0.008) / (0.28 * TAU);
  let w = fract(turns - atan2(sp.y, sp.x) / TAU);
  let suture = (1.0 - smoothstep(0.02, 0.07, min(w, 1.0 - w))) * (1.0 - smoothstep(1.5, 1.9, turns)) * step(0.0, turns);
  let grooves = 0.5 + 0.5 * cos(w * TAU * 24.0);
  var a = vec3f(0.022, 0.022, 0.025) * (0.92 + 0.16 * grooves);
  let worn = 1.0 - smoothstep(0.03, 0.08, r + 0.06 * (vn3(local * 18.0) - 0.5));
  a = mix(a, vec3f(0.15, 0.145, 0.135) * (0.75 + 0.5 * vn3(local * 50.0)), worn * 0.8);
  a *= 1.0 - 0.4 * suture;
  return skin(a, n0, mix(0.1 + 0.05 * grooves, 0.55, worn), mix(0.9, 0.35, worn));
}

// Zebra top shell: bold black zigzag stripes across white, spiral cords,
// and the apex worn through to pearl.
fn topSkin(uv: vec4f, local: vec3f, n0: vec3f, tng: vec3f, v: vec3f, outer: bool, ext: f32) -> Skin {
  let t = uv.x;
  let th = atan2(uv.w, uv.z);
  let fromApex = t * coilTurns(TOP);
  if (!outer) {
    // Pearly at the lip, darkening into the depths of the shell.
    var a = nacre(n0, v, local.xz * 40.0) * mix(0.22, 0.8, smoothstep(0.95, 0.995, t));
    a = mix(a, vec3f(0.16, 0.1, 0.05), (1.0 - ext) * (1.0 - smoothstep(0.93, 0.985, t)));
    return skin(a, n0, 0.15, 0.9);
  }
  let zig = abs(fract(th / TAU * 2.0 + 0.25) - 0.5) * 2.0;
  let stripe = fract(fromApex * 11.0 + zig * 0.45 + 0.2 * vn3(local * 12.0));
  let ink = smoothstep(0.4, 0.46, stripe) * (1.0 - smoothstep(0.86, 0.92, stripe));
  var a = mix(vec3f(0.7, 0.69, 0.63), vec3f(0.03, 0.03, 0.035), ink);
  let bt = normalize(cross(n0, tng) + vec3f(1e-5, 0.0, 0.0));
  let n = normalize(n0 + bt * (sin(th * 10.0) * 0.3));
  a *= 0.86 + 0.14 * (0.5 + 0.5 * cos(th * 10.0));
  a *= 1.0 - 0.55 * suture(uv);
  let worn = 1.0 - smoothstep(0.9, 1.7, fromApex + 0.5 * vn3(local * 20.0));
  a = mix(a, nacre(n, v, local.xz * 40.0), worn);
  return skin(a, n, mix(0.32, 0.15, worn), mix(0.5, 1.0, worn));
}

// Periwinkle: blue-grey, a paler band round each whorl, the apex worn brown
// and a dark chocolate opening.
fn winkleSkin(uv: vec4f, local: vec3f, seed: f32, n0: vec3f, outer: bool, ext: f32) -> Skin {
  let t = uv.x;
  let th = atan2(uv.w, uv.z);
  if (!outer) {
    let lip = smoothstep(0.93, 0.99, t);
    var a = mix(vec3f(0.1, 0.05, 0.025), vec3f(0.26, 0.15, 0.08), lip);
    a = mix(a, vec3f(0.18, 0.11, 0.05), (1.0 - ext) * (1.0 - lip));
    return skin(a, n0, 0.2, 0.7);
  }
  let fromApex = t * coilTurns(WINKLE);
  var a = mix(vec3f(0.26, 0.28, 0.3), vec3f(0.2, 0.21, 0.23), seed) * (0.85 + 0.3 * vn3(local * 30.0 + seed * 9.0));
  a = mix(a, vec3f(0.44, 0.45, 0.46), smoothstep(0.55, 0.9, uv.z) * 0.4);
  a *= 0.92 + 0.08 * cos(th * 16.0);
  a *= 1.0 - 0.5 * suture(uv);
  let worn = 1.0 - smoothstep(0.5, 1.4, fromApex);
  a = mix(a, vec3f(0.42, 0.32, 0.24), worn);
  return skin(a, n0, 0.35, 0.5);
}

// Chiton: eight valves overlapping like roof tiles, a paler ridge down the
// middle, fine granules, and on many a little green algae.
fn chitonSkin(uv: vec4f, local: vec3f, seed: f32, n0: vec3f, tng: vec3f) -> Skin {
  let along = uv.x;
  let across = clamp(uv.y, 0.0, 1.0);
  let valve = floor(uv.z);
  let w = fract(uv.z);
  let mid = abs(across - 0.5) * 2.0;
  let pick = fract(seed * 11.3);
  // Olive-brown, chestnut, grey-green or slate; the water greens them all.
  var base = vec3f(0.25, 0.18, 0.09);
  if (pick > 0.75) {
    base = vec3f(0.25, 0.14, 0.08);
  } else if (pick > 0.5) {
    base = vec3f(0.2, 0.17, 0.11);
  } else if (pick > 0.3) {
    base = vec3f(0.16, 0.14, 0.13);
  }
  var a = base * (0.8 + 0.4 * hash1(valve * 0.37 + seed * 13.0));
  a *= 0.7 + 0.6 * fbm3(local.xz * 18.0 + seed * 9.0);
  a = mix(a, a * 1.7 + 0.03, (1.0 - smoothstep(0.06, 0.2, mid)) * 0.55);
  let gr = voronoi(vec2f(along * 56.0, across * 16.0) + seed * 5.0);
  a *= 0.88 + 0.24 * (1.0 - smoothstep(0.1, 0.35, gr.x));
  // Shadowed just behind the edge of the valve in front, which catches the light.
  let lip = 1.0 - smoothstep(0.0, 0.14, w);
  a *= 1.0 - 0.6 * lip;
  a = mix(a, a * 1.5 + 0.02, smoothstep(0.86, 0.98, w) * 0.5);
  let n = normalize(n0 - tng * (0.3 * (1.0 - lip) - 0.8 * lip));
  let algae = smoothstep(0.55, 0.72, fbm3(local.xz * 8.0 + seed * 21.0)) * step(0.45, fract(seed * 7.7));
  a = mix(a, vec3f(0.11, 0.12, 0.05) * (0.7 + 0.6 * vnoise(local.xz * 90.0)), algae * 0.7);
  return skin(a, n, mix(0.42, 0.75, algae), mix(0.4, 0.15, algae));
}

// The girdle: banded and finely scaled, or (mossy chitons) dark and bristly.
fn girdleSkin(uv: vec4f, local: vec3f, seed: f32, n0: vec3f) -> Skin {
  let ang = atan2(uv.w, uv.z);
  let hairy = step(0.5, fract(seed * 3.3));
  let bands = smoothstep(0.35, 0.65, fract(ang / TAU * 9.0 + 0.4 * vnoise(local.xz * 6.0 + seed)));
  var a = mix(vec3f(0.16, 0.13, 0.08), vec3f(0.31, 0.25, 0.16), bands * (1.0 - hairy * 0.6));
  a = mix(a, vec3f(0.1, 0.09, 0.05), hairy * 0.5);
  let sc = voronoi(local.xz * 150.0 + seed * 3.0);
  a *= 0.8 + 0.35 * smoothstep(0.05, 0.3, sc.x);
  return skin(a, n0, 0.55, 0.3);
}

// The girdle's edge, combed into spicules or bristles.
fn girdleCut(uv: vec4f, local: vec3f, seed: f32, fade: f32) -> bool {
  let edge = uv.x * 3.0;
  if (edge >= 1.0) {
    return false;
  }
  let ang = atan2(uv.w, uv.z);
  let hairy = step(0.5, fract(seed * 3.3));
  let comb = abs(fract(ang / TAU * mix(160.0, 100.0, hairy) + 0.5 * vnoise(local.xz * 50.0)) - 0.5) * 2.0;
  return edge < comb * mix(0.45, 0.95, hairy) * fade;
}

// Foot, head and tentacles, or a limpet's mantle skirt.
fn softSkin(vr: i32, part: i32, uv: vec4f, local: vec3f, seed: f32, n0: vec3f) -> Skin {
  var a = vec3f(0.11, 0.105, 0.1);
  if (vr == NERITE) {
    a = vec3f(0.11, 0.105, 0.1) * (0.6 + 0.8 * fbm3(local.xz * 30.0 + seed * 7.0));
  } else if (vr == TOP) {
    let fleck = 1.0 - smoothstep(0.05, 0.14, voronoi(local.xz * 28.0 + seed * 3.0).x);
    a = mix(vec3f(0.045, 0.042, 0.04), vec3f(0.55, 0.52, 0.45), fleck * 0.75);
  } else if (vr == WINKLE) {
    if (part == 2 || part == 3) {
      a *= 0.6 + 0.8 * step(0.5, fract(uv.x * 4.5));
    }
  } else if (vr == LIMPET) {
    // The mantle edge, pale, with a fringe of tiny tentacles.
    a = vec3f(0.5, 0.46, 0.38) * (0.8 + 0.3 * vnoise(local.xz * 80.0));
    a *= 1.0 - 0.35 * step(0.6, fract(atan2(uv.w, uv.z) / TAU * 90.0)) * (1.0 - smoothstep(0.3, 0.6, uv.x));
  }
  if (part == 1 && vr != LIMPET) {
    a = mix(a, a * 1.25 + 0.02, 1.0 - smoothstep(0.0, 0.3, uv.x));
  }
  // Eyes at the outer base of each tentacle.
  if ((part == 2 || part == 3) && uv.x < 0.14 && uv.y > 0.5) {
    a = vec3f(0.01);
  }
  // Soft, finely wrinkled skin breaks up the wet sheen.
  let q = local * 70.0 + seed * 11.0;
  let bump = vec3f(vn3(q), vn3(q + 7.3), vn3(q + 13.1)) - 0.5;
  var k = skin(a, normalize(n0 + bump * 0.35), 0.5, 0.3);
  k.trans = 0.35;
  return k;
}

@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let ps = poseOf(shells[in.id]);
  let vr = ps.variety;
  let part = i32(in.part + 0.5);
  let outer = front == (in.side >= 0.0);
  var n0 = normalize(in.normal);
  if (!outer) {
    n0 = -n0;
  }
  let v = normalize(frame.camera.xyz - in.world);
  let tng = normalize(in.tng + vec3f(1e-6, 0.0, 0.0));
  if (vr == CHITON && part == 1) {
    // The bristles grow in only where they're a few pixels apart; finer,
    // they'd shimmer.
    let px = distance(in.world, frame.camera.xyz) * frame.grade.w;
    let fade = smoothstep(2.0, 4.0, 0.016 * ps.size / px);
    if (girdleCut(in.uv, in.local, ps.seed, fade)) {
      discard;
    }
  }
  var k: Skin;
  if (part == 0) {
    if (vr == LIMPET) {
      k = limpetSkin(in.uv, in.local, ps.seed, n0, tng, outer);
    } else if (vr == CHITON) {
      k = chitonSkin(in.uv, in.local, ps.seed, n0, tng);
    } else if (vr == NERITE) {
      k = neriteSkin(in.uv, in.local, n0, ps.ext);
    } else if (vr == TOP) {
      k = topSkin(in.uv, in.local, n0, tng, v, outer, ps.ext);
    } else {
      k = winkleSkin(in.uv, in.local, ps.seed, n0, outer, ps.ext);
    }
    // Out of the water, a wet shell glistens; a dry one turns pale and chalky.
    let depth = waterSurface(in.world.xz).x - in.world.y;
    let air = 1.0 - smoothstep(-0.003, 0.003, depth);
    let dry = mix(k.albedo, vec3f(luminance(k.albedo)) * 1.05 + 0.03, 0.35);
    k.albedo = mix(k.albedo, mix(dry, k.albedo * 0.85, ps.wet), air);
    k.rough = mix(k.rough, mix(0.65, max(0.5 * k.rough, 0.07), ps.wet), air);
    k.spec = mix(k.spec, mix(0.2, 0.9, ps.wet), air);
  } else if (vr == CHITON && part == 1) {
    k = girdleSkin(in.uv, in.local, ps.seed, n0);
  } else {
    k = softSkin(vr, part, in.uv, in.local, ps.seed, n0);
  }
  // Tucked against the rock, and inside the shell, it's darker.
  let ao = mix(0.55, 1.0, smoothstep(0.0, 0.2, in.local.y)) * select(0.55, 1.0, outer);
  let s = Surface(k.albedo, k.rough, k.spec, ao, k.trans);
  return sceneOut(shade(in.world, k.n, v, s, in.position.xy), in.world);
}
