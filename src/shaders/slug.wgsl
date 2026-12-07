// Sea slugs: a Spanish shawl, a blue-and-gold chromodorid, a sea lemon, an
// opalescent nudibranch and a sea hare. Each body is a dome on a broad foot,
// laid along a curving spine and draped over the rock under it. On it stand
// the rhinophores, the dorids' ring of gills, the aeolids' cerata and the
// sea hare's wing-like parapodia.

struct Slug {
  a: vec4f, // middle of the sole xyz, heading
  b: vec4f, // rock normal xyz, length at rest
  c: vec4f, // variety, seed, bend (heading change over the body), head swing
  d: vec4f, // contraction 0..1, rhinophores out 0..1, gills out 0..1, lift off the rock
  e: vec4f, // swim 0..1, flap 0..1, flap phase, glide phase
  f: vec4f, // look angle, look 0..1, sway, cling 0..1
  g: vec4f, // cerata flare 0..1, breathing phase, swim phase, unused
}

@group(2) @binding(0) var<storage, read> slugs: array<Slug>;

const GRID_EXTEND: f32 = 1.45;

struct Shape {
  wide: f32,     // half-width, as a fraction of the length
  tall: f32,     // height, as a fraction of the length
  brim: f32,     // height of the mantle's edge, as a fraction of the height
  sole: f32,     // the sole's half-width, as a fraction of the half-width
  dome: f32,     // how flat-topped the back is (2 = elliptic)
  front: f32,    // length of the rounded head end
  back: f32,     // length of the tapering tail
  tailPow: f32,  // 2 rounds the tail off, 1 draws it to a point
  tailExp: f32,
  hump: f32,     // the height follows the width to this power
  footOut: f32,  // the foot's margin beyond the body, in half-widths
  footTail: f32, // the foot's tail beyond the body, in lengths
}

fn shapeOf(variety: i32) -> Shape {
  switch variety {
    case 0: {
      // Spanish shawl: slender, drawn to a long pointed tail.
      return Shape(0.062, 0.072, 0.0, 0.9, 2.0, 0.07, 0.62, 1.0, 1.2, 0.7, 0.55, 0.08);
    }
    case 1: {
      // Chromodorid: a long, high-backed mantle with parallel sides.
      return Shape(0.125, 0.12, 0.34, 0.6, 2.3, 0.14, 0.18, 2.0, 0.5, 1.0, 0.14, 0.12);
    }
    case 2: {
      // Sea lemon: a broad, low oval.
      return Shape(0.27, 0.17, 0.26, 0.62, 2.3, 0.3, 0.32, 2.0, 0.5, 1.0, 0.1, 0.03);
    }
    case 3: {
      // Opalescent nudibranch: slender, the tail drawn out.
      return Shape(0.068, 0.072, 0.0, 0.9, 2.0, 0.07, 0.58, 1.0, 1.2, 0.7, 0.55, 0.08);
    }
    default: {
      // Sea hare: a plump, soft body behind a small head.
      return Shape(0.17, 0.2, 0.06, 0.85, 1.7, 0.09, 0.3, 2.0, 0.6, 0.9, 0.12, 0.05);
    }
  }
}

fn isDorid(variety: i32) -> bool {
  return variety == 1 || variety == 2;
}

fn isAeolid(variety: i32) -> bool {
  return variety == 0 || variety == 3;
}

// The body's outline from above, 0..1, along s from the head (0) to the
// tail (1).
fn planWidth(sh: Shape, variety: i32, s: f32) -> f32 {
  let a = clamp(s / sh.front, 0.0, 1.0);
  let nose = sqrt(max(1.0 - (1.0 - a) * (1.0 - a), 0.0));
  let b = clamp((s - 1.0 + sh.back) / sh.back, 0.0, 1.0);
  let tail = pow(max(1.0 - pow(b, sh.tailPow), 0.0), sh.tailExp);
  var w = nose * tail;
  if (variety == 4) {
    // The sea hare's small head on a neck, then the deep, rounded body.
    let hd = (s - 0.07) / 0.06;
    let head = 0.5 + 0.14 * exp(-hd * hd);
    w *= mix(head, 1.0, smoothstep(0.14, 0.52, s));
  }
  return max(w, 0.03);
}

struct Pose {
  o: vec3f,
  up: vec3f,
  h0: f32,
  L: f32,
  W: f32,
  H: f32,
  variety: i32,
  seed: f32,
  bend: f32,
  swing: f32,
  flex: f32,
  air: f32,
  lift: f32,
  sh: Shape,
}

fn poseOf(sl: Slug) -> Pose {
  var po: Pose;
  po.o = sl.a.xyz;
  po.up = normalize(sl.b.xyz);
  po.h0 = sl.a.w;
  po.variety = i32(sl.c.x + 0.5);
  po.seed = sl.c.y;
  po.bend = sl.c.z;
  po.swing = sl.c.w;
  po.sh = shapeOf(po.variety);
  // Touched, it shortens and rounds up; in a surge it clings flat.
  let contract = sl.d.x;
  let cling = sl.f.w;
  let breathe = 1.0 + 0.015 * sin(sl.g.y);
  po.L = sl.b.w * (1.0 - 0.36 * contract);
  po.W = po.sh.wide * sl.b.w * (1.0 + 0.28 * contract + 0.12 * cling) * breathe;
  po.H = po.sh.tall * sl.b.w * (1.0 + 0.3 * contract - 0.3 * cling) * breathe;
  po.flex = sl.e.x * sin(sl.g.z);
  po.lift = sl.d.w;
  po.air = smoothstep(0.0, 0.012, sl.d.w);
  return po;
}

// The spine's heading along the body: its curve as it turns, the head
// swinging, and the swimmer's side-to-side U.
fn headingAt(po: Pose, s: f32) -> f32 {
  let head = 1.0 - smoothstep(0.0, 0.45, s);
  return po.h0 + (po.bend + po.flex * 2.8) * (0.5 - s) + po.swing * head * head;
}

