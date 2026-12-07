// Sea urchins: a flattened test patterned in fives, a pincushion of spines on
// a Fibonacci spiral, and tube feet with suckers that reach out between them.
// Each spine turns on its ball joint: it wanders a little on its own, swings
// toward a still hand or a touch, and leans downstream in a surge. Purple
// urchins sit in hollows worn into the rock and may hold a scrap of shell or
// weed on top; the long-spined urchin wears blue dotted lines that glow at
// night around the orange-ringed cone on its crown.

struct Urchin {
  a: vec4f, // base on the rock xyz, test radius
  b: vec4f, // up xyz, stepping phase
  c: vec4f, // focus xyz (what the spines point at), lean 0..1
  d: vec4f, // bristle 0..1, tube feet out 0..1, flow x, flow z
  e: vec4f, // seed, variety + 4 * camouflage, hollow 0..1, spine length
}

@group(2) @binding(0) var<storage, read> urchins: array<Urchin>;

const SPINES: i32 = 128;
const FEET: i32 = 10;
const CAMO_PART: i32 = 139;
const RIM_PART: i32 = 140;
const GOLDEN: f32 = 2.39996323;

struct Body {
  o: vec3f,
  up: vec3f,
  t1: vec3f,
  t2: vec3f,
  R: f32,
  H: f32,
  L: f32,
  seed: f32,
  variety: i32,
  camo: i32,
}

fn bodyOf(u: Urchin) -> Body {
  var b: Body;
  b.up = normalize(u.b.xyz);
  b.seed = u.e.x;
  let tb = tangentBasis(b.up);
  let turn = fract(b.seed * 0.137) * TAU;
  b.t1 = tb[0] * cos(turn) + tb[1] * sin(turn);
  b.t2 = cross(b.up, b.t1);
  b.R = u.a.w;
  let vc = i32(u.e.y + 0.5);
  b.variety = vc % 4;
  b.camo = vc / 4;
  b.L = u.e.w;
  // How flat the test is, and how high the spines underneath hold it.
  var squash = 0.58;
  var lift = 0.0;
  if (b.variety == 1) {
    squash = 0.5;
    lift = 0.4;
  } else if (b.variety == 2) {
    squash = 0.64;
    lift = 0.04;
  }
  b.H = b.R * squash;
  b.o = u.a.xyz + b.up * (b.H * 0.76 + b.R * lift - u.e.z * b.H * 0.34);
  return b;
}

// The test from the crown (th = 0) to the mouth (th = PI): flatter beneath,
// a little pentagonal, and on the long-spined urchin a cone on top.
fn testPoint(b: Body, th: f32, ph: f32) -> vec3f {
  let ct = cos(th);
  let st = sin(th);
  var y = b.H * ct * mix(0.72, 1.0, smoothstep(-0.3, 0.3, ct));
  if (b.variety == 1) {
    y += b.R * 0.34 * exp(-th * th / 0.03);
  }
  let pent = 1.0 + 0.04 * cos(5.0 * ph) * st;
  return b.o + b.up * y + (b.t1 * cos(ph) + b.t2 * sin(ph)) * (b.R * st * pent);
}

fn testNormal(b: Body, th: f32, ph: f32) -> vec3f {
  let t = clamp(th, 0.06, PI - 0.06);
  let a = testPoint(b, t + 0.02, ph) - testPoint(b, t - 0.02, ph);
  let c = testPoint(b, t, ph + 0.02) - testPoint(b, t, ph - 0.02);
  let n = normalize(cross(a, c));
  return normalize(mix(mix(n, b.up, smoothstep(0.06, 0.0, th)), -b.up, smoothstep(PI - 0.06, PI, th)));
}

// Spines on a Fibonacci spiral from the crown to well below the widest part.
fn spineSite(k: i32) -> vec2f {
  let f = (f32(k) + 0.5) / f32(SPINES);
  return vec2f(acos(clamp(1.0 - f * 1.8, -1.0, 1.0)), f32(k) * GOLDEN);
}

struct Spine {
  base: vec3f,
  dir: vec3f,
  len: f32,
  r: f32,
  tip: f32,
}

