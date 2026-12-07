// Fan worms: a tube standing out of the rock (leathery and grey-brown for the
// feather duster, chalky white and ringed for the serpulid), the worm's
// collar showing at its mouth, and a crown of feathery radioles in two lobes
// that spread into a funnel, banded so the bands line up into rings. When the
// worm snaps in, the crown bunches into a brush and slides down the tube
// after the curve of it; the serpulid's stopper comes down last and plugs the
// mouth. The pinnules along each radiole are painted in the fragment shader:
// a coloured shaft, fine barbs slanting toward the tip, and a combed edge.

struct Worm {
  a: vec4f, // base on the rock xyz, tube length
  b: vec4f, // crown axis xyz (the way the mouth faces), crown radius
  c: vec4f, // tube leaves the rock along xyz, variety
  d: vec4f, // out 0..1, open 0..1, seed, twitch
  e: vec4f, // flow x, flow z, tube radius, unused
}

@group(2) @binding(0) var<storage, read> worms: array<Worm>;

const RADIOLES: i32 = 32;
const LOBE: i32 = 16;
const COLLAR_PART: i32 = 33;
const STOPPER_PART: i32 = 34;

struct Tube {
  p0: vec3f,
  p1: vec3f,
  p2: vec3f,
  side: vec3f,
  len: f32,
  r: f32,
  rIn: f32,
}

fn tubeOf(w: Worm) -> Tube {
  let variety = i32(w.c.w + 0.5);
  let dir = normalize(w.c.xyz);
  let axis = normalize(w.b.xyz);
  let L = w.a.w;
  let r = w.e.z;
  let seed = w.d.z;
  let tm = frame.camera.w;
  var tb: Tube;
  tb.r = r;
  tb.rIn = r * select(0.84, 0.68, variety == 1);
  tb.p0 = w.a.xyz - dir * r * 1.5;
  if (variety == 1) {
    // The serpulid's tube is cemented along the rock, its old narrow end
    // sunk into it.
    tb.p0 -= terrainNormal(w.a.xz, 0.02) * r * 1.6;
  }
  tb.p1 = w.a.xyz + dir * L * 0.55;
  var p2 = tb.p1 + axis * L * 0.5;
  var sd = cross(dir, axis);
  if (dot(sd, sd) < 1e-4) {
    sd = tangentBasis(axis)[0];
  }
  tb.side = normalize(sd);
  if (variety == 0) {
    // The leathery tube gives a little to the water, and jerks as the worm
    // whips down it.
    let sway = vec3f(sin(tm * 0.8 + seed), 0.0, cos(tm * 0.63 + seed * 1.3)) * 0.07;
    let flow = vec3f(w.e.x, 0.0, w.e.y) * 0.3;
    let jerk = tb.side * sin(tm * 47.0) * w.d.w * 0.1;
    p2 += (sway + flow + jerk) * L;
  }
  tb.p2 = p2;
  tb.len = length(tb.p1 - tb.p0) + length(p2 - tb.p1);
  return tb;
}

struct Track {
  p: vec3f,
  t: vec3f,
}

// The tube's centreline `back` behind its mouth, and the way it runs there.
// Negative is out beyond the mouth along its axis; past the root of the tube
// it carries straight on into the rock.
fn trackAt(tb: Tube, back: f32) -> Track {
  var o: Track;
  if (back <= 0.0) {
    o.t = bezierTangent(tb.p0, tb.p1, tb.p2, 1.0);
    o.p = tb.p2 - o.t * back;
    return o;
  }
  let u = 1.0 - back / tb.len;
  if (u >= 0.0) {
    o.p = bezier(tb.p0, tb.p1, tb.p2, u);
    o.t = bezierTangent(tb.p0, tb.p1, tb.p2, u);
    return o;
  }
  o.t = bezierTangent(tb.p0, tb.p1, tb.p2, 0.0);
  o.p = tb.p0 + o.t * u * tb.len;
  return o;
}