// The spine at s, from the middle of the body, in xz.
fn spineAt(po: Pose, s: f32) -> vec2f {
  var q = vec2f(0.0);
  let ds = (s - 0.5) / 8.0;
  for (var i = 0; i < 8; i++) {
    let h = headingAt(po, 0.5 + (f32(i) + 0.5) * ds);
    q -= vec2f(cos(h), sin(h)) * (ds * po.L);
  }
  return q;
}

// The cross-section at s, around angle psi (0 under the middle of the sole,
// PI along the top of the back): (offset to the side, height). The back is a
// dome; under it the flat sole curves up into the foot's side, and in the
// dorids up again to the mantle's overhanging brim.
fn section(po: Pose, s: f32, psi: f32) -> vec2f {
  let w = planWidth(po.sh, po.variety, s);
  let W = po.W * w;
  let H = po.H * pow(w, po.sh.hump);
  let e = po.sh.brim * H;
  let cs = cos(psi);
  let sn = sin(psi);
  if (cs <= 0.0) {
    let a = clamp(abs(sn), 1e-4, 1.0);
    return vec2f(W * sn, e + (H - e) * sqrt(max(1.0 - pow(a, po.sh.dome), 0.0)));
  }
  let k = abs(atan2(sn, cs)) / (0.5 * PI);
  let f = po.sh.sole;
  if (k < 0.5) {
    return vec2f(sign(sn) * k * 2.0 * f * W, 0.0);
  }
  let tau = (k - 0.5) * PI;
  return vec2f(sign(sn) * W * (f + (1.0 - f) * sin(tau)), e * (1.0 - cos(tau)));
}

// The rock as drawn: the terrain grid's flat triangles, which sit a little
// above the smooth height in hollows.
fn meshHeight(xz: vec2f) -> f32 {
  let ext = TERRAIN_HALF * GRID_EXTEND;
  let cells = SLUG_GRID - 1.0;
  let g = ((xz - TERRAIN_CENTER) / ext * 0.5 + 0.5) * cells;
  let c = floor(g);
  let f = g - c;
  let size = 2.0 * ext / cells;
  let p00 = TERRAIN_CENTER - ext + c * size;
  let h00 = terrainHeight(p00);
  let h10 = terrainHeight(p00 + vec2f(size.x, 0.0));
  let h01 = terrainHeight(p00 + vec2f(0.0, size.y));
  if (f.x + f.y < 1.0) {
    return h00 + f.x * (h10 - h00) + f.y * (h01 - h00);
  }
  let h11 = terrainHeight(p00 + size);
  return h11 + (1.0 - f.x) * (h01 - h11) + (1.0 - f.y) * (h10 - h11);
}

// The sole's height over a point: on the rock, or lifted off it swimming.
fn rockUnder(po: Pose, xz: vec2f) -> f32 {
  let rock = max(terrainHeight(xz), meshHeight(xz));
  return mix(rock, po.o.y, po.air) + po.lift + 0.0004;
}

fn groundUp(po: Pose, xz: vec2f) -> vec3f {
  return normalize(mix(terrainNormal(xz, 0.02), po.up, max(po.air, 0.35)));
}

// Turns v by the rotation that takes straight up to n.
fn tilt(v: vec3f, n: vec3f) -> vec3f {
  let a = vec3f(n.z, 0.0, -n.x);
  return v + cross(a, v) + cross(a, cross(a, v)) / (1.0 + n.y);
}

struct BodyPt {
  p: vec3f,
  n: vec3f,
  up: vec3f,
  fwd: vec3f,
  side: vec3f,
  x: f32,
  y: f32,
}

// A point on the body and its normal. The normal is the undraped body's,
// turned to the rock's smooth slope under it, so the rock's facets don't
// crease the skin.
fn bodyAt(po: Pose, s: f32, psi: f32) -> BodyPt {
  let h = headingAt(po, s);
  let fwd = vec2f(cos(h), sin(h));
  let side = vec2f(-fwd.y, fwd.x);
  let sec = section(po, s, psi);
  let q = po.o.xz + spineAt(po, s) + side * sec.x;
  let up = groundUp(po, q);
  var o: BodyPt;
  o.p = vec3f(q.x, rockUnder(po, q), q.y) + up * sec.y;
  o.up = up;
  o.x = sec.x;
  o.y = sec.y;
  let f3 = vec3f(fwd.x, 0.0, fwd.y);
  let s3 = vec3f(side.x, 0.0, side.y);
  o.fwd = normalize(tilt(f3, up));
  o.side = normalize(tilt(s3, up));
  let e = 0.004;
  let dpsi = section(po, s, psi + 0.03) - section(po, s, psi - 0.03);
  let dsec = section(po, s + e, psi) - section(po, s - e, psi);
  let turn = (headingAt(po, s + e) - headingAt(po, s - e)) / (2.0 * e);
  let du = s3 * dpsi.x + vec3f(0.0, dpsi.y, 0.0);
  let dv = -f3 * (po.L + turn * sec.x) * (2.0 * e) + s3 * dsec.x + vec3f(0.0, dsec.y, 0.0);
  let nf = cross(du, dv);
  let len = length(nf);
  var n = f3 * select(-1.0, 1.0, s < 0.5);
  if (len > 1e-14) {
    n = nf / len;
  }
  o.n = normalize(tilt(n, up));
  return o;
}

// How far a point on the back is from the mantle's edge, in half-widths.
fn edgeDistance(po: Pose, s: f32, lateral: f32) -> f32 {
  let w = planWidth(po.sh, po.variety, s);
  let slope = (planWidth(po.sh, po.variety, s + 0.01) - planWidth(po.sh, po.variety, s - 0.01)) * po.W / (0.02 * po.L);
  return w * (1.0 - abs(lateral)) / sqrt(1.0 + slope * slope);
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  uv: vec2f,
  aux: vec4f,
}

// A part this slug doesn't have, shrunk to a point.
fn collapsed(po: Pose) -> Placed {
  var o: Placed;
  o.world = po.o;
  o.normal = po.up;
  o.uv = vec2f(0.0);
  o.aux = vec4f(0.0);
  return o;
}

