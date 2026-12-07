// Helpers shared by the creature shaders.

// Two tangent directions for a surface whose normal is `up`.
fn tangentBasis(up: vec3f) -> mat2x3f {
  var refAxis = vec3f(0.0, 0.0, 1.0);
  if (abs(up.z) > 0.9) {
    refAxis = vec3f(1.0, 0.0, 0.0);
  }
  let t1 = normalize(cross(up, refAxis));
  let t2 = cross(up, t1);
  return mat2x3f(t1, t2);
}

// Two directions around a tube running along `t`: the first level, the
// second on its upper side, so angle 0.25 of a turn is the top of the tube
// and 0.75 its underside.
fn ringBasis(t: vec3f) -> mat2x3f {
  var refAxis = vec3f(0.0, 1.0, 0.0);
  if (abs(t.y) > 0.95) {
    refAxis = vec3f(1.0, 0.0, 0.0);
  }
  let n1 = normalize(cross(t, refAxis));
  return mat2x3f(n1, cross(n1, t));
}

// Keeps a thin part about a pixel wide, so antennae and spines thin out
// with distance instead of breaking up into flickering dashes.
fn atLeastPixel(r: f32, world: vec3f) -> f32 {
  return max(r, distance(world, frame.camera.xyz) * frame.grade.w * 0.55);
}

fn bezier(a: vec3f, b: vec3f, c: vec3f, t: f32) -> vec3f {
  let s = 1.0 - t;
  return a * s * s + b * 2.0 * s * t + c * t * t;
}

fn bezierTangent(a: vec3f, b: vec3f, c: vec3f, t: f32) -> vec3f {
  return normalize((b - a) * (1.0 - t) + (c - b) * t + vec3f(1e-6, 0.0, 0.0));
}

// The rock under a point, plus a little, so things draped over it never
// sink in.
fn onRock(p: vec3f, lift: f32) -> vec3f {
  return vec3f(p.x, terrainHeight(p.xz) + lift, p.z);
}
