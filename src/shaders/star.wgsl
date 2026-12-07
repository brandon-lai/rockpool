// Sea stars on the rock, arm tips slowly curling. Varieties 0-2 are
// five-armed stars from a wavy disc. Varieties 3-5 are built from tapering
// arms joined to a disc: an eight-armed carpet star, a slender blood star and
// an eleven-armed star with a run of short arms still regrowing.

struct Star {
  a: vec4f, // position xyz, size
  b: vec4f, // up normal xyz, rotation
  c: vec4f, // variety, seed, curl, unused
}

@group(2) @binding(0) var<storage, read> stars: array<Star>;

fn arm(theta: f32, rot: f32) -> f32 {
  return pow(0.5 + 0.5 * cos(5.0 * (theta - rot)), 1.7);
}

fn starPoint(st: Star, u: f32, theta: f32) -> vec3f {
  let size = st.a.w;
  let up = normalize(st.b.xyz);
  let tb = tangentBasis(up);
  let rot = st.b.w;
  let a = arm(theta, rot);
  let armIndex = floor(((theta - rot) / TAU * 5.0) + 0.5);
  let armLen = 1.0 + (hashCell(vec2i(i32(armIndex), i32(st.c.y * 50.0))).x - 0.5) * 0.18;
  let radius = size * (0.3 + 0.7 * a * armLen);
  let thick = size * 0.17 * pow(max(1.0 - pow(u, 1.5), 0.0), 0.6) * (0.35 + 0.65 * a) + size * 0.015;
  let curl = st.c.z * pow(u, 3.0) * size * 0.25 * a * (0.6 + 0.4 * sin(frame.camera.w * 0.25 + armIndex * 1.7 + st.c.y));
  let dir = tb[0] * cos(theta) + tb[1] * sin(theta);
  return st.a.xyz + dir * u * radius + up * (thick + curl);
}

// ---------------------------------------------------------------- arm stars

struct Plan {
  n: f32,     // arms
  disc: f32,  // disc radius, in sizes
  base: f32,  // arm half-width at the centre
  tip: f32,   // arm half-width at the tip
  blend: f32, // fillet where arms meet the disc and each other
  warp: f32,  // how strongly the mesh's columns crowd onto the arms
  tube: f32,  // height of an arm over its half-width: 1 is a round tube
  dome: f32,  // rise of the disc
}

fn starVariety(st: Star) -> i32 {
  return i32(st.c.x + 0.5);
}

fn starHash(st: Star, k: f32, salt: i32) -> vec2f {
  return hashCell(vec2i(i32(k) + salt * 37, i32(st.c.y * 50.0) + salt));
}

fn plan(st: Star) -> Plan {
  let v = starVariety(st);
  if (v == 3) {
    // Carpet star: eight short, broad arms webbed almost to their tips.
    return Plan(8.0, 0.54, 0.4, 0.11, 0.24, 0.2, 0.3, 0.06);
  }
  if (v == 4) {
    // Blood star: five long, round arms from a small disc.
    return Plan(5.0, 0.17, 0.12, 0.034, 0.07, 0.72, 0.9, 0.06);
  }
  // Eleven-armed star, now and then with fewer.
  let h = starHash(st, 0.0, 5).x;
  let n = select(11.0, select(10.0, 9.0, h < 0.08), h < 0.22);
  return Plan(n, 0.19, 0.1, 0.048, 0.06, 0.72, 0.85, 0.05);
}

// Length and sideways bend of arm k, in sizes.
fn armShape(st: Star, pl: Plan, k: f32) -> vec2f {
  let km = k - pl.n * floor(k / pl.n);
  let j = starHash(st, km, 1);
  if (starVariety(st) != 5) {
    return vec2f(1.0 + (j.x - 0.5) * 0.14, (j.y - 0.5) * 0.08);
  }
  let bend = (j.y - 0.5) * 0.22;
  // It splits itself in two and each half regrows the arms it lacks, so a
  // run of neighbouring arms is often short, all much the same length.
  let r = starHash(st, 0.0, 2);
  let count = select(0.0, floor(4.0 + r.y * 2.99), r.x < 0.8);
  let first = floor(fract(r.x * 7.13) * pl.n);
  let rel = km - first - pl.n * floor((km - first) / pl.n);
  if (rel < count) {
    return vec2f(0.38 + fract(r.y * 13.7) * 0.2 + (j.x - 0.5) * 0.07, bend * 0.5);
  }
  return vec2f(0.94 + (j.x - 0.5) * 0.12, bend);
}