// Rows bunched toward the head and tail, where the outline turns fastest.
fn bodyS(u: f32) -> f32 {
  return u - 0.45 * sin(TAU * u) / TAU;
}

fn placeBody(po: Pose, u: f32, v: f32) -> Placed {
  let s = bodyS(u);
  // From under the sole, up one side, over the back and down the other,
  // with more of the points on the back.
  let psi = -(TAU * v + 0.45 * sin(TAU * v));
  let bp = bodyAt(po, s, psi);
  let w = planWidth(po.sh, po.variety, s);
  let lat = clamp(bp.x / (po.W * w), -1.0, 1.0);
  let H = po.H * pow(w, po.sh.hump);
  var o: Placed;
  o.world = bp.p;
  o.normal = bp.n;
  o.uv = vec2f(s, lat);
  o.aux = vec4f(cos(psi), sin(psi), edgeDistance(po, s, lat), bp.y / max(H, 1e-6));
  return o;
}

// The foot: a flat skirt from under the middle of the body out past its
// edge, its margin rippling as the slug glides.
fn placeFoot(po: Pose, sl: Slug, u: f32, v: f32) -> Placed {
  let ff = 0.02;
  let ft = po.sh.footTail;
  let sv = sin(PI * v);
  let sigma = sv * sv * (1.0 + ff + ft) - ff;
  let lat = -sign(sin(TAU * v));
  let sb = clamp((sigma + ff) / (1.0 + ff + ft), 0.0, 1.0);
  var spread = 1.0 + po.sh.footOut;
  if (isDorid(po.variety)) {
    spread = po.sh.sole + po.sh.footOut;
  }
  let fw = po.W * planWidth(po.sh, po.variety, sb) * spread;
  let h = headingAt(po, sigma);
  let fwd = vec2f(cos(h), sin(h));
  let side = vec2f(-fwd.y, fwd.x);
  let r = u;
  let q = po.o.xz + spineAt(po, sigma) + side * (lat * r * fw);
  let up = groundUp(po, q);
  let glide = sl.e.w;
  let wave = sin(sigma * 26.0 + glide);
  let amp = po.H * 0.12 * (0.5 + 0.5 * wave);
  var o: Placed;
  o.world = vec3f(q.x, rockUnder(po, q) + 0.0001, q.y) + up * (amp * r * r);
  // The ripple's slopes along the foot and out across it, steepened a
  // little so the light catches it.
  let dAlong = po.H * 0.12 * 0.5 * 26.0 * cos(sigma * 26.0 + glide) * r * r / po.L;
  let dAcross = 2.0 * amp * r / max(fw, 1e-5);
  let f3 = vec3f(fwd.x, 0.0, fwd.y);
  let s3 = vec3f(side.x, 0.0, side.y);
  let flatN = normalize(vec3f(0.0, 1.0, 0.0) + (f3 * dAlong - s3 * (lat * dAcross)) * 2.0);
  o.normal = normalize(tilt(flatN, up));
  o.uv = vec2f(sigma, lat * r);
  o.aux = vec4f(r, wave, 0.0, 0.0);
  return o;
}

struct TubePt {
  p: vec3f,
  n: vec3f,
  t: vec3f,
}

// A point on a tapering tube along the curve a-b-c, around angle theta. Its
// section is an ellipse `thin` times as deep as it is wide along `wide`; dr
// is how fast the radius changes along u.
fn tubeAt(a: vec3f, b: vec3f, c: vec3f, u: f32, theta: f32, r: f32, dr: f32, thin: f32, wide: vec3f) -> TubePt {
  let mid = bezier(a, b, c, u);
  let d = (b - a) * (1.0 - u) + (c - b) * u;
  let speed = max(length(d) * 2.0, 1e-6);
  let t = normalize(d + vec3f(1e-7, 0.0, 0.0));
  var b0 = wide - t * dot(wide, t);
  if (dot(b0, b0) < 1e-8) {
    b0 = ringBasis(t)[0];
  }
  b0 = normalize(b0);
  let b1 = cross(b0, t);
  let rw = atLeastPixel(r, mid);
  let rt = atLeastPixel(r * thin, mid);
  var o: TubePt;
  o.p = mid + b0 * (cos(theta) * rw) + b1 * (sin(theta) * rt);
  let nr = normalize(b0 * (cos(theta) * rt) + b1 * (sin(theta) * rw));
  o.n = normalize(nr - t * (dr / speed));
  o.t = t;
  return o;
}

// Rounds a tube's end off over the last `over` of its length.
fn capOff(u: f32, over: f32) -> f32 {
  let e = max(u - 1.0 + over, 0.0) / over;
  return sqrt(max(1.0 - e * e, 0.0));
}

fn rhinoProfile(variety: i32, u: f32) -> f32 {
  if (variety == 4) {
    // The hare's "ears": rolled, broadest past the middle.
    return (0.55 + 0.45 * sin(PI * (0.12 + 0.8 * u))) * capOff(u, 0.15);
  }
  // A slender stalk and a thicker, ringed club.
  return (1.0 + 0.8 * smoothstep(0.3, 0.45, u)) * capOff(u, 0.2);
}