fn spineOf(u: Urchin, b: Body, k: i32) -> Spine {
  let site = spineSite(k);
  let ct = cos(site.x);
  let n = testNormal(b, site.x, site.y);
  let h = hashCell(vec2i(k, i32(b.seed * 97.0)));
  var sp: Spine;
  sp.base = testPoint(b, site.x, site.y);

  // Long primaries with shorter secondaries between, shorter underneath,
  // and pressed down under anything it carries.
  var len = b.L * (0.84 + 0.32 * h.x);
  let secondary = k % 3 == 1;
  if (secondary) {
    len *= select(0.6, 0.34, b.variety == 1);
  }
  len *= mix(select(0.55, 0.85, b.variety == 1), 1.0, smoothstep(-0.75, -0.05, ct));
  if (b.camo > 0) {
    len *= mix(1.0, 0.78, smoothstep(0.55, 0.95, ct));
  }

  // Each wanders on its ball joint; underneath they row the urchin along.
  let t = frame.camera.w;
  let bristle = u.d.x;
  let tb = tangentBasis(n);
  let calm = 1.0 - 0.7 * bristle;
  var d = n + (tb[0] * sin(t * (0.45 + 0.5 * h.x) + h.y * TAU) + tb[1] * sin(t * (0.35 + 0.45 * h.y) + h.x * 9.0)) * 0.1 * calm;
  d += tb[0] * sin(t * 37.0 + h.y * 50.0) * 0.035 * bristle;
  let under = smoothstep(0.0, -0.5, ct);
  d += tb[1] * sin(u.b.w + h.x * TAU) * 0.3 * under;
  d = normalize(d);

  // They swing to point at whatever disturbs them, those facing it most.
  let toF = normalize(u.c.xyz - sp.base + vec3f(0.0, 1e-4, 0.0));
  let face = smoothstep(-0.55, 0.45, dot(n, toF));
  let pull = min(u.c.w * 0.82 + bristle * 0.9, 0.9) * face;
  d = normalize(mix(d, toF, pull));
  // And lean downstream.
  d = normalize(d + vec3f(u.d.z, 0.0, u.d.w) * 2.5 * (1.0 - 0.5 * bristle) * mix(1.0, 0.4, under));

  // The lowest rest their tips on the rock instead of piercing it.
  let reachY = terrainHeight((sp.base + d * len).xz) + 0.003;
  if (sp.base.y + d.y * len < reachY) {
    let dy = clamp((reachY - sp.base.y) / len, -0.95, 0.95);
    let level = normalize(vec3f(d.x, 0.0, d.z) + vec3f(1e-5, 0.0, 0.0));
    d = level * sqrt(1.0 - dy * dy) + vec3f(0.0, dy, 0.0);
  }
  sp.dir = d;
  sp.len = len * (1.0 + 0.06 * bristle);

  var thick = array<f32, 3>(0.085, 0.042, 0.072);
  var tip = array<f32, 3>(0.26, 0.06, 0.17);
  sp.r = b.R * thick[b.variety] * select(1.0, 0.72, secondary);
  sp.tip = tip[b.variety];
  return sp;
}

// Tube feet come out of the five rows of pores, two to a row.
struct Foot {
  base: vec3f,
  n: vec3f,
  t1: vec3f,
  t2: vec3f,
  len: f32,
}

fn footOf(u: Urchin, b: Body, j: i32) -> Foot {
  let row = f32(j / 5);
  let th = mix(0.9, 1.45, row);
  let ph = (f32(j % 5) + 0.5) * TAU / 5.0 + (row - 0.5) * 0.1;
  var f: Foot;
  f.base = testPoint(b, th, ph);
  f.n = testNormal(b, th, ph);
  let tb = tangentBasis(f.n);
  f.t1 = tb[0];
  f.t2 = tb[1];
  var reach = b.L * 1.3;
  if (b.variety == 1) {
    reach = b.R * 1.7;
  }
  f.len = reach * mix(0.05, 1.0, u.d.y);
  return f;
}