// A direction square to the centreline at angle `ang` around it, measured
// from the side the tube bends about, so the frame never twists.
fn around(tb: Tube, t: vec3f, ang: f32) -> vec3f {
  let s = normalize(tb.side - t * dot(tb.side, t) + vec3f(1e-6, 0.0, 0.0));
  let q = cross(t, s);
  return s * cos(ang) + q * sin(ang);
}

struct Crown {
  // How far the crown's base sits below the mouth (negative: above it).
  inset: f32,
  Lr: f32,
  rb: f32,
  spread: f32,
  turn: f32,
}

fn crownOf(w: Worm, tb: Tube) -> Crown {
  let variety = i32(w.c.w + 0.5);
  var c: Crown;
  let out = w.d.x;
  c.Lr = w.b.w * select(1.2, 1.12, variety == 1);
  c.inset = (1.0 - out) * (c.Lr + tb.r * 2.0) - tb.r * 0.5;
  c.spread = smoothstep(0.0, 1.0, w.d.y) * smoothstep(0.55, 1.0, out);
  c.rb = tb.rIn * mix(0.55, 0.85, c.spread);
  c.turn = fract(w.d.z * 0.37) * TAU;
  return c;
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  uv: vec2f,
}

// The water working at a crown: a slow sway, quicker little shivers, and the
// surge bending it over.
fn swayOf(w: Worm) -> vec3f {
  let tm = frame.camera.w;
  let seed = w.d.z;
  return vec3f(
    sin(tm * 0.9 + seed * 1.7) * 0.5 + sin(tm * 2.3 + seed) * 0.18,
    0.0,
    cos(tm * 0.7 + seed) * 0.5 + cos(tm * 1.9 + seed * 2.0) * 0.18,
  ) * (0.12 + 0.1 * frame.extra.w);
}

// The surge bends the crown over at the lip, like a flower in the wind:
// a turn about the mouth, square to the flow, so nothing stretches.
struct Bend {
  lip: vec3f,
  k: vec3f,
  a: f32,
}

fn bendOf(w: Worm, tb: Tube) -> Bend {
  var b: Bend;
  b.lip = tb.p2;
  let t = bezierTangent(tb.p0, tb.p1, tb.p2, 1.0);
  let k = cross(t, vec3f(w.e.x, 0.0, w.e.y));
  let kl = length(k);
  b.k = k / max(kl, 1e-6);
  b.a = select(0.0, min(kl * 1.8, 1.15), kl > 1e-5);
  return b;
}

fn turn(v: vec3f, k: vec3f, a: f32) -> vec3f {
  let c = cos(a);
  return v * c + cross(k, v) * sin(a) + k * dot(k, v) * (1.0 - c);
}

