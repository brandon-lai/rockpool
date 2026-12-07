// Pufferfish: a common toadfish ("toado") and a clown toby. The body is one
// tube that morphs from a club-shaped fish into a prickly ball as it gulps
// water. Small dorsal and anal fins scull near the tail, the pectorals buzz,
// the tail stays folded until a dash, and each eye swivels on its own.

struct Puffer {
  a: vec4f, // centre xyz, heading
  b: vec4f, // length (snout to tail tip), pitch, roll, inflate 0..1
  c: vec4f, // variety, seed, scull phase, scull amplitude
  d: vec4f, // pectoral phase, tail phase, tail sweep 0..1, tail spread 0..1
  e: vec4f, // right eye yaw, pitch, left eye yaw, pitch
  f: vec4f, // breathing phase, bend, shudder 0..1, mouth open 0..1
  g: vec4f, // pectoral beat 0..1, gulp 0..1, fins folded 0..1, unused
}

@group(2) @binding(0) var<storage, read> puffers: array<Puffer>;

// The body (snout to the base of the tail) is this much of the length; the
// rest is tail fin.
const BODY: f32 = 0.8;
// The point along the body (0 snout .. 1 tail base) at the instance position.
const MIDDLE: f32 = 0.4;
// Inflated, the ball closes behind at this point along the body.
const BALL_END: f32 = 0.76;
const SPINES: i32 = 72;

struct Pf {
  o: vec3f,
  fwd: vec3f,
  side: vec3f, // the fish's right
  up: vec3f,
  len: f32, // body length
  e: f32, // inflated 0..1
  toby: f32,
  bend: f32,
  sweep: f32,
  shudder: f32,
  mouth: f32,
  breathe: f32,
  gulp: f32,
  t: f32,
}

fn frameOf(p: Puffer) -> Pf {
  var k: Pf;
  k.o = p.a.xyz;
  let hd = p.a.w;
  let pitch = p.b.y;
  let roll = p.b.z;
  k.fwd = vec3f(cos(hd) * cos(pitch), sin(pitch), sin(hd) * cos(pitch));
  let s0 = vec3f(-sin(hd), 0.0, cos(hd));
  let u0 = cross(s0, k.fwd);
  k.side = s0 * cos(roll) + u0 * sin(roll);
  k.up = u0 * cos(roll) - s0 * sin(roll);
  k.len = p.b.x * BODY;
  k.e = clamp(p.b.w, 0.0, 1.0);
  k.toby = clamp(p.c.x, 0.0, 1.0);
  k.bend = p.f.y;
  k.sweep = sin(p.d.y) * p.d.z;
  k.shudder = p.f.z;
  k.mouth = p.f.w;
  k.breathe = p.f.x;
  k.gulp = p.g.y;
  k.t = frame.camera.w;
  return k;
}

// The slim fish from the side and from above: the back's height, the
// belly's depth and the half-width at s (0 snout .. 1 tail base), in body
// lengths. The toado's head is broad and blunt and its body tapers like a
// club to a narrow tail stalk; the toby's snout is drawn out to a point and
// its body is deeper and narrower.
fn outline(k: Pf, s: f32) -> vec3f {
  let sn = mix(0.17, 0.36, k.toby);
  let q = clamp(1.0 - s / sn, 0.0, 1.0);
  let blunt = sqrt(max(1.0 - q * q, 0.0)) * (0.8 + 0.2 * (1.0 - q));
  // A long snout, straight to slightly hollow, rising to a rounded brow,
  // with a small mouth at its tip.
  let a = 1.0 - q;
  let pointed = (0.12 + 0.88 * mix(1.0 - q * q, a * a * (3.0 - 2.0 * a), 0.5)) * sqrt(clamp(s / 0.015, 0.0, 1.0));
  let nose = mix(blunt, pointed, k.toby);
  let taper = smoothstep(mix(0.27, 0.4, k.toby), 0.93, s);
  let close = sqrt(clamp((1.0 - s) / 0.03, 0.0, 1.0));
  let top = mix(0.145, 0.2, k.toby) * mix(1.0, mix(0.28, 0.22, k.toby), taper);
  let bottom = mix(0.135, 0.18, k.toby) * mix(1.0, mix(0.26, 0.2, k.toby), taper);
  let width = mix(0.148, 0.095, k.toby) * mix(1.0, 0.24, taper);
  return vec3f(top, bottom, width) * nose * close;
}