// Searching about: a slow wave runs out along each foot.
fn footAt(u: Urchin, b: Body, f: Foot, j: i32, s: f32) -> vec3f {
  let ph = frame.camera.w * 0.55 + f32(j) * 2.1 + b.seed;
  let wave = (f.t1 * sin(ph - s * 2.4) + f.t2 * cos(ph * 0.83 - s * 1.9)) * 0.32 * s;
  let flow = vec3f(u.d.z, 0.0, u.d.w) * s * 2.0;
  return f.base + (f.n + b.up * 0.15 * s + wave + flow) * s * f.len;
}

// A scrap held on top: a broken piece of cockle shell, or of sea lettuce.
fn camoPoint(b: Body, p: vec2f) -> vec3f {
  let ang = fract(b.seed * 0.71) * TAU;
  let ta = b.t1 * cos(ang) + b.t2 * sin(ang);
  let tc = cross(b.up, ta);
  let tilt = (fract(b.seed * 0.31) - 0.5) * 0.6;
  let up2 = normalize(b.up + ta * tilt);
  // Held down among the spines, their tips poking past it.
  let top = b.o + b.up * (b.H + b.L * 0.42);
  if (b.camo == 1) {
    if (mussel(b.seed)) {
      // A mussel valve: long and narrow, domed along its length.
      let size = b.R * 1.05;
      let w = 0.42 * (0.55 + 0.45 * (p.x + 1.0) * 0.5);
      return top + ta * p.x * size + tc * p.y * w * size + up2 * (0.32 * (1.0 - p.y * p.y) * (1.0 - p.x * p.x * 0.5) - 0.12) * size;
    }
    let size = b.R * (0.5 + 0.25 * fract(b.seed * 2.3));
    return top + ta * (p.x * size + b.R * 0.22) + tc * p.y * size * 0.85 + up2 * (0.55 - dot(p, p) * 0.5) * size * 0.45;
  }
  // Drapes over the spines, sagging at both torn ends.
  let half = b.R * 1.5;
  let sway = sin(frame.camera.w * 0.9 + b.seed) * 0.15;
  let ruffle = sin(p.x * 7.0 + b.seed) * 0.12 * abs(p.y) + sin(p.y * 5.0 + p.x * 3.0 + b.seed * 2.0) * 0.06;
  let sag = -(p.x * p.x) * (0.55 + sway) - p.y * p.y * 0.12;
  return top + ta * p.x * half + tc * p.y * half * 0.36 + up2 * (sag + ruffle) * b.R;
}

fn mussel(seed: f32) -> bool {
  return fract(seed * 1.7) > 0.5;
}

// The hollow it has worn: a lip of rock crusted pink with coralline, rising
// out of the rock around it and falling away inside.
fn rimPoint(u: Urchin, b: Body, s: f32, ph: f32) -> vec3f {
  let radial = b.t1 * cos(ph) + b.t2 * sin(ph);
  let wob = 1.0 + (0.09 * sin(ph * 3.0 + b.seed) + 0.05 * sin(ph * 7.0 + b.seed * 2.3)) * s;
  let r = b.R * (0.84 + 1.0 * s) * wob;
  let xz = u.a.xz + normalize(vec2f(radial.x, radial.z) + vec2f(1e-5, 0.0)) * r;
  let lp = (s - 0.2) / 0.26;
  let q = 1.0 - s;
  let lip = 0.15 * exp(-lp * lp) - 0.14 * q * q * q * q * q * q;
  return vec3f(xz.x, terrainHeight(xz) + b.R * lip - 0.004 * smoothstep(0.7, 1.0, s), xz.y);
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  uv: vec2f,
}

fn testUv(u: f32) -> f32 {
  // Rings bunch up toward the crown, where the detail is.
  return pow(u, 1.3);
}

