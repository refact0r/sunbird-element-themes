// Shallows: clear shallow water over pale sand, seen from above.
// A real wave simulation (damped wave equation on a height field) runs in the state
// pass on a grid of CELL-point cells kept in one corner of the feedback buffer, which
// also shades a slow swell and soft caustics on a coarse grid; main only samples and colours.

const CELL = 4.0;
const SPEED = 170.0;
const SETTLE = 3.0;
const LEVEL = 0.4;
const LIGHT = 2.0;
const FOCUS = 320.0;
const RIPPLE = 2.5;

const SAND = vec3f(0.95, 0.93, 0.85);
const ABSORB = vec3f(2.8, 0.5, 0.3);
const SCATTER = vec3f(0.0, 0.32, 0.42);
const SUN = vec3f(1.0, 0.99, 0.94);

fn hash(p: vec2f) -> f32 {
   return fract(sin(dot(p, vec2f(127.1, 311.7))) * 43758.5453);
}

fn noise(p: vec2f) -> f32 {
   let i = floor(p);
   let f = fract(p);
   let u = f * f * (3.0 - 2.0 * f);
   let a = mix(hash(i), hash(i + vec2f(1.0, 0.0)), u.x);
   let b = mix(hash(i + vec2f(0.0, 1.0)), hash(i + vec2f(1.0, 1.0)), u.x);
   return mix(a, b, u.y);
}

fn fbm(p0: vec2f) -> f32 {
   var p = p0;
   var sum = 0.0;
   var amp = 0.5;
   for (var i = 0; i < 4; i++) {
      sum += amp * noise(p);
      p = mat2x2f(1.6, 1.2, -1.2, 1.6) * p;
      amp *= 0.5;
   }
   return sum;
}

fn grid(cell: f32) -> vec2i {
   return vec2i(ceil(sunbird.resolution / (cell * sunbird.scale))) + 1;
}

fn texel(p: vec2i, n: vec2i) -> vec4f {
   return sunbird_texel(clamp(p, vec2i(0), n - 1));
}

fn sample(origin: vec2i, n: vec2i, g: vec2f) -> vec4f {
   return sunbird_buffer(vec2f(origin) + clamp(g, vec2f(0.5), vec2f(n) - 0.5));
}

fn blob(d: vec2f, r: f32) -> f32 {
   return exp(-dot(d, d) / (r * r));
}

fn splash(age: f32, rate: f32) -> f32 {
   return sin(rate * age) * smoothstep(0.0, 0.05, age) * (1.0 - smoothstep(2.0 / rate, 7.0 / rate, age));
}