fn radiole(w: Worm, tb: Tube, cr: Crown, k: i32, s: f32, across: f32) -> Placed {
  let variety = i32(w.c.w + 0.5);
  let seed = w.d.z;
  let tm = frame.camera.w;
  let sp = cr.spread;
  let lobe = k / LOBE;
  let j = k % LOBE;
  let fj = f32(j) / f32(LOBE - 1);
  let h = hashCell(vec2i(k, i32(seed * 31.0)));
  let gap = 0.42;
  var phi = cr.turn + f32(lobe) * PI + gap * 0.5 + (f32(j) + 0.5) / f32(LOBE) * (PI - gap);
  phi += sin(tm * 1.3 + f32(k) * 1.9 + s * 2.5) * 0.05 * s * sp;

  // Two lobes, each winding up a little in a loose spiral; the serpulid's
  // spiral more.
  let rise = fj * tb.r * select(0.6, 1.6, variety == 1) * sp;
  let len = cr.Lr * (0.9 + 0.2 * h.x) * (1.0 - select(0.0, 0.15, variety == 1) * fj);
  let pulse = 1.0 - 0.07 * (0.5 + 0.5 * sin(tm * 0.45 + seed));
  let wave = sin(tm * 1.7 + phi * 2.0 - s * 3.5 + seed) * 0.12 * s * sp;
  let th0 = mix(0.04, 0.42, sp);
  let th1 = mix(-0.08, select(1.2, 1.0, variety == 1) * pulse + (h.y - 0.5) * 0.16, sp) + wave;
  let q0 = vec2f(rise, cr.rb);
  let q1 = q0 + vec2f(cos(th0), sin(th0)) * len * 0.55;
  let q2 = q1 + vec2f(cos(th1), sin(th1)) * len * 0.5;
  let si = 1.0 - s;
  let q = q0 * si * si + q1 * 2.0 * si * s + q2 * s * s;
  let dq = normalize((q1 - q0) * si + (q2 - q1) * s + vec2f(1e-6, 0.0));

  // Up the tube after its curve while it is withdrawn, squeezed to fit.
  let back = cr.inset - q.x;
  let tr = trackAt(tb, back);
  var rad = q.y;
  if (back > 0.0) {
    rad = min(rad, tb.rIn * 0.8);
  }
  let E = around(tb, tr.t, phi);
  let C = around(tb, tr.t, phi + PI * 0.5);
  var p = tr.p + E * rad;
  let above = max(-back, 0.0);
  p += swayOf(w) * above;

  // A ribbon across the funnel, its pinnules raised in a V.
  let D = normalize(tr.t * dq.x + E * dq.y);
  let N = normalize(cross(D, C));
  let width = TAU * (cr.rb + len * 0.7) / f32(RADIOLES) * 0.62 * mix(0.45, 1.0, sp);
  let prof = (0.35 + 0.65 * smoothstep(0.0, 0.25, s)) * (1.0 - 0.75 * smoothstep(0.55, 1.0, s));
  let hw = atLeastPixel(width * prof * 0.5, p);
  p += C * across * hw + N * abs(across) * hw * 0.45;
  var nrm = normalize(N - C * sign(across) * 0.45);
  let bd = bendOf(w, tb);
  let ba = bd.a * smoothstep(0.0, tb.r * 2.0, above) * (0.55 + 0.45 * s);
  p = bd.lip + turn(p - bd.lip, bd.k, ba);
  nrm = turn(nrm, bd.k, ba);
  if (above > 0.0) {
    p.y = max(p.y, terrainHeight(p.xz) + 0.002);
  }
  var o: Placed;
  o.world = p;
  o.normal = nrm;
  o.uv = vec2f(s, across * 0.5 + 0.5);
  return o;
}