fn place(vertex: vec4f, u: Urchin) -> Placed {
  let b = bodyOf(u);
  let part = i32(vertex.x + 0.5);
  var o: Placed;
  if (part == 0) {
    let th = testUv(vertex.y) * PI;
    let ph = vertex.z * TAU;
    o.world = testPoint(b, th, ph);
    o.normal = testNormal(b, th, ph);
    o.uv = vec2f(th / PI, vertex.z);
    return o;
  }
  if (part <= SPINES) {
    let sp = spineOf(u, b, part - 1);
    let s = select(vertex.y, 0.07, abs(vertex.y - 0.5) < 0.01);
    let c = sp.base + sp.dir * (s * sp.len - sp.r * 0.8);
    var prof = mix(1.0, 1.22, smoothstep(0.0, 0.07, s));
    if (s > 0.08) {
      prof = mix(1.22, sp.tip, (s - 0.07) / 0.93);
    }
    let r = atLeastPixel(sp.r * prof, c);
    let rb = ringBasis(sp.dir);
    let a = vertex.z * TAU;
    let rad = rb[0] * cos(a) + rb[1] * sin(a);
    o.world = c + rad * r;
    o.normal = normalize(rad + sp.dir * 0.1);
    o.uv = vec2f(s, vertex.z);
    return o;
  }
  if (part <= SPINES + FEET) {
    let j = part - 1 - SPINES;
    let f = footOf(u, b, j);
    let i = i32(round(vertex.y * 7.0));
    var s = f32(i) / 5.0 * 0.9;
    var prof = 1.0;
    if (i == 6) {
      s = 0.955;
      prof = 2.5;
    } else if (i == 7) {
      s = 0.935;
      prof = 0.0;
    }
    let c = footAt(u, b, f, j, s);
    let tg = normalize(footAt(u, b, f, j, min(s + 0.03, 1.0)) - footAt(u, b, f, j, max(s - 0.03, 0.0)) + vec3f(1e-6, 0.0, 0.0));
    // They thicken as they shorten.
    let r = select(atLeastPixel(b.R * 0.032 * mix(1.8, 1.0, u.d.y) * prof, c), 0.0, i == 7);
    let rb = ringBasis(tg);
    let a = vertex.z * TAU;
    let rad = rb[0] * cos(a) + rb[1] * sin(a);
    o.world = c + rad * r;
    o.normal = select(normalize(rad + tg * select(0.0, 0.7, i == 6)), tg, i == 7);
    o.uv = vec2f(s, vertex.z);
    return o;
  }
  if (part == CAMO_PART) {
    if (b.camo == 0) {
      o.world = b.o;
      o.normal = b.up;
      o.uv = vec2f(0.0);
      return o;
    }
    let p = vec2f(vertex.y, vertex.z) * 2.0 - 1.0;
    o.world = camoPoint(b, p);
    let dx = camoPoint(b, p + vec2f(0.05, 0.0)) - camoPoint(b, p - vec2f(0.05, 0.0));
    let dy = camoPoint(b, p + vec2f(0.0, 0.05)) - camoPoint(b, p - vec2f(0.0, 0.05));
    var n = normalize(cross(dx, dy));
    if (dot(n, b.up) < 0.0) {
      n = -n;
    }
    o.normal = n;
    o.uv = p;
    return o;
  }
  // The hollow's rim.
  if (u.e.z < 0.5) {
    o.world = b.o;
    o.normal = b.up;
    o.uv = vec2f(0.0);
    return o;
  }
  let s = vertex.y;
  let ph = vertex.z * TAU;
  o.world = rimPoint(u, b, s, ph);
  let ds = rimPoint(u, b, min(s + 0.04, 1.0), ph) - rimPoint(u, b, max(s - 0.04, 0.0), ph);
  let dp = rimPoint(u, b, s, ph + 0.03) - rimPoint(u, b, s, ph - 0.03);
  o.normal = normalize(cross(ds, dp));
  o.uv = vec2f(s, vertex.z);
  return o;
}

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) uv: vec2f,
  @location(3) @interpolate(flat) id: u32,
  @location(4) @interpolate(flat) part: f32,
}

