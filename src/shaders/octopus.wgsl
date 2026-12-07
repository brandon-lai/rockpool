// Octopuses: a head and mantle on a curved axis, and eight arms that drape
// over the rock and coil at the tips. One arm reaches up to a still hand, and
// the arms trail behind when the octopus jets away. The skin's colour,
// papillae and blue rings follow its mood.

struct Octopus {
  a: vec4f, // crown xyz, heading
  b: vec4f, // up xyz, mantle length
  c: vec4f, // arm length, mantle lift 0..1, jet 0..1, flatten 0..1
  d: vec4f, // seed, variety, mood (-1 dark .. 1 blanched), ring flash
  e: vec4f, // reach target xyz, reach 0..1
  f: vec4f, // reaching arm, breathing phase, coil 0..1, crawl phase
  g: vec4f, // crawl 0..1, papillae 0..1, unused, unused
}

@group(2) @binding(0) var<storage, read> octopuses: array<Octopus>;

const ARM_STEPS: i32 = 16;

struct Body {
  o: vec3f,
  up: vec3f,
  fwd: vec3f,
  side: vec3f,
  R: f32,
  L: f32,
}

fn bodyOf(oc: Octopus) -> Body {
  var b: Body;
  b.o = oc.a.xyz;
  b.up = normalize(oc.b.xyz);
  let h = vec3f(cos(oc.a.w), 0.0, sin(oc.a.w));
  b.fwd = normalize(h - b.up * dot(h, b.up));
  b.side = normalize(cross(b.fwd, b.up));
  b.R = oc.b.w;
  b.L = oc.c.x;
  return b;
}

// The head and mantle hang on a curve from the crown (s = 0) to the mantle's
// tip (s = 1); it lies back when resting and points ahead when jetting.
fn mantleAxis(oc: Octopus, b: Body) -> array<vec3f, 3> {
  let lift = oc.c.y;
  let jet = oc.c.z;
  let flat = oc.c.w;
  let back = -b.fwd;
  let p0 = b.o + b.up * b.R * 0.1;
  let p1 = b.o + b.up * b.R * mix(0.9, 0.25, jet) * (1.0 - 0.4 * flat) + back * b.R * mix(0.1, 0.6, jet);
  let p2 = b.o + b.up * b.R * mix(mix(0.5, 1.3, lift), 0.3, jet) * (1.0 - 0.55 * flat) + back * b.R * mix(mix(1.5, 0.9, lift), 2.0, jet);
  return array<vec3f, 3>(p0, p1, p2);
}

fn wrapPi(a: f32) -> f32 {
  return select(a, a - TAU, a > PI);
}

fn mantleRadius(oc: Octopus, s: f32, theta: f32) -> f32 {
  let breathe = sin(oc.f.y);
  let hs = (s - 0.22) / 0.2;
  let bs = (s - 0.68) / 0.28;
  let head = 0.42 * exp(-hs * hs);
  let bag = (0.56 + 0.035 * breathe) * exp(-bs * bs);
  let base = 0.2 * (1.0 - smoothstep(0.0, 0.25, s));
  let close = sqrt(max(1.0 - pow(s, 6.0), 0.0)) * sqrt(0.25 + 0.75 * smoothstep(0.0, 0.06, s));
  // Eyes bulge from the sides of the head, with a horn of skin above each.
  let side = abs(wrapPi(theta));
  let e = vec2f((s - 0.27) / 0.075, (side - 1.2) / 0.4);
  let eye = exp(-dot(e, e));
  let hn = vec2f((s - 0.37) / 0.035, (side - 1.0) / 0.16);
  let horn = exp(-dot(hn, hn)) * (0.3 + oc.g.y);
  // The mantle's skin wrinkles a little when the papillae rise.
  let wrinkle = 1.0 + oc.g.y * 0.04 * sin(s * 40.0 + theta * 3.0 + oc.d.x);
  return oc.b.w * (head + bag + base) * close * (1.0 + 0.22 * eye + 0.22 * horn) * wrinkle;
}

fn mantlePoint(oc: Octopus, b: Body, s: f32, theta: f32) -> vec3f {
  let ax = mantleAxis(oc, b);
  let c = bezier(ax[0], ax[1], ax[2], s);
  let t = bezierTangent(ax[0], ax[1], ax[2], s);
  // The axis stays in the up/forward plane, so `side` is square to it.
  let front = normalize(cross(t, b.side));
  let r = mantleRadius(oc, s, theta);
  return c + (front * cos(theta) + b.side * sin(theta)) * r;
}

