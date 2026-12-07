// Brittle stars: Ophiothrix, the spiny brittle star, banded red, purple and
// white and fringed with glassy spines, and Ophiocoma, with a near-black
// disc and brown and cream arms. A small five-lobed disc and five long
// jointed arms, each laid over the rock along its length and writhing like a
// snake. They row along with one arm leading and the two pairs beside it
// pulling like oars; by day they hide in crevices with a few arms out, and
// at night the spiny ones hold arms up into the water to feed.

struct Star {
  a: vec4f, // disc middle xyz on the rock, spin (the angle of arm 0)
  b: vec4f, // the curious arm's turn toward the hand, -, -, disc radius
  c: vec4f, // variety, seed, leading arm 0..5, stroke phase
  d: vec4f, // rowing 0..1, writhe phase, arms raised 0..1, arms tucked 0..1
  e: vec4f, // curious arm, curious 0..1, grip 0..1, arm length
  f: vec4f, // crevice direction, hidden 0..1, disc lift, wave phase
}

@group(2) @binding(0) var<storage, read> stars: array<Star>;

const GRID_EXTEND: f32 = 1.45;
const ARM_ROWS: f32 = 42.0;
const ARM_STEPS: i32 = 12;
// A fifth of a turn: the angle between arms.
const ARM_GAP: f32 = 1.25663706;

