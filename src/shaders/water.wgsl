// Composites the water over the lit scene: finds the surface along each
// view ray, then mixes the refracted scene below (absorbed and hazed by the
// depth of water it crossed) with reflected sky and rock, sun glints, foam
// and, at night, glowing plankton. Ink clouds hang in the water between the
// surface and whatever is below.

struct InkPuff {
  a: vec4f, // centre xyz, radius
  b: vec4f, // optical depth through the middle, tint 0..1, seed, unused
}

struct Inks {
  count: vec4f,
  puffs: array<InkPuff, 16>,
}

@group(1) @binding(0) var sceneColor: texture_2d<f32>;
@group(1) @binding(1) var sceneDist: texture_2d<f32>;
@group(1) @binding(2) var shadowMap: texture_depth_2d;
@group(1) @binding(3) var shadowSampler: sampler_comparison;
@group(1) @binding(4) var<uniform> inks: Inks;

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) uv: vec2f,
}

@vertex
fn vs(@builtin(vertex_index) index: u32) -> VsOut {
  var o: VsOut;
  o.position = fullscreen(index);
  o.uv = vec2f(o.position.x * 0.5 + 0.5, 0.5 - o.position.y * 0.5);
  return o;
}

fn surfaceShadow(p: vec3f) -> f32 {
  let clip = frame.sunViewProj * vec4f(p, 1.0);
  let uv = vec2f(clip.x * 0.5 + 0.5, 0.5 - clip.y * 0.5);
  if (any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) {
    return 1.0;
  }
  var sum = 0.0;
  for (var i = 0; i < 4; i++) {
    let a = f32(i) * 1.5708 + 0.4;
    sum += textureSampleCompareLevel(shadowMap, shadowSampler, uv + vec2f(cos(a), sin(a)) * 2.0 / SHADOW_SIZE, clip.z - 0.001);
  }
  return sum * 0.25;
}

fn microRipples(p: vec2f, footprint: f32) -> vec2f {
  let t = frame.camera.w;
  let e = 0.006;
  let fade = 1.0 - smoothstep(0.004, 0.02, footprint);
  let wind = frame.extra.y;
  let q = p * 22.0 + vec2f(t * 0.9, -t * 0.6);
  let r = mat2x2f(0.8, 0.6, -0.6, 0.8) * p * 37.0 - vec2f(t * 1.3, t * 0.4);
  let gx = (vnoise(q + vec2f(e * 22.0, 0.0)) - vnoise(q - vec2f(e * 22.0, 0.0))) +
    (vnoise(r + vec2f(e * 37.0, 0.0)) - vnoise(r - vec2f(e * 37.0, 0.0))) * 0.5;
  let gz = (vnoise(q + vec2f(0.0, e * 22.0)) - vnoise(q - vec2f(0.0, e * 22.0))) +
    (vnoise(r + vec2f(0.0, e * 37.0)) - vnoise(r - vec2f(0.0, e * 37.0))) * 0.5;
  return vec2f(gx, gz) * (0.06 + 0.25 * wind) * fade;
}

fn rockReflection(p: vec3f, r: vec3f) -> vec4f {
  var travel = 0.03;
  for (var i = 0; i < 14; i++) {
    let q = p + r * travel;
    let h = terrainHeight(q.xz);
    if (h > q.y) {
      let n = terrainNormal(q.xz, 0.02);
      let lit = frame.sunColor.rgb * max(dot(n, frame.sunDir.xyz), 0.0) * 0.5 + skyAmbient(n);
      let tone = mix(0.07, 0.2, fbm3(q.xz * 1.3));
      return vec4f(lit * tone, 1.0);
    }
    travel *= 1.32;
  }
  return vec4f(0.0);
}

// Foam lace: a broken web of white between drifting foam cells, with fine
// grain. Sparse foam is a few filaments; dense foam closes up into a sheet.
// x: the lace, y: slow noise that gathers the foam into drifts.
fn foamPattern(p: vec2f, t: f32) -> vec2f {
  let warp = fbm3(p * 4.0 + t * 0.2);
  let streaks = fbm3(p * 9.0 + vec2f(t * 0.15, t * 0.3));
  let v = voronoi(p * 11.0 + vec2f(warp, streaks) * 2.6);
  let lace = (1.0 - smoothstep(0.0, 0.32, v.y)) * smoothstep(0.2, 0.6, streaks + 0.25 * v.z);
  let grain = vnoise(p * 150.0 + t * 0.5);
  return vec2f(clamp(lace * 0.85 + streaks * 0.4 + grain * 0.14 - 0.15, 0.0, 1.0), warp);
}