fn armAngle(k: i32) -> f32 {
  let j = f32(k % 4);
  return select(1.0, -1.0, k >= 4) * (0.32 + 0.74 * j);
}

fn armBase(b: Body, k: i32) -> vec3f {
  let a = armAngle(k);
  return b.o + (b.fwd * cos(a) + b.side * sin(a)) * b.R * 0.3 + b.up * b.R * 0.12;
}

// Lying on the rock: the arm's heading turns along it (a slow drift, the
// crawl's stroke and a coil at the tip), integrated to a curve, then laid on
// the rock under it.
fn armRest(oc: Octopus, b: Body, k: i32, u: f32) -> vec3f {
  let kf = f32(k);
  let seed = oc.d.x;
  let t = frame.camera.w;
  let alpha = armAngle(k);
  let len = b.L * (0.88 + 0.24 * hash1(kf * 0.37 + seed));
  let crawl = oc.g.x;
  let bend = 0.35 * sin(t * 0.31 + kf * 1.7 + seed) + crawl * 0.7 * sin(oc.f.w + kf * 1.9);
  let turn = select(1.0, -1.0, (k + i32(seed)) % 2 == 0);
  let curl = turn * mix(1.0, 4.2, oc.f.z) * (0.75 + 0.25 * sin(t * 0.43 + kf * 2.1 + seed));
  var q = vec2f(0.0);
  let du = u / f32(ARM_STEPS);
  for (var i = 0; i < ARM_STEPS; i++) {
    let w = (f32(i) + 0.5) * du;
    let th = alpha + bend * w + curl * w * w * w;
    q += vec2f(cos(th), sin(th)) * du * len;
  }
  let base = armBase(b, k);
  var p = base + b.fwd * q.x + b.side * q.y;
  let r = armRadius(b, u);
  let rest = terrainHeight(p.xz) + r * 0.75;
  p.y = mix(base.y, rest, smoothstep(0.0, 0.2, u));
  return p;
}

// Jetting: the arms stream out behind in a loose, rippling bundle.
fn armJet(oc: Octopus, b: Body, k: i32, u: f32) -> vec3f {
  let kf = f32(k);
  let t = frame.camera.w;
  let alpha = armAngle(k);
  let fan = (1.0 - u * 0.75) * b.R * 0.45;
  let ripple = sin(t * 9.0 - u * 7.0 + kf) * b.R * 0.14 * u;
  let ripple2 = cos(t * 8.0 - u * 6.0 + kf * 1.3) * b.R * 0.1 * u;
  return armBase(b, k) + b.fwd * u * b.L + b.side * (sin(alpha) * fan + ripple) + b.up * (cos(alpha) * fan * 0.4 + ripple2);
}

// Reaching: an arched curve from the arm's root to the target, its tip
// curling around it.
fn armReach(oc: Octopus, b: Body, k: i32, u: f32) -> vec3f {
  let base = armBase(b, k);
  let d = oc.e.xyz - base;
  let dist = max(length(d), 1e-4);
  let span = min(dist, b.L * 0.92);
  let goal = base + d * (span / dist);
  let ctrl = mix(base, goal, 0.35) + b.up * span * 0.4;
  var p = bezier(base, ctrl, goal, u);
  let a = frame.camera.w * 2.2 + u * 16.0 + f32(k);
  let curl = smoothstep(0.72, 1.0, u) * b.R * 0.16;
  return p + (b.side * cos(a) + b.fwd * sin(a)) * curl;
}

fn armRadius(b: Body, u: f32) -> f32 {
  return b.R * (0.19 * pow(1.0 - u, 1.05) + 0.012);
}

fn armCenter(oc: Octopus, b: Body, k: i32, u: f32) -> vec3f {
  var p = armRest(oc, b, k, u);
  let jet = oc.c.z;
  if (jet > 0.001) {
    p = mix(p, armJet(oc, b, k, u), jet);
  }
  let reach = oc.e.w * select(0.0, 1.0, k == i32(oc.f.x + 0.5));
  if (reach > 0.001) {
    p = mix(p, armReach(oc, b, k, u), reach);
  }
  return p;
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  uv: vec2f,
}