// The rhinophores: the pair of scent-tasting horns on the head.
fn placeRhino(po: Pose, sl: Slug, k: i32, u: f32, v: f32) -> Placed {
  let sg = select(1.0, -1.0, k == 1);
  let t = frame.camera.w;
  // Where along the body, how far off the midline and how long; then the
  // lean forward and out, and the stalk's radius, all as fractions of L.
  var spot = vec3f(0.09, 0.55, 0.2);
  var lean = vec2f(0.35, 0.3);
  var r0 = 0.012;
  switch po.variety {
    case 0: {
      spot = vec3f(0.09, 0.55, 0.21);
    }
    case 1: {
      spot = vec3f(0.12, 0.45, 0.2);
      lean = vec2f(0.15, 0.22);
      r0 = 0.012;
    }
    case 2: {
      spot = vec3f(0.15, 0.42, 0.16);
      lean = vec2f(0.12, 0.26);
      r0 = 0.013;
    }
    case 3: {
      spot = vec3f(0.1, 0.55, 0.18);
    }
    default: {
      spot = vec3f(0.12, 0.55, 0.17);
      lean = vec2f(-0.4, 0.45);
      r0 = 0.034;
    }
  }
  let extent = sl.d.y;
  let bp = bodyAt(po, spot.x, PI - sg * spot.y);
  var dir = normalize(bp.up + bp.fwd * lean.x + bp.side * (sg * lean.y));
  let la = sl.f.x;
  let toward = normalize(bp.up * 0.5 + vec3f(cos(la), 0.0, sin(la)));
  dir = normalize(mix(dir, toward, sl.f.y * 0.75));
  // Sensing: each sways on its own, a little.
  let wob = vec2f(sin(t * 1.7 + po.seed * 5.0 + sg), sin(t * 1.3 + po.seed * 3.0 + 2.0 * sg)) * 0.12;
  dir = normalize(dir + bp.fwd * wob.x + bp.side * wob.y + bp.side * (sl.f.z * 0.3));
  let len = po.L * spot.z * mix(0.12, 1.0, extent);
  let rr = r0 * po.L * mix(0.75, 1.0, extent);
  let a = bp.p - bp.n * (rr * 0.5);
  let c = a + dir * len;
  let b = a + normalize(mix(bp.up, dir, 0.6)) * (len * 0.5);
  let r = rr * rhinoProfile(po.variety, u);
  let dr = rr * (rhinoProfile(po.variety, min(u + 0.01, 1.0)) - rhinoProfile(po.variety, max(u - 0.01, 0.0))) / 0.02;
  let thin = select(1.0, 0.45, po.variety == 4);
  let tp = tubeAt(a, b, c, u, v * TAU, r, dr, thin, bp.side);
  var o: Placed;
  o.world = tp.p;
  o.normal = tp.n;
  o.uv = vec2f(u, v);
  o.aux = vec4f(tp.t, extent);
  return o;
}

// The oral tentacles, reaching forward and out from the mouth.
fn placeOral(po: Pose, sl: Slug, k: i32, u: f32, v: f32) -> Placed {
  let sg = select(1.0, -1.0, k == 1);
  let t = frame.camera.w;
  var frac = 0.3;
  var r0 = 0.013;
  var thin = 1.0;
  var spread = 0.75;
  switch po.variety {
    case 0: {
      frac = 0.32;
    }
    case 3: {
      frac = 0.28;
    }
    case 4: {
      frac = 0.13;
      r0 = 0.035;
      thin = 0.4;
      spread = 0.85;
    }
    default: {
      frac = 0.06;
      r0 = 0.02;
      spread = 0.95;
    }
  }
  let bp = bodyAt(po, 0.035, PI - sg * 1.3);
  let ang = spread + 0.18 * sin(t * 0.6 + po.seed * 4.0 + sg * 1.3) + sl.f.y * 0.15 - sl.d.x * 0.3;
  let horiz = normalize(bp.fwd * cos(ang) + bp.side * (sg * sin(ang)));
  let len = po.L * frac * mix(1.0, 0.5, sl.d.x);
  let rr = r0 * po.L;
  let a = bp.p - bp.n * (rr * 0.3);
  var c = a + horiz * len;
  // Laid along the rock at the tip.
  c.y = rockUnder(po, c.xz) + rr * 0.5;
  let b = a + horiz * (len * 0.5) + bp.up * (len * 0.2);
  var prof = (1.0 - 0.65 * u) * capOff(u, 0.15);
  var prof2 = (1.0 - 0.65 * min(u + 0.01, 1.0)) * capOff(min(u + 0.01, 1.0), 0.15);
  if (po.variety == 4) {
    prof = (0.75 + 0.4 * sin(PI * u * 0.85)) * capOff(u, 0.25);
    prof2 = (0.75 + 0.4 * sin(PI * min(u + 0.01, 1.0) * 0.85)) * capOff(min(u + 0.01, 1.0), 0.25);
  }
  let dr = rr * (prof2 - prof) / 0.01;
  let wide = normalize(cross(bp.up, horiz) + vec3f(1e-6, 0.0, 0.0));
  let tp = tubeAt(a, b, c, u, v * TAU, rr * prof, dr, thin, wide);
  var o: Placed;
  o.world = tp.p;
  o.normal = tp.n;
  o.uv = vec2f(u, v);
  o.aux = vec4f(tp.t, 0.0);
  return o;
}

