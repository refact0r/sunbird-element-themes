// Contours: a slowly morphing height field cut into flat bands of bold colour, a topographic map the pointer raises and a click ripples.
// The field is warped simplex noise in x, y and time, so the bands flow, merge and split as nested blobs.
// A state pass keeps a hill per pixel that grows under a resting pointer and sinks slowly once it leaves;
// texels 0,0 and 1,0 keep the last two clicks, each a peak that spreads outward as rings.

const BANDS = 8;
const SCALE = 520.0;
const DRIFT = 0.05;
const BASE = 0.47;
const RELIEF = 0.95;
const CEILING = 7.7;

const HILL = 2.7;
const HILL_RADIUS = 170.0;
const RISE = 2.4;
const FALL = 0.35;

const PEAK = 2.6;
const RING_SPEED = 230.0;
const AGE_MAX = 10.0;

const PALETTE = array<vec3f, 8>(
   vec3f(0.070, 0.090, 0.280),
   vec3f(0.090, 0.130, 0.400),
   vec3f(0.130, 0.170, 0.520),
   vec3f(0.190, 0.190, 0.620),
   vec3f(0.270, 0.210, 0.700),
   vec3f(0.360, 0.240, 0.750),
   vec3f(0.450, 0.290, 0.800),
   vec3f(0.560, 0.380, 0.860),
);

fn pcg3(v: vec3u) -> vec3u {
   var x = v * 1664525u + 1013904223u;
   x.x += x.y * x.z;
   x.y += x.z * x.x;
   x.z += x.x * x.y;
   x ^= x >> vec3u(16u);
   x.x += x.y * x.z;
   x.y += x.z * x.x;
   x.z += x.x * x.y;
   return x;
}

fn gradient(i: vec3f) -> vec3f {
   let h = pcg3(bitcast<vec3u>(vec3i(i)));
   return normalize(vec3f(h >> vec3u(8u)) / 8388608.0 - 1.0 + vec3f(1e-4));
}

// simplex noise in three dimensions, about -1 to 1
fn simplex(v: vec3f) -> f32 {
   let i = floor(v + dot(v, vec3f(1.0 / 3.0)));
   let x0 = v - i + dot(i, vec3f(1.0 / 6.0));
   let g = step(x0.yzx, x0.xyz);
   let l = 1.0 - g;
   let i1 = min(g, l.zxy);
   let i2 = max(g, l.zxy);
   let x1 = x0 - i1 + 1.0 / 6.0;
   let x2 = x0 - i2 + 1.0 / 3.0;
   let x3 = x0 - 0.5;
   let w = max(vec4f(0.5) - vec4f(dot(x0, x0), dot(x1, x1), dot(x2, x2), dot(x3, x3)), vec4f(0.0));
   let w4 = w * w * w * w;
   let d = vec4f(dot(gradient(i), x0), dot(gradient(i + i1), x1), dot(gradient(i + i2), x2), dot(gradient(i + 1.0), x3));
   return 82.0 * dot(w4, d);
}

// the landscape, warped so its contours swirl
fn field(pt: vec2f, t: f32) -> f32 {
   let p = pt / SCALE;
   let z = t * DRIFT;
   let warp = vec2f(simplex(vec3f(p * 0.7, z * 0.8 + 3.1)), simplex(vec3f(p * 0.7 + vec2f(5.2, 1.3), z * 0.8 + 7.4)));
   return simplex(vec3f(p + 0.4 * warp + vec2f(0.12, -0.08) * z, z));
}

// the hill in two half floats, a coarse value and its remainder: one alone steps the contours crossing it
fn hill_at(q: vec2i) -> f32 {
   let v = sunbird_texel(q);
   return v.r + v.g;
}

fn step_seconds() -> f32 {
   return clamp(sunbird.time / max(sunbird.frame, 1.0), 1.0 / 240.0, 1.0 / 20.0);
}

@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let q = vec2i(pos.xy);
   let dt = step_seconds();
   let mouse = sunbird.mouse / sunbird.scale;
   let down = sunbird.mouse_down;
   if (q.y == 0 && q.x < 2) {
      if (sunbird.frame < 1.5) {
         return vec4f(-1e4, -1e4, AGE_MAX, 0.0);
      }
      let last = sunbird_texel(vec2i(0, 0));
      let fresh = down > 0.5 && last.w < 0.5 && mouse.x > -100.0;
      if (q.x == 0) {
         if (fresh) {
            return vec4f(mouse, 0.0, 1.0);
         }
         return vec4f(last.xy, min(last.z + dt, AGE_MAX), down);
      }
      if (fresh) {
         return vec4f(last.xyz, 0.0);
      }
      let before = sunbird_texel(q);
      return vec4f(before.xy, min(before.z + dt, AGE_MAX), 0.0);
   }
   let h = hill_at(q);
   let d = pos.xy / sunbird.scale - mouse;
   let goal = exp(-dot(d, d) / (HILL_RADIUS * HILL_RADIUS));
   let rate = select(FALL, RISE, goal > h);
   let next = h + (goal - h) * (1.0 - exp(-rate * dt));
   let coarse = round(next * 256.0) / 256.0;
   return vec4f(coarse, next - coarse, 0.0, 1.0);
}

// a click: a sharp peak that sinks as it spreads outward in rings
fn ripple(pt: vec2f, click: vec4f) -> f32 {
   let age = click.z;
   if (age >= AGE_MAX) {
      return 0.0;
   }
   let u = distance(pt, click.xy) - RING_SPEED * age;
   let w = 30.0 + 35.0 * age;
   return PEAK * exp(-age) * exp(-u * u / (w * w)) * cos(6.2832 * u / (90.0 + 40.0 * age));
}

fn band(k: i32) -> vec3f {
   var palette = PALETTE;
   return palette[clamp(k, 0, BANDS - 1)];
}

@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let pt = pos.xy / sunbird.scale;
   let hill = hill_at(vec2i(i32(pos.x), max(i32(pos.y), 1)));
   let ground = f32(BANDS) * (BASE + RELIEF * 0.5 * field(pt, sunbird.time));
   let raised = ground + HILL * hill * (1.3 - ground / f32(BANDS)) + ripple(pt, sunbird_texel(vec2i(0, 0))) + ripple(pt, sunbird_texel(vec2i(1, 0)));
   // a soft ceiling: what is pushed past the top crowds into rings instead of a flat plateau
   let f = clamp(CEILING - log(1.0 + exp(CEILING - raised)), 0.0, f32(BANDS) - 0.001);

   let e = round(f);
   let edge = clamp((f - e) / max(length(vec2f(dpdx(f), dpdy(f))), 1e-5) + 0.5, 0.0, 1.0);
   return vec4f(mix(band(i32(e) - 1), band(i32(e)), edge), 1.0);
}