// Where each eye sits on the head: along the body, and its angle up from
// the side.
fn eyeSpot(k: Pf) -> vec2f {
  return vec2f(mix(0.165, 0.27, k.toby), mix(0.8, 0.72, k.toby));
}

// Along the body, ahead of the instance position (body lengths): the slim
// fish, or the ball whose front is the snout and whose back is the tail's
// stalk, drawn in until little more than the tail fin shows.
fn axial(k: Pf, s: f32, R: f32) -> f32 {
  let slim = MIDDLE - s;
  var ball = R * cos(PI * min(s / BALL_END, 1.0));
  if (s > BALL_END) {
    ball = -R - (s - BALL_END) * 0.35;
  }
  return mix(slim, ball, k.e);
}

fn ballRadius(k: Pf) -> f32 {
  return mix(0.29, 0.27, k.toby);
}

// The skin at (s, theta) in the fish's own frame (x ahead, y to its right,
// z up), in body lengths, before any bending.
fn skinLocal(k: Pf, s: f32, theta: f32) -> vec3f {
  let c = cos(theta);
  let sn = sin(theta);
  let o = outline(k, s);
  let upper = smoothstep(-0.45, 0.45, sn);
  let R = ballRadius(k);
  // The ball: the skin stretched over a near-sphere, fullest in the belly,
  // with the tail's stalk left slim behind it.
  let phi = PI * min(s / BALL_END, 1.0);
  let ring = R * sin(phi);
  let stalk = o * smoothstep(0.45, 0.7, s);
  var w = smax(ring, stalk.z, 0.03);
  var hu = smax(ring * 0.96, stalk.x, 0.03);
  var hd = smax(ring * 1.05, stalk.y, 0.03);
  if (s > BALL_END) {
    w = stalk.z;
    hu = stalk.x;
    hd = stalk.y;
  }
  let slim = vec2f(c * o.z, sn * mix(o.y, o.x, upper));
  let ball = vec2f(c * w, sn * mix(hd, hu, upper) - 0.02 * sin(phi));
  var r = mix(slim, ball, k.e);

  // Raised sockets for the eyes, high on the head.
  let es = eyeSpot(k);
  let de = vec2f((s - es.x) / 0.06, length(vec2f(abs(c) - cos(es.y), sn - sin(es.y))) / 0.42);
  var swell = 1.0 + 0.1 * exp(-dot(de, de)) * (1.0 + 0.6 * k.e);
  // Breathing pumps the throat and gill covers; each gulp balloons the throat.
  let ts = (s - 0.2) / 0.09;
  let throat = exp(-ts * ts) * (1.0 - upper * 0.7);
  swell *= 1.0 + throat * (0.018 * sin(k.breathe) + 0.14 * k.gulp * (1.0 - k.e * 0.6));
  // Letting the water out, the skin shudders.
  swell *= 1.0 + k.shudder * 0.03 * sin(k.t * 47.0 + s * 26.0 + theta * 2.0);
  r *= swell;

  var x = axial(k, s, R);
  // The mouth: a small beak at the front that opens into an O.
  let m = clamp(1.0 - s / 0.032, 0.0, 1.0);
  x -= k.mouth * 0.05 * m * m;
  r *= 1.0 - k.mouth * 0.25 * m;
  return vec3f(x, r.x, r.y);
}

// Sideways bend: turning curls the slim body, and the tail's stalk swings
// with the tail. The ball stays round.
fn lateral(k: Pf, s: f32) -> f32 {
  let rigid = 1.0 - k.e * (1.0 - smoothstep(BALL_END - 0.08, 1.0, s));
  let d = s - MIDDLE;
  let ss = smoothstep(0.55, 1.0, s);
  return (k.bend * d * d * 0.5 * (1.0 - 0.85 * k.e) + k.sweep * ss * ss * 0.16) * rigid;
}

fn lateralSlope(k: Pf, s: f32) -> f32 {
  return (lateral(k, s + 0.01) - lateral(k, s - 0.01)) / 0.02;
}

fn toWorld(k: Pf, p: vec3f) -> vec3f {
  return k.o + (k.fwd * p.x + k.side * p.y + k.up * p.z) * k.len;
}