// The aeolids' cerata: finger-like tubes in bunches and rows over the
// back, each carrying a branch of the gut and stinging cells at its tip.
fn placeCeras(po: Pose, sl: Slug, j: i32, uIn: f32, v: f32) -> Placed {
  let t = frame.camera.w;
  // Rings bunched toward the tip, so it rounds off.
  let u = 1.0 - (1.0 - uIn) * (1.0 - uIn);
  let sg = select(1.0, -1.0, j >= 24);
  let i = j % 24;
  let rnd = hash1(f32(j) * 7.13 + po.seed * 31.0);
  let rnd2 = hash1(f32(j) * 3.71 + po.seed * 17.0);
  var sC = 0.0;
  var off = 0.0;
  var len = 0.0;
  var r0 = 0.0;
  // Nudges to each one's direction: forward, outward, up.
  var fan = vec3f(0.0);
  if (po.variety == 0) {
    // Spanish shawl: six bunches a side, each four cerata fanning out from
    // one raised stalk.
    let cl = f32(i / 4);
    sC = 0.2 + 0.093 * cl;
    off = 1.0;
    len = 0.3 * (1.0 - 0.4 * clamp((sC - 0.25) / 0.5, 0.0, 1.0));
    r0 = 0.021;
    switch i % 4 {
      case 0: {
        fan = vec3f(0.22, 0.06, 0.1);
      }
      case 1: {
        fan = vec3f(-0.22, 0.1, 0.0);
      }
      case 2: {
        fan = vec3f(0.03, -0.22, 0.25);
        len *= 1.12;
      }
      default: {
        fan = vec3f(0.0, 0.32, -0.1);
        len *= 0.85;
      }
    }
  } else {
    // Opalescent: eight rows a side, three to a row, the inner ones longest.
    let row = f32(i / 3);
    let w = f32(i % 3);
    sC = 0.24 + 0.075 * row;
    off = 0.78 + 0.3 * w;
    len = 0.27 * (1.0 - 0.4 * clamp((sC - 0.24) / 0.52, 0.0, 1.0)) * (1.0 - 0.2 * w);
    r0 = 0.021;
    fan = vec3f((w - 1.0) * 0.12 + (rnd - 0.5) * 0.3, w * 0.2 + (rnd2 - 0.5) * 0.3, 0.1);
  }
  let bp = bodyAt(po, sC, PI - sg * off);
  let outward = bp.side * sg;
  let flare = sl.g.x;
  var d = normalize(bp.n * 0.8 + bp.up * 0.7 - bp.fwd * 0.35);
  d = normalize(d + bp.fwd * (fan.x + (rnd2 - 0.5) * 0.2) + outward * fan.y + bp.up * fan.z);
  // Disturbed, it bristles them out toward the threat.
  d = normalize(d + outward * (flare * 0.7) + bp.up * (flare * 0.2));
  d = normalize(d + (bp.side * sin(t * 1.1 + f32(j) * 0.7) + bp.fwd * sin(t * 0.83 + f32(j) * 1.3)) * 0.07 + bp.side * (sl.f.z * 0.35));
  let l = po.L * len * (0.78 + 0.44 * rnd);
  let rr = po.L * r0 * (0.9 + 0.2 * rnd2);
  let a = bp.p - bp.n * (rr * 0.6) + bp.fwd * (fan.x * rr);
  let c = a + d * l;
  let b = a + normalize(bp.n + bp.up) * (l * 0.45);
  let prof = (1.0 + 0.25 * sin(PI * u)) * capOff(u, 0.2);
  let prof2 = (1.0 + 0.25 * sin(PI * min(u + 0.01, 1.0))) * capOff(min(u + 0.01, 1.0), 0.2);
  let tp = tubeAt(a, b, c, u, v * TAU, rr * prof, rr * (prof2 - prof) / 0.01, 1.0, bp.side);
  var o: Placed;
  o.world = tp.p;
  o.normal = tp.n;
  o.uv = vec2f(u, rnd);
  o.aux = vec4f(cos(v * TAU), sin(v * TAU), 0.0, 0.0);
  return o;
}

// The dorids' gills: a ring of eight feathery plumes around the anus at the
// back, each a stem with a branch to either side.
fn placeGill(po: Pose, sl: Slug, j: i32, uIn: f32, v: f32) -> Placed {
  let t = frame.camera.w;
  let u = 1.0 - (1.0 - uIn) * (1.0 - uIn);
  let gill = sl.d.z;
  let g = j % 8;
  let br = j / 8;
  let sG = 0.8;
  let mid = bodyAt(po, sG, PI);
  let phi = (f32(g) + 0.5) / 8.0 * TAU;
  let wG = planWidth(po.sh, po.variety, sG);
  let ringR = 0.36 * po.W * wG * mix(0.3, 1.0, gill);
  let s2 = sG - cos(phi) * ringR / po.L;
  let x = sin(phi) * ringR;
  let w2 = po.W * planWidth(po.sh, po.variety, s2);
  let bp = bodyAt(po, s2, PI - asin(clamp(x / w2, -1.0, 1.0)));
  let radial = normalize(mid.fwd * cos(phi) + mid.side * sin(phi));
  let tang = normalize(cross(mid.n, radial) + vec3f(1e-6, 0.0, 0.0));
  // Upright and splayed a little, like feathers in a vase.
  var d = normalize(mid.n + radial * mix(0.9, 0.5, gill) - mid.fwd * 0.15);
  d = normalize(d + radial * (0.08 * sin(t * 0.8 + f32(g))) + mid.side * (sl.f.z * 0.3));
  var frac = 0.17;
  var r0 = 0.03;
  if (po.variety == 2) {
    frac = 0.15;
    r0 = 0.032;
  }
  var l = po.L * frac * mix(0.1, 1.0, gill);
  var rr = po.L * r0 * mix(0.4, 1.0, gill);
  var a = bp.p - bp.n * (rr * 0.3);
  if (br > 0) {
    // A side branch from partway up the stem, out in the plume's plane.
    let sb = select(1.0, -1.0, br == 2);
    a += d * (l * 0.32);
    d = normalize(d * 0.8 + tang * (sb * 0.62) + radial * 0.12);
    l *= 0.58;
    rr *= 0.62;
  }
  let c = a + d * l;
  let b = a + normalize(mid.n + d) * (l * 0.5);
  let prof = pow(max(sin(PI * (0.1 + 0.9 * u)), 0.0), 0.6);
  let prof2 = pow(max(sin(PI * (0.1 + 0.9 * min(u + 0.01, 1.0))), 0.0), 0.6);
  let tp = tubeAt(a, b, c, u, v * TAU, rr * prof, rr * (prof2 - prof) / 0.01, 0.3, tang);
  var o: Placed;
  o.world = tp.p;
  o.normal = tp.n;
  o.uv = vec2f(u, f32(br));
  o.aux = vec4f(cos(v * TAU), sin(v * TAU), 0.0, 0.0);
  return o;
}

fn placeAppendage(po: Pose, sl: Slug, j: i32, u: f32, v: f32) -> Placed {
  if (isAeolid(po.variety)) {
    return placeCeras(po, sl, j, u, v);
  }
  if (isDorid(po.variety) && j < 24) {
    return placeGill(po, sl, j, u, v);
  }
  return collapsed(po);
}

// How far the sea hare's parapodia are spread, 0 folded over its back to 1
// spread like wings.
fn paraOpen(sl: Slug) -> f32 {
  return clamp(sl.e.y * (0.5 + 0.5 * sin(sl.e.z)) + 0.05 * (0.5 + 0.5 * sin(sl.g.y)), 0.0, 1.0);
}

struct ParaPt {
  p: vec3f,
  outer: vec3f,
}

