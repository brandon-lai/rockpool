// Prawns: the rock-pool prawn Palaemon elegans (variety 0), clear as glass
// and pencilled with dark lines, its legs banded yellow and blue; and the red
// rock shrimp Lysmata californica (variety 1), a cleaner, clear with bold red
// stripes and long white antennae. A carapace with a toothed rostrum, a
// six-segment abdomen that curls hard under for the tail-flip escape, a tail
// fan, five pairs of slim legs (the first two with tiny claws that pick),
// swimmerets, stalked eyes and long sweeping antennae.

struct Prawn {
  a: vec4f, // where it stands (on the rock, or in the water), heading
  b: vec4f, // ground normal xyz, body length
  c: vec4f, // seed, variety, flex 0..1 (abdomen curled under), swim 0..1
  d: vec4f, // gait phase, pick phase, pick 0..1, antenna sweep -1..1
  e: vec4f, // dance rock -1..1, body height in lengths, tail fan spread 0..1, swimmeret phase
  f: vec4f, // cling 0..1, pitch, reach up 0..1, stride 0..1
}

@group(2) @binding(0) var<storage, read> prawns: array<Prawn>;

// Lengths along the body are in body lengths, from the carapace's front: the
// carapace to 0.26, then six abdominal segments to the tail fan at 0.64.
const TUBE: f32 = 0.64;
// Where the body's origin sits along it, over the legs.
const THORAX: f32 = 0.13;

struct Body {
  o: vec3f,
  fwd: vec3f,
  up: vec3f,
  side: vec3f,
  // Where the legs stand round, level with the rock and not swayed.
  feet: vec3f,
  fwdG: vec3f,
  upG: vec3f,
  sideG: vec3f,
  L: f32,
}

fn bodyOf(pr: Prawn) -> Body {
  var b: Body;
  b.L = pr.b.w;
  b.upG = normalize(pr.b.xyz);
  let h = vec3f(cos(pr.a.w), 0.0, sin(pr.a.w));
  b.fwdG = normalize(h - b.upG * dot(h, b.upG));
  b.sideG = normalize(cross(b.fwdG, b.upG));
  let pitch = pr.f.y;
  let rock = pr.e.x;
  let up = b.upG * cos(pitch) - b.fwdG * sin(pitch);
  b.fwd = b.fwdG * cos(pitch) + b.upG * sin(pitch);
  // The cleaner's dance rocks the body from side to side over its feet.
  let roll = rock * 0.3;
  b.up = up * cos(roll) + b.sideG * sin(roll);
  b.side = b.sideG * cos(roll) - up * sin(roll);
  b.feet = pr.a.xyz + b.upG * pr.e.y * b.L;
  b.o = b.feet + b.sideG * rock * b.L * 0.1;
  return b;
}

// The spine's angle at a few points along it (rising toward the tail): level
// over the carapace, arched at the third segment, the abdomen curling under
// as it flexes and straightening as it swims.
fn knotsOf(pr: Prawn) -> array<vec2f, 6> {
  let flex = pr.c.z;
  let swim = pr.c.w;
  var k = array<vec2f, 6>(
    vec2f(0.0, -0.03),
    vec2f(0.26, 0.07),
    vec2f(0.36, mix(0.2, 0.06, swim)),
    vec2f(0.45, mix(-0.5, -0.16, swim)),
    vec2f(0.56, mix(-0.3, -0.1, swim)),
    vec2f(0.64, mix(-0.1, -0.04, swim)),
  );
  for (var i = 2; i < 6; i++) {
    k[i].y -= flex * 3.1 * (k[i].x - 0.26) / 0.38;
  }
  return k;
}

// The spine in the body's own plane: x tailward and y up from the carapace's
// front, and z its angle there. The angle runs straight between knots, so
// each stretch integrates exactly.
fn spine2(knots: array<vec2f, 6>, l: f32) -> vec3f {
  var k = knots;
  var q = vec2f(0.0);
  var phi = k[0].y;
  for (var i = 0; i < 5; i++) {
    let a = k[i];
    let c = k[i + 1];
    let l1 = min(c.x, l);
    if (l1 <= a.x) {
      break;
    }
    let slope = (c.y - a.y) / (c.x - a.x);
    let p1 = a.y + slope * (l1 - a.x);
    if (abs(slope) < 0.01) {
      let pm = (a.y + p1) * 0.5;
      q += vec2f(cos(pm), sin(pm)) * (l1 - a.x);
    } else {
      q += vec2f(sin(p1) - sin(a.y), cos(a.y) - cos(p1)) / slope;
    }
    phi = p1;
  }
  return vec3f(q, phi);
}

struct Spine {
  p: vec3f,
  // Tailward along it, and square to that on its upper side.
  d: vec3f,
  dorsal: vec3f,
}