struct ArmHit {
  d: f32,      // signed distance to the arm's outline
  along: f32,  // distance out along the arm
  across: f32, // sideways offset, -1..1 between the arm's edges
  width: f32,  // the arm's half-width here
}

// Arm k as a tapering capsule from the centre out to its rounded tip.
fn armAt(st: Star, pl: Plan, shape: vec2f, q: vec2f, k: f32) -> ArmHit {
  let size = st.a.w;
  let len = shape.x * size;
  let angle = st.b.w + k * TAU / pl.n;
  let ax = vec2f(cos(angle), sin(angle));
  let x = dot(q, ax);
  let t = max(x, 0.0) / len;
  let y = dot(q, vec2f(-ax.y, ax.x)) - shape.y * len * t * t;
  let r1 = pl.base * size * select(1.0, 0.65 + 0.35 * min(shape.x, 1.0), starVariety(st) == 5);
  let r2 = min(pl.tip * size, r1 * 0.9);
  let h = max(len - r2, 1e-4);
  let b = (r1 - r2) / h;
  let a = sqrt(max(1.0 - b * b, 0.0));
  let p = vec2f(abs(y), x);
  let kk = dot(p, vec2f(-b, a));
  var d = dot(p, vec2f(a, b)) - r1;
  if (kk < 0.0) {
    d = length(p) - r1;
  } else if (kk > a * h) {
    d = length(p - vec2f(0.0, h)) - r2;
  }
  let width = mix(r1, r2, clamp(x / h, 0.0, 1.0));
  return ArmHit(d, x, y / width, width);
}

struct Arms {
  k: f32,
  prev: vec2f,
  here: vec2f,
  next: vec2f,
}

fn armsNear(st: Star, pl: Plan, k: f32) -> Arms {
  return Arms(k, armShape(st, pl, k - 1.0), armShape(st, pl, k), armShape(st, pl, k + 1.0));
}

fn shapeAt(st: Star, pl: Plan, arms: Arms, q: vec2f) -> f32 {
  let size = st.a.w;
  let blend = pl.blend * size;
  var d = length(q) - pl.disc * size;
  d = smin(d, armAt(st, pl, arms.prev, q, arms.k - 1.0).d, blend);
  d = smin(d, armAt(st, pl, arms.here, q, arms.k).d, blend);
  d = smin(d, armAt(st, pl, arms.next, q, arms.k + 1.0).d, blend);
  return d;
}