// A point on one of the sea hare's parapodia: flaps rising from its flanks
// and curling over its back, at u along the body and v up to the free edge.
fn paraPoint(po: Pose, sl: Slug, sg: f32, u: f32, v: f32) -> ParaPt {
  let s = mix(0.3, 0.9, u);
  let bp = bodyAt(po, s, PI - sg * 1.3);
  let w = planWidth(po.sh, po.variety, s);
  let hf = 1.6 * po.W * w * pow(max(sin(PI * u), 0.0), 0.55);
  let open = paraOpen(sl);
  let a0 = mix(0.12, -0.75, open);
  let kap = mix(1.7, 0.5, open) * (1.0 - 0.22 * smoothstep(0.55, 1.0, u));
  var acc = vec2f(0.0);
  for (var i = 0; i < 6; i++) {
    let tt = (f32(i) + 0.5) / 6.0 * v;
    let al = a0 + kap * tt * tt;
    acc += vec2f(sin(al), cos(al));
  }
  acc *= v / 6.0;
  let inward = -bp.side * sg;
  let alpha = a0 + kap * v * v;
  var o: ParaPt;
  o.outer = bp.side * (sg * cos(alpha)) + bp.up * sin(alpha);
  let ruffle = v * v * sin(u * 19.0 + po.seed * 7.0 + frame.camera.w * 0.7) * 0.1 * hf;
  o.p = bp.p - bp.n * 0.0005 + (inward * acc.x + bp.up * acc.y) * hf + o.outer * ruffle;
  return o;
}

fn placePara(po: Pose, sl: Slug, k: i32, u: f32, v: f32) -> Placed {
  if (po.variety != 4) {
    return collapsed(po);
  }
  let sg = select(1.0, -1.0, k == 1);
  let pp = paraPoint(po, sl, sg, u, v);
  let pu = paraPoint(po, sl, sg, min(u + 0.02, 1.0), v).p - paraPoint(po, sl, sg, max(u - 0.02, 0.0), v).p;
  let pv = paraPoint(po, sl, sg, u, min(v + 0.03, 1.0)).p - paraPoint(po, sl, sg, u, max(v - 0.03, 0.0)).p;
  let nc = cross(pu, pv);
  var n = pp.outer;
  if (dot(nc, nc) > 1e-20) {
    n = normalize(nc);
  }
  var o: Placed;
  o.world = pp.p;
  o.normal = n;
  o.uv = vec2f(u, v);
  o.aux = vec4f(sign(dot(n, pp.outer)), 0.0, 0.0, 0.0);
  return o;
}

fn place(vertex: vec4f, sl: Slug) -> Placed {
  let po = poseOf(sl);
  let part = i32(vertex.x + 0.5);
  let u = vertex.y;
  let v = vertex.z;
  if (part == 0) {
    return placeBody(po, u, v);
  }
  if (part == 1) {
    return placeFoot(po, sl, u, v);
  }
  if (part <= 3) {
    return placeRhino(po, sl, part - 2, u, v);
  }
  if (part <= 5) {
    return placeOral(po, sl, part - 4, u, v);
  }
  if (part <= 53) {
    return placeAppendage(po, sl, part - 6, u, v);
  }
  return placePara(po, sl, part - 54, u, v);
}

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) uv: vec2f,
  @location(3) @interpolate(flat) id: u32,
  @location(4) @interpolate(flat) part: f32,
  @location(5) aux: vec4f,
}