// Layout of the buffer, in physical pixels. Top row of blocks on the CELL grid: the
// height field (h, velocity), its slope and curvature, the seabed (depth, sand, calm),
// then two texels of memory. Below them on the finer LIGHT grid: the shaded surface
// (slope, caustic light, sheen) that main only samples.
@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let n = grid(CELL);
   let ip = vec2i(pos.xy);
   if (ip.y >= n.y + 2) {
      let f = grid(LIGHT);
      let q = ip - vec2i(0, n.y + 2);
      if (any(q >= f)) { discard; }
      let p = (vec2f(q) + 0.5) * LIGHT;
      let ripple = RIPPLE * sample(vec2i(n.x + 2, 0), n, p / CELL).xyz / vec3f(CELL, CELL, CELL * CELL);
      let sea = sample(vec2i(2 * n.x + 4, 0), n, p / CELL);
      let wave = (0.35 + 0.55 * sea.z) * swell(p - FOCUS * ripple.xy, sunbird.time, sea.w);
      let curve = FOCUS * (wave[1] + vec3f(0.5 * ripple.zz, 0.0));
      let focus = (1.0 + curve.x) * (1.0 + curve.y) - curve.z * curve.z;
      return vec4f(wave[0].xy + ripple.xy, 1.3 / (abs(focus) + 0.3) - 1.0, dot(ripple.xy, vec2f(-0.6, -0.8)));
   }
   let block = ip.x / (n.x + 2);
   let q = vec2i(ip.x - block * (n.x + 2), ip.y);
   if (ip.y >= n.y || q.x >= n.x || block > 3 || (block == 3 && (ip.y > 0 || q.x > 1))) { discard; }

   if (block == 2) {
      let p = (vec2f(q) + 0.5) * CELL;
      let t = sunbird.time;
      return vec4f(seabed(p), smoothstep(0.2, 0.8, fbm(p / 520.0 + vec2f(0.03, 0.01) * t)), 6.0 * fbm(p / 340.0 - vec2f(0.01, 0.02) * t));
   }

   let memory = vec2i(3 * n.x + 6, 0);
   let mouse = sunbird.mouse / sunbird.scale;
   let m0 = sunbird_texel(memory);
   let m1 = sunbird_texel(memory + vec2i(1, 0));
   let tick = clamp(fract(fract(sunbird.time) - m1.z + 1.0), 1.0 / 250.0, 1.0 / 20.0);
   let dt = select(1.0 / 60.0, mix(m1.y, tick, 0.05), m1.y > 0.0);
   let press = select(select(0.0, min(m1.w + dt, 60.0), m1.w > 0.0), dt, sunbird.mouse_down > 0.5 && m1.x < 0.5);

   if (block == 3) {
      let hi = floor(mouse / 32.0) * 32.0;
      return select(vec4f(hi.x, mouse.x - hi.x, hi.y, mouse.y - hi.y), vec4f(sunbird.mouse_down, dt, fract(sunbird.time), press), q.x == 1);
   }

   let c = texel(q, n);
   let e = texel(q + vec2i(1, 0), n);
   let w = texel(q - vec2i(1, 0), n);
   let s = texel(q + vec2i(0, 1), n);
   let u = texel(q - vec2i(0, 1), n);
   let corners = texel(q + vec2i(1, 1), n).r + texel(q + vec2i(-1, 1), n).r
               + texel(q + vec2i(1, -1), n).r + texel(q + vec2i(-1, -1), n).r;
   let lap = (4.0 * (e.r + w.r + s.r + u.r) + corners - 20.0 * c.r) / 6.0;

   if (block == 1) {
      return vec4f(0.5 * (e.r - w.r), 0.5 * (s.r - u.r), lap, 0.0);
   }

   let p = (vec2f(q) + 0.5) * CELL;
   let k = min(pow(SPEED * dt / CELL, 2.0), 0.5);
   var v = c.g + k * lap + min(0.6 * dt, 0.01) * (e.g + w.g + s.g + u.g - 4.0 * c.g);
   v *= exp(-dt / SETTLE);
   var h = c.r * (1.0 - LEVEL * dt) + v;

   let last = vec2f(m0.x + m0.y, m0.z + m0.w);
   let size = sunbird.resolution / sunbird.scale;
   let inside = all(abs(mouse - 0.5 * size) < 0.5 * size + 40.0) && all(abs(last - 0.5 * size) < 0.5 * size + 40.0);
   let moved = distance(mouse, last);
   if (inside && moved < 400.0 && sunbird.frame > 1.0) {
      h += 0.35 * (blob(p - last, 28.0) - blob(p - mouse, 28.0));
   }
   if (press > 0.0) {
      h -= 11.0 * dt * splash(press, 16.0) * blob(p - mouse, 20.0);
   }

   let origin = vec2f(0.6 * size.x, size.y - 70.0);
   h -= 9.0 * dt * splash(sunbird.message, 10.0) * blob(p - origin, 30.0);

   let period = 3.7;
   let beat = floor(sunbird.time / period);
   let spot = vec2f(hash(vec2f(beat, 1.7)), hash(vec2f(beat, 8.3))) * size;
   h -= 7.0 * dt * splash(sunbird.time - beat * period, 9.0) * blob(p - spot, 32.0);

   return vec4f(clamp(h, -6.0, 6.0), clamp(v, -6.0, 6.0), 0.0, 1.0);
}

fn swell(p: vec2f, t: f32, drift: f32) -> mat2x3f {
   var out = mat2x3f(vec3f(0.0), vec3f(0.0));
   for (var i = 0; i < 7; i++) {
      let fi = f32(i);
      let a = fi * 2.39996 + 0.4;
      let len = 38.0 + 4.0 * fi;
      let k = 6.2832 / len;
      let dir = vec2f(cos(a), sin(a));
      let phase = k * dot(p, dir) - sqrt(k * 500.0) * t + fi * 1.7 + drift * (fi - 3.0);
      let amp = 0.26 / (k * k * FOCUS);
      out += amp * mat2x3f(vec3f(k * dir * cos(phase), 0.0), -k * k * sin(phase) * vec3f(dir.x * dir.x, dir.y * dir.y, dir.x * dir.y));
   }
   return out;
}

fn seabed(p: vec2f) -> vec2f {
   let q = p / 700.0;
   let depth = smoothstep(0.32, 0.68, fbm(q + 0.5 * vec2f(fbm(q * 1.7 + 4.0), fbm(q * 1.7 + 9.0))));
   let marks = fbm(p / 38.0 + vec2f(fbm(p / 210.0) * 3.0, 0.0));
   return vec2f(depth, marks);
}

@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let n = grid(CELL);
   let p = pos.xy / sunbird.scale;
   let surface = sample(vec2i(0, n.y + 2), grid(LIGHT), p / LIGHT);
   let bed = sample(vec2i(2 * n.x + 4, 0), n, (p - FOCUS * surface.xy) / CELL).xy;

   let water = exp(-ABSORB * (0.3 + 2.6 * bed.x));
   var col = SAND * (0.92 + 0.08 * bed.y) * water + SCATTER * (1.0 - water);
   col += clamp(surface.z, -0.2, 1.6) * (0.18 - 0.12 * bed.x) * (0.4 * col + 0.18 * SUN);
   col += SUN * (surface.w + 0.05 * smoothstep(0.02, 0.06, surface.w));
   col += (hash(pos.xy + fract(sunbird.time)) - 0.5) / 255.0;
   return vec4f(col, 1.0);
}