// How far the outline reaches along a ray from the centre.
fn rimAlong(st: Star, pl: Plan, arms: Arms, dir: vec2f) -> f32 {
  var lo = 0.0;
  var hi = st.a.w * 1.3;
  for (var i = 0; i < 16; i++) {
    let mid = 0.5 * (lo + hi);
    if (shapeAt(st, pl, arms, dir * mid) < 0.0) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return 0.5 * (lo + hi);
}

struct Ray {
  dir: vec2f,
  rim: f32,
  arms: Arms,
}

// The mesh's columns, spread evenly around, are crowded onto the arms so
// slender arms get as many as the webbing between them.
fn rayAt(st: Star, pl: Plan, theta: f32) -> Ray {
  let t = (theta - st.b.w) / TAU * pl.n;
  let k = floor(t + 0.5);
  let s = t - k;
  let sw = s - pl.warp * sin(TAU * s) / TAU;
  let angle = st.b.w + (k + sw) * TAU / pl.n;
  let dir = vec2f(cos(angle), sin(angle));
  let arms = armsNear(st, pl, k);
  return Ray(dir, rimAlong(st, pl, arms, dir), arms);
}

// The rock under a point, bridging cracks narrower than the terrain mesh.
fn rockUnder(xz: vec2f) -> f32 {
  let e = 0.012;
  let around = terrainHeight(xz + vec2f(e, 0.0)) + terrainHeight(xz - vec2f(e, 0.0)) + terrainHeight(xz + vec2f(0.0, e)) + terrainHeight(xz - vec2f(0.0, e));
  return max(terrainHeight(xz), around * 0.25) + 0.0015;
}

struct Body {
  world: vec3f,
  local: vec2f, // position in the star's plane, in sizes
  arm: vec4f,   // along the nearest arm and across it, its half-width, depth inside the outline (in sizes)
}

fn armBody(st: Star, pl: Plan, ray: Ray, u: f32) -> Body {
  let size = st.a.w;
  let up = normalize(st.b.xyz);
  let tb = tangentBasis(up);
  let q = ray.dir * u * ray.rim;
  let depth = max(-shapeAt(st, pl, ray.arms, q), 0.0);

  // Each arm is a tube whose cross-section is a (flattened) circle; where arms
  // meet, their half-widths blend so the surface stays smooth.
  let h0 = armAt(st, pl, ray.arms.prev, q, ray.arms.k - 1.0);
  let h1 = armAt(st, pl, ray.arms.here, q, ray.arms.k);
  let h2 = armAt(st, pl, ray.arms.next, q, ray.arms.k + 1.0);
  let soft = 0.03 * size;
  let lo = min(h0.d, min(h1.d, h2.d));
  let w0 = exp(-(h0.d - lo) / soft);
  let w1 = exp(-(h1.d - lo) / soft);
  let w2 = exp(-(h2.d - lo) / soft);
  let width = (h0.width * w0 + h1.width * w1 + h2.width * w2) / (w0 + w1 + w2);
  let f = min(depth / width, 1.0);
  let r = length(q) / (pl.disc * size * 1.35);
  var lift = width * pl.tube * sqrt(f * (2.0 - f));
  lift += pl.dome * size * max(1.0 - r * r, 0.0) * smoothstep(0.0, 0.3 * pl.disc * size, depth);

  // Arm tips lift and curl a little, each in its own time.
  let reach = h1.along / max(ray.arms.here.x * size, 1e-4);
  let tip = clamp(reach, 0.0, 1.0);
  lift += st.c.z * tip * tip * tip * size * 0.12 * (0.6 + 0.4 * sin(frame.camera.w * 0.25 + ray.arms.k * 1.7 + st.c.y));

  let flat = st.a.xyz + tb[0] * q.x + tb[1] * q.y;
  let onto = flat + up * ((rockUnder(flat.xz) - flat.y) / max(up.y, 0.35));
  var o: Body;
  o.world = onto + up * lift;
  o.local = q / size;
  o.arm = vec4f(h1.along / size, h1.across, h1.width / size, depth / size);
  return o;
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  local: vec2f,
  arm: vec4f,
}

fn place(vertex: vec4f, st: Star) -> Placed {
  let u = max(vertex.y, 0.002);
  let theta = vertex.z * TAU;
  var o: Placed;
  if (starVariety(st) >= 3) {
    let pl = plan(st);
    let ray = rayAt(st, pl, theta);
    let body = armBody(st, pl, ray, u);
    let du = armBody(st, pl, ray, min(u + 0.01, 1.0)).world - armBody(st, pl, ray, max(u - 0.01, 0.0)).world;
    let dt = armBody(st, pl, rayAt(st, pl, theta + 0.01), u).world - armBody(st, pl, rayAt(st, pl, theta - 0.01), u).world;
    var n = normalize(cross(du, dt) + st.b.xyz * 1e-6);
    if (dot(n, st.b.xyz) < 0.0) {
      n = -n;
    }
    o.world = body.world;
    o.normal = n;
    o.local = body.local;
    o.arm = body.arm;
    return o;
  }
  let p = starPoint(st, u, theta);
  let du = starPoint(st, min(u + 0.01, 1.0), theta) - starPoint(st, max(u - 0.01, 0.0), theta);
  let dt = starPoint(st, u, theta + 0.01) - starPoint(st, u, theta - 0.01);
  var n = normalize(cross(du, dt));
  if (dot(n, st.b.xyz) < 0.0) {
    n = -n;
  }
  o.world = p;
  o.normal = n;
  o.local = vec2f(cos(theta), sin(theta)) * u * (0.3 + 0.7 * arm(theta, st.b.w));
  o.arm = vec4f(0.0);
  return o;
}

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) local: vec2f,
  @location(3) @interpolate(flat) id: u32,
  @location(4) arm: vec4f,
}