fn skinAt(k: Pf, s: f32, theta: f32) -> vec3f {
  let p = skinLocal(k, s, theta);
  // Bent, each ring stays square to the spine.
  return toWorld(k, vec3f(p.x + p.y * lateralSlope(k, s), p.y + lateral(k, s), p.z));
}

// Toward the snout along the spine at s.
fn axisFwd(k: Pf, s: f32) -> vec3f {
  return normalize(k.fwd - k.side * lateralSlope(k, s));
}

fn skinNormal(k: Pf, s: f32, theta: f32) -> vec3f {
  // The rings close to a point at the snout and at the tail's end, so
  // measure around a little short of there and turn to the axis at the tips.
  let sa = clamp(s, 0.014, 0.984);
  let ds = skinAt(k, sa + 0.006, theta) - skinAt(k, sa - 0.006, theta);
  let dt = skinAt(k, sa, theta + 0.04) - skinAt(k, sa, theta - 0.04);
  let c = cross(dt, ds);
  var n = c / max(length(c), 1e-9);
  n = normalize(mix(n, k.fwd, 1.0 - smoothstep(0.0, 0.016, s)) + vec3f(0.0, 1e-6, 0.0));
  n = normalize(mix(n, -axisFwd(k, 1.0), smoothstep(0.985, 1.0, s)) + vec3f(0.0, 1e-6, 0.0));
  return n;
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  uv: vec2f,
  ring: vec2f,
}

// The body's rings bunch toward the snout and the tail's end, where the
// shape turns fastest.
fn bodyS(u: f32) -> f32 {
  return u - 0.55 * sin(TAU * u) / TAU;
}