fn place(vertex: vec4f, w: Worm) -> Placed {
  let variety = i32(w.c.w + 0.5);
  let tb = tubeOf(w);
  let cr = crownOf(w, tb);
  let part = i32(vertex.x + 0.5);
  let ang = vertex.z * TAU;
  var o: Placed;
  o.uv = vertex.yz;

  if (part == 0) {
    // The tube: up the outside, over the lip and down into the dark.
    let row = i32(vertex.y * 16.0 + 0.5);
    if (row <= 10) {
      let u = f32(row) / 10.0;
      let back = (1.0 - u) * tb.len;
      let tr = trackAt(tb, back);
      let E = around(tb, tr.t, ang);
      var r = tb.r;
      if (variety == 0) {
        r *= 1.0 + 0.07 * sin(u * 23.0 + w.d.z) + 0.08 * smoothstep(0.8, 1.0, u);
      } else {
        // A chalky tube, narrow where the worm began it and flaring into a
        // collar at the mouth, with a ridge or two where it grew in spurts.
        r *= mix(0.45, 1.0, smoothstep(0.0, 0.5, u)) + 0.22 * smoothstep(0.82, 1.0, u);
        r *= 1.0 + 0.1 * smoothstep(0.75, 1.0, sin(u * 31.0 + w.d.z * 3.0));
      }
      o.world = tr.p + E * atLeastPixel(r, tr.p);
      o.normal = E;
      return o;
    }
    let tr = trackAt(tb, 0.0);
    let E = around(tb, tr.t, ang);
    let rOut = tb.r * select(1.08, 1.22, variety == 1);
    // A soft tube puckers shut over the worm when it is in.
    let rIn = tb.rIn * select(mix(0.55, 1.0, smoothstep(0.0, 0.5, w.d.x)), 1.0, variety == 1);
    if (row <= 13) {
      let a = f32(row - 10) / 3.0 * PI;
      let mid = (rOut + rIn) * 0.5;
      let thick = (rOut - rIn) * 0.5;
      o.world = tr.p + tr.t * sin(a) * thick + E * (mid + cos(a) * thick);
      o.normal = normalize(E * cos(a) + tr.t * sin(a));
      return o;
    }
    let f = f32(row - 13) / 3.0;
    let deep = f * tb.r * 3.0;
    let ti = trackAt(tb, deep);
    let Ei = around(tb, ti.t, ang);
    o.world = ti.p + Ei * rIn * (1.0 - 0.92 * f * f);
    o.normal = normalize(-Ei + ti.t * f * 1.5);
    return o;
  }

  if (part <= RADIOLES) {
    return radiole(w, tb, cr, part - 1, vertex.y, vertex.z * 2.0 - 1.0);
  }

  if (part == COLLAR_PART) {
    // The worm's own collar, just showing above the lip when it is out.
    let back = cr.inset + (1.0 - vertex.y) * tb.r * 2.5;
    let tr = trackAt(tb, back);
    let E = around(tb, tr.t, ang);
    var rad = tb.rIn * 0.9;
    var p = tr.p;
    var n = E;
    if (vertex.y > 0.99) {
      rad *= 0.72;
      p += tr.t * tb.r * 0.12;
      n = normalize(E + tr.t);
    }
    o.world = p + E * rad;
    o.normal = n;
    return o;
  }

  // The serpulid's stopper: a funnel on a stalk that rises from the crown
  // and comes down last to plug the mouth.
  if (variety != 1) {
    let tr = trackAt(tb, tb.r * 2.0);
    o.world = tr.p;
    o.normal = tr.t;
    return o;
  }
  let row = i32(vertex.y * 8.0 + 0.5);
  let stalk = cr.Lr * 0.78;
  let hf = tb.r * 1.3;
  let topBack = min(cr.inset - stalk, 0.0);
  let rf = tb.rIn * 0.97;
  let lean = around(tb, trackAt(tb, topBack).t, cr.turn + 1.2) * tb.rIn * 0.6 * cr.spread;
  var back = topBack;
  var rad = rf;
  var off = lean;
  var nAlong = 0.0;
  if (row <= 4) {
    let f = f32(row) / 4.0;
    back = mix(cr.inset, topBack + hf, f);
    rad = tb.r * 0.15;
    off = lean * f;
  } else if (row == 5) {
    back = topBack + hf;
    rad = tb.r * 0.22;
    nAlong = -0.8;
  } else if (row == 6) {
    back = topBack + hf * 0.45;
    rad = rf * 0.7;
    nAlong = -0.6;
  } else if (row == 8) {
    back = topBack + hf * 0.3;
    rad = 0.0;
    nAlong = 3.0;
  } else {
    nAlong = 1.0;
  }
  let tr = trackAt(tb, back);
  let E = around(tb, tr.t, ang);
  let c = tr.p + off;
  let bd = bendOf(w, tb);
  let ba = bd.a * smoothstep(0.0, tb.r * 2.0, -back) * 0.8;
  o.world = bd.lip + turn(c + E * atLeastPixel(rad, c) - bd.lip, bd.k, ba);
  o.normal = turn(normalize(E + tr.t * nAlong), bd.k, ba);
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
  let p = place(vertex, worms[id]);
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
  return frame.sunViewProj * vec4f(place(vertex, worms[id]).world, 1.0);
}