fn place(vertex: vec4f, oc: Octopus) -> Placed {
  let b = bodyOf(oc);
  let part = i32(vertex.x + 0.5);
  var o: Placed;
  if (part == 0) {
    let s = clamp(vertex.y, 0.0, 1.0);
    let theta = vertex.z * TAU;
    o.world = mantlePoint(oc, b, s, theta);
    let ds = mantlePoint(oc, b, min(s + 0.01, 1.0), theta) - mantlePoint(oc, b, max(s - 0.01, 0.0), theta);
    // The ring shrinks to a point at the mantle's tip, so measure around it
    // a little short of there, and turn the normal to the axis at the tip.
    let sr = min(s, 0.97);
    let dt = mantlePoint(oc, b, sr, theta + 0.02) - mantlePoint(oc, b, sr, theta - 0.02);
    let ax = mantleAxis(oc, b);
    let tip = bezierTangent(ax[0], ax[1], ax[2], 1.0);
    o.normal = normalize(mix(normalize(cross(dt, ds)), tip, smoothstep(0.96, 1.0, s)));
    o.uv = vec2f(s, theta);
    return o;
  }
  let k = part - 1;
  let u = vertex.y;
  let theta = vertex.z * TAU;
  let c = armCenter(oc, b, k, u);
  let ahead = armCenter(oc, b, k, min(u + 0.02, 1.0));
  let behind = armCenter(oc, b, k, max(u - 0.02, 0.0));
  let t = normalize(ahead - behind + vec3f(1e-6, 0.0, 0.0));
  let rb = ringBasis(t);
  let r = atLeastPixel(armRadius(b, u), c);
  let n = rb[0] * cos(theta) + rb[1] * sin(theta);
  // Flattened a little top to bottom, like a real arm.
  o.world = c + rb[0] * cos(theta) * r + rb[1] * sin(theta) * r * 0.8;
  o.normal = n;
  o.uv = vec2f(u, vertex.z);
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
  let p = place(vertex, octopuses[id]);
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
  return frame.sunViewProj * vec4f(place(vertex, octopuses[id]).world, 1.0);
}

