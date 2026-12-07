// Blennies, gobies and sculpins: a tube body bent along a swimming spine,
// with a long dorsal fin, tail, anal fin and fanned pectorals. All shape and
// markings come from the instance data and the vertex's (part, u, v).
// Variety 4 is the schooling fry (creatures/fry.ts): its own slim shape and
// silver skin, placed by placeFry and shaded by shadeFry below.

struct Fish {
  a: vec4f, // position xyz, heading
  b: vec4f, // length, swim phase, amplitude, bend
  c: vec4f, // pitch, seed, variety, pectoral flare
  d: vec4f, // fry: roll, dart; unused by the others
}

@group(2) @binding(0) var<storage, read> fish: array<Fish>;

const BODY_CENTER: f32 = 0.42;

struct Frame3 {
  center: vec3f,
  fwd: vec3f,
  side: vec3f,
  len: f32,
  phase: f32,
  amp: f32,
  bend: f32,
  pitch: f32,
}

fn frameOf(f: Fish) -> Frame3 {
  var k: Frame3;
  k.center = f.a.xyz;
  k.fwd = vec3f(cos(f.a.w), 0.0, sin(f.a.w));
  k.side = vec3f(-sin(f.a.w), 0.0, cos(f.a.w));
  k.len = f.b.x;
  k.phase = f.b.y;
  k.amp = f.b.z;
  k.bend = f.b.w;
  k.pitch = f.c.x;
  return k;
}

fn halfWidth(s: f32) -> f32 {
  var w = 0.0;
  if (s < 0.2) {
    let k = (0.2 - s) / 0.2;
    w = 0.1 * pow(max(1.0 - k * k, 0.0), 0.55);
  } else {
    w = 0.1 * mix(1.0, 0.18, smoothstep(0.2, 0.97, s));
  }
  return w * sqrt(clamp((1.0 - s) / 0.02, 0.0, 1.0));
}

fn halfHeight(s: f32) -> f32 {
  var h = 0.0;
  if (s < 0.17) {
    let k = (0.17 - s) / 0.17;
    h = 0.11 * pow(max(1.0 - k * k, 0.0), 0.5);
  } else {
    h = 0.11 * mix(1.0, 0.32, smoothstep(0.17, 0.95, s));
  }
  return h * sqrt(clamp((1.0 - s) / 0.02, 0.0, 1.0));
}

fn lateral(k: Frame3, s: f32) -> f32 {
  let envelope = 0.1 + 0.9 * s * s;
  return sin(k.phase - s * TAU * 0.85) * k.amp * envelope + k.bend * (s - 0.15) * (s - 0.15) * 0.6;
}

fn spine(k: Frame3, s: f32) -> vec3f {
  let offset = (BODY_CENTER - s) * k.len;
  return k.center + k.fwd * offset * cos(k.pitch) + k.side * lateral(k, s) * k.len + vec3f(0.0, offset * sin(k.pitch), 0.0);
}

fn tangent(k: Frame3, s: f32) -> vec3f {
  return normalize(spine(k, s + 0.01) - spine(k, s - 0.01));
}

struct Placed {
  world: vec3f,
  normal: vec3f,
  s: f32,
  angle: f32,
}

