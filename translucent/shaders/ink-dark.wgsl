// Ink in deep water: Midnight teal ink blooming and curling through dark navy water.
// A real simulation: a single-buffer compressible fluid with vorticity confinement (velocity in rg,
// density as pressure in b, ink in a), self-advected semi-Lagrangian on a 3 point grid kept in the
// corner of the state buffer, stirred by slow curl-noise currents, the pointer and falling ink drops.

const CELL = 3.0;
const PRESSURE = 0.03;
const VISC = 0.1;
const CONFINE = 0.08;
const VIGOUR = 140.0;
const DROP_EVERY = 3.5;
const LIGHT = 0.18;

const SHALLOW = vec3f(0.05, 0.10, 0.22);
const DEEP = vec3f(0.02, 0.05, 0.13);
const INK_THIN = vec3f(0.10, 0.32, 0.42);
const INK_DEEP = vec3f(0.30, 0.72, 0.80);

fn hash(p: vec2f) -> f32 {
   return fract(sin(dot(p, vec2f(127.1, 311.7))) * 43758.5453);
}

fn rand(n: f32) -> f32 {
   return fract(sin(n * 78.233 + 12.9898) * 43758.5453);
}

// rounds as the half-float buffer will, so a still pointer reads as still
fn as_half(v: vec2f) -> vec2f {
   let step = exp2(floor(log2(max(abs(v), vec2f(1e-3)))) - 10.0);
   return round(v / step) * step;
}

// value noise with its gradient
fn noised(p: vec2f) -> vec3f {
   let i = floor(p);
   let f = fract(p);
   let u = f * f * (3.0 - 2.0 * f);
   let du = 6.0 * f * (1.0 - f);
   let a = hash(i);
   let b = hash(i + vec2f(1.0, 0.0));
   let c = hash(i + vec2f(0.0, 1.0));
   let d = hash(i + vec2f(1.0, 1.0));
   let k = a - b - c + d;
   return vec3f(a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y, du * vec2f(b - a + k * u.y, c - a + k * u.x));
}

// the grid: cell i lives in texel i + 1, texel 0,0 holds the pointer
fn grid_last() -> vec2i {
   return vec2i(ceil(sunbird.resolution / (CELL * sunbird.scale))) + vec2i(1);
}

fn cell(q: vec2i) -> vec4f {
   return sunbird_texel(clamp(q, vec2i(1), grid_last()));
}

fn bilinear(x: vec2f) -> vec4f {
   let q = x - vec2f(0.5);
   let i = vec2i(floor(q));
   let f = q - floor(q);
   return mix(mix(cell(i), cell(i + vec2i(1, 0)), f.x), mix(cell(i + vec2i(0, 1)), cell(i + vec2i(1, 1)), f.x), f.y);
}

// ink carried with Catmull-Rom interpolation, held within its nearest four cells,
// so the coarse grid does not smear it into haze
fn sharp(x: vec2f) -> f32 {
   let q = x - vec2f(0.5);
   let base = vec2i(floor(q)) - vec2i(1);
   let f = q - floor(q);
   let wx = catmull(f.x);
   let wy = catmull(f.y);
   var sum = 0.0;
   var lo = 1e4;
   var hi = -1e4;
   for (var j = 0; j < 4; j++) {
      var row = 0.0;
      for (var i = 0; i < 4; i++) {
         let v = cell(base + vec2i(i, j)).w;
         row += wx[i] * v;
         if ((i == 1 || i == 2) && (j == 1 || j == 2)) {
            lo = min(lo, v);
            hi = max(hi, v);
         }
      }
      sum += wy[j] * row;
   }
   return clamp(sum, lo, hi);
}

fn catmull(t: f32) -> vec4f {
   let t2 = t * t;
   let t3 = t2 * t;
   return 0.5 * vec4f(-t3 + 2.0 * t2 - t, 3.0 * t3 - 5.0 * t2 + 2.0, -3.0 * t3 + 4.0 * t2 + t, t3 - t2);
}