fn spineAt(b: Body, k: array<vec2f, 6>, l: f32) -> Spine {
  let q = spine2(k, clamp(l, 0.0, TUBE));
  let q0 = spine2(k, THORAX);
  var s: Spine;
  s.p = b.o + (-b.fwd * (q.x - q0.x) + b.up * (q.y - q0.y)) * b.L;
  s.d = -b.fwd * cos(q.z) + b.up * sin(q.z);
  s.dorsal = b.fwd * sin(q.z) + b.up * cos(q.z);
  return s;
}

// Half the body's depth and width: a deep carapace narrowing to the head, an
// abdomen tapering to the tail.
fn bodyH(l: f32) -> f32 {
  let cara = mix(0.052, 0.09, smoothstep(0.0, 0.13, l)) * (1.0 - 0.1 * smoothstep(0.17, 0.26, l));
  let abd = mix(0.081, 0.036, smoothstep(0.26, 0.64, l));
  return select(cara, abd, l > 0.26) * sqrt(clamp(l / 0.035, 0.02, 1.0));
}

fn bodyW(l: f32) -> f32 {
  return bodyH(l) * mix(0.64, 0.74, smoothstep(0.22, 0.4, l));
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  // Along and across the part, then the angle round a tube as a direction
  // (so it blends cleanly across the tube's seam).
  uv: vec4f,
}

// atLeastPixel for these three-sided tubes: a triangle's width across is
// less than its corners' reach, so they need a little more to stay unbroken.
fn thinFloor(r: f32, world: vec3f) -> f32 {
  return max(atLeastPixel(r, world), distance(world, frame.camera.xyz) * frame.grade.w * 0.72);
}

// A jointed limb: two straight pieces meeting at p1, round in section.
fn limb(p0: vec3f, p1: vec3f, p2: vec3f, u: f32, theta: f32, r: f32) -> Placed {
  var a = p0;
  var c = p1;
  var k = u * 2.0;
  if (u > 0.5) {
    a = p1;
    c = p2;
    k = u * 2.0 - 1.0;
  }
  var t = normalize(c - a + vec3f(1e-6, 0.0, 0.0));
  if (abs(u - 0.5) < 0.01) {
    t = normalize(normalize(p1 - p0 + vec3f(1e-6, 0.0, 0.0)) + normalize(p2 - p1 + vec3f(1e-6, 0.0, 0.0)));
  }
  let rb = ringBasis(t);
  let n = rb[0] * cos(theta) + rb[1] * sin(theta);
  let centre = mix(a, c, k);
  var o: Placed;
  o.world = centre + n * thinFloor(r, centre);
  o.normal = n;
  o.uv = vec4f(u, 0.0, cos(theta), sin(theta));
  return o;
}

// Which way an antenna runs a fraction `w` along it: out and up from the
// head, the rock-pool prawn's sweeping back along its body, the cleaner's
// held forward in a wide V, both swaying.
fn antennaDir(pr: Prawn, b: Body, sgn: f32, w: f32, t: f32) -> vec3f {
  let seed = pr.c.x;
  let sweep = pr.d.w;
  let cleaner = select(0.0, 1.0, pr.c.y > 0.5);
  let yaw = sgn * (0.32 + mix(2.0 * pow(w, 1.5), 0.75 * w, cleaner)) + sweep * 0.5 * (1.0 - 0.5 * w) + sin(t * 0.9 + w * 3.0 + seed * 2.0 + sgn) * 0.18 * w;
  let pitch = mix(0.3 - 0.6 * w, 0.42 - 0.3 * w, cleaner) + sin(t * 1.4 + w * 4.0 + seed + sgn * 1.7) * 0.12 * w;
  return b.fwd * cos(yaw) * cos(pitch) + b.side * sin(yaw) * cos(pitch) + b.up * sin(pitch);
}

const ANTENNA_STEPS: i32 = 12;