// Skin: blotches, pale spots and papillae, with dark bands that roll across
// it now and then ("passing clouds"). The blue-ringed octopus wears rings
// that blaze when it is alarmed.
@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let oc = octopuses[in.id];
  let seed = oc.d.x;
  let variety = i32(oc.d.y + 0.5);
  let mood = oc.d.z;
  let flash = oc.d.w;
  let papillae = oc.g.y;
  let part = i32(in.part + 0.5);
  let t = frame.camera.w;
  var n = normalize(in.normal);
  if (!front) {
    n = -n;
  }
  let v = normalize(frame.camera.xyz - in.world);

  // Pattern space that stays put on the skin.
  var q = vec2f(0.0);
  var under = 0.0;
  var along = 0.0;
  if (part == 0) {
    // Mirrored left to right, as an octopus's own markings are, which also
    // closes the seam where the ring of the mantle meets itself.
    q = vec2f(in.uv.x * 5.0, abs(wrapPi(in.uv.y)) * 1.6);
    along = in.uv.x;
  } else {
    let k = f32(part - 1);
    q = vec2f(in.uv.x * 14.0 + k * 7.3, in.uv.y * 2.2);
    under = smoothstep(0.35, 0.8, -sin(in.uv.y * TAU));
    along = in.uv.x;
  }
  q += seed;

  var albedo = vec3f(0.0);
  var emit = vec3f(0.0);
  let blotch = fbm3(q * 1.3);
  let cells = voronoi(q * 3.2);
  let bump = 1.0 - smoothstep(0.0, 0.3, cells.x);

  if (variety == 0) {
    // Gloomy octopus: red-brown, mottled, with pale spots.
    albedo = mix(vec3f(0.36, 0.13, 0.065), vec3f(0.12, 0.045, 0.03), smoothstep(0.4, 0.7, blotch));
    let spots = (1.0 - smoothstep(0.05, 0.14, voronoi(q * 2.1 + 3.0).x)) * step(0.6, voronoi(q * 2.1 + 3.0).z);
    albedo = mix(albedo, vec3f(0.78, 0.66, 0.55), spots * 0.75);
    // Passing clouds: dark bands that roll from the head down the arms.
    let clouds = smoothstep(0.35, 1.0, sin(t * 0.23 + seed)) * (1.0 - abs(mood));
    let band = smoothstep(0.55, 0.95, sin(along * 16.0 - t * 4.5 + f32(part)));
    albedo *= 1.0 - band * clouds * 0.6;
  } else {
    // Blue-ringed: ochre with brown patches, each ringed in blue.
    let rc = voronoi(q * 1.9 + 1.7);
    albedo = mix(vec3f(0.62, 0.47, 0.18), vec3f(0.3, 0.17, 0.06), smoothstep(0.42, 0.25, rc.x) * 0.85);
    let ring = smoothstep(0.24, 0.3, rc.x) * (1.0 - smoothstep(0.36, 0.42, rc.x)) * step(0.15, rc.z);
    let outline = (smoothstep(0.2, 0.24, rc.x) * (1.0 - smoothstep(0.3, 0.33, rc.x)) + smoothstep(0.36, 0.4, rc.x) * (1.0 - smoothstep(0.42, 0.46, rc.x))) * step(0.15, rc.z);
    let glow = 0.25 + 0.75 * flash;
    albedo = mix(albedo, vec3f(0.05, 0.035, 0.02), outline * (0.4 + 0.6 * flash));
    albedo = mix(albedo, mix(vec3f(0.16, 0.24, 0.36), vec3f(0.06, 0.32, 1.0), glow), ring);
    // Alarmed, the rings blaze, and the skin between them darkens.
    albedo *= mix(1.0, 0.7, flash * (1.0 - ring));
    emit = vec3f(0.12, 0.55, 2.4) * ring * (flash * flash * (0.8 + 0.2 * sin(t * 18.0)) + 0.06 * frame.grade.y);
  }

  // Papillae: little raised points with pale tips.
  albedo = mix(albedo, albedo * 1.6 + 0.04, bump * papillae * 0.5);
  if (papillae > 0.01) {
    let e = 0.03;
    let gx = voronoi(q * 3.2 + vec2f(e, 0.0)).x - cells.x;
    let gy = voronoi(q * 3.2 + vec2f(0.0, e)).x - cells.x;
    let tb = tangentBasis(n);
    n = normalize(n + (tb[0] * gx + tb[1] * gy) / e * papillae * 0.06);
  }

  // Mood: blanched pale with fright, darkened when hiding.
  albedo = mix(albedo, vec3f(0.78, 0.73, 0.68), max(mood, 0.0) * 0.85);
  albedo *= 1.0 - max(-mood, 0.0) * 0.55;

  var rough = 0.36;
  var spec = 0.55;
  if (part == 0) {
    // Eyes: a gold iris with a dark, level slit of a pupil.
    let side = wrapPi(in.uv.y);
    let e = vec2f((in.uv.x - 0.27) / 0.05, (abs(side) - 1.2) / 0.26);
    let d = length(e);
    let iris = 1.0 - smoothstep(0.85, 1.0, d);
    let pupil = (1.0 - smoothstep(0.22, 0.32, abs(e.x))) * (1.0 - smoothstep(0.62, 0.72, abs(e.y)));
    albedo = mix(albedo, vec3f(0.72, 0.56, 0.2) * (0.75 + 0.5 * vnoise(e * 4.0 + seed)), iris);
    albedo = mix(albedo, vec3f(0.01), pupil * iris);
    rough = mix(rough, 0.06, iris);
    spec = mix(spec, 1.6, iris);
  } else {
    // Suckers along the underside, two staggered rows.
    let row = select(0.0, 0.5, fract(in.uv.y * 18.0) > 0.5);
    let along2 = fract(in.uv.x * 26.0 + row) - 0.5;
    let acrossR = fract(in.uv.y * 18.0) - 0.5;
    let sucker = 1.0 - smoothstep(0.28, 0.4, length(vec2f(along2, acrossR)));
    let rim = smoothstep(0.16, 0.28, length(vec2f(along2, acrossR))) * sucker;
    var pale = vec3f(0.82, 0.7, 0.62);
    if (variety == 1) {
      pale = vec3f(0.78, 0.66, 0.4);
    }
    albedo = mix(albedo, mix(pale * 0.9, pale, rim), under * (0.55 + 0.45 * sucker));
  }

  let s = Surface(albedo, rough, spec, 1.0, 0.35);
  let color = shade(in.world, n, v, s, in.position.xy) + emit;
  return sceneOut(color, in.world);
}