fn place(vertex: vec4f, f: Fish) -> Placed {
  if (i32(f.c.z + 0.5) == 4) {
    return placeFry(vertex, f);
  }
  let k = frameOf(f);
  let part = i32(vertex.x + 0.5);
  let u = vertex.y;
  let v = vertex.z;
  let up = vec3f(0.0, 1.0, 0.0);
  var o: Placed;
  o.s = u;
  o.angle = 0.0;
  let t = f.c.y * 13.0 + frame.camera.w;

  if (part == 0) {
    let s = u;
    let back = tangent(k, s);
    let side = normalize(cross(up, back));
    let theta = v * TAU;
    let w = halfWidth(s) * k.len;
    let h = halfHeight(s) * k.len * select(1.0, 0.8, sin(theta) < 0.0);
    o.world = spine(k, s) + side * cos(theta) * w + up * sin(theta) * h;
    o.normal = normalize(side * cos(theta) / max(w, 1e-4) + up * sin(theta) / max(h, 1e-4) - back * 0.3 * (1.0 - smoothstep(0.0, 0.12, s)));
    o.angle = theta;
  } else if (part == 1) {
    // Long dorsal fin.
    let s = mix(0.18, 0.9, u);
    let height = k.len * 0.075 * (0.55 + 0.45 * sin(u * PI)) * (1.0 - 0.25 * u);
    let flutter = sin(t * 7.0 - u * 9.0) * 0.12 * v;
    let side = normalize(cross(up, tangent(k, s)));
    o.world = spine(k, s) + up * (halfHeight(s) * k.len * 0.92 + v * height) + side * flutter * height;
    o.normal = side;
    o.s = s;
    o.angle = 7.0 + v;
  } else if (part == 2) {
    // Tail fan.
    let base = spine(k, 0.97);
    let back = -tangent(k, 0.96);
    let side = normalize(cross(up, back));
    let spread = (v - 0.5) * 1.3;
    let r = u * k.len * 0.17 * (1.0 - 0.15 * abs(v - 0.5) * 2.0);
    let flex = sin(k.phase - 5.6) * k.amp * u * 0.6;
    o.world = base + back * cos(spread) * r + up * sin(spread) * r * 1.1 + side * flex * r * 3.0;
    o.normal = side;
    o.s = 0.97 + u * 0.1;
    o.angle = 8.0 + v;
  } else if (part == 3 || part == 4) {
    // Pectoral fans, propped out when resting.
    let sgn = select(-1.0, 1.0, part == 4);
    let s0 = 0.2;
    let back = -tangent(k, s0);
    let side = normalize(cross(up, -back)) * sgn;
    let anchor = spine(k, s0) + side * halfWidth(s0) * k.len * 0.85 - up * halfHeight(s0) * k.len * 0.35;
    let flare = f.c.w;
    let beat = sin(t * 5.0 + sgn) * 0.25 * (1.0 - flare);
    let phi = v * mix(0.7, 1.7, flare) + beat;
    let dir = normalize(back * cos(phi) + side * sin(phi) - up * 0.3 * flare);
    let r = u * k.len * 0.17 * (0.75 + 0.25 * sin(v * PI));
    o.world = anchor + dir * r;
    o.normal = normalize(cross(dir, normalize(back * -sin(phi) + side * cos(phi))));
    o.s = s0;
    o.angle = 9.0 + v;
  } else {
    // Anal fin.
    let s = mix(0.5, 0.88, u);
    let side = normalize(cross(up, tangent(k, s)));
    let height = k.len * 0.045 * sin(u * PI * 0.9 + 0.2);
    o.world = spine(k, s) - up * (halfHeight(s) * k.len * 0.75 + v * height);
    o.normal = side;
    o.s = s;
    o.angle = 10.0 + v;
  }
  return o;
}

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) @interpolate(flat) id: u32,
  @location(3) s: f32,
  @location(4) angle: f32,
}