fn place(vertex: vec4f, p: Puffer) -> Placed {
  let k = frameOf(p);
  let part = i32(vertex.x + 0.5);
  let u = vertex.y;
  let v = vertex.z;
  var o: Placed;
  o.uv = vec2f(u, v);
  o.ring = vec2f(0.0);

  if (part == 0) {
    let s = bodyS(u);
    let theta = v * TAU;
    o.world = skinAt(k, s, theta);
    o.normal = skinNormal(k, s, theta);
    o.uv = vec2f(s, 0.0);
    o.ring = vec2f(cos(theta), sin(theta));
    return o;
  }

  if (part == 1) {
    // The tail fin: folded into a narrow paddle while it hovers, fanned and
    // sweeping in a dash, its tip lagging behind each stroke.
    let s0 = 0.97;
    let base = toWorld(k, vec3f(axial(k, s0, ballRadius(k)), lateral(k, s0), 0.0));
    let back = -axisFwd(k, s0);
    let up = k.up;
    let side = normalize(cross(up, back));
    let spread = mix(0.3, 0.72, p.d.w);
    let a = (v - 0.5) * 2.0 * spread;
    let hb = outline(k, 0.94).x * 0.8;
    let w2 = v * 2.0 - 1.0;
    let r = (1.0 / BODY - 0.97) * u * (1.0 - 0.07 * w2 * w2);
    let flex = (-cos(p.d.y) * p.d.z * 0.45 + 0.05 * sin(k.t * 3.1 + v * 3.0 + p.c.y)) * u * u;
    o.world = base + (back * cos(a) * r + up * (sin(a) * r + w2 * hb * (1.0 - u)) + side * flex * r) * k.len;
    o.normal = normalize(side - back * flex);
    return o;
  }

  if (part == 2 || part == 3) {
    // Dorsal and anal fins, set far back opposite each other: the puffer's
    // engine, sculling side to side together in a quick travelling wave.
    let dorsal = part == 2;
    let th = select(PI * 1.5, PI * 0.5, dorsal);
    let s = mix(mix(0.62, 0.6, k.toby), mix(0.74, 0.72, k.toby), u);
    let base = skinAt(k, s, th);
    let n = skinNormal(k, s, th);
    let fw = axisFwd(k, s);
    // Resting, the fins fold back against the body.
    let ray = normalize(n * mix(0.72, 0.3, p.g.z) - fw * mix(0.69, 0.95, p.g.z));
    let across = normalize(cross(fw, n)) * select(-1.0, 1.0, dorsal);
    let beat = p.c.w * 0.75 * sin(p.c.z - u * 2.4);
    let dir = ray * cos(beat) + across * sin(beat);
    let tall = select(mix(0.1, 0.09, k.toby), mix(0.118, 0.105, k.toby), dorsal);
    let h = tall * (1.0 - 0.5 * u * u) * (0.75 + 0.25 * sin(PI * min(u * 1.4, 1.0)));
    o.world = base - n * 0.006 * k.len + dir * h * v * k.len;
    o.normal = normalize(across * cos(beat) - ray * sin(beat));
    return o;
  }

  if (part == 4 || part == 5) {
    // Pectoral fins, small and rounded just behind the gill openings,
    // buzzing in a wave from top to bottom.
    let right = part == 4;
    let sp = mix(0.29, 0.39, k.toby);
    let a = -0.08 + (0.5 - v) * 0.55;
    let th = select(PI - a, a, right);
    let base = skinAt(k, sp, th);
    let n = skinNormal(k, sp, th);
    let back = -axisFwd(k, sp);
    let flap = sin(p.d.x + v * 2.4 + select(1.3, 0.0, right));
    let open = mix(0.45, 0.2, p.g.z) + 0.4 * k.e + p.g.x * 0.5 * flap;
    let dir = normalize(back * cos(open) + n * sin(open) + k.up * (0.5 - v) * 0.45);
    let reach = mix(0.12, 0.11, k.toby) * (0.72 + 0.28 * sin(PI * v));
    o.world = base - n * 0.004 * k.len + dir * reach * u * k.len;
    o.normal = normalize(cross(dir, k.up) + vec3f(0.0, 1e-5, 0.0));
    return o;
  }

  if (part == 6 || part == 7) {
    // Eyes: big, high on the head, each turning on its own. The ball's pole
    // is the pupil, so turning the ball turns the gaze.
    let right = part == 6;
    let sg = select(-1.0, 1.0, right);
    let es = eyeSpot(k);
    let th = select(PI - es.y, es.y, right);
    let n = skinNormal(k, es.x, th);
    let re = k.len * mix(0.047, 0.038, k.toby) * (1.0 + 0.18 * k.e);
    let centre = skinAt(k, es.x, th) + n * re * (-0.25 + 0.4 * k.e);
    let yaw = select(p.e.z, p.e.x, right);
    let pitch = select(p.e.w, p.e.y, right);
    let g = normalize(k.fwd * cos(pitch) * cos(yaw) + k.side * sg * cos(pitch) * sin(yaw) + k.up * sin(pitch));
    let rb = ringBasis(g);
    let pol = u * PI;
    let az = v * TAU;
    let dir = g * cos(pol) + (rb[0] * cos(az) + rb[1] * sin(az)) * sin(pol);
    o.world = centre + dir * re;
    o.normal = dir;
    o.uv = vec2f(u, 0.0);
    o.ring = vec2f(cos(az), sin(az));
    return o;
  }

  // Prickles: flat in the skin until the ball stretches it, then standing
  // out all over the belly and sides, spread evenly over the ball.
  let j = f32(part - 10);
  let tj = (j + 0.5) / f32(SPINES);
  let sj = clamp(BALL_END * acos(1.0 - 2.0 * mix(0.07, 0.95, tj)) / PI + (hash1(j * 3.1) - 0.5) * 0.02, 0.06, 0.74);
  let thj = -PI * 0.5 + (fract(j * 0.618034) * 2.0 - 1.0) * 1.95;
  let base = skinAt(k, sj, thj);
  let n = skinNormal(k, sj, thj);
  let dir = normalize(n - axisFwd(k, sj) * 0.4);
  let stand = smoothstep(0.3, 0.85, k.e);
  let h = k.len * mix(0.08, 0.06, k.toby) * (0.75 + 0.5 * hash1(j * 1.37 + 0.4));
  let rb = ringBasis(dir);
  let az = v * TAU;
  let around = rb[0] * cos(az) + rb[1] * sin(az);
  let r = atLeastPixel(k.len * 0.011, base) * stand;
  o.world = base - n * r * 0.6 + dir * h * stand * u + around * r * (1.0 - u);
  o.normal = normalize(around + dir * 0.35);
  o.uv = vec2f(u, sj);
  o.ring = vec2f(cos(thj), sin(thj));
  return o;
}

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) uv: vec2f,
  @location(3) ring: vec2f,
  @location(4) @interpolate(flat) id: u32,
  @location(5) @interpolate(flat) part: f32,
}