@vertex
fn vs(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> VsOut {
  let p = place(vertex, urchins[id]);
  var o: VsOut;
  o.position = frame.viewProj * vec4f(p.world, 1.0);
  o.world = p.world;
  o.normal = p.normal;
  o.uv = p.uv;
  o.id = id;
  o.part = vertex.x;
  return o;
}

@vertex
fn vsShadow(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> @builtin(position) vec4f {
  return frame.sunViewProj * vec4f(place(vertex, urchins[id]).world, 1.0);
}

// Round bosses in rows down each band, where the spines sit; the rows narrow
// toward the crown as the bands do.
fn tubercles(across: f32, th: f32, rows: f32) -> f32 {
  let st = max(sin(th), 0.08);
  let merc = log(tan(clamp(th, 0.05, PI - 0.05) * 0.5));
  let q = vec2f(across / 0.2 * 1.0, merc * rows);
  let row = floor(q.y);
  let shift = select(0.0, 0.5, fract(row * 0.5) > 0.25);
  let cell = fract(vec2f(q.x + shift, q.y)) - 0.5;
  return 1.0 - smoothstep(0.18, 0.34, length(cell));
}

@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let u = urchins[in.id];
  let seed = u.e.x;
  let vc = i32(u.e.y + 0.5);
  let variety = vc % 4;
  let camo = vc / 4;
  let part = i32(in.part + 0.5);
  let t = frame.camera.w;
  let night = frame.grade.y;
  var n = normalize(in.normal);
  if (!front) {
    n = -n;
  }
  let v = normalize(frame.camera.xyz - in.world);

  var albedo = vec3f(0.0);
  var rough = 0.4;
  var spec = 0.5;
  var ao = 1.0;
  var trans = 0.15;
  var emit = vec3f(0.0);

  if (part == 0) {
    // The test, mostly glimpsed between the spines.
    let th = in.uv.x * PI;
    let sector = fract(in.uv.y * 5.0) - 0.5;
    let across = sector * TAU / 5.0;
    let amb = 1.0 - smoothstep(0.1, 0.14, abs(sector));
    var base = array<vec3f, 3>(vec3f(0.1, 0.022, 0.1), vec3f(0.018, 0.016, 0.022), vec3f(0.12, 0.13, 0.05));
    var boss = array<vec3f, 3>(vec3f(0.42, 0.2, 0.46), vec3f(0.08, 0.07, 0.1), vec3f(0.42, 0.42, 0.24));
    albedo = base[variety];
    let tub = tubercles(across, th, 3.2) * (1.0 - amb * 0.5);
    albedo = mix(albedo, boss[variety], tub * 0.8);
    // Paired pores down each of the five ambulacra.
    let pore = fract(log(tan(clamp(th, 0.05, PI - 0.05) * 0.5)) * 9.0) - 0.5;
    let pores = (1.0 - smoothstep(0.18, 0.3, length(vec2f(pore, (abs(sector) - 0.085) * 14.0)))) * step(0.15, th);
    albedo = mix(albedo, albedo * 0.25, pores);
    // Tiny pale pincers scattered between.
    let ped = voronoi(vec2f(in.uv.y * 60.0, in.uv.x * 28.0) + seed);
    albedo = mix(albedo, boss[variety] * 1.3, (1.0 - smoothstep(0.05, 0.12, ped.x)) * step(0.7, ped.z) * 0.6);
    // The crown: five plates around a small dark vent.
    let crown = 1.0 - smoothstep(0.1, 0.16, th);
    let petal = 0.5 + 0.5 * cos(in.uv.y * TAU * 5.0);
    albedo = mix(albedo, mix(albedo * 0.5, boss[variety], petal * smoothstep(0.03, 0.08, th)), crown * select(1.0, 0.0, variety == 1));
    ao = 0.5;
    rough = 0.45;
    if (variety == 1) {
      // Blue dotted lines down the interambulacra, glowing at night.
      let ia = 0.5 - abs(sector);
      let zig = 0.1 + 0.035 * abs(fract(th * 6.0) * 2.0 - 1.0);
      let line = 1.0 - smoothstep(0.012, 0.03, abs(ia - zig));
      let dots = smoothstep(0.25, 0.45, abs(fract(th * 26.0) - 0.5) * 2.0);
      let lines = line * dots * smoothstep(0.12, 0.2, th) * (1.0 - smoothstep(1.25, 1.6, th));
      let shimmer = 0.6 + 0.4 * sin(dot(v, n) * 9.0 + th * 4.0);
      albedo = mix(albedo, vec3f(0.08, 0.3, 0.9) * shimmer, lines * 0.8);
      emit = vec3f(0.1, 0.45, 1.3) * lines * (0.02 + 0.5 * night) * shimmer;
      // The anal cone: a glossy dark bulb ringed with orange.
      let ring = smoothstep(0.175, 0.195, th) * (1.0 - smoothstep(0.215, 0.24, th)) * (0.55 + 0.45 * vnoise(vec2f(in.uv.y * 40.0, seed)));
      albedo = mix(albedo, vec3f(0.62, 0.17, 0.03), ring * 0.85);
      emit += vec3f(0.4, 0.1, 0.01) * ring * night * 0.1;
      let cone = 1.0 - smoothstep(0.15, 0.2, th);
      albedo = mix(albedo, vec3f(0.03, 0.03, 0.04), cone);
      rough = mix(rough, 0.2, cone + lines);
      spec = mix(spec, 1.2, cone + lines);
      ao = mix(0.5, 1.0, cone);
    }
  } else if (part <= SPINES) {
    let k = part - 1;
    let s = in.uv.x;
    let hk = hashCell(vec2i(k, 3)).x;
    let ct = 1.0 - (f32(k) + 0.5) / f32(SPINES) * 1.8;
    let collar = 1.0 - smoothstep(0.02, 0.07, abs(s - 0.06));
    if (variety == 0) {
      // Vivid purple, darker at the root, paler to the blunt tips.
      albedo = mix(vec3f(0.09, 0.01, 0.13), vec3f(0.3, 0.035, 0.42), smoothstep(0.0, 0.35, s));
      albedo = mix(albedo, vec3f(0.52, 0.17, 0.62), smoothstep(0.65, 1.0, s));
      albedo *= 0.8 + 0.4 * hk;
      rough = 0.3;
      spec = 0.7;
      trans = 0.3;
    } else if (variety == 1) {
      // Black, with a purple-blue sheen that shifts as you move.
      let ndv = abs(dot(n, v));
      let sheen = mix(vec3f(0.06, 0.02, 0.12), vec3f(0.015, 0.06, 0.12), 0.5 + 0.5 * sin(ndv * 7.0 + s * 4.0 + hk * 6.0));
      albedo = vec3f(0.008, 0.007, 0.01) + sheen * (0.08 + 0.6 * (1.0 - ndv) * (1.0 - ndv));
      rough = 0.28;
      spec = 0.8;
    } else {
      // Green, with pale or violet tips.
      let tipC = select(vec3f(0.68, 0.64, 0.5), vec3f(0.4, 0.13, 0.45), fract(seed * 3.7) > 0.5);
      albedo = mix(vec3f(0.05, 0.1, 0.025), vec3f(0.14, 0.28, 0.06), smoothstep(0.0, 0.4, s));
      albedo = mix(albedo, tipC, smoothstep(0.6, 0.95, s));
      albedo *= 0.85 + 0.3 * hk;
      rough = 0.32;
      spec = 0.6;
      trans = 0.25;
    }
    albedo = mix(albedo, albedo * 1.6 + 0.03, collar * 0.5);
    // Deep in the pincushion the light barely reaches.
    ao = mix(0.25, 1.0, smoothstep(0.0, 0.45, s)) * mix(1.0, 0.6, smoothstep(-0.2, -0.7, ct));
  } else if (part <= SPINES + FEET) {
    // Tube feet: translucent stalks ending in a darker sucker.
    let s = in.uv.x;
    var foot = array<vec3f, 3>(vec3f(0.42, 0.24, 0.48), vec3f(0.08, 0.08, 0.1), vec3f(0.4, 0.42, 0.26));
    albedo = foot[variety];
    let sucker = smoothstep(0.9, 0.93, s);
    albedo = mix(albedo, albedo * 0.45, sucker);
    albedo = mix(albedo, albedo * 1.25, (1.0 - sucker) * (0.5 + 0.5 * sin(s * 40.0)) * 0.3);
    trans = 0.75;
    rough = 0.3;
    spec = 0.6;
    ao = mix(0.5, 1.0, smoothstep(0.0, 0.4, s));
  } else if (part == CAMO_PART) {
    let p = in.uv;
    if (camo == 1 && mussel(seed)) {
      // A mussel valve: glossy blue-black, banded with growth lines, the
      // brown skin worn at the edge, pearly inside.
      if (length(p) > 1.0 || abs(p.y) > 0.98) {
        discard;
      }
      let growth = 0.5 + 0.5 * sin(length(p - vec2f(-1.0, 0.0)) * 34.0 + fbm3(p * 4.0) * 2.0);
      albedo = mix(vec3f(0.025, 0.03, 0.055), vec3f(0.07, 0.075, 0.11), growth);
      albedo = mix(albedo, vec3f(0.16, 0.11, 0.05), smoothstep(0.75, 0.98, length(p)) * 0.7);
      rough = 0.25;
      spec = 0.9;
      ao = 0.9;
      if (dot(n, b_up(u)) < 0.0) {
        albedo = mix(vec3f(0.45, 0.5, 0.62), vec3f(0.62, 0.6, 0.66), growth);
      }
    } else if (camo == 1) {
      // A broken cockle valve: ribs fanning from the hinge, growth lines,
      // weathered cream outside and chalky white within.
      let ang = atan2(p.y, p.x);
      let edge = 0.84 + 0.07 * sin(ang * 4.0 + seed) + 0.06 * sin(ang * 11.0 + seed * 3.0);
      if (length(p) > edge) {
        discard;
      }
      let hinge = length(p - vec2f(-0.95, 0.0));
      let ribs = 0.5 + 0.5 * cos(atan2(p.y, p.x + 0.95) * 24.0);
      let growth = 0.5 + 0.5 * sin(hinge * 26.0 + fbm3(p * 3.0) * 3.0);
      albedo = mix(vec3f(0.42, 0.34, 0.27), vec3f(0.6, 0.53, 0.45), ribs * 0.7) * (0.82 + 0.18 * growth);
      // Darker bands where it stopped growing over winter.
      let winter = smoothstep(0.55, 0.62, abs(sin(hinge * 5.5 + seed)));
      albedo = mix(albedo, vec3f(0.3, 0.17, 0.1), winter * 0.55);
      albedo = mix(albedo, vec3f(0.42, 0.22, 0.17), smoothstep(0.8, 1.7, hinge) * 0.45);
      rough = 0.6;
      spec = 0.3;
      ao = 0.85;
      if (dot(n, b_up(u)) < 0.0) {
        albedo = vec3f(0.62, 0.6, 0.58);
      }
    } else {
      // A torn scrap of drift kelp draped over the spines.
      let side = abs(p.y) - (0.8 + 0.08 * sin(p.x * 9.0 + seed));
      let end = abs(p.x) - (0.88 + 0.1 * sin(p.y * 7.0 + seed * 2.0) * sign(p.x));
      if (side > 0.0 || end > 0.0) {
        discard;
      }
      let streak = fbm3(vec2f(p.x * 1.5, p.y * 6.0) + seed);
      albedo = mix(vec3f(0.11, 0.075, 0.025), vec3f(0.24, 0.17, 0.055), streak);
      albedo = mix(albedo, albedo * 0.6, smoothstep(-0.12, 0.0, max(side, end)));
      trans = 0.7;
      rough = 0.35;
      spec = 0.45;
    }
  } else {
    // The worn hollow: the floor itself, raised into a lip crusted with pink
    // coralline and worn smooth and dark where it falls away inside.
    let s = in.uv.x;
    let floor = floorAlbedo(in.world);
    let crust = vnoise(in.world.xz * 300.0) * 0.6 + vnoise(in.world.xz * 70.0) * 0.4;
    let pink = mix(vec3f(0.2, 0.075, 0.11), vec3f(0.4, 0.2, 0.25), crust) * 0.7;
    let lipBand = smoothstep(0.0, 0.2, s) * (1.0 - smoothstep(0.3, 0.75, s));
    albedo = mix(floor, pink, lipBand * 0.75);
    albedo = mix(albedo * vec3f(0.5, 0.45, 0.5), albedo, smoothstep(0.02, 0.2, s));
    ao = mix(0.4, 1.0, smoothstep(0.0, 0.3, s));
    n = normalize(mix(n, floorNormal(in.world.xz), smoothstep(0.55, 0.95, s)));
    rough = 0.6;
    spec = 0.2;
    trans = 0.0;
  }

  let sf = Surface(albedo, rough, spec, ao, trans);
  let color = shade(in.world, n, v, sf, in.position.xy) + emit;
  return sceneOut(color, in.world);
}

fn b_up(u: Urchin) -> vec3f {
  return normalize(u.b.xyz);
}

// The pool floor's own colour and grain (as the terrain paints it), so the
// hollow's rim melts into the rock around it.
fn floorDetail(p: vec2f) -> f32 {
  return fbm(p * 9.0) * 0.6 + vnoise(p * 38.0) * 0.25;
}

fn floorNormal(xz: vec2f) -> vec3f {
  let n = terrainNormal(xz, 0.012);
  let e = 0.004;
  let dh = vec2f(
    floorDetail(xz + vec2f(e, 0.0)) - floorDetail(xz - vec2f(e, 0.0)),
    floorDetail(xz + vec2f(0.0, e)) - floorDetail(xz - vec2f(0.0, e)),
  ) / (2.0 * e) * 0.03;
  return normalize(n + vec3f(-dh.x, 0.0, -dh.y));
}

fn floorAlbedo(p: vec3f) -> vec3f {
  let data = terrainData(p.xz);
  let crack = data.w;
  let sand = data.y;
  let rel = p.y;
  let cavity = clamp(0.5 + (floorDetail(p.xz) - 0.45) * 1.6, 0.0, 1.0);
  let tone = fbm(p.xz * 1.3);
  let warm = fbm3(p.xz * 0.5 + 9.0);
  let grain = vnoise(p.xz * 60.0) * 0.5 + vnoise(p.xz * 150.0) * 0.5;
  var rock = mix(vec3f(0.055, 0.056, 0.062), vec3f(0.19, 0.155, 0.12), smoothstep(0.3, 0.7, warm));
  rock = mix(rock, vec3f(0.33, 0.31, 0.28), smoothstep(0.45, 0.8, tone) * 0.8);
  rock *= 0.8 + grain * 0.35;
  rock *= mix(0.75, 1.1, cavity);
  let coral = smoothstep(0.55, 0.66, fbm(p.xz * 3.6 + 5.0)) * smoothstep(-0.02, -0.05, rel);
  let film = smoothstep(0.35, 0.7, fbm3(p.xz * 3.0 - 2.0));
  var albedo = mix(rock * vec3f(0.75, 0.9, 0.7), vec3f(0.09, 0.11, 0.04), film * 0.65);
  let redWeed = smoothstep(0.6, 0.72, fbm(p.xz * 5.0 + 17.0)) * (1.0 - coral);
  albedo = mix(albedo, vec3f(0.18, 0.04, 0.05), redWeed * 0.8);
  let crust = vnoise(p.xz * 40.0) * 0.6 + vnoise(p.xz * 9.0) * 0.4;
  let pink = mix(vec3f(0.22, 0.08, 0.12), vec3f(0.42, 0.22, 0.27), crust);
  albedo = mix(albedo, pink * mix(0.8, 1.1, cavity), coral * (1.0 - crack));
  let peb = voronoi(p.xz * 13.0 + vec2f(fbm3(p.xz * 6.0), fbm3(p.xz * 6.0 + 3.0)) * 0.9);
  var pebColor = mix(vec3f(0.12, 0.115, 0.11), vec3f(0.42, 0.39, 0.34), peb.z);
  pebColor = mix(pebColor, vec3f(0.3, 0.18, 0.12), step(0.82, peb.w));
  pebColor *= mix(0.85, 1.05, smoothstep(0.0, 0.3, 0.45 - peb.x));
  let gravel = smoothstep(0.1, 0.3, -rel) * (1.0 - smoothstep(0.32, 0.48, peb.x)) * smoothstep(0.4, 0.6, fbm3(p.xz * 1.7 + 8.0));
  albedo = mix(albedo, pebColor, gravel * (1.0 - coral) * 0.7);
  let grains = vnoise(p.xz * 160.0) * 0.14 + 0.93;
  let shells = step(0.86, vnoise(p.xz * 90.0)) * 0.3;
  albedo = mix(albedo, vec3f(0.48, 0.42, 0.32) * grains + shells, sand);
  return albedo * 0.7;
}