@vertex
fn vs(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> VsOut {
  let p = place(vertex, fish[id]);
  var o: VsOut;
  o.position = frame.viewProj * vec4f(p.world, 1.0);
  o.world = p.world;
  o.normal = p.normal;
  o.id = id;
  o.s = p.s;
  o.angle = p.angle;
  return o;
}

@vertex
fn vsShadow(@location(0) vertex: vec4f, @builtin(instance_index) id: u32) -> @builtin(position) vec4f {
  return frame.sunViewProj * vec4f(place(vertex, fish[id]).world, 1.0);
}

fn palette(variety: i32) -> array<vec3f, 3> {
  if (variety == 0) {
    return array<vec3f, 3>(vec3f(0.3, 0.33, 0.13), vec3f(0.07, 0.08, 0.03), vec3f(0.62, 0.6, 0.38));
  }
  if (variety == 1) {
    return array<vec3f, 3>(vec3f(0.42, 0.26, 0.11), vec3f(0.1, 0.055, 0.03), vec3f(0.7, 0.56, 0.36));
  }
  if (variety == 2) {
    return array<vec3f, 3>(vec3f(0.55, 0.47, 0.33), vec3f(0.16, 0.12, 0.08), vec3f(0.85, 0.8, 0.66));
  }
  // A bright orange juvenile with blue flecks.
  return array<vec3f, 3>(vec3f(0.9, 0.28, 0.03), vec3f(0.6, 0.12, 0.02), vec3f(0.15, 0.35, 0.9));
}

@fragment
fn fs(in: VsOut, @builtin(front_facing) front: bool) -> SceneOut {
  let f = fish[in.id];
  if (i32(f.c.z + 0.5) == 4) {
    return shadeFry(f, in.world, in.normal, in.s, in.angle, in.position.xy);
  }
  let seed = f.c.y;
  let pal = palette(i32(f.c.z + 0.5));
  var n = normalize(in.normal);
  if (!front) {
    n = -n;
  }
  let v = normalize(frame.camera.xyz - in.world);
  var albedo = pal[0];
  var rough = 0.35;
  var spec = 0.7;
  var translucency = 0.2;

  if (in.angle < 6.5) {
    let s = in.s;
    let theta = in.angle;
    let top = sin(theta);
    let around = vec2f(s * 11.0, theta * 1.6);
    let mottle = fbm3(around + seed);
    let saddle = smoothstep(0.55, 0.78, sin(s * TAU * 3.0 + seed + mottle * 2.5) * 0.5 + 0.5) * smoothstep(-0.4, 0.2, top);
    albedo = mix(pal[0], pal[1], saddle * 0.85);
    albedo = mix(albedo, pal[1], smoothstep(0.58, 0.72, mottle) * 0.6);
    let dots = voronoi(vec2f(s * 46.0, theta * 6.0) + seed);
    albedo = mix(albedo, pal[2], (1.0 - smoothstep(0.08, 0.2, dots.x)) * step(0.55, dots.z) * 0.8);
    albedo = mix(albedo, pal[2] * 1.1, smoothstep(-0.25, -0.75, top));
    // Eyes high on the head.
    let eyeAngle = select(TAU - 0.55, 0.55, cos(theta) > 0.0);
    let ed = length(vec2f((s - 0.075) * 1.0, (theta - eyeAngle) * 0.055));
    let r = 0.024;
    let iris = 1.0 - smoothstep(r * 0.9, r, ed);
    let pupil = 1.0 - smoothstep(r * 0.5, r * 0.6, ed);
    albedo = mix(albedo, vec3f(0.5, 0.35, 0.08), iris);
    albedo = mix(albedo, vec3f(0.01), pupil);
    rough = mix(0.35, 0.08, iris);
    spec = mix(0.7, 1.4, iris);
  } else {
    // Fins: translucent with banded rays.
    let across = fract(in.angle);
    let rays = smoothstep(0.6, 1.0, sin(across * 60.0) * 0.5 + 0.5);
    let bands = smoothstep(0.4, 0.8, sin(in.s * 70.0 + across * 4.0 + seed) * 0.5 + 0.5);
    albedo = mix(pal[0] * 0.9, pal[2] * 0.8, rays * 0.5);
    albedo = mix(albedo, pal[1], bands * 0.5);
    translucency = 0.8;
    rough = 0.5;
    spec = 0.3;
  }

  let s = Surface(albedo, rough, spec, 1.0, translucency);
  let color = shade(in.world, n, v, s, in.position.xy);
  return sceneOut(color, in.world);
}

// ------------------------------------------------------------------- fry
// Juvenile silversides and mullet: slim, translucent green-grey above, a
// crisp silver stripe and mirror flanks below. The flanks' guanine platelets
// stand near-vertical in the fish's own frame, so from above a level fry
// shows dark water in them, and one that banks tips them into the light and
// flashes. d = (roll, dart).

fn fryWidth(s: f32) -> f32 {
  var w = 0.0;
  if (s < 0.2) {
    let k = (0.2 - s) / 0.2;
    w = 0.05 * pow(max(1.0 - k * k, 0.0), 0.62);
  } else {
    w = 0.05 * mix(1.0, 0.22, smoothstep(0.2, 0.92, s));
  }
  return w * sqrt(clamp((1.0 - s) / 0.04, 0.0, 1.0));
}

fn fryHeight(s: f32) -> f32 {
  var h = 0.0;
  if (s < 0.27) {
    let k = (0.27 - s) / 0.27;
    h = 0.078 * pow(max(1.0 - k * k, 0.0), 0.56);
  } else {
    h = 0.078 * mix(1.0, 0.3, smoothstep(0.3, 0.92, s));
  }
  return h * sqrt(clamp((1.0 - s) / 0.04, 0.0, 1.0));
}

fn rollAbout(p: vec3f, axis: vec3f, angle: f32) -> vec3f {
  let c = cos(angle);
  let s = sin(angle);
  return p * c + cross(axis, p) * s + axis * dot(axis, p) * (1.0 - c);
}

fn placeFry(vertex: vec4f, f: Fish) -> Placed {
  let k = frameOf(f);
  let part = i32(vertex.x + 0.5);
  let u = vertex.y;
  let v = vertex.z;
  let up = vec3f(0.0, 1.0, 0.0);
  let dart = f.d.y;
  let flare = f.c.w;
  let t = f.c.y * 13.0 + frame.camera.w;
  var o: Placed;
  o.s = u;
  o.angle = 0.0;
  var world = k.center;
  var normal = up;

  if (part == 0) {
    let s = u;
    let back = tangent(k, s);
    let side = normalize(cross(up, back));
    let theta = v * TAU;
    let w = fryWidth(s) * k.len;
    let h = fryHeight(s) * k.len * select(1.0, 0.9, sin(theta) < 0.0);
    world = spine(k, s) + side * cos(theta) * w + up * sin(theta) * h;
    normal = normalize(side * cos(theta) / max(w, 1e-5) + up * sin(theta) / max(h, 1e-5) - back * 0.35 * (1.0 - smoothstep(0.0, 0.14, s)));
    o.angle = theta;
  } else if (part == 1) {
    // Two small dorsal fins well apart: u up to 5/12 is the first, from
    // 7/12 the second.
    var s = 0.55;
    var height = 0.0;
    if (u < 0.46) {
      let q = u / 0.4167;
      s = mix(0.4, 0.5, q);
      height = 0.075 * pow(sin(clamp(q, 0.0, 1.0) * PI), 0.6) * (1.0 - 0.45 * q);
    } else if (u > 0.54) {
      let q = (u - 0.5833) / 0.4167;
      s = mix(0.61, 0.76, q);
      height = 0.062 * pow(sin(clamp(q, 0.0, 1.0) * PI), 0.6) * (1.0 - 0.4 * q);
    }
    height *= k.len * (1.0 - 0.55 * dart);
    let back = tangent(k, s);
    let side = normalize(cross(up, back));
    let flutter = sin(t * 9.0 - u * 8.0) * 0.1 * v;
    world = spine(k, s) + up * (fryHeight(s) * k.len * 0.9 + v * height) + back * v * height * 0.55 + side * flutter * height;
    normal = side;
    o.s = s;
    o.angle = 7.0 + v * 0.98;
  } else if (part == 2) {
    // A small forked tail, beating with the body.
    let s0 = 0.955;
    let base = spine(k, s0);
    let back = tangent(k, 0.975);
    let side = normalize(cross(up, back));
    let lobe = v * 2.0 - 1.0;
    let spread = lobe * mix(0.6, 0.78, dart);
    let reach = 0.5 + 0.5 * pow(abs(lobe), 1.2);
    let r = u * k.len * 0.19 * reach;
    let flex = sin(k.phase - 6.4) * k.amp * u * u;
    world = base + back * cos(spread) * r + up * sin(spread) * r + side * flex * k.len * 0.6;
    normal = side;
    o.s = u;
    o.angle = 8.0 + v * 0.98;
  } else if (part == 3 || part == 4) {
    // Pectorals set high behind the gill cover: folded back when cruising,
    // sculling out when it hovers.
    let sgn = select(-1.0, 1.0, part == 4);
    let s0 = 0.22;
    let back = tangent(k, s0);
    let side = normalize(cross(up, back)) * sgn;
    let anchor = spine(k, s0) + side * fryWidth(s0) * k.len * 0.85 + up * fryHeight(s0) * k.len * 0.1;
    let scull = sin(t * 11.0 + sgn * 1.3) * 0.35 * flare;
    let phi = mix(0.1, 0.95, flare) * (1.0 - dart) + scull;
    let out = normalize(back * cos(phi) + side * sin(phi));
    let alpha = (v - 0.5) * 0.9 - 0.15;
    let dir = normalize(out * cos(alpha) + up * sin(alpha));
    let r = u * k.len * 0.13 * (0.75 + 0.25 * sin(v * PI));
    world = anchor + dir * r;
    normal = normalize(cross(out, up));
    o.s = u;
    o.angle = 9.0 + v * 0.98;
  } else {
    // A short anal fin under the second dorsal.
    let s = mix(0.6, 0.76, u);
    let back = tangent(k, s);
    let side = normalize(cross(up, back));
    let height = k.len * 0.05 * pow(sin(u * PI * 0.92 + 0.15), 0.7) * (1.0 - 0.5 * dart);
    world = spine(k, s) - up * (fryHeight(s) * k.len * 0.8 + v * height) + back * v * height * 0.5;
    normal = side;
    o.s = s;
    o.angle = 10.0 + v * 0.98;
  }

  // Banking rolls the whole fish about its long axis.
  let axis = normalize(k.fwd * cos(k.pitch) + up * sin(k.pitch));
  o.world = k.center + rollAbout(world - k.center, axis, f.d.x);
  o.normal = rollAbout(normal, axis, f.d.x);
  return o;
}

// A mirror's sun glint: the GGX lobe without the dielectric Fresnel, since
// fish silver reflects strongly at every angle.
fn fryGlint(n: vec3f, v: vec3f, l: vec3f, a: f32) -> f32 {
  let h = normalize(v + l);
  let nh = max(dot(n, h), 0.0);
  let a2 = a * a;
  let d = nh * nh * (a2 - 1.0) + 1.0;
  return a2 / (PI * d * d) * smoothstep(0.0, 0.15, dot(n, l)) * smoothstep(0.0, 0.15, dot(n, v));
}

fn shadeFry(f: Fish, world: vec3f, normalIn: vec3f, s: f32, angle: f32, pixel: vec2f) -> SceneOut {
  let seed = f.c.y;
  let v = normalize(frame.camera.xyz - world);
  // The body is a closed tube, so its outward normal always holds; only the
  // two-sided fins turn theirs to face the eye. (The grid's winding makes
  // front_facing report the tube's outside as the back.)
  var n = normalize(normalIn);
  if (angle > 6.5 && dot(n, v) < 0.0) {
    n = -n;
  }
  let heading = f.a.w;
  let roll = f.d.x;
  let fwd = vec3f(cos(heading), 0.0, sin(heading));
  let side = vec3f(-sin(heading), 0.0, cos(heading));
  let upR = vec3f(0.0, cos(roll), 0.0) + side * sin(roll);
  let sideR = side * cos(roll) - vec3f(0.0, sin(roll), 0.0);

  var albedo = vec3f(0.2, 0.24, 0.22);
  var rough = 0.45;
  var spec = 0.4;
  var translucency = 0.6;
  // How much of a mirror it is, and how far its platelets tip up.
  var silver = 0.0;
  var tilt = 0.4;
  var eye = 0.0;
  var eyeN = n;

  if (angle < 6.5) {
    let theta = angle;
    let top = sin(theta);
    let flank = abs(cos(theta));
    // Height up the flank in body lengths, so markings keep their size.
    let y = top * fryHeight(s);
    let tailward = smoothstep(0.25, 0.9, s);

    // Translucent green-grey back, its scale pockets edged dark.
    let backCol = vec3f(0.085, 0.115, 0.085);
    let lowerCol = vec3f(0.2, 0.22, 0.22);
    let bellyCol = vec3f(0.72, 0.73, 0.7);
    let dorsal = smoothstep(0.012, 0.03, y - mix(0.012, 0.0, tailward));
    albedo = mix(lowerCol, backCol, dorsal);
    let q = vec2f(s * 62.0, y * 62.0);
    let net = min(abs(fract(q.x + q.y) - 0.5), abs(fract(q.x - q.y) - 0.5));
    albedo *= mix(1.0, 0.45, (1.0 - smoothstep(0.04, 0.1, net)) * dorsal * smoothstep(0.08, 0.3, s));
    let mel = voronoi(vec2f(s * 95.0, y * 95.0 + seed * 7.0));
    albedo = mix(albedo, vec3f(0.015, 0.018, 0.015), (1.0 - smoothstep(0.1, 0.2, mel.x)) * step(0.45, mel.z) * smoothstep(0.0, 0.5, top) * 0.9);
    // The dark line along the top of the back.
    albedo = mix(albedo, vec3f(0.02, 0.03, 0.025), (1.0 - smoothstep(0.08, 0.16, flank)) * step(0.0, top) * smoothstep(0.15, 0.3, s) * 0.85);
    silver = mix(0.85, 0.06, dorsal);

    // The silver stripe along the side, edged above by a fine dark line.
    let mid = mix(0.016, 0.003, tailward);
    let half = mix(0.0125, 0.007, tailward);
    let along = smoothstep(0.2, 0.26, s) * (1.0 - smoothstep(0.93, 0.97, s));
    let stripe = (1.0 - smoothstep(half * 0.75, half, abs(y - mid))) * along;
    let edge = (1.0 - smoothstep(0.0012, 0.0028, abs(y - mid - half - 0.0022))) * along;
    albedo = mix(albedo, vec3f(0.55, 0.57, 0.58), stripe);
    albedo = mix(albedo, vec3f(0.02, 0.025, 0.03), edge * 0.9);
    silver = mix(silver, 1.0, stripe);
    tilt = mix(tilt, 0.25, stripe);

    // White belly.
    let belly = smoothstep(-0.25, -0.7, top);
    albedo = mix(albedo, bellyCol, belly);
    silver = mix(silver, 0.35, belly);

    // Silver gill cover behind the eye; a dark snout above, white chin below.
    let cover = (1.0 - smoothstep(0.205, 0.23, s + 0.03 * top * top)) * smoothstep(0.11, 0.14, s) * (1.0 - smoothstep(0.45, 0.75, top));
    albedo = mix(albedo, vec3f(0.5, 0.5, 0.48), cover * 0.8);
    silver = mix(silver, 0.95, cover);
    let snout = (1.0 - smoothstep(0.03, 0.08, s)) * smoothstep(-0.1, 0.4, top);
    albedo = mix(albedo, vec3f(0.05, 0.06, 0.05), snout * 0.8);

    // A big dark eye with a silver ring, high on the head.
    let er = 0.031;
    let ec = vec2f(0.088, 0.019);
    let e = vec2f(s, y) - ec;
    let ed = length(e) / er;
    let onSide = smoothstep(0.2, 0.45, flank);
    eye = (1.0 - smoothstep(0.92, 1.0, ed)) * onSide;
    let pupil = (1.0 - smoothstep(0.5, 0.58, ed)) * onSide;
    let ring = smoothstep(0.5, 0.62, ed) * (1.0 - smoothstep(0.84, 0.94, ed));
    albedo = mix(albedo, vec3f(0.42, 0.42, 0.38), eye);
    albedo = mix(albedo, vec3f(0.16, 0.14, 0.09), eye * (1.0 - smoothstep(0.84, 0.94, ed)) * (1.0 - ring) );
    albedo = mix(albedo, vec3f(0.004, 0.005, 0.006), pupil);
    silver = mix(silver, 0.6 * ring, eye);
    eyeN = normalize(n - fwd * e.x / er * 0.6 + upR * e.y / er * 0.6);
    rough = mix(0.4, 0.15, eye);
    spec = mix(0.45, 0.8, eye);
    translucency = mix(0.35, 0.05, silver);
  } else {
    // Fins: clear, faintly rayed; the tail's edge dusky.
    let code = floor(angle);
    let across = fract(angle) / 0.98;
    let rays = smoothstep(0.55, 1.0, sin(across * 40.0) * 0.5 + 0.5);
    albedo = mix(vec3f(0.2, 0.23, 0.22), vec3f(0.34, 0.36, 0.34), rays * 0.6);
    if (code == 8.0) {
      albedo = mix(albedo, vec3f(0.07, 0.08, 0.08), smoothstep(0.7, 1.0, s) * 0.5);
    }
    // Lit as if facing up, so a fin turned away from the light still reads
    // as clear membrane rather than a dark vane.
    n = normalize(mix(n, vec3f(0.0, 1.0, 0.0), 0.6));
    translucency = 0.9;
    rough = 0.45;
    spec = 0.35;
  }

  let base = shade(world, n, v, Surface(albedo, rough, spec, 1.0, translucency), pixel);

  // The light reaching it under the water.
  let toLight = -refractedSun();
  let depth = max(waterSurface(world.xz).x - world.y, 0.0);
  let through = exp(-frame.absorption.rgb * depth / max(toLight.y, 0.15));
  let shadow = shadowAt(world, n, pixel);
  let caustic = mix(vec3f(1.0), causticAt(world), frame.extra.z * smoothstep(0.0, 0.025, depth));
  let sun = frame.sunColor.rgb * through * shadow * caustic;

  // What the platelets mirror: Snell's window and the sun above, dim water
  // below.
  let sgn = select(-1.0, 1.0, dot(n, sideR) > 0.0);
  let plate = normalize(sideR * sgn * cos(tilt) + upR * sin(tilt));
  let nm = normalize(mix(n, plate, 0.65));
  let r = reflect(-v, nm);
  let window = smoothstep(0.45, 0.8, r.y);
  let down = frame.scatter.rgb * 0.55;
  let sky = skyAmbient(r) * 1.3 + sun * pow(max(dot(r, toLight), 0.0), 8.0) * 0.45;
  let env = mix(down, sky, window) * exp(-frame.absorption.rgb * depth);
  let glint = sun * fryGlint(nm, v, toLight, 0.14) * 0.14;
  let shimmer = dot(nm, v) * 5.0 + s * 7.0;
  let sheen = vec3f(0.94, 0.98, 1.04) + 0.07 * vec3f(sin(shimmer), sin(shimmer + 2.1), sin(shimmer + 4.2));
  var color = base + (env * 0.75 + glint) * sheen * silver;
  // The wet cornea catches the sun.
  color += sun * fryGlint(eyeN, v, toLight, 0.05) * 0.05 * eye;
  return sceneOut(color, world);
}