// The colour bands down a radiole, which line up across the crown in rings.
fn bands(variety: i32, seed: f32, s: f32) -> vec3f {
  if (variety == 0) {
    let pal = fract(seed * 0.37);
    let maroon = mix(vec3f(0.4, 0.035, 0.07), vec3f(0.42, 0.09, 0.04), pal);
    let cream = vec3f(0.8, 0.7, 0.52);
    let orange = mix(vec3f(0.78, 0.3, 0.05), vec3f(0.62, 0.3, 0.08), pal);
    let x = fract(s * 4.6 + fract(seed * 0.13) * 0.3);
    var c = mix(maroon, cream, smoothstep(0.36, 0.44, x) - smoothstep(0.54, 0.62, x));
    c = mix(c, orange, smoothstep(0.62, 0.7, x) - smoothstep(0.86, 0.94, x));
    return mix(cream * 0.85, c, smoothstep(0.04, 0.16, s));
  }
  let pal = fract(seed * 0.53);
  let red = mix(vec3f(0.74, 0.035, 0.04), vec3f(0.8, 0.13, 0.04), pal);
  let white = vec3f(0.85, 0.81, 0.77);
  let x = fract(s * 3.1 + 0.15);
  var c = mix(red, white, smoothstep(0.62, 0.68, x) - smoothstep(0.8, 0.86, x));
  c = mix(c, white, smoothstep(0.9, 0.97, s));
  return mix(vec3f(0.78, 0.42, 0.36), c, smoothstep(0.03, 0.15, s));
}