@vertex
fn vs(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> VsOut {
  let p = place(vertex, puffers[id]);
  var o: VsOut;
  o.position = frame.viewProj * vec4f(p.world, 1.0);
  o.world = p.world;
  o.normal = p.normal;
  o.uv = p.uv;
  o.ring = p.ring;
  o.id = id;
  o.part = vertex.x;
  return o;
}

@vertex
fn vsShadow(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> @builtin(position) vec4f {
  return frame.sunViewProj * vec4f(place(vertex, puffers[id]).world, 1.0);
}

// Pattern space on the body: along it in body lengths, and round it as arc
// length from the side's middle (up the back is positive). It is the same
// on both sides, so the markings mirror left and right and meet without a
// seam along the back and belly; it is fixed to the skin, so the markings
// spread as the skin stretches over the ball.
//
// The toado: sandy olive above with small dark-brown spots and darker
// saddles, a row of blotches over a pale yellowish line along each side,
// and a crisp white belly set with tiny prickles.
fn toadoSkin(s: f32, el: f32, girth: f32, seed: f32, e: f32) -> vec3f {
  let q = vec2f(s, el * girth) * 26.0 + seed;
  let line = -0.06 + 0.05 * sin(s * 9.0 + seed);
  let belly = smoothstep(line - 0.05, line - 0.16, el);
  let mottle = fbm3(q * 0.3);
  var c = mix(vec3f(0.17, 0.15, 0.07), vec3f(0.3, 0.25, 0.12), smoothstep(0.3, 0.75, mottle));
  // Three ragged saddles over the back, fading down the sides.
  let d = abs(fract(s * 5.0 + (mottle - 0.5) * 0.6) - 0.5);
  let saddle = (1.0 - smoothstep(0.1, 0.24, d)) * smoothstep(0.2, 0.8, el + (mottle - 0.5) * 0.6) * smoothstep(0.1, 0.18, s) * (1.0 - smoothstep(0.84, 0.94, s));
  c = mix(c, vec3f(0.1, 0.075, 0.04), saddle * (0.55 - 0.25 * e));
  // Small dark spots all over the back and upper sides, and a row of
  // larger blotches low on the side.
  let sp = voronoi(q * 1.1);
  let spot = (1.0 - smoothstep(0.1, 0.2, sp.x)) * step(0.2, sp.z) * smoothstep(line, line + 0.12, el);
  c = mix(c, vec3f(0.05, 0.034, 0.018), spot * (0.9 - 0.3 * e));
  let row = voronoi(vec2f(s * 15.0 + seed, 0.5));
  let blotch = (1.0 - smoothstep(0.18, 0.34, length(vec2f(row.x, (el - line - 0.13) * 3.2)))) * smoothstep(0.1, 0.2, s) * (1.0 - smoothstep(0.82, 0.95, s));
  c = mix(c, vec3f(0.09, 0.065, 0.035), blotch * 0.75);
  // The pale yellow line, then the white belly.
  let stripe = 1.0 - smoothstep(0.025, 0.06, abs(el - line - 0.015));
  c = mix(c, vec3f(0.6, 0.53, 0.26), stripe * smoothstep(0.05, 0.12, s));
  var white = mix(vec3f(0.8, 0.79, 0.74), vec3f(0.9, 0.89, 0.86), e);
  let pr = voronoi(q * 3.4);
  white *= 1.0 - (1.0 - smoothstep(0.06, 0.14, pr.x)) * 0.16;
  c = mix(c, white, belly);
  // Stretched thin over the ball, the back's colour pales.
  return mix(c, c * 1.25 + vec3f(0.03, 0.028, 0.02), e * 0.5 * (1.0 - belly));
}

// The clown toby: an orange-brown back and a pale belly, laced with fine
// iridescent blue lines that radiate from the eye and run along the body,
// and blue spots below. Returns the colour and where the blue is.
fn tobySkin(s: f32, el: f32, girth: f32, seed: f32, e: f32) -> vec4f {
  let q = vec2f(s, el * girth) * 26.0 + seed;
  let mottle = fbm3(q * 0.25);
  var c = mix(vec3f(0.36, 0.12, 0.03), vec3f(0.5, 0.22, 0.05), smoothstep(0.3, 0.75, mottle));
  let line = -0.14 + 0.05 * sin(s * 7.0 + seed);
  let belly = smoothstep(line + 0.05, line - 0.2, el);
  c = mix(c, vec3f(0.8, 0.74, 0.62), belly);
  // Lines radiating from the eye.
  let es = vec2f(0.27, 0.72);
  let d = vec2f(s - es.x, (el - es.y) * girth);
  let r = length(d);
  let ang = atan2(d.y, d.x);
  var blue = smoothstep(0.72, 0.95, cos(ang * 9.0 + 0.4)) * (1.0 - smoothstep(0.07, 0.17, r)) * smoothstep(0.034, 0.042, r);
  // Fine wavy lines along the back and sides.
  let wave = el * girth * 120.0 + sin(s * 26.0 + seed) * 1.4 + mottle * 2.0;
  blue = max(blue, smoothstep(0.82, 0.97, sin(wave)) * smoothstep(0.15, 0.3, s) * smoothstep(line - 0.05, line + 0.1, el) * (1.0 - smoothstep(0.85, 0.97, s)));
  // Spots low on the sides and over the belly.
  let sp = voronoi(q * 0.95 + 7.0);
  blue = max(blue, (1.0 - smoothstep(0.1, 0.18, sp.x)) * step(0.25, sp.z) * smoothstep(line + 0.15, line - 0.05, el) * smoothstep(0.08, 0.15, s));
  c = mix(c, c * 1.2 + vec3f(0.04, 0.03, 0.02), e * 0.45 * (1.0 - belly));
  return vec4f(c, blue * (1.0 - 0.25 * e));
}

@fragment
fn fs(in: VsOut) -> SceneOut {
  let p = puffers[in.id];
  let k = frameOf(p);
  let seed = p.c.y;
  let toby = p.c.x > 0.5;
  let e = k.e;
  let part = i32(in.part + 0.5);
  let v = normalize(frame.camera.xyz - in.world);
  var n = normalize(in.normal);
  // The fins are thin: lit from whichever side is seen.
  if (part >= 1 && part <= 5 && dot(n, v) < 0.0) {
    n = -n;
  }
  let facing = abs(dot(n, v));

  var albedo = vec3f(0.5);
  var rough = mix(0.4, 0.26, e);
  var spec = mix(0.45, 0.7, e);
  var trans = 0.15;
  let ao = 1.0;

  if (part == 0) {
    let s = in.uv.x;
    let rc = in.ring / max(length(in.ring), 1e-5);
    let el = asin(clamp(rc.y, -1.0, 1.0));
    let o = outline(k, s);
    let girth = (o.x + o.y) * 0.5 + 0.02;
    var blue = 0.0;
    if (toby) {
      let t = tobySkin(s, el, girth, seed, e);
      albedo = t.rgb;
      blue = t.w;
    } else {
      albedo = toadoSkin(s, el, girth, seed, e);
    }
    // The gill opening: a small dark hole just ahead of each pectoral fin,
    // opening a little with each breath.
    let gs = (s - mix(0.262, 0.362, k.toby)) / (0.006 + 0.004 * max(sin(k.breathe), 0.0));
    let ge = (el + 0.1) / 0.17;
    let gill = 1.0 - smoothstep(0.55, 1.0, length(vec2f(gs, ge)));
    albedo = mix(albedo, vec3f(0.02, 0.015, 0.01), gill * 0.85);
    // The beak: pale plates of fused teeth round a dark slit at the tip of
    // the snout, opening into a small O.
    let vert = rc.y * girth;
    let tip = 1.0 - smoothstep(0.02, 0.036, s);
    let lip = tip * (1.0 - smoothstep(0.004, 0.016, abs(vert)));
    albedo = mix(albedo, vec3f(0.82, 0.78, 0.66), lip * 0.8);
    let slit = tip * (1.0 - smoothstep(0.0015, 0.004, abs(vert + 0.0015))) * (1.0 - k.mouth);
    let gape = (1.0 - smoothstep(0.008, 0.018, s)) * smoothstep(0.03, 0.15, k.mouth);
    albedo = mix(albedo, vec3f(0.03, 0.015, 0.012), max(slit, gape));
    trans = 0.0;
    if (toby) {
      let irid = mix(vec3f(0.03, 0.2, 0.85), vec3f(0.08, 0.62, 0.7), pow(1.0 - facing, 1.5));
      albedo = mix(albedo, irid, blue);
      spec = mix(spec, 1.1, blue);
      rough = mix(rough, 0.2, blue);
    }
  } else if (part <= 5) {
    // Fins: thin and translucent, with fine rays.
    var rays = 0.0;
    var edge = 0.0;
    if (part == 1) {
      rays = smoothstep(0.5, 0.95, sin(in.uv.y * 69.1) * 0.5 + 0.5);
      edge = in.uv.x;
    } else if (part <= 3) {
      rays = smoothstep(0.5, 0.95, sin(in.uv.x * 56.5) * 0.5 + 0.5);
      edge = in.uv.y;
    } else {
      rays = smoothstep(0.5, 0.95, sin(in.uv.y * 94.2) * 0.5 + 0.5);
      edge = in.uv.x;
    }
    if (toby) {
      albedo = mix(vec3f(0.6, 0.45, 0.1), vec3f(0.78, 0.62, 0.2), rays);
    } else {
      albedo = mix(vec3f(0.3, 0.27, 0.13), vec3f(0.46, 0.41, 0.21), rays);
      if (part == 1) {
        // The tail: dusky, with a few dark spots and a darker margin.
        let sp = voronoi(vec2f(in.uv.x * 5.0, in.uv.y * 7.0) + seed);
        albedo = mix(albedo, vec3f(0.12, 0.09, 0.04), (1.0 - smoothstep(0.12, 0.25, sp.x)) * step(0.4, sp.z) * 0.7);
        albedo *= mix(1.0, 0.6, smoothstep(0.75, 0.95, edge));
      }
    }
    if (part >= 4) {
      albedo = mix(albedo, vec3f(0.72, 0.7, 0.56), 0.35);
    }
    trans = 0.85;
    rough = 0.5;
    spec = 0.3;
  } else if (part <= 7) {
    // An eye: a dark round pupil in a gold-green iris (the toby's ringed in
    // blue-green), under a glossy cornea.
    let pol = in.uv.x;
    let rc = in.ring / max(length(in.ring), 1e-5);
    let ang = atan2(rc.y, rc.x);
    let pupil = 1.0 - smoothstep(0.11, 0.135, pol);
    let iris = 1.0 - smoothstep(0.3, 0.335, pol);
    let fleck = vnoise(vec2f(ang * 7.0, pol * 18.0) + seed);
    var col = mix(vec3f(0.78, 0.62, 0.16), vec3f(0.36, 0.44, 0.12), smoothstep(0.18, 0.31, pol));
    // Skin covers the eyeball up to the iris.
    var outer = mix(vec3f(0.3, 0.25, 0.12), vec3f(0.17, 0.14, 0.07), smoothstep(0.34, 0.5, pol));
    if (toby) {
      col = mix(vec3f(0.7, 0.55, 0.12), vec3f(0.1, 0.5, 0.45), smoothstep(0.2, 0.3, pol));
      outer = mix(vec3f(0.5, 0.2, 0.05), vec3f(0.38, 0.13, 0.04), smoothstep(0.34, 0.5, pol));
      let ray = smoothstep(0.8, 0.97, cos(ang * 9.0)) * smoothstep(0.36, 0.42, pol);
      outer = mix(outer, vec3f(0.05, 0.3, 0.8), ray);
    }
    col *= 0.7 + 0.5 * fleck;
    col = mix(col, vec3f(0.85, 0.7, 0.3), (1.0 - smoothstep(0.0, 0.03, abs(pol - 0.15))) * 0.6);
    albedo = mix(outer, col, iris);
    albedo = mix(albedo, vec3f(0.008, 0.01, 0.014), pupil);
    rough = 0.05;
    spec = 1.6;
    trans = 0.0;
  } else {
    // Prickles: pale, darkening to the tip.
    let u = in.uv.x;
    albedo = select(mix(vec3f(0.8, 0.78, 0.7), vec3f(0.42, 0.35, 0.22), u), mix(vec3f(0.82, 0.76, 0.62), vec3f(0.55, 0.3, 0.1), u), toby);
    rough = 0.35;
    spec = 0.6;
    trans = 0.4;
  }

  let surf = Surface(albedo, rough, spec, ao, trans);
  let color = shade(in.world, n, v, surf, in.position.xy);
  return sceneOut(color, in.world);
}