fn place(vertex: vec4f, pr: Prawn) -> Placed {
  let b = bodyOf(pr);
  let k = knotsOf(pr);
  let part = i32(vertex.x + 0.5);
  let u = vertex.y;
  let theta = vertex.z * TAU;
  let cleaner = pr.c.y > 0.5;
  let t = frame.camera.w;
  let seed = pr.c.x;
  var o: Placed;

  if (part == 0) {
    // Carapace and abdomen: an oval tube on the spine, deeper below, where
    // the carapace's sides and the abdomen's side plates hang.
    let l = u * TUBE;
    let sp = spineAt(b, k, l);
    let w = bodyW(l) * b.L;
    let hh = bodyH(l) * b.L * select(1.0, 1.15, sin(theta) < 0.0);
    o.world = sp.p + b.side * cos(theta) * w + sp.dorsal * sin(theta) * hh;
    let front = 1.0 - smoothstep(0.0, 0.05, l);
    o.normal = normalize(b.side * cos(theta) / w + sp.dorsal * sin(theta) / hh - sp.d * front * 0.8 / w);
    o.uv = vec4f(l, 0.0, cos(theta), sin(theta));
    return o;
  }

  if (part == 1) {
    // The rostrum: a blade from the carapace's crest, toothed above (two of
    // the teeth behind the eyes) and below near its tip.
    let l0 = 0.05;
    let sp = spineAt(b, k, l0);
    let rise = select(0.1, 0.05, cleaner);
    let fwdR = normalize(-sp.d * cos(rise) + sp.dorsal * sin(rise));
    let upR = normalize(sp.dorsal * cos(rise) + sp.d * sin(rise));
    let len = select(0.25, 0.15, cleaner) * b.L;
    let base = sp.p + sp.dorsal * bodyH(l0) * b.L * 0.82;
    let centre = base + fwdR * u * len + upR * u * u * len * 0.06;
    let i = i32(round(u * 16.0));
    let odd = i % 2 == 1;
    let top = (0.02 * pow(1.0 - u, 0.7) + 0.002) * b.L;
    let low = (0.016 * sin(PI * clamp(u * 1.15, 0.0, 1.0)) * (1.0 - 0.3 * u) + 0.0015) * b.L;
    let lastTop = select(13, 9, cleaner);
    let tooth = select(0.0, 0.011 * (1.0 - 0.4 * u) * b.L, odd && i <= lastTop);
    let toothLow = select(0.0, 0.007 * b.L, odd && i >= 9 && i <= 13);
    if (vertex.z > 0.5) {
      o.world = centre + upR * (top + tooth) + fwdR * tooth * 0.7;
    } else {
      o.world = centre - upR * (low + toothLow) + fwdR * toothLow * 0.7;
    }
    o.normal = normalize(cross(fwdR, upR));
    o.uv = vec4f(u, vertex.z, 0.0, 0.0);
    return o;
  }

  if (part == 2) {
    // The tail fan: the telson between two pairs of uropods, spreading as
    // it flips and swims.
    let sp = spineAt(b, k, TUBE);
    let spread = mix(0.14, 0.9, pr.e.z);
    var radii = array<f32, 11>(0.13, 0.17, 0.148, 0.165, 0.142, 0.18, 0.142, 0.165, 0.148, 0.17, 0.13);
    let j = clamp(i32(round(vertex.z * 10.0)), 0, 10);
    let across = (vertex.z - 0.5) * 2.0;
    let a = across * spread;
    let dir = sp.d * cos(a) + b.side * sin(a);
    let root = sp.p + b.side * across * bodyW(TUBE) * b.L * 0.8;
    o.world = root + dir * radii[j] * u * b.L - sp.dorsal * 0.02 * u * u * b.L;
    // Cupped a little, so its sheen runs in a band rather than over all of it.
    o.normal = normalize(sp.dorsal + sp.d * 0.25 * u + b.side * across * 0.45);
    o.uv = vec4f(u, vertex.z, 0.0, 0.0);
    return o;
  }

  if (part <= 12) {
    // Legs: five pairs from under the carapace. The feet stand on the rock
    // and step in a wave; the first two pairs, with their tiny claws, pick
    // at the rock (or reach up to a hand) by turns; swimming, they trail.
    let leg = part - 3;
    let j = leg / 2;
    let sgn = select(-1.0, 1.0, leg % 2 == 0);
    var rootAt = array<f32, 5>(0.07, 0.1, 0.14, 0.18, 0.22);
    var lengths = array<f32, 5>(0.2, 0.3, 0.26, 0.27, 0.28);
    var angles = array<f32, 5>(0.3, 0.5, 1.15, 1.7, 2.15);
    let lr = rootAt[j];
    let sp = spineAt(b, k, lr);
    let root = sp.p - sp.dorsal * bodyH(lr) * b.L * 0.8 + b.side * sgn * bodyW(lr) * b.L * 0.45;
    let len = lengths[j] * b.L;
    let cling = pr.f.x;
    let stride = pr.f.w;
    let swim = pr.c.w;

    let g = pr.d.x + f32(j) * 1.9 + select(PI, 0.0, sgn > 0.0);
    let reach = len * 0.78 * (1.0 + 0.25 * cling);
    let ang = angles[j] + cling * 0.15;
    let anchor = b.feet + b.fwdG * (THORAX - lr) * b.L;
    var foot = anchor + (b.fwdG * cos(ang) + b.sideG * sgn * sin(ang)) * reach + b.fwdG * cos(g) * 0.06 * b.L * stride;
    foot.y = terrainHeight(foot.xz) + 0.0015 + max(sin(g), 0.0) * 0.035 * b.L * stride;

    let trail = root + (-b.fwd * 0.45 + b.side * sgn * 0.3 - b.up * 0.5) * len * 0.8;
    foot = mix(foot, trail, swim);

    if (j < 2) {
      let pick = pr.d.z;
      let mouth = spineAt(b, k, 0.02).p - sp.dorsal * bodyH(0.02) * b.L * 0.9 + b.fwd * 0.04 * b.L;
      var aim = b.feet + b.fwdG * (0.12 + 0.03 * f32(j)) * b.L + b.sideG * sgn * 0.025 * b.L;
      aim.y = terrainHeight(aim.xz) + 0.002;
      let up = mouth + b.fwd * 0.12 * b.L + b.up * 0.14 * b.L + b.side * sgn * 0.02 * b.L;
      aim = mix(aim, up, pr.f.z);
      let pp = pr.d.y + select(PI, 0.0, sgn > 0.0) + f32(j) * 1.2;
      aim += (b.sideG * sin(pp * 0.37 + f32(j)) + b.fwdG * cos(pp * 0.53)) * 0.012 * b.L;
      let ext = 0.5 + 0.5 * sin(pp);
      foot = mix(foot, mix(mouth, aim, ext), pick);
    }

    // Over a ledge the rock drops away: the leg reaches down as far as it
    // goes and no further.
    let span = foot - root;
    foot = root + span * min(1.0, len * 1.2 / max(length(span), 1e-5));

    let knee = mix(root, foot, 0.42) + b.upG * len * 0.3 * (1.0 - 0.6 * swim) + b.sideG * sgn * len * 0.08;

    var r = mix(select(0.01, 0.008, j < 2), 0.004, u) * b.L;
    if (j < 2) {
      // The claw: a little swelling before the tip.
      r = mix(r, select(0.008, 0.01, j == 1) * b.L, smoothstep(0.6, 0.75, u) * (1.0 - smoothstep(0.85, 1.0, u)));
    }
    o = limb(root, knee, foot, u, theta, r);
    return o;
  }

  if (part <= 14) {
    // The long antennae, draped over the rock where they reach it.
    let sgn = select(-1.0, 1.0, part == 13);
    let sp = spineAt(b, k, 0.03);
    let root = sp.p + b.side * sgn * bodyW(0.03) * b.L * 0.9 - sp.dorsal * bodyH(0.03) * b.L * 0.3;
    let len = select(1.3, 1.5, cleaner) * b.L;
    var q = vec3f(0.0);
    let du = u / f32(ANTENNA_STEPS);
    for (var i = 0; i < ANTENNA_STEPS; i++) {
      let w = (f32(i) + 0.5) * du;
      q += antennaDir(pr, b, sgn, w, t) * du * len;
    }
    var c = root + q;
    // Draped over low rock; into a wall it just runs on behind it.
    c.y = max(c.y, min(terrainHeight(c.xz) + 0.002, c.y + 0.25 * b.L));
    let dir = antennaDir(pr, b, sgn, u, t);
    let rb = ringBasis(dir);
    let n = rb[0] * cos(theta) + rb[1] * sin(theta);
    o.world = c + n * thinFloor((0.006 * (1.0 - u) + 0.0015) * b.L, c);
    o.normal = n;
    o.uv = vec4f(u, 0.0, cos(theta), sin(theta));
    return o;
  }

  if (part <= 18) {
    // Antennules: two short flagella a side, flicking now and then.
    let idx = part - 15;
    let sgn = select(-1.0, 1.0, idx < 2);
    let kk = f32(idx % 2);
    let sp = spineAt(b, k, 0.0);
    let root = sp.p - sp.d * 0.01 * b.L + sp.dorsal * 0.012 * b.L + b.side * sgn * 0.014 * b.L;
    let flick = 0.3 * pow(max(sin(t * 2.3 + seed * 3.0 + f32(idx) * 1.7), 0.0), 12.0);
    let yaw = sgn * (0.22 + 0.22 * kk);
    let pitch = 0.3 + 0.15 * kk + flick;
    let len = (0.42 - 0.12 * kk) * b.L;
    let d0 = b.fwd * cos(yaw) * cos(pitch) + b.side * sin(yaw) * cos(pitch) + b.up * sin(pitch);
    let yaw1 = yaw + sgn * 0.3;
    let pitch1 = pitch + 0.2;
    let d1 = b.fwd * cos(yaw1) * cos(pitch1) + b.side * sin(yaw1) * cos(pitch1) + b.up * sin(pitch1);
    let p1 = root + d0 * len * 0.5;
    let p2 = p1 + d1 * len * 0.5;
    let c = bezier(root, p1, p2, u);
    let rb = ringBasis(bezierTangent(root, p1, p2, u));
    let n = rb[0] * cos(theta) + rb[1] * sin(theta);
    o.world = c + n * thinFloor(mix(0.006, 0.0018, u) * b.L, c);
    o.normal = n;
    o.uv = vec4f(u, 0.0, cos(theta), sin(theta));
    return o;
  }

  if (part <= 20) {
    // Eyes: a short stalk and a round black eye at its end.
    let sgn = select(-1.0, 1.0, part == 19);
    let sp = spineAt(b, k, 0.025);
    let root = sp.p + b.side * sgn * bodyW(0.025) * b.L * 0.5 + sp.dorsal * bodyH(0.025) * b.L * 0.45;
    let dir = normalize(-sp.d * 0.55 + b.side * sgn * 0.75 + sp.dorsal * 0.28);
    let ring = clamp(i32(round(u * 3.0)), 0, 3);
    var radii = array<f32, 4>(0.014, 0.022, 0.026, 0.0);
    var along = array<f32, 4>(0.0, 0.028, 0.058, 0.073);
    let rb = ringBasis(dir);
    let n = rb[0] * cos(theta) + rb[1] * sin(theta);
    o.world = root + dir * along[ring] * b.L + n * radii[ring] * b.L;
    let ball = root + dir * 0.047 * b.L;
    o.normal = select(n, normalize(o.world - ball), ring > 0);
    o.uv = vec4f(u, 0.0, cos(theta), sin(theta));
    return o;
  }

  if (part <= 22) {
    // The antennal scales: thin leaves beside the rostrum, a spine at the
    // outer corner.
    let sgn = select(-1.0, 1.0, part == 21);
    let sp = spineAt(b, k, 0.03);
    let root = sp.p + b.side * sgn * bodyW(0.03) * b.L * 0.8 - sp.dorsal * bodyH(0.03) * b.L * 0.1;
    let fwdS = normalize(-sp.d + b.side * sgn * 0.12 + sp.dorsal * 0.06);
    let lat = normalize(b.side * sgn - fwdS * dot(b.side * sgn, fwdS));
    let len = select(0.2, 0.17, cleaner) * b.L;
    let outer = vertex.z > 0.5;
    var along = u * len;
    var across = 0.0;
    if (u < 0.25) {
      across = select(0.0, 0.012, outer);
    } else if (u < 0.75) {
      across = select(-0.004, 0.036, outer);
    } else {
      across = select(0.006, 0.016, outer);
      along = len * select(0.95, 1.06, outer);
    }
    o.world = root + fwdS * along + lat * across * b.L;
    o.normal = normalize(normalize(cross(fwdS, lat)) * sgn + lat * select(-0.35, 0.35, outer));
    o.uv = vec4f(u, vertex.z, 0.0, 0.0);
    return o;
  }

  // Swimmerets: a fringed paddle pair under each of the first five
  // segments, beating tail to head in a wave, fast when it swims.
  let idx = part - 23;
  var mids = array<f32, 5>(0.29, 0.35, 0.415, 0.48, 0.54);
  let l = mids[clamp(idx, 0, 4)];
  let sp = spineAt(b, k, l);
  let swim = pr.c.w;
  let beat = pr.e.w - f32(idx) * 0.9;
  let beta = -0.55 + mix(0.25, 0.85, swim) * sin(beat) + swim * 0.3;
  let down = -sp.dorsal * cos(beta) + sp.d * sin(beta);
  let across = (vertex.z - 0.5) * 2.0;
  let root = sp.p - sp.dorsal * bodyH(l) * b.L * 1.05 + b.side * across * bodyW(l) * b.L * 0.7;
  let len = 0.085 * b.L * (1.0 - 0.1 * f32(idx));
  o.world = root + down * u * len + b.side * across * u * 0.02 * b.L;
  o.normal = normalize(cross(b.side, down));
  o.uv = vec4f(u, vertex.z, 0.0, 0.0);
  return o;
}

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) uv: vec4f,
  @location(3) @interpolate(flat) id: u32,
  @location(4) @interpolate(flat) part: f32,
}