fn erfish(x: f32) -> f32 {
  return tanh(1.2 * x);
}

// How much the ink clouds along a stretch of the ray hide (w) and their
// colour (rgb): each is a soft, billowing blob, its depth integrated over the
// part of the ray that is in the water.
fn inkAlong(p: vec3f, d: vec3f, span: f32, light: vec3f) -> vec4f {
  let count = min(i32(inks.count.x), 16);
  var tau = 0.0;
  var purple = 0.0;
  var grain = 0.0;
  let t = frame.camera.w;
  for (var i = 0; i < count; i++) {
    let puff = inks.puffs[i];
    let c = puff.a.xyz;
    let r = puff.a.w;
    let tc = dot(c - p, d);
    let off = (p + d * tc - c) / r;
    let d2 = dot(off, off);
    if (d2 > 7.0) {
      continue;
    }
    // Billows: the edge pushed in and out, and wisps drawn out of it.
    let w = off.xz * 1.4 + vec2f(puff.b.z, puff.b.z * 0.7);
    let billow = fbm3(w + vec2f(t * 0.07, -t * 0.05));
    let wisp = vnoise(w * 3.1 - t * 0.11);
    let shape = exp(-d2 * (1.6 - 1.25 * billow)) * (0.55 + 0.9 * wisp);
    let held = 0.5 * (erfish((span - tc) / r) - erfish(-tc / r));
    let k = puff.b.x * shape * max(held, 0.0);
    tau += k;
    purple += k * puff.b.y;
    grain += k * (billow + 0.5 * wisp);
  }
  if (tau < 1e-3) {
    return vec4f(0.0);
  }
  let tint = purple / tau;
  let cover = 1.0 - exp(-tau);
  // Sunlight catches the billows on top, and the thickest ink swallows it,
  // so the cloud reads as smoke over a bright floor or a shadowed one.
  let sepia = mix(vec3f(0.13, 0.085, 0.055), vec3f(0.2, 0.06, 0.26), tint);
  let lit = sepia * (0.35 + 0.8 * grain / tau) * (1.0 - 0.5 * cover * cover);
  return vec4f(lit * (light * 0.85 + 0.03), cover);
}