@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let w = worms[in.id];
  let variety = i32(w.c.w + 0.5);
  let seed = w.d.z;
  let part = i32(in.part + 0.5);
  var n = normalize(in.normal);
  if (!front) {
    n = -n;
  }
  let v = normalize(frame.camera.xyz - in.world);
  // Taken up here, where every pixel of the quad runs it.
  let duv = fwidth(in.uv);

  var albedo = vec3f(0.0);
  var rough = 0.5;
  var spec = 0.3;
  var ao = 1.0;
  var trans = 0.1;

  if (part == 0) {
    let zone = in.uv.x;
    let ar = in.uv.y;
    let along = zone / 0.625;
    let L = w.a.w;
    let r = w.e.z;
    if (variety == 0) {
      // Parchment: grey-brown and wrinkled, crusted with silt and grains.
      let mott = fbm3(vec2f(ar * 5.0, along * L * 160.0) + seed);
      albedo = mix(vec3f(0.25, 0.21, 0.16), vec3f(0.45, 0.38, 0.29), mott);
      let wrinkle = sin(along * L / r * 5.5 + mott * 4.0);
      albedo *= 0.86 + 0.14 * wrinkle;
      let grit = vnoise(vec2f(ar * 60.0, along * L * 1400.0) + seed);
      albedo = mix(albedo, vec3f(0.62, 0.56, 0.46), smoothstep(0.72, 0.86, grit) * 0.6);
      albedo = mix(albedo, vec3f(0.08, 0.1, 0.045), (1.0 - smoothstep(0.0, 0.3, along)) * 0.6);
      rough = 0.85;
      spec = 0.15;
    } else {
      // Chalk: white, ringed with growth lines, a few flecks of weed on it.
      let ring = sin(along * L / r * 9.0 + sin(ar * TAU + seed) * 0.6);
      albedo = vec3f(0.8, 0.77, 0.72) * (0.9 + 0.1 * ring);
      albedo = mix(albedo, vec3f(0.84, 0.7, 0.68), smoothstep(0.4, 0.8, fbm3(vec2f(ar * 3.0, along * 4.0) + seed)) * 0.4);
      let foul = vnoise(vec2f(ar * 12.0, along * L * 300.0) + seed * 3.0);
      albedo = mix(albedo, vec3f(0.5, 0.26, 0.3), smoothstep(0.7, 0.8, foul) * 0.7);
      albedo = mix(albedo, vec3f(0.22, 0.3, 0.14), (1.0 - smoothstep(0.0, 0.35, along)) * 0.5);
      rough = 0.6;
      spec = 0.35;
    }
    ao = mix(0.55, 1.0, smoothstep(0.0, 0.25, along));
    if (zone > 0.63) {
      // Over the lip and down into the dark of the tube.
      let lipC = select(vec3f(0.4, 0.35, 0.28), vec3f(0.86, 0.83, 0.78), variety == 1);
      albedo = lipC;
      ao = 1.0;
      if (zone > 0.81) {
        let f = (zone - 0.8125) / 0.1875;
        albedo = mix(lipC * 0.5, vec3f(0.012, 0.01, 0.008), smoothstep(0.0, 0.7, f));
        ao = mix(0.6, 0.15, f);
      }
    }
  } else if (part <= RADIOLES) {
    let s = in.uv.x;
    let ac = in.uv.y * 2.0 - 1.0;
    let aw = abs(ac);
    // Fine pinnules either side of the shaft, slanting toward the tip, with
    // dark water showing between them; they blur together far off.
    let nb = select(46.0, 36.0, variety == 1);
    let barb = s * nb - aw * 1.6;
    let fw = duv.x * nb + duv.y * 3.2;
    let fine = 1.0 - smoothstep(0.25, 0.7, fw);
    let stripe = abs(fract(barb) - 0.5) * 2.0;
    let gapv = smoothstep(0.45, 0.85, stripe) * fine;
    if ((aw > 0.7 && gapv > 0.5) || (s > 0.97 && aw > (1.0 - s) * 30.0)) {
      discard;
    }
    let band = bands(variety, seed, s);
    let shaft = 1.0 - smoothstep(0.08, 0.17, aw);
    var col = mix(band * 0.92 + 0.035, band * 0.8, shaft);
    col = mix(col, vec3f(0.02, 0.035, 0.035), gapv * 0.7 * (1.0 - shaft));
    if (variety == 0) {
      // Pairs of dark eyespots down the shaft.
      let spot = fract(s * 9.2 + 0.3);
      let eye = (1.0 - smoothstep(0.06, 0.09, spot)) * smoothstep(0.1, 0.14, aw) * (1.0 - smoothstep(0.26, 0.3, aw)) * step(0.2, s);
      col = mix(col, vec3f(0.05, 0.025, 0.02), eye);
    }
    albedo = col;
    rough = 0.5;
    spec = 0.25;
    trans = 0.55;
    ao = mix(0.5, 1.0, smoothstep(0.0, 0.3, s));
  } else if (part == COLLAR_PART) {
    let seg = 0.5 + 0.5 * sin(in.uv.x * 16.0);
    albedo = select(vec3f(0.4, 0.24, 0.12), vec3f(0.62, 0.13, 0.06), variety == 1) * (0.8 + 0.2 * seg);
    rough = 0.45;
    spec = 0.35;
    trans = 0.3;
    ao = mix(0.4, 1.0, in.uv.x);
  } else {
    // The stopper: a pale stalk and a red funnel, ribbed and toothed at the rim.
    let f = in.uv.x;
    let rib = 0.5 + 0.5 * cos(in.uv.y * TAU * 16.0);
    if (f < 0.56) {
      albedo = vec3f(0.78, 0.6, 0.55);
      trans = 0.45;
    } else {
      albedo = mix(vec3f(0.62, 0.08, 0.06), vec3f(0.8, 0.3, 0.2), rib * 0.6);
      if (f > 0.9) {
        albedo = mix(vec3f(0.45, 0.05, 0.04), vec3f(0.8, 0.5, 0.42), rib);
      }
      trans = 0.3;
    }
    rough = 0.4;
    spec = 0.4;
  }

  let sf = Surface(albedo, rough, spec, ao, trans);
  let color = shade(in.world, n, v, sf, in.position.xy);
  return sceneOut(color, in.world);
}