@vertex
fn vs(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> VsOut {
  let p = place(vertex, prawns[id]);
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
  return frame.sunViewProj * vec4f(place(vertex, prawns[id]).world, 1.0);
}

// A sharp glint off wet cuticle: the GGX lobe, narrower than shade() allows
// under water.
fn glint(n: vec3f, v: vec3f, l: vec3f, a: f32) -> f32 {
  let h = normalize(v + l);
  let nh = max(dot(n, h), 0.0);
  let a2 = a * a;
  let d = nh * nh * (a2 - 1.0) + 1.0;
  return a2 / (PI * d * d) * smoothstep(0.0, 0.2, dot(n, l)) * smoothstep(0.0, 0.2, dot(n, v));
}

// A line `w` wide either side of `x` = 0, softened over `aa` (a pixel's
// worth of `x`).
fn line(x: f32, w: f32, aa: f32) -> f32 {
  return 1.0 - smoothstep(w - aa, w + aa, abs(x));
}

// How far along the body from the nearest abdominal segment's back edge.
fn segmentEdge(l: f32) -> f32 {
  var edges = array<f32, 6>(0.31, 0.375, 0.445, 0.505, 0.56, 0.632);
  var best = 1.0;
  for (var i = 0; i < 6; i++) {
    best = min(best, abs(l - edges[i]));
  }
  return best;
}

// The rock under the water as the terrain shader colours it, in its broad
// strokes (albedo, and the crevice shading in w): what shows through a clear
// body.
fn rockBehind(xz: vec2f) -> vec4f {
  let data = terrainData(xz);
  let tone = fbm(xz * 1.3);
  let warm = fbm3(xz * 0.5 + 9.0);
  var rock = mix(vec3f(0.055, 0.056, 0.062), vec3f(0.19, 0.155, 0.12), smoothstep(0.3, 0.7, warm));
  rock = mix(rock, vec3f(0.33, 0.31, 0.28), smoothstep(0.45, 0.8, tone) * 0.8);
  let coral = smoothstep(0.55, 0.66, fbm(xz * 3.6 + 5.0)) * smoothstep(-0.02, -0.05, data.x);
  let film = smoothstep(0.35, 0.7, fbm3(xz * 3.0 - 2.0));
  var albedo = mix(rock * vec3f(0.75, 0.9, 0.7), vec3f(0.09, 0.11, 0.04), film * 0.65);
  let redWeed = smoothstep(0.6, 0.72, fbm(xz * 5.0 + 17.0)) * (1.0 - coral);
  albedo = mix(albedo, vec3f(0.18, 0.04, 0.05), redWeed * 0.8);
  let pink = mix(vec3f(0.22, 0.08, 0.12), vec3f(0.42, 0.22, 0.27), vnoise(xz * 9.0));
  albedo = mix(albedo, pink, coral * (1.0 - data.w));
  albedo = mix(albedo, vec3f(0.45, 0.4, 0.3), data.y);
  return vec4f(albedo * 0.7, data.z);
}

// The light the rock behind gets, as shade() lights it under water (its own
// shadow only half there: a clear animal's shadow is faint).
fn lightOnRock(p: vec3f, ao: f32, pixel: vec2f) -> vec3f {
  let n = terrainNormal(p.xz, 0.012);
  let toLight = -refractedSun();
  let depth = max(waterSurface(p.xz).x - p.y, 0.0);
  let through = exp(-frame.absorption.rgb * depth / max(toLight.y, 0.15));
  let caustic = mix(vec3f(1.0), causticAt(p), frame.extra.z * smoothstep(0.0, 0.025, depth));
  let shadow = mix(1.0, shadowAt(p, n, pixel), 0.45);
  let sun = frame.sunColor.rgb * max(dot(n, toLight), 0.0) * through * caustic * shadow;
  return sun + skyAmbient(n) * exp(-frame.absorption.rgb * depth * 1.4) * ao;
}

// Clear cuticle over clear flesh: what shows is mostly the rock behind,
// bent a little as through a lens, plus whatever is pigmented or inside (the
// pencilled lines and stripes, the digestive gland and gut, the eyes), and
// the bright edges where the cuticle mirrors the light.
@fragment
fn fs(in: VsOut) -> SceneOut {
  // Pixel footprints, taken before any branch (derivatives need uniform
  // control flow).
  let aaL = max(fwidth(in.uv.x), 1e-5);
  let aaV = max(fwidth(in.uv.y), 1e-5);
  let aaA = max(length(fwidth(in.uv.zw)), 1e-5);

  let pr = prawns[in.id];
  let seed = pr.c.x;
  let cleaner = pr.c.y > 0.5;
  let part = i32(in.part + 0.5);
  let uv = in.uv;
  let v = normalize(frame.camera.xyz - in.world);
  var n = normalize(in.normal);
  let sheet = part == 1 || part == 2 || part >= 21;
  if (sheet && dot(n, v) < 0.0) {
    n = -n;
  }
  let ring = normalize(uv.zw + vec2f(1e-5, 0.0));

  var albedo = vec3f(0.3, 0.31, 0.3);
  // 1 where it is clear, toward 0 where pigment or an organ shows.
  var clear = 1.0;
  var eye = 0.0;
  let red = vec3f(0.6, 0.03, 0.025);
  let ink = vec3f(0.03, 0.024, 0.02);
  let mottle = vnoise(vec2f(uv.x * 90.0, ring.y * 3.0 + ring.x * 5.0) + seed);

  if (part == 0) {
    let l = uv.x;
    let lat = ring.x;
    let top = ring.y;
    // Angle from the back's midline: 0 on top, PI underneath.
    let fromTop = abs(atan2(lat, top));
    let abdomen = smoothstep(0.25, 0.28, l);

    // Inside: the orange-yellow digestive gland filling the carapace's back
    // half, the stomach before it, and the gut running back along the
    // abdomen near its top.
    let gland = 1.0 - smoothstep(0.5, 1.0, length(vec2f((l - 0.16) / 0.075, (top + 0.05) / 0.7)));
    albedo = mix(albedo, mix(vec3f(0.75, 0.36, 0.04), vec3f(0.95, 0.66, 0.12), mottle), gland);
    let stomach = 1.0 - smoothstep(0.4, 1.0, length(vec2f((l - 0.075) / 0.04, (top - 0.3) / 0.4)));
    albedo = mix(albedo, vec3f(0.22, 0.14, 0.06), stomach * 0.7);
    let gut = line(fromTop - 0.55, 0.12, aaA) * smoothstep(0.2, 0.26, l) * (1.0 - smoothstep(0.6, 0.63, l));
    albedo = mix(albedo, vec3f(0.08, 0.05, 0.025), gut);
    clear -= max(max(gland * 0.92, stomach * 0.4), gut * 0.6);

    if (!cleaner) {
      // Pencilled dark lines: oblique bars on the carapace's sides, a line
      // along its crest, the abdominal segments' back edges, and a fine line
      // along the abdomen's side.
      let c = l * 20.0 + top * 1.5;
      let oblique = line(fract(c) - 0.5, 0.06, 20.0 * aaL + 1.5 * aaA) * step(1.4, c) * step(c, 5.4) * smoothstep(0.35, 0.6, fromTop) * (1.0 - smoothstep(2.3, 2.6, fromTop)) * (1.0 - abdomen);
      let crest = line(fromTop, 0.1, aaA) * (1.0 - abdomen) * smoothstep(0.04, 0.08, l);
      let across = line(segmentEdge(l), 0.0035, aaL) * abdomen * (1.0 - smoothstep(1.9, 2.3, fromTop));
      let along = line(fromTop - 1.45, 0.05, aaA) * abdomen * (1.0 - smoothstep(0.56, 0.6, l));
      let pencil = max(max(oblique, crest), max(across, along));
      albedo = mix(albedo, ink, pencil);
      clear -= pencil * 0.85;
      // Scattered yellow and white points.
      let pts = voronoi(vec2f(l * 80.0, fromTop * 4.0) + seed * 3.0);
      let speck = (1.0 - smoothstep(0.12, 0.25, pts.x)) * step(0.7, pts.z) * (1.0 - pencil);
      albedo = mix(albedo, select(vec3f(0.9, 0.7, 0.12), vec3f(0.85, 0.85, 0.8), pts.w > 0.5), speck);
      clear -= speck * 0.8;
    } else {
      // Bold red stripes from head to tail, clear between, and a white line
      // down the back.
      var stripes = 0.0;
      var at = array<f32, 5>(0.45, 0.95, 1.5, 2.05, 2.65);
      var widths = array<f32, 5>(0.17, 0.16, 0.18, 0.16, 0.16);
      for (var i = 0; i < 5; i++) {
        stripes = max(stripes, line(fromTop - at[i], widths[i], aaA));
      }
      let white = line(fromTop, 0.12, aaA);
      albedo = mix(albedo, red * (0.8 + 0.4 * mottle), stripes);
      albedo = mix(albedo, vec3f(0.85, 0.85, 0.8), white);
      // The abdomen's segments: faint, darker joints.
      let joint = line(segmentEdge(l), 0.004, aaL) * abdomen;
      albedo *= 1.0 - joint * 0.45;
      clear -= max(max(stripes, white) * 0.9, joint * 0.4);
    }
  } else if (part == 1) {
    // Rostrum: a dark (or red) line along its middle and its toothed crest.
    let mid = line(uv.y - 0.5, 0.15, aaV) * smoothstep(0.1, 0.25, uv.x);
    let crest = smoothstep(0.72, 0.95, uv.y);
    albedo = mix(albedo, select(ink, red, cleaner), max(mid, crest));
    clear -= max(mid * 0.8, crest * 0.75);
  } else if (part == 2) {
    // Tail fan: the lobes edged dark, a blue-black and yellow spot on each
    // outer uropod; or striped red with white tips.
    let q = uv.y * 10.0;
    let lobe = abs(q - (2.0 * floor((q - 1.0) * 0.5 + 0.5) + 1.0));
    let outer = step(0.6, abs(uv.y - 0.5) * 2.0);
    if (!cleaner) {
      let edge = line(uv.x - 0.85, 0.06, aaL);
      let spot = (1.0 - smoothstep(0.08, 0.14, length(vec2f(uv.x - 0.6, lobe * 0.1)))) * outer;
      let ring2 = (1.0 - smoothstep(0.14, 0.2, length(vec2f(uv.x - 0.6, lobe * 0.1)))) * outer;
      albedo = mix(albedo, ink, edge);
      albedo = mix(albedo, vec3f(0.05, 0.12, 0.45), ring2);
      albedo = mix(albedo, vec3f(0.95, 0.7, 0.1), spot);
      clear -= max(edge * 0.7, ring2 * 0.9);
    } else {
      let stripe = line(lobe, 0.25, 10.0 * aaV) * smoothstep(0.1, 0.25, uv.x);
      let tip = smoothstep(0.8, 0.9, uv.x);
      albedo = mix(albedo, red, stripe);
      albedo = mix(albedo, vec3f(0.9, 0.88, 0.85), tip);
      clear -= max(stripe * 0.85, tip * 0.8);
    }
  } else if (part <= 12) {
    // Legs: banded blue and yellow, or red and white; the claws clear.
    let u = uv.x;
    let f = fract(u * 4.0 + 0.1);
    let j = (part - 3) / 2;
    if (!cleaner) {
      let blue = smoothstep(0.02, 0.1, f) * (1.0 - smoothstep(0.36, 0.44, f));
      let yellow = smoothstep(0.5, 0.58, f) * (1.0 - smoothstep(0.84, 0.92, f));
      albedo = mix(albedo, vec3f(0.06, 0.18, 0.65), blue);
      albedo = mix(albedo, vec3f(0.95, 0.72, 0.08), yellow);
      clear -= max(blue, yellow) * 0.85;
    } else {
      let band = smoothstep(0.05, 0.12, f) * (1.0 - smoothstep(0.45, 0.52, f));
      albedo = mix(vec3f(0.8, 0.78, 0.74), red, band);
      clear -= 0.7;
    }
    if (j < 2) {
      let claw = smoothstep(0.66, 0.72, u);
      albedo = mix(albedo, select(vec3f(0.45, 0.5, 0.55), vec3f(0.9, 0.88, 0.85), cleaner), claw);
    }
  } else if (part <= 18) {
    // Antennae and antennules: ringed amber, or white (red at the base).
    if (cleaner) {
      albedo = vec3f(0.9, 0.9, 0.86);
      if (part >= 15) {
        albedo = mix(albedo, red, 1.0 - smoothstep(0.3, 0.45, uv.x));
      }
      clear = 0.1;
    } else {
      let rings = (1.0 - smoothstep(0.6, 0.8, abs(fract(uv.x * 24.0) - 0.5) * 2.0)) * (1.0 - smoothstep(0.3, 0.6, 24.0 * aaL));
      albedo = mix(vec3f(0.5, 0.4, 0.26), ink, rings * 0.7);
      clear = 0.35;
    }
  } else if (part <= 20) {
    // Eyes: black and glossy on a clear stalk flecked with yellow.
    eye = smoothstep(0.48, 0.56, uv.x);
    let fleck = (1.0 - smoothstep(0.12, 0.22, abs(uv.x - 0.3))) * smoothstep(0.3, 0.6, ring.y);
    albedo = mix(albedo, select(vec3f(0.9, 0.7, 0.12), red, cleaner), fleck);
    albedo = mix(albedo, vec3f(0.005, 0.005, 0.007), eye);
    clear = mix(1.0 - fleck * 0.8, 0.0, eye);
  } else if (part <= 22) {
    // Antennal scales: clear, edged dark (or red) on the outside.
    let edge = smoothstep(0.7, 0.9, uv.y);
    albedo = mix(albedo, select(ink, red, cleaner), edge);
    clear -= edge * 0.7;
  } else {
    // Swimmerets: clear, faintly tinted.
    albedo = mix(vec3f(0.6, 0.58, 0.52), select(vec3f(0.7, 0.55, 0.3), red, cleaner), 0.35);
    clear -= 0.12;
  }
  clear = clamp(clear, 0.0, 1.0);

  // The pigment and organs, lit as an opaque surface.
  let surface = Surface(albedo, 0.3, 0.6, 1.0, 0.6);
  let solid = shade(in.world, n, v, surface, in.position.xy);

  // The rock behind, seen through the body: down along the view, shifted by
  // the body's curve.
  let ground = terrainHeight(in.world.xz);
  let reach = max(in.world.y - ground, 0.0) / max(v.y, 0.3);
  var behind = in.world - v * reach + vec3f(n.x, 0.0, n.z) * 0.006;
  behind.y = terrainHeight(behind.xz);
  let rock = rockBehind(behind.xz);
  let seen = rock.rgb * lightOnRock(behind, rock.w, in.position.xy) * vec3f(0.88, 0.94, 0.95);

  let nv = clamp(dot(n, v), 0.0, 1.0);
  let fresnel = pow(1.0 - nv, 3.0);
  // Faintly milky where it is clear: more so seen edge-on.
  let milk = frame.scatter.rgb * (0.25 + 0.6 * fresnel);
  var color = mix(seen + milk * 0.3, solid, 1.0 - clear * 0.85);

  // The cuticle mirrors the water around and the bright window above, almost
  // wholly at its edges, which draws the clear body's outline.
  let toLight = -refractedSun();
  let depth = max(waterSurface(in.world.xz).x - in.world.y, 0.0);
  let r = reflect(-v, n);
  let env = mix(frame.scatter.rgb * 0.8, skyAmbient(r) * 1.3, smoothstep(0.05, 0.7, r.y)) * exp(-frame.absorption.rgb * depth);
  color = color * (1.0 - fresnel * 0.6) + env * (0.04 + 1.4 * fresnel);

  let through = exp(-frame.absorption.rgb * depth / max(toLight.y, 0.15));
  let shadow = shadowAt(in.world, n, in.position.xy);
  let caustic = mix(vec3f(1.0), causticAt(in.world), frame.extra.z * smoothstep(0.0, 0.025, depth));
  let sun = frame.sunColor.rgb * through * shadow * caustic;
  color += sun * glint(n, v, toLight, 0.09) * select(0.06, 0.02, sheet);
  color += sun * glint(n, v, toLight, 0.035) * 0.05 * eye;
  return sceneOut(color, in.world);
}