fn bloom(pt: vec2f, at: vec2f, radius: f32) -> f32 {
   let d = pt - at;
   return exp(-dot(d, d) / (radius * radius));
}

// slow currents, the curl of three drifting noise layers, in points per 60 Hz frame
fn current(pt: vec2f, t: f32) -> vec2f {
   let a = noised(pt / 420.0 + vec2f(0.021, 0.013) * t);
   let b = noised(pt / 200.0 + vec2f(-0.027, 0.033) * t + vec2f(7.3, 1.9));
   let c = noised(pt / 95.0 + vec2f(0.041, -0.036) * t + vec2f(3.1, 8.6));
   let g = a.yz / 420.0 + 0.5 * b.yz / 200.0 + 0.35 * c.yz / 95.0;
   return vec2f(g.y, -g.x) * VIGOUR;
}

// a dilute ink drop that falls somewhere every few seconds, lands as a ragged cloud and then blooms
// outward for a second, turning one way or the other: how much ink lands here, and the push it gives the water
fn drop(pt: vec2f, t: f32, size: vec2f) -> vec3f {
   let slot = floor(t / DROP_EVERY);
   let age = t - slot * DROP_EVERY;
   let at = (vec2f(0.08, 0.1) + vec2f(0.84, 0.8) * vec2f(rand(slot * 3.1), rand(slot * 7.7 + 1.3))) * size;
   let radius = 28.0 + 20.0 * rand(slot * 5.3 + 2.9);
   let d = (pt - at) / radius;
   let lobes = noised(d * 1.6 + vec2f(slot * 7.0, 1.0)).x;
   let here = exp(-dot(d, d)) * (0.2 + 1.6 * lobes);
   let lands = smoothstep(0.0, 0.1, age) * (1.0 - smoothstep(0.2, 0.4, age)) * here;
   let turn = sign(rand(slot * 9.7 + 4.1) - 0.5) * (0.6 + 0.4 * rand(slot * 2.3 + 6.1));
   let blooms = smoothstep(0.1, 0.3, age) * (1.0 - smoothstep(0.6, 1.4, age)) * here;
   return vec3f(lands, blooms * (0.8 * d + 0.6 * turn * vec2f(-d.y, d.x)));
}

fn curl(q: vec2i) -> f32 {
   return 0.5 * (cell(q + vec2i(1, 0)).y - cell(q - vec2i(1, 0)).y - cell(q + vec2i(0, 1)).x + cell(q - vec2i(0, 1)).x);
}

@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let q = vec2i(pos.xy);
   let last = grid_last();
   if (q.y > last.y || q.x > 2 * last.x + 1) {
      return vec4f(0.0);
   }
   if (q.y >= 1 && q.x > last.x + 1) {
      return look(q - vec2i(last.x + 1, 0));
   }
   let t = sunbird.time;
   let rate = clamp(60.0 * t / max(sunbird.frame, 1.0), 0.5, 2.0);

   let held = sunbird_texel(vec2i(0));
   let mouse = as_half(sunbird.mouse / sunbird.scale);
   var moved = (mouse - held.xy) / rate;
   if (mouse.x < -100.0 || held.x < -100.0 || (held.x == 0.0 && held.y == 0.0) || length(moved) > 120.0) {
      moved = vec2f(0.0);
   }
   let stroke = mix(held.zw, moved, 0.5);
   if (q.x == 0 && q.y == 0) {
      return vec4f(mouse, stroke);
   }
   if (any(q < vec2i(1)) || q.x > last.x) {
      return vec4f(0.0);
   }
   let pt = (pos.xy - vec2f(1.0)) * CELL;

   let here = cell(q);
   let r = cell(q + vec2i(1, 0));
   let l = cell(q - vec2i(1, 0));
   let d = cell(q + vec2i(0, 1));
   let u = cell(q - vec2i(0, 1));
   let dx = 0.5 * (r - l);
   let dy = 0.5 * (d - u);
   let around = 0.25 * (r + l + d + u);

   // diffusion pulls the upstream value toward its neighbours, a blend that cannot ring when the flow is fast
   let back = pos.xy - rate * here.xy;
   let upstream = bilinear(back);
   var density = mix(upstream.z, around.z, 0.4 * rate) - rate * (1.0 + here.z) * (dx.x + dy.y);
   var vel = mix(upstream.xy, around.xy, 4.0 * VISC * rate) - rate * PRESSURE * vec2f(dx.z, dy.z);
   var ink = mix(sharp(back), around.w, 0.08 * rate);

   let spin = dx.y - dy.x;
   let towards = vec2f(abs(curl(q + vec2i(1, 0))) - abs(curl(q - vec2i(1, 0))), abs(curl(q + vec2i(0, 1))) - abs(curl(q - vec2i(0, 1))));
   vel += rate * CONFINE * spin * vec2f(towards.y, -towards.x) / (length(towards) + 1e-4);

   vel += (current(pt, t) / CELL - vel) * 0.006 * rate;
   vel += (stroke / CELL - vel) * bloom(pt, mouse, 36.0) * 0.1 * rate;

   let size = sunbird.resolution / sunbird.scale;
   let fall = drop(pt, t, size);
   ink += fall.x * 0.05 * rate;
   vel += fall.yz * 0.02 * rate;

   let click = sunbird.mouse_down * bloom(pt, mouse, 22.0);
   ink += click * 0.08 * rate;
   density += click * 0.03 * rate;

   ink *= 1.0 - 0.0004 * rate;
   density *= 1.0 - 0.002 * rate;
   let speed = length(vel);
   if (speed > 1.0) {
      vel /= speed;
   }
   return vec4f(vel, clamp(density, -0.5, 1.0), clamp(ink, 0.0, 1.0));
}