@vertex
fn vs(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> VsOut {
  let p = place(vertex, slugs[id]);
  var o: VsOut;
  o.position = frame.viewProj * vec4f(p.world, 1.0);
  o.world = p.world;
  o.normal = p.normal;
  o.uv = p.uv;
  o.id = id;
  o.part = vertex.x;
  o.aux = p.aux;
  return o;
}

@vertex
fn vsShadow(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> @builtin(position) vec4f {
  return frame.sunViewProj * vec4f(place(vertex, slugs[id]).world, 1.0);
}

// Soft brown to purple-brown, mottled, with pale blotches and uneven pale
// rings, and a faint dark net between.
fn hareSkin(q: vec2f) -> vec3f {
  let m = fbm3(q * vec2f(8.0, 11.0));
  let m2 = fbm3(q * 3.5 + 3.0);
  var c = mix(vec3f(0.15, 0.07, 0.04), vec3f(0.11, 0.09, 0.04), smoothstep(0.3, 0.7, m));
  c = mix(c, vec3f(0.13, 0.05, 0.09), smoothstep(0.45, 0.75, m2) * 0.6);
  let blotch = smoothstep(0.6, 0.72, fbm3(q * 15.0 + 11.0));
  c = mix(c, vec3f(0.36, 0.31, 0.25), blotch * 0.4);
  let warp = vec2f(fbm3(q * 20.0), fbm3(q * 20.0 + 5.0)) - 0.5;
  let rv = voronoi(q * 14.0 + warp * 0.6);
  let ring = (1.0 - smoothstep(0.025, 0.055, abs(rv.x - 0.18 - 0.08 * (rv.z - 0.5)))) * step(0.7, rv.z);
  c = mix(c, vec3f(0.45, 0.41, 0.34), ring * 0.3);
  let net = 1.0 - smoothstep(0.0, 0.06, voronoi(q * 30.0 + 7.0).y);
  return c * (1.0 - net * 0.25);
}

@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let sl = slugs[in.id];
  let po = poseOf(sl);
  let variety = po.variety;
  let seed = po.seed;
  let part = i32(in.part + 0.5);
  var n = normalize(in.normal);
  if (!front) {
    n = -n;
  }
  let view = normalize(frame.camera.xyz - in.world);

  // Pattern space on the body: along it, and across the back, in lengths.
  let s = in.uv.x;
  let w = planWidth(po.sh, variety, clamp(s, 0.0, 1.0));
  let q = vec2f(s, in.uv.y * po.W * w / po.L);

  // The sea lemon's tubercles, as bumps in the shading. Screen derivatives
  // have to be taken outside any branch.
  var bumpH = 0.0;
  if (part == 0 && variety == 2) {
    bumpH = 1.0 - smoothstep(0.0, 0.45, voronoi(q * 26.0 + seed * 3.0).x);
  }
  let dwx = dpdx(in.world);
  let dwy = dpdy(in.world);
  let dbx = dpdx(bumpH);
  let dby = dpdy(bumpH);
  let cellPx = max(length(dpdx(q)), length(dpdy(q))) * 26.0;

  var albedo = vec3f(0.5);
  var emit = vec3f(0.0);
  var rough = 0.32;
  var spec = 0.6;
  var trans = 0.4;
  var ao = 1.0;
  let dark = vec3f(0.01, 0.012, 0.03);

  if (part == 0) {
    let lat = in.uv.y;
    let al = abs(lat);
    let under = smoothstep(-0.1, 0.3, in.aux.x);
    let edge = in.aux.z;
    ao = mix(0.55, 1.0, smoothstep(0.0, 0.4, in.aux.w));
    var c = vec3f(0.0);
    var below = vec3f(0.0);
    switch variety {
      case 0: {
        // Spanish shawl: vivid violet.
        let m = fbm3(q * vec2f(16.0, 40.0) + seed * 7.0);
        c = mix(vec3f(0.19, 0.035, 0.4), vec3f(0.3, 0.07, 0.56), m);
        below = vec3f(0.3, 0.12, 0.5);
        trans = 0.6;
      }
      case 1: {
        // Chromodorid: royal blue, a dark-edged white line down the middle,
        // dark lines down the sides, a white band and a golden margin.
        c = mix(vec3f(0.012, 0.07, 0.5), vec3f(0.03, 0.14, 0.66), (1.0 - smoothstep(0.0, 0.7, al)) * 0.6);
        let span = smoothstep(0.1, 0.2, s) * (1.0 - smoothstep(0.68, 0.76, s));
        let mid = 1.0 - smoothstep(0.035, 0.055, al);
        let midDark = (1.0 - smoothstep(0.08, 0.1, al)) * (1.0 - mid);
        c = mix(c, dark, midDark * span);
        c = mix(c, vec3f(0.85, 0.88, 0.95), mid * span);
        let sideLine = 1.0 - smoothstep(0.018, 0.032, abs(al - 0.5));
        c = mix(c, dark, sideLine * smoothstep(0.06, 0.16, s) * (1.0 - smoothstep(0.84, 0.94, s)));
        c = mix(c, vec3f(0.85, 0.88, 0.92), 1.0 - smoothstep(0.22, 0.27, edge));
        c = mix(c, vec3f(0.95, 0.6, 0.04), 1.0 - smoothstep(0.11, 0.15, edge));
        below = vec3f(0.5, 0.56, 0.72);
        rough = 0.26;
        spec = 0.75;
        trans = 0.25;
      }
      case 2: {
        // Sea lemon: warty lemon-yellow, paler on the tubercles, with dark
        // spots scattered between them.
        var cc = mix(vec3f(0.78, 0.46, 0.04), vec3f(0.95, 0.7, 0.18), bumpH);
        let sp = voronoi(q * 9.0 + seed * 11.0);
        let spot = (1.0 - smoothstep(0.1, 0.17, sp.x)) * step(0.7, sp.z);
        cc = mix(cc, vec3f(0.07, 0.035, 0.012), spot * 0.85);
        c = cc * (0.88 + 0.24 * fbm3(q * 14.0 + seed));
        below = vec3f(0.82, 0.62, 0.22);
        rough = 0.5;
        spec = 0.35;
        trans = 0.3;
        let det = dot(dwx, cross(dwy, n));
        if (abs(det) > 1e-16) {
          let hAmp = 0.012 * po.L * (1.0 - smoothstep(0.2, 0.45, cellPx)) * (1.0 - under);
          let grad = sign(det) * (dbx * cross(dwy, n) + dby * cross(n, dwx)) * hAmp;
          n = normalize(abs(det) * n - grad);
        }
      }
      case 3: {
        // Opalescent: clear white, an orange stripe down the head and
        // electric-blue lines that run from beside it along the back.
        c = vec3f(0.62, 0.68, 0.74);
        let stripe = (1.0 - smoothstep(0.1, 0.16, al)) * smoothstep(0.02, 0.06, s) * (1.0 - smoothstep(0.32, 0.45, s));
        let lineAt = mix(0.24, 0.66, smoothstep(0.12, 0.6, s));
        let blue = (1.0 - smoothstep(0.03, 0.06, abs(al - lineAt))) * smoothstep(0.03, 0.08, s) * (1.0 - smoothstep(0.85, 0.97, s));
        let blue2 = (1.0 - smoothstep(0.03, 0.06, abs(al - 0.92))) * smoothstep(0.1, 0.2, s) * (1.0 - smoothstep(0.8, 0.95, s));
        c = mix(c, vec3f(0.95, 0.38, 0.04), stripe);
        let lines = max(blue, blue2 * 0.8) * (1.0 - under);
        c = mix(c, vec3f(0.05, 0.35, 1.0), lines);
        emit = vec3f(0.01, 0.05, 0.16) * lines * (1.0 - frame.grade.y);
        below = vec3f(0.55, 0.6, 0.65);
        trans = 0.9;
        rough = 0.25;
        spec = 0.8;
      }
      default: {
        // Sea hare, with a small dark eye on each side of the head.
        c = hareSkin(q + seed);
        let eye = length(vec2f(s - 0.1, (al - 0.62) * w * po.W / po.L));
        c = mix(c, vec3f(0.01), (1.0 - smoothstep(0.006, 0.009, eye)) * (1.0 - under));
        below = c * 0.7 + vec3f(0.02, 0.015, 0.01);
        rough = 0.45;
        spec = 0.4;
        trans = 0.3;
      }
    }
    albedo = mix(c, below, under);
  } else if (part == 1) {
    // The foot, paler and clearer at its rippling margin.
    let r = in.aux.x;
    var fc = vec3f(0.28, 0.1, 0.5);
    switch variety {
      case 0: {
        trans = 0.7;
      }
      case 1: {
        fc = vec3f(0.18, 0.3, 0.7);
      }
      case 2: {
        fc = vec3f(0.85, 0.6, 0.16);
      }
      case 3: {
        fc = mix(vec3f(0.6, 0.66, 0.72), vec3f(0.05, 0.35, 1.0), smoothstep(0.82, 0.92, r) * 0.6);
        trans = 0.9;
      }
      default: {
        fc = hareSkin(vec2f(in.uv.x, in.uv.y * 0.2) + seed) * 0.8;
      }
    }
    albedo = mix(fc, fc * 1.25 + 0.03, smoothstep(0.6, 1.0, r));
    ao = 0.85;
  } else if (part <= 3) {
    // Rhinophores: a stalk and a club of stacked plates; the hare's are
    // rolled ears.
    let u = in.uv.x;
    let tng = normalize(in.aux.xyz + vec3f(1e-6, 0.0, 0.0));
    let club = smoothstep(0.32, 0.45, u) * (1.0 - smoothstep(0.88, 0.97, u));
    var rc = vec3f(0.42, 0.03, 0.06);
    var plates = 24.0;
    switch variety {
      case 1: {
        rc = vec3f(0.9, 0.22, 0.03);
        plates = 20.0;
      }
      case 2: {
        rc = vec3f(0.85, 0.7, 0.32);
        plates = 18.0;
      }
      case 3: {
        rc = vec3f(0.6, 0.42, 0.24);
        plates = 14.0;
      }
      default: {}
    }
    if (variety == 4) {
      let slit = (1.0 - smoothstep(0.03, 0.07, abs(in.uv.y - 0.75))) * smoothstep(0.15, 0.3, u);
      albedo = hareSkin(vec2f(u * 0.2, in.uv.y * 0.1) + seed) * mix(1.0, 0.6, smoothstep(0.6, 1.0, u));
      albedo = mix(albedo, vec3f(0.02, 0.012, 0.01), slit);
      rough = 0.45;
      spec = 0.4;
    } else {
      let ph = u * plates * TAU;
      albedo = rc * mix(1.0, 0.5, club * (0.5 - 0.5 * cos(ph)));
      n = normalize(n + tng * (sin(ph) * 0.6 * club));
      trans = 0.5;
    }
  } else if (part <= 5) {
    // Oral tentacles.
    let u = in.uv.x;
    switch variety {
      case 0: {
        albedo = mix(vec3f(0.22, 0.05, 0.45), vec3f(0.36, 0.14, 0.58), u);
        trans = 0.6;
      }
      case 1: {
        albedo = vec3f(0.05, 0.16, 0.6);
      }
      case 2: {
        albedo = vec3f(0.85, 0.6, 0.14);
      }
      case 3: {
        let ln = 1.0 - smoothstep(0.03, 0.08, abs(in.uv.y - 0.75));
        albedo = mix(vec3f(0.62, 0.68, 0.74), vec3f(0.05, 0.35, 1.0), ln * 0.8);
        trans = 0.9;
      }
      default: {
        albedo = hareSkin(vec2f(u * 0.2, in.uv.y * 0.1) + seed);
        rough = 0.45;
        spec = 0.4;
      }
    }
  } else if (part <= 53) {
    let u = in.uv.x;
    let rnd = in.uv.y;
    if (variety == 0) {
      // Orange cerata on violet stalks.
      var cc = mix(vec3f(0.95, 0.3, 0.02), vec3f(0.85, 0.14, 0.02), rnd);
      cc = mix(cc, vec3f(1.0, 0.55, 0.12), smoothstep(0.8, 1.0, u) * 0.6);
      albedo = mix(vec3f(0.25, 0.05, 0.45), cc, smoothstep(0.06, 0.28, u));
      trans = 0.7;
    } else if (variety == 3) {
      // A brown core seen through a clear sheath, a ring of orange and a
      // white tip.
      let core = mix(vec3f(0.6, 0.22, 0.04), vec3f(0.5, 0.25, 0.07), rnd);
      let rim = 1.0 - abs(dot(n, view));
      albedo = mix(core, vec3f(0.7, 0.72, 0.75), 0.12 + 0.45 * rim);
      albedo = mix(albedo, vec3f(1.0, 0.5, 0.06), smoothstep(0.62, 0.7, u) * 0.9);
      albedo = mix(albedo, vec3f(0.92, 0.92, 0.94), smoothstep(0.78, 0.84, u));
      trans = 0.8;
    } else {
      // Gills: feathery, the side branches in chevrons up each plume.
      let across = abs(in.aux.x);
      let fronds = smoothstep(0.2, 0.6, abs(sin(PI * (u * 11.0 + across * 1.6))));
      var gc = vec3f(0.95, 0.32, 0.03);
      if (variety == 2) {
        gc = vec3f(0.88, 0.8, 0.58);
      }
      albedo = gc * (0.6 + 0.4 * fronds);
      albedo = mix(albedo, gc * 1.15 + 0.05, smoothstep(0.85, 1.0, across));
      trans = 0.6;
      rough = 0.4;
      spec = 0.45;
    }
  } else {
    // Parapodia: skin outside, darker and more purple inside, dark-rimmed.
    let u = in.uv.x;
    let v = in.uv.y;
    let outside = front == (in.aux.x > 0.0);
    let sg = select(1.0, -1.0, part == 55);
    var pc = hareSkin(vec2f(mix(0.3, 0.9, u), (0.25 + v * 0.18) * sg) + seed);
    if (!outside) {
      pc = pc * 0.55 + vec3f(0.03, 0.0, 0.03);
    }
    albedo = mix(pc, vec3f(0.04, 0.02, 0.035), smoothstep(0.9, 0.97, v) * 0.8);
    rough = 0.45;
    spec = 0.4;
    trans = 0.35;
    ao = mix(0.6, 1.0, smoothstep(0.0, 0.4, v));
  }

  let surf = Surface(albedo, rough, spec, ao, trans);
  let color = shade(in.world, n, view, surf, in.position.xy) + emit;
  return sceneOut(color, in.world);
}