@vertex
fn vs(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> VsOut {
  let p = place(vertex, stars[id]);
  var o: VsOut;
  o.position = frame.viewProj * vec4f(p.world, 1.0);
  o.world = p.world;
  o.normal = p.normal;
  o.local = p.local;
  o.id = id;
  o.arm = p.arm;
  return o;
}

@vertex
fn vsShadow(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> @builtin(position) vec4f {
  let st = stars[id];
  let u = max(vertex.y, 0.002);
  let theta = vertex.z * TAU;
  var world: vec3f;
  if (starVariety(st) >= 3) {
    let pl = plan(st);
    world = armBody(st, pl, rayAt(st, pl, theta), u).world;
  } else {
    world = starPoint(st, u, theta);
  }
  return frame.sunViewProj * vec4f(world, 1.0);
}

// Fine detail fades to its average once it would be smaller than a pixel.
fn detail(cell: f32, world: vec3f) -> f32 {
  let pixel = distance(world, frame.camera.xyz) * frame.grade.w;
  return smoothstep(1.2, 3.5, cell / pixel);
}

fn carpetSkin(st: Star, in: VsOut) -> Surface {
  // Every carpet star is its own mosaic of greens, blue-greens, oranges, reds
  // and browns, its back paved with tiny granular plates.
  var tones = array<vec3f, 6>(
    vec3f(0.11, 0.15, 0.065),
    vec3f(0.045, 0.12, 0.115),
    vec3f(0.42, 0.16, 0.05),
    vec3f(0.21, 0.105, 0.055),
    vec3f(0.3, 0.075, 0.05),
    vec3f(0.25, 0.2, 0.085),
  );
  let pick = starHash(st, 0.0, 9);
  let first = tones[u32(pick.x * 5.99)];
  let second = tones[(u32(pick.x * 5.99) + 1u + u32(pick.y * 4.99)) % 6u];
  let blotch = smoothstep(0.44, 0.58, fbm3(in.local * 5.5 + st.c.y * 3.1));
  var albedo = mix(first, second, blotch * 0.85);
  albedo *= 0.78 + 0.44 * fbm3(in.local * 15.0 - st.c.y);
  // Plates: each a slightly different shade, with dark seams between them.
  let plates = voronoi(in.local * 30.0 + st.c.y);
  let g = detail(st.a.w / 30.0, in.world);
  let seam = 1.0 - smoothstep(0.0, 0.16, plates.y);
  let dome = smoothstep(0.55, 0.0, plates.x);
  albedo *= mix(1.0, (0.9 + 0.22 * plates.z) * (1.0 - seam * 0.42) * (0.9 + 0.14 * dome), g);
  // Paler midlines down the arms, and a thin pale fringe of spinelets at the
  // margin.
  let midline = 1.0 - smoothstep(0.0, 0.2, abs(in.arm.y));
  albedo = mix(albedo, albedo * 1.3 + 0.015, midline * smoothstep(0.3, 0.7, in.arm.x) * 0.3);
  let margin = 1.0 - smoothstep(0.0, 0.035, in.arm.w);
  albedo = mix(albedo, albedo * 1.6 + vec3f(0.06, 0.05, 0.035), margin * 0.5);
  return Surface(albedo, 0.7, 0.28, mix(1.0, 0.72 + 0.28 * (1.0 - seam), g), 0.05);
}

fn bloodSkin(st: Star, in: VsOut) -> Surface {
  // Smooth, finely porous and red right through, from orange-red to blood.
  let hue = starHash(st, 0.0, 9).x;
  var albedo = mix(vec3f(0.56, 0.11, 0.035), vec3f(0.38, 0.025, 0.03), hue);
  albedo *= 0.78 + 0.42 * fbm3(in.local * 5.0 + st.c.y);
  let pores = voronoi(in.local * 45.0 + st.c.y);
  let g = detail(st.a.w / 45.0, in.world);
  albedo *= mix(1.0, 0.72 + 0.28 * smoothstep(0.0, 0.15, pores.y), g);
  // Deeper along the flanks, a little paler toward the tips.
  albedo *= 0.75 + 0.25 * (1.0 - in.arm.y * in.arm.y);
  let out = clamp(length(in.local), 0.0, 1.0);
  albedo = mix(albedo, albedo * vec3f(1.2, 1.5, 1.4), smoothstep(0.6, 1.0, out) * 0.5);
  return Surface(albedo, 0.58, 0.28, 1.0, 0.15);
}

fn elevenSkin(st: Star, in: VsOut) -> Surface {
  // Mottled orange, brown and blue-grey, with rows of pale spines down every
  // arm and scattered ones on the disc.
  let m1 = fbm3(in.local * 4.0 + st.c.y * 2.3);
  let m2 = fbm3(in.local * 9.0 - st.c.y);
  var albedo = mix(vec3f(0.26, 0.12, 0.06), vec3f(0.52, 0.19, 0.06), smoothstep(0.35, 0.7, m1));
  albedo = mix(albedo, vec3f(0.19, 0.22, 0.27), smoothstep(0.5, 0.68, m2) * 0.9);
  let size = st.a.w;
  let pl = plan(st);
  let along = in.arm.x * size;
  let width = in.arm.z * size;
  let spacing = 0.55 * pl.base * size;
  // Three rows on an arm, closing in toward the tip.
  let row = clamp(round(in.arm.y / 0.62), -1.0, 1.0);
  let side = (in.arm.y - row * 0.62) * width;
  let shift = select(0.0, 0.5, abs(row) == 1.0);
  let cell = floor(along / spacing + shift);
  let jitter = hashCell(vec2i(i32(cell), i32(row) + i32(st.c.y * 10.0))) - 0.5;
  let centre = (cell + 0.5 - shift + jitter.x * 0.3) * spacing;
  let off = vec2f(along - centre, side - jitter.y * 0.15 * width);
  let onArm = smoothstep(pl.disc * 1.3, pl.disc * 1.9, in.arm.x) * (1.0 - smoothstep(0.9, 1.0, abs(in.arm.y)));
  let r = length(off) / spacing;
  let scattered = voronoi(in.local * 30.0 + st.c.y);
  let g = detail(spacing, in.world);
  let spine = max((1.0 - smoothstep(0.11, 0.18, r)) * onArm, (1.0 - smoothstep(0.06, 0.12, scattered.x)) * (1.0 - onArm)) * g;
  let wreath = (1.0 - smoothstep(0.18, 0.3, r)) * onArm * g;
  albedo = mix(albedo, vec3f(0.62, 0.5, 0.5), wreath * 0.45);
  albedo = mix(albedo, vec3f(0.78, 0.72, 0.62), spine * (0.75 + 0.25 * jitter.x));
  albedo = mix(albedo, mix(albedo, vec3f(0.75, 0.65, 0.6), 0.08), 1.0 - g);
  return Surface(albedo, 0.55, 0.4, 1.0 - wreath * 0.25, 0.08);
}

@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let st = stars[in.id];
  let variety = i32(st.c.x + 0.5);
  if (variety >= 3) {
    let n = normalize(in.normal) * select(-1.0, 1.0, front);
    let v = normalize(frame.camera.xyz - in.world);
    var s: Surface;
    if (variety == 3) {
      s = carpetSkin(st, in);
    } else if (variety == 4) {
      s = bloodSkin(st, in);
    } else {
      s = elevenSkin(st, in);
    }
    return sceneOut(shade(in.world, n, v, s, in.position.xy), in.world);
  }
  var base = array<vec3f, 3>(vec3f(0.62, 0.22, 0.04), vec3f(0.26, 0.05, 0.17), vec3f(0.55, 0.12, 0.08));
  let n = normalize(in.normal);
  let v = normalize(frame.camera.xyz - in.world);
  let cells = voronoi(in.local * 16.0 + st.c.y * 7.0);
  let spines = 1.0 - smoothstep(0.08, 0.2, cells.x);
  let net = 1.0 - smoothstep(0.02, 0.08, cells.y);
  var albedo = base[variety] * (0.85 + 0.3 * vnoise(in.local * 30.0));
  albedo = mix(albedo, vec3f(0.82, 0.74, 0.6), spines * 0.75);
  albedo = mix(albedo, base[variety] * 0.6, net * 0.4);
  let s = Surface(albedo, 0.55, 0.45, 1.0, 0.1);
  let color = shade(in.world, n, v, s, in.position.xy);
  return sceneOut(color, in.world);
}