// the colour of one cell, from its smoothed 3x3 neighbourhood: kept in a second block right of the
// grid so main only blends four texels
fn look(q: vec2i) -> vec4f {
   var ink = 0.0;
   var slope = vec2f(0.0);
   var swell = vec2f(0.0);
   for (var j = -1; j <= 1; j++) {
      for (var i = -1; i <= 1; i++) {
         let v = cell(q + vec2i(i, j)).zw;
         let side = vec2f(f32(2 - abs(i)), f32(2 - abs(j)));
         ink += side.x * side.y * v.y;
         slope += vec2f(f32(i) * side.y, f32(j) * side.x) * v.y;
         swell += vec2f(f32(i) * side.y, f32(j) * side.x) * v.x;
      }
   }
   ink /= 16.0;
   slope /= 8.0;
   swell /= 8.0;

   let pt = (vec2f(q) - vec2f(0.5)) * CELL;
   let size = sunbird.resolution / sunbird.scale;
   let depth = 0.5 * dot(pt / size, vec2f(0.45, 0.55)) + 0.5 * noised(pt / 700.0 + vec2f(0.011, -0.007) * sunbird.time).x;
   var c = mix(SHALLOW, DEEP, smoothstep(0.2, 1.0, depth));
   let k = 1.0 - exp(-1.6 * ink);
   c = mix(c, INK_THIN, 0.6 * smoothstep(0.0, 0.3, k));
   c = mix(c, INK_DEEP, 0.85 * smoothstep(0.25, 0.95, k));
   c += 0.06 * clamp(slope.x - slope.y, -0.5, 0.5) + LIGHT * clamp(swell.y - swell.x, -0.1, 0.1);
   return vec4f(c, 1.0);
}

fn colour(q: vec2i, last: vec2i) -> vec3f {
   return sunbird_texel(clamp(q, vec2i(1), last) + vec2i(last.x + 1, 0)).rgb;
}

@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let last = grid_last();
   let x = pos.xy / sunbird.scale / CELL + vec2f(0.5);
   let i = vec2i(floor(x));
   let f = fract(x);
   var c = mix(mix(colour(i, last), colour(i + vec2i(1, 0), last), f.x), mix(colour(i + vec2i(0, 1), last), colour(i + vec2i(1, 1), last), f.x), f.y);
   c += (hash(pos.xy + fract(sunbird.time)) - 0.5) / 255.0;
   return vec4f(c, 1.0);
}