// The rock as drawn: the terrain grid's flat triangles, which sit a little
// above the smooth height in hollows.
fn meshHeight(xz: vec2f) -> f32 {
  let ext = TERRAIN_HALF * GRID_EXTEND;
  let cells = STAR_GRID - 1.0;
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

fn rockAt(xz: vec2f) -> f32 {
  return max(terrainHeight(xz), meshHeight(xz));
}

// The rock under a point. In a crevice, what reaches in keeps to the level
// of the disc, so it stays inside the rock rising over it.
fn bedAt(st: Star, xz: vec2f, inside: f32) -> f32 {
  let rock = rockAt(xz);
  return mix(rock, min(rock, st.a.y), inside);
}

// Where the disc sits: pushed to the back of its crevice when hiding.
fn discMiddle(st: Star) -> vec2f {
  return st.a.xz + vec2f(cos(st.f.x), sin(st.f.x)) * st.b.w * 0.5 * st.f.y;
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  uv: vec2f,
  aux: vec4f,
}

// ---- The disc ----

fn discHeight(st: Star, rho: f32) -> f32 {
  return st.b.w * 0.42 * pow(max(1.0 - pow(rho, 2.6), 0.0), 0.45) * (1.0 - 0.3 * st.e.z);
}

// A point on the disc at `rho` of the way out, `ang` round from arm 0. It is
// lobed out to each arm and pinched in between.
fn discPoint(st: Star, rho: f32, ang: f32) -> vec3f {
  let lobe = 1.0 + 0.13 * cos(5.0 * ang);
  let phi = ang + st.a.w;
  let xz = discMiddle(st) + vec2f(cos(phi), sin(phi)) * st.b.w * lobe * rho;
  let y = bedAt(st, xz, st.f.y) + discHeight(st, rho) + st.f.z + 0.0005;
  return vec3f(xz.x, y, xz.y);
}

fn placeDisc(st: Star, u: f32, v: f32) -> Placed {
  let ang = v * TAU;
  let phi = ang + st.a.w;
  let p = discPoint(st, u, ang);
  let uu = max(u, 0.06);
  let pu = discPoint(st, min(uu + 0.03, 1.0), ang) - discPoint(st, uu - 0.03, ang);
  let pv = discPoint(st, uu, ang + 0.06) - discPoint(st, uu, ang - 0.06);
  var n = vec3f(0.0, 1.0, 0.0);
  let c = cross(pu, pv);
  if (u > 0.01 && dot(c, c) > 1e-24) {
    n = normalize(c);
    if (dot(n, vec3f(cos(phi), 1.0, sin(phi))) < 0.0) {
      n = -n;
    }
  }
  var o: Placed;
  o.world = p;
  o.normal = n;
  o.uv = vec2f(u, v);
  o.aux = vec4f(0.0);
  return o;
}

// ---- The arms ----

// One arm's share of what the star is doing.
struct ArmCtl {
  base: f32,    // the way it leaves the disc
  side: f32,    // -1 or 1 either side of the leading arm, 0 for it
  sweep: f32,   // the stroke's swing at the base
  lag: f32,     // how far the outer arm trails the stroke
  lift: f32,    // lifted coming forward
  writhe: f32,
  phase: f32,
  raise: f32,   // held up into the water
  curious: f32, // reaching up toward a hand
  hidden: f32,  // reaching into the crevice
  len: f32,
}

fn armCtl(st: Star, k: i32) -> ArmCtl {
  let variety = i32(st.c.x + 0.5);
  let seed = st.c.y;
  let fk = f32(k);
  var c: ArmCtl;
  c.base = st.a.w + fk * ARM_GAP;
  var rel = fk - st.c.z;
  rel -= 5.0 * round(rel / 5.0);
  let ar = abs(rel);
  c.side = sign(rel) * smoothstep(0.0, 0.6, ar);
  let front = 1.0 - clamp(abs(ar - 1.0), 0.0, 1.0);
  let rear = 1.0 - clamp(abs(ar - 2.0), 0.0, 1.0);
  let lead = 1.0 - clamp(ar, 0.0, 1.0);
  let row = st.d.x;
  let ph = st.c.w;
  let phR = ph - 1.1;
  // The pairs either side of the leading arm pull back together like oars,
  // pressed to the rock on the power stroke and lifted coming forward.
  c.sweep = row * c.side * (front * 0.5 * -cos(ph) + rear * 0.34 * -cos(phR)) + row * lead * 0.1 * sin(ph * 0.5 + seed);
  c.lag = -row * c.side * (front * 0.6 * sin(ph) + rear * 0.4 * sin(phR));
  c.lift = row * (front * max(0.0, -sin(ph)) * 0.4 + rear * max(0.0, -sin(phR)) * 0.3 + lead * 0.12);
  let grip = st.e.z;
  let tuck = st.d.w;
  c.writhe = mix(1.0, 0.35, row) * (1.0 - 0.75 * grip) * (1.0 - 0.8 * tuck);
  c.phase = st.d.y + hash1(seed * 0.37 + fk * 0.21) * TAU;
  // The spiny brittle star feeds with three arms up and two holding on.
  let r = (k + i32(seed)) % 5;
  var raised = 0.0;
  if (variety == 0 && (r == 0 || r == 2 || r == 3)) {
    raised = 1.0;
  }
  c.raise = st.d.z * raised * (1.0 - grip);
  c.curious = st.e.y * select(0.0, 1.0, k == i32(st.e.x + 0.5));
  c.hidden = st.f.y * smoothstep(-0.05, 0.45, cos(c.base - st.f.x)) * (1.0 - c.curious);
  c.len = st.e.w * (1.0 - 0.3 * tuck);
  return c;
}

// The arm's heading at `t` of its length: a slow wave running out along it,
// the stroke, a coil when tucked, and a wave toward a hand.
fn armTurn(st: Star, c: ArmCtl, t: f32) -> f32 {
  var a = c.base + c.sweep;
  a += c.writhe * 0.95 * t * sin(TAU * 1.1 * t - c.phase);
  a += c.lag * t * t;
  a += st.d.w * 6.0 * t * t;
  a += c.curious * (st.b.x * smoothstep(0.0, 0.4, t) + 0.9 * sin(st.f.w) * smoothstep(0.35, 1.0, t));
  a += c.raise * 0.3 * sin(st.d.y * 0.4 + c.base * 3.0) * t;
  return a;
}

// How steeply the arm climbs at `t`: raised arms rise steeply and arch over.
fn armRise(st: Star, c: ArmCtl, t: f32) -> f32 {
  var e = c.lift * smoothstep(0.2, 0.8, t);
  e += c.raise * (1.3 * smoothstep(0.03, 0.3, t) - 0.95 * smoothstep(0.5, 1.0, t));
  e += c.curious * (1.1 * smoothstep(0.4, 0.85, t) + 0.25 * sin(st.f.w * 1.3) * smoothstep(0.6, 1.0, t));
  return e;
}

struct ArmPt {
  p: vec3f,
  t: vec3f,
}

// The arm's middle at `s` of its length, walked out from the disc and laid
// over the rock, and its direction there.
fn armPoint(st: Star, c: ArmCtl, s: f32, r: f32) -> ArmPt {
  let root = discMiddle(st) + vec2f(cos(c.base), sin(c.base)) * st.b.w * 0.45;
  var xz = root;
  var h = 0.0;
  let ds = s / f32(ARM_STEPS);
  for (var i = 0; i < ARM_STEPS; i++) {
    let t = (f32(i) + 0.5) * ds;
    let a = armTurn(st, c, t);
    let e = armRise(st, c, t);
    xz += vec2f(cos(a), sin(a)) * cos(e) * c.len * ds;
    h += sin(e) * c.len * ds;
  }
  let inside = c.hidden * smoothstep(0.0, 0.08, s);
  var y = bedAt(st, xz, inside) + r * 0.75 + h + st.f.z * (1.0 - smoothstep(0.0, 0.3, s));
  y -= inside * (r * 3.0 + 0.006);
  y = min(y, -0.006);
  let a = armTurn(st, c, s);
  let e = armRise(st, c, s);
  let dir = vec2f(cos(a), sin(a));
  let n = terrainNormal(xz, 0.01);
  let slope = -(n.x * dir.x + n.z * dir.y) / max(n.y, 0.25) * (1.0 - inside);
  var o: ArmPt;
  o.p = vec3f(xz.x, y, xz.y);
  o.t = normalize(vec3f(dir.x * cos(e), slope * cos(e) + sin(e), dir.y * cos(e)));
  return o;
}

fn placeArm(st: Star, k: i32, u: f32, v: f32) -> Placed {
  let variety = i32(st.c.x + 0.5);
  let R = st.b.w;
  let c = armCtl(st, k);
  let row = i32(round(u * ARM_ROWS));
  let j = i32(round(v * 5.0));
  // Every third ring carries a pair of spines, and the rings either side
  // of it close in so each spine stands on a narrow base.
  let q = row % 3;
  let base = select(0.65, 0.4, variety == 1);
  var shift = 0.0;
  if (q == 1) {
    shift = base;
  } else if (q == 0 && row > 0) {
    shift = -base;
  }
  let s = (f32(row) + shift) / ARM_ROWS;
  let spineRow = q == 2 && row < i32(ARM_ROWS) - 1;
  // Jointed: pinched where the spines sit, swelling between.
  let bead = select(1.06, 0.88, q == 2);
  let taper = (1.0 - 0.8 * s) * sqrt(max(1.0 - pow(s, 10.0), 0.0));
  let r0 = R * select(0.21, 0.25, variety == 1) * taper * bead;
  let ap = armPoint(st, c, s, r0);
  let r = atLeastPixel(r0, ap.p);
  let rb = ringBasis(ap.t);
  // Five sides: a ridge along the top, the flanks just above level and a
  // flat underside.
  let ang = (v + 0.25) * TAU;
  let flat = 0.72;
  var off = (rb[0] * cos(ang) + rb[1] * sin(ang) * flat) * r;
  let n = normalize(rb[0] * cos(ang) * flat + rb[1] * sin(ang));
  var spike = 0.0;
  if (spineRow && (j == 1 || j == 4)) {
    let hs = hash1(st.c.y * 3.1 + f32(k) * 17.3 + f32(row) * 1.37 + f32(j) * 0.71);
    let reach = select(1.05, 0.3, variety == 1);
    let len = R * reach * (1.0 - 0.55 * s) * (0.7 + 0.5 * hs) * (1.0 - c.hidden);
    // Alternately raised and lowered, so they fan round the arm.
    let rise = select(-0.2, 0.4, (row / 3) % 2 == 0) + (hs - 0.5) * 0.3;
    off += rb[0] * cos(ang) * len + ap.t * len * (0.15 + 0.25 * hs) + rb[1] * len * rise;
    spike = 1.0;
  }
  var o: Placed;
  o.world = ap.p + off;
  o.normal = n;
  o.uv = vec2f(s, v);
  o.aux = vec4f(spike, sin(ang), f32(k), c.raise);
  return o;
}

fn place(vertex: vec4f, st: Star) -> Placed {
  let part = i32(vertex.x + 0.5);
  if (part == 0) {
    return placeDisc(st, vertex.y, vertex.z);
  }
  return placeArm(st, part - 1, vertex.y, vertex.z);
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
  let p = place(vertex, stars[id]);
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
  return frame.sunViewProj * vec4f(place(vertex, stars[id]).world, 1.0);
}

@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let st = stars[in.id];
  let variety = i32(st.c.x + 0.5);
  let seed = st.c.y;
  let part = i32(in.part + 0.5);
  var n = normalize(in.normal);
  if (!front) {
    n = -n;
  }
  let view = normalize(frame.camera.xyz - in.world);
  // Pattern space on the disc, a unit circle turned with the star.
  let ang = in.uv.y * TAU;
  let dq = vec2f(cos(ang), sin(ang)) * in.uv.x;
  // The disc's granules, as bumps in the shading. Screen derivatives have
  // to be taken outside any branch.
  var bumpH = 0.0;
  if (part == 0) {
    bumpH = 1.0 - smoothstep(0.0, 0.5, voronoi(dq * 9.0 + seed).x);
  }
  let dwx = dpdx(in.world);
  let dwy = dpdy(in.world);
  let dbx = dpdx(bumpH);
  let dby = dpdy(bumpH);
  // How fast the pattern runs past per pixel, to fade fine detail out
  // before it shimmers.
  let along = max(abs(dpdx(in.uv.x)), abs(dpdy(in.uv.x)));
  let grainPx = max(length(dpdx(dq)), length(dpdy(dq))) * 9.0;

  var albedo = vec3f(0.5);
  var rough = 0.4;
  var spec = 0.5;
  var trans = 0.3;
  var ao = 1.0;
  if (part == 0) {
    let rho = in.uv.x;
    var da = ang;
    da -= ARM_GAP * round(da / ARM_GAP);
    let ad = abs(da);
    var c = vec3f(0.0);
    if (variety == 0) {
      // Crimson to purple, a darker star from the middle out to the arms,
      // a smooth pair of shields at each arm's root, and white spinelets.
      c = mix(vec3f(0.4, 0.05, 0.1), vec3f(0.26, 0.05, 0.24), fbm3(dq * 4.0 + seed));
      let starR = 0.28 + 0.6 * pow(max(1.0 - ad / 0.63, 0.0), 2.0);
      c = mix(c, vec3f(0.13, 0.02, 0.1), (1.0 - smoothstep(starR - 0.08, starR + 0.04, rho)) * 0.75);
      let sh = length(vec2f((ad - 0.21) / 0.12, (rho - 0.74) / 0.2));
      let shield = 1.0 - smoothstep(0.75, 1.0, sh);
      c = mix(c, vec3f(0.55, 0.12, 0.16), shield);
      c = mix(c, vec3f(0.85, 0.7, 0.75), (smoothstep(0.7, 0.85, sh) - smoothstep(0.9, 1.05, sh)) * 0.5);
      let spk = voronoi(dq * 24.0 + seed * 2.0);
      let fine = 1.0 - smoothstep(0.3, 0.8, grainPx * 2.6);
      c = mix(c, vec3f(0.92, 0.86, 0.9), (1.0 - smoothstep(0.1, 0.2, spk.x)) * (1.0 - shield) * 0.65 * fine);
      rough = 0.45;
      spec = 0.5;
    } else {
      // Near-black brown, finely granular.
      c = mix(vec3f(0.03, 0.019, 0.014), vec3f(0.075, 0.045, 0.03), bumpH * 0.8);
      c *= 0.85 + 0.3 * fbm3(dq * 6.0 + seed);
      rough = 0.5;
      spec = 0.35;
    }
    albedo = c;
    ao = mix(0.6, 1.0, 1.0 - smoothstep(0.75, 1.0, rho));
    let det = dot(dwx, cross(dwy, n));
    if (abs(det) > 1e-18) {
      let hAmp = 0.035 * st.b.w * (1.0 - smoothstep(0.25, 0.5, grainPx));
      let grad = sign(det) * (dbx * cross(dwy, n) + dby * cross(n, dwx)) * hAmp;
      n = normalize(abs(det) * n - grad);
    }
  } else {
    let s = in.uv.x;
    let spike = in.aux.x;
    let glass = smoothstep(0.1, 0.85, spike);
    let top = in.aux.y;
    let off = hash1(seed + in.aux.z * 0.31);
    let bandFade = 1.0 - smoothstep(0.08, 0.2, along * 7.0);
    let jointFade = 1.0 - smoothstep(0.15, 0.35, along * ARM_ROWS / 3.0);
    var c = vec3f(0.0);
    if (variety == 0) {
      // Bands of crimson and violet with a white band every so often, a
      // pale line down the top, and glassy spines.
      let f = fract(s * 7.0 + off);
      let red = vec3f(0.5, 0.035, 0.07);
      let purple = vec3f(0.24, 0.04, 0.3);
      let white = vec3f(0.85, 0.78, 0.84);
      var bc = mix(red, purple, smoothstep(0.3, 0.4, f) - smoothstep(0.78, 0.88, f));
      bc = mix(bc, white, 1.0 - smoothstep(0.1, 0.16, f));
      let avg = red * 0.5 + purple * 0.4 + white * 0.1;
      c = mix(avg, bc, bandFade);
      c = mix(c, vec3f(0.75, 0.6, 0.7), smoothstep(0.85, 0.99, top) * 0.4);
      c = mix(c, mix(c * 1.3 + vec3f(0.1, 0.08, 0.12), vec3f(0.88, 0.85, 0.92), 0.7), glass);
      rough = mix(0.36, 0.1, glass);
      spec = mix(0.55, 1.0, glass);
      trans = mix(0.35, 1.0, glass);
    } else {
      // Dark brown with cream bands of uneven width; short, stout spines.
      let band = floor(s * 8.0 + off);
      let f = fract(s * 8.0 + off);
      let w = 0.22 + 0.12 * hash1(band * 3.7 + seed);
      let brown = vec3f(0.11, 0.06, 0.033);
      let cream = vec3f(0.6, 0.48, 0.32);
      let bc = mix(brown, cream, 1.0 - smoothstep(w - 0.06, w, f));
      c = mix(brown * 0.75 + cream * 0.25, bc, bandFade);
      c = mix(c, c * 0.55, glass);
      rough = 0.42;
      spec = 0.45;
      trans = 0.25;
    }
    // Paler underneath; a dark line at each joint, where the spines sit.
    c = mix(c, c * 0.6 + vec3f(0.12, 0.1, 0.1), 1.0 - smoothstep(-0.7, -0.2, top));
    let jt = abs(fract(s * ARM_ROWS / 3.0 - 0.1667) - 0.5) * 2.0;
    c *= 1.0 - 0.3 * (1.0 - smoothstep(0.0, 0.3, jt)) * jointFade * (1.0 - glass);
    albedo = c;
    ao = mix(0.65, 1.0, smoothstep(-0.6, 0.3, top));
  }

  let surf = Surface(albedo, rough, spec, ao, trans);
  let color = shade(in.world, n, view, surf, in.position.xy);
  return sceneOut(color, in.world);
}