@fragment
fn fs(in: VsOut) -> @location(0) vec4f {
  let px = vec2i(in.position.xy);
  let scene = textureLoad(sceneColor, px, 0);
  let dist = textureLoad(sceneDist, px, 0).x;
  let ndc = vec2f(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
  let farPoint = frame.invViewProj * vec4f(ndc, 1.0, 1.0);
  let origin = frame.camera.xyz;
  let dir = normalize(farPoint.xyz / farPoint.w - origin);
  if (dir.y > -0.002) {
    return scene;
  }

  var travel = -origin.y / dir.y;
  for (var i = 0; i < 3; i++) {
    let q = origin + dir * travel;
    travel = (waterSurface(q.xz).x - origin.y) / dir.y;
  }
  if (travel > dist - 0.0004) {
    return scene;
  }

  let t = frame.camera.w;
  let p = origin + dir * travel;
  let sample = waterSurface(p.xz);
  let extras = waterExtras(p.xz);
  let footprint = travel * frame.grade.w;
  let ripple = microRipples(p.xz, footprint);
  let n = normalize(vec3f(-sample.y - ripple.x, 1.0, -sample.z - ripple.y));
  let calm = normalize(vec3f(-sample.y * 0.75 - ripple.x * 0.3, 1.0, -sample.z * 0.75 - ripple.y * 0.3));
  let view = -dir;
  let cosine = clamp(dot(n, view), 0.0, 1.0);
  let fresnel = 0.02 + 0.98 * pow(1.0 - cosine, 5.0);

  // Refraction: look into the scene along the bent ray.
  let below = max(dist - travel, 0.0);
  let bent = refract(dir, calm, 1.0 / WATER_IOR);
  let unbent = refract(dir, vec3f(0.0, 1.0, 0.0), 1.0 / WATER_IOR);
  let reach = min(below, 0.8);
  let aimed = p + (bent - unbent) * reach * 1.3 + dir * reach;
  let clip = frame.viewProj * vec4f(aimed, 1.0);
  let size = frame.resolution.xy;
  let shiftedUv = clamp(vec2f(clip.x / clip.w * 0.5 + 0.5, 0.5 - clip.y / clip.w * 0.5), vec2f(0.0), vec2f(0.999));
  let shiftedPx = vec2i(shiftedUv * size);
  let shiftedDist = textureLoad(sceneDist, shiftedPx, 0).x;
  let useShifted = shiftedDist > travel + 0.004;
  let seen = select(scene.rgb, textureSampleLevel(sceneColor, linearClamp, shiftedUv, 0.0).rgb, useShifted);
  let span = select(below, max(shiftedDist - travel, 0.0), useShifted);

  let absorb = frame.absorption.rgb;
  let transmit = exp(-absorb * span);
  let shadow = surfaceShadow(p);
  let light = frame.sunColor.rgb * max(frame.sunDir.y, 0.0) * (0.3 + 0.7 * shadow) + skyAmbient(vec3f(0.0, 1.0, 0.0));
  let medium = absorb + 0.05;
  let deep = smoothstep(0.35, 1.2, span);
  let hazeColor = mix(frame.scatter.rgb, vec3f(0.03, 0.16, 0.2), deep * 0.85);
  let haze = hazeColor * frame.scatter.w * light * (1.0 - exp(-medium * span)) / medium * 0.35;

  // Reflection: rocks if the reflected ray hits them, else the sky.
  var r = reflect(dir, n);
  r.y = max(r.y, 0.02);
  let rock = rockReflection(p, normalize(r));
  let reflection = mix(skyColor(normalize(r)), rock.rgb, rock.a);

  let glint = frame.sunColor.rgb * frame.sunColor.w * shadow * 0.6 *
    (ggx(n, view, frame.sunDir.xyz, 0.035) * 0.6 + ggx(n, view, frame.sunDir.xyz, 0.09) * 0.12 + ggx(n, view, frame.sunDir.xyz, 0.22) * 0.04);

  var under = seen * transmit + haze;
  if (inks.count.x > 0.5) {
    let ink = inkAlong(p, bent, span, light);
    under = mix(under, ink.rgb + haze * 0.4, ink.w);
  }
  var color = (1.0 - fresnel) * under + fresnel * reflection + glint;

  // Foam: from the simulation, around the outer rocks and on the surge.
  let terrainH = terrainHeight(p.xz);
  let shore = 1.0 - smoothstep(0.0, 0.05 + 0.04 * frame.extra.w, sample.x - terrainH);
  let seaSide = 1.0 - smoothstep(-2.7, -1.6, p.z);
  let crest = smoothstep(0.035, 0.07, sample.x) * seaSide;
  let foam = foamPattern(p.xz, t);
  let gather = 0.45 + 0.9 * smoothstep(0.3, 0.7, foam.y);
  let density = clamp(extras.x * 1.2 + (shore * (0.35 + frame.extra.w) * seaSide + crest) * gather, 0.0, 1.0);
  let cover = smoothstep(0.0, 0.2, foam.x - (1.0 - density * 1.25)) * smoothstep(0.0, 0.12, density);
  // Bubble walls are opaque, their middles thinner, so even dense foam has grain.
  let foamAmount = cover * mix(0.5, 1.0, foam.x);
  let foamColor = vec3f(0.9, 0.93, 0.95) * light * 0.95 * (0.8 + 0.2 * foam.x);
  color = mix(color, foamColor, foamAmount * 0.9);

  // Plankton glow at night where the water is disturbed.
  let sparkle = smoothstep(0.6, 0.95, vnoise(p.xz * 140.0 + t * 3.0));
  color += vec3f(0.15, 0.65, 1.0) * extras.y * frame.grade.z * (0.35 + 1.6 * sparkle);

  // Soften the line where water meets rock.
  let edge = smoothstep(0.0, 0.006, span);
  color = mix(scene.rgb, color, edge);
  return vec4f(color, 1.0);
}
