// Ink in water: three inks bloom, curl and fold into each other over a deep night ground, stirred by currents, the pointer and falling drops.
// A real simulation in the state buffer: a compressible fluid with vorticity confinement on a 2 point grid
// (velocity in rg, density as pressure in b) carries three inks on a 1 point grid, one per channel, advected
// with clamped Catmull-Rom so filaments stay thin; main draws them with crisp antialiased edges.

const VEL_PX = 4.0;
const DYE_PX = 2.0;
const PRESSURE = 0.03;
const VISC = 0.1;
const CONFINE = 0.035;
const VIGOUR = 140.0;
const DROP_EVERY = 2.6;
const EDGE = 0.1;
const HALO = 0.12;
const RELIEF = 2.0;
const SHEEN = 0.25;

const GROUND_HIGH = vec3f(0.11, 0.04, 0.16);
const GROUND_LOW = vec3f(0.02, 0.02, 0.07);
// each ink from its thin edge to its dense core: tangerine, magenta, cobalt
const THIN = mat3x3f(vec3f(0.8, 0.2, 0.04), vec3f(0.55, 0.03, 0.28), vec3f(0.07, 0.12, 0.7));
const CORE = mat3x3f(vec3f(1.0, 0.6, 0.2), vec3f(1.0, 0.3, 0.5), vec3f(0.35, 0.52, 1.0));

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

// the buffer: texel 0,0 holds the pointer, velocity cell i lives in texel i + 1, ink cell j right of it
fn vel_count() -> vec2i {
   return vec2i(ceil(sunbird.resolution / VEL_PX));
}

fn ink_count() -> vec2i {
   return vec2i(ceil(sunbird.resolution / DYE_PX));
}

fn ink_origin() -> vec2i {
   return vec2i(vel_count().x + 2, 1);
}

fn vel_cell(i: vec2i) -> vec4f {
   return sunbird_texel(clamp(i, vec2i(0), vel_count() - vec2i(1)) + vec2i(1));
}

fn ink_cell(j: vec2i) -> vec4f {
   return sunbird_texel(clamp(j, vec2i(0), ink_count() - vec2i(1)) + ink_origin());
}

// velocity at x in velocity cells, centres at i + 0.5
fn vel_at(x: vec2f) -> vec4f {
   let q = x - vec2f(0.5);
   let i = vec2i(floor(q));
   let f = q - floor(q);
   return mix(mix(vel_cell(i), vel_cell(i + vec2i(1, 0)), f.x), mix(vel_cell(i + vec2i(0, 1)), vel_cell(i + vec2i(1, 1)), f.x), f.y);
}

fn catmull(t: f32) -> vec4f {
   let t2 = t * t;
   let t3 = t2 * t;
   return 0.5 * vec4f(-t3 + 2.0 * t2 - t, 3.0 * t3 - 5.0 * t2 + 2.0, -3.0 * t3 + 4.0 * t2 + t, t3 - t2);
}

// ink at x in ink cells, Catmull-Rom held within its nearest four cells so it neither smears nor rings
fn ink_at(x: vec2f) -> vec4f {
   let q = x - vec2f(0.5);
   let base = vec2i(floor(q)) - vec2i(1);
   let f = q - floor(q);
   let wx = catmull(f.x);
   let wy = catmull(f.y);
   var sum = vec4f(0.0);
   var lo = vec4f(1e4);
   var hi = vec4f(-1e4);
   for (var j = 0; j < 4; j++) {
      var row = vec4f(0.0);
      for (var i = 0; i < 4; i++) {
         let v = ink_cell(base + vec2i(i, j));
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

// the inks take turns
fn which(n: f32) -> vec3f {
   let k = n - 3.0 * floor(n / 3.0);
   return vec3f(f32(k < 0.5), f32(k > 0.5 && k < 1.5), f32(k > 1.5));
}

// a drop of ink age seconds after it touched the water at at: it lands as a ragged cloud and then blooms
// outward for a second, turning one way or the other: how much ink lands here, and the push it gives the water
fn drop(pt: vec2f, at: vec2f, age: f32, radius: f32, n: f32) -> vec3f {
   let d = (pt - at) / radius;
   if (dot(d, d) > 9.0 || age > 1.4) {
      return vec3f(0.0);
   }
   let lobes = noised(d * 1.6 + vec2f(n * 7.0, 1.0)).x;
   let here = exp(-dot(d, d)) * (0.2 + 1.6 * lobes);
   let lands = smoothstep(0.0, 0.1, age) * (1.0 - smoothstep(0.2, 0.4, age)) * here;
   let turn = sign(rand(n * 9.7 + 4.1) - 0.5) * (0.6 + 0.4 * rand(n * 2.3 + 6.1));
   let blooms = smoothstep(0.1, 0.3, age) * (1.0 - smoothstep(0.6, 1.4, age)) * here;
   return vec3f(lands, blooms * (0.8 * d + 0.6 * turn * vec2f(-d.y, d.x)));
}

struct Drops {
   ink: vec3f,
   push: vec2f,
}

// one drop falls somewhere every few seconds, and one wherever the pointer clicks
fn drops(pt: vec2f) -> Drops {
   let t = sunbird.time;
   let slot = floor(t / DROP_EVERY);
   let at = (vec2f(0.08, 0.1) + vec2f(0.84, 0.8) * vec2f(rand(slot * 3.1), rand(slot * 7.7 + 1.3))) * sunbird.resolution / sunbird.scale;
   let falls = drop(pt, at, t - slot * DROP_EVERY, 34.0 + 30.0 * rand(slot * 5.3 + 2.9), slot);
   let click = sunbird_texel(vec2i(1, 0));
   let pressed = drop(pt, click.xy, click.z, 44.0, click.w + 0.37);
   return Drops(which(slot) * falls.x + which(click.w) * 1.6 * pressed.x, falls.yz + 2.0 * pressed.yz);
}

// what is already in the water when the shader starts
fn seed(pt: vec2f, size: vec2f) -> vec3f {
   var ink = vec3f(0.0);
   for (var n = 0.0; n < 9.0; n += 1.0) {
      let at = (vec2f(0.1, 0.12) + vec2f(0.8, 0.76) * vec2f(rand(n * 4.3 + 0.7), rand(n * 6.1 + 2.2))) * size;
      let d = (pt - at) / (40.0 + 60.0 * rand(n * 3.7));
      let lobes = noised(d * 1.4 + vec2f(n * 5.0, 3.0)).x + 0.5 * noised(d * 3.1 + vec2f(2.0, n * 3.0)).x;
      ink += which(n) * exp(-dot(d, d)) * (1.6 * lobes - 0.2);
   }
   return max(ink, vec3f(0.0));
}

fn curl(i: vec2i) -> f32 {
   return 0.5 * (vel_cell(i + vec2i(1, 0)).y - vel_cell(i - vec2i(1, 0)).y - vel_cell(i + vec2i(0, 1)).x + vel_cell(i - vec2i(0, 1)).x);
}

fn rate() -> f32 {
   return clamp(60.0 * sunbird.time / max(sunbird.frame, 1.0), 0.5, 2.0);
}

fn step_velocity(i: vec2i, mouse: vec2f, stroke: vec2f) -> vec4f {
   let t = sunbird.time;
   let dt = rate();
   let cell = VEL_PX / sunbird.scale;
   let pt = (vec2f(i) + vec2f(0.5)) * cell;

   let here = vel_cell(i);
   let r = vel_cell(i + vec2i(1, 0));
   let l = vel_cell(i - vec2i(1, 0));
   let d = vel_cell(i + vec2i(0, 1));
   let u = vel_cell(i - vec2i(0, 1));
   let dx = 0.5 * (r - l);
   let dy = 0.5 * (d - u);
   let around = 0.25 * (r + l + d + u);

   // diffusion pulls the upstream value toward its neighbours, a blend that cannot ring when the flow is fast
   let upstream = vel_at(vec2f(i) + vec2f(0.5) - dt * here.xy);
   var density = mix(upstream.z, around.z, 0.4 * dt) - dt * (1.0 + here.z) * (dx.x + dy.y);
   var vel = mix(upstream.xy, around.xy, 4.0 * VISC * dt) - dt * PRESSURE * vec2f(dx.z, dy.z);

   let spin = dx.y - dy.x;
   let towards = vec2f(abs(curl(i + vec2i(1, 0))) - abs(curl(i - vec2i(1, 0))), abs(curl(i + vec2i(0, 1))) - abs(curl(i - vec2i(0, 1))));
   vel += dt * CONFINE * spin * vec2f(towards.y, -towards.x) / (length(towards) + 1e-4);

   vel += (current(pt, t) / cell - vel) * 0.006 * dt;
   vel += (stroke / cell - vel) * bloom(pt, mouse, 36.0) * 0.1 * dt;
   vel += drops(pt).push * 0.02 * dt;

   density *= 1.0 - 0.002 * dt;
   let speed = length(vel);
   if (speed > 1.0) {
      vel /= speed;
   }
   return vec4f(vel, clamp(density, -0.5, 1.0), 0.0);
}

fn step_ink(j: vec2i) -> vec4f {
   let dt = rate();
   let size = sunbird.resolution / sunbird.scale;
   let x = vec2f(j) + vec2f(0.5);
   let pt = x * DYE_PX / sunbird.scale;
   if (sunbird.frame < 1.5) {
      return vec4f(seed(pt, size), 0.0);
   }
   let vel = vel_at(x * DYE_PX / VEL_PX).xy * (VEL_PX / DYE_PX);
   var ink = ink_at(x - dt * vel).rgb;

   ink += drops(pt).ink * 0.05 * dt;

   ink *= 1.0 - 0.00015 * dt;
   return vec4f(clamp(ink, vec3f(0.0), vec3f(3.0)), 0.0);
}

@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let q = vec2i(pos.xy);
   let held = sunbird_texel(vec2i(0));
   let mouse = as_half(sunbird.mouse / sunbird.scale);
   var moved = (mouse - held.xy) / rate();
   if (mouse.x < -100.0 || held.x < -100.0 || (held.x == 0.0 && held.y == 0.0) || length(moved) > 120.0) {
      moved = vec2f(0.0);
   }
   let stroke = mix(held.zw, moved, 0.5);
   if (q.x == 0 && q.y == 0) {
      return vec4f(mouse, stroke);
   }
   // texel 1,0 holds the last click: where, how long ago, and how many there have been
   if (q.x == 1 && q.y == 0) {
      let click = sunbird_texel(q);
      if (sunbird.frame < 1.5) {
         return vec4f(-1e4, -1e4, 100.0, 0.0);
      }
      if (sunbird.mouse_down > 0.5 && click.z > 0.3 && mouse.x > -100.0) {
         return vec4f(mouse, 0.0, (click.w + 1.0) % 999.0);
      }
      return vec4f(click.xy, min(click.z + rate() / 60.0, 100.0), click.w);
   }
   let i = q - vec2i(1);
   if (all(i >= vec2i(0)) && all(i < vel_count())) {
      return step_velocity(i, mouse, stroke);
   }
   let j = q - ink_origin();
   if (all(j >= vec2i(0)) && all(j < ink_count())) {
      return step_ink(j);
   }
   return vec4f(0.0);
}

fn ink_px(p: vec2f) -> vec3f {
   let x = clamp(p / DYE_PX, vec2f(0.5), vec2f(ink_count()) - vec2f(0.5));
   return sunbird_buffer(vec2f(ink_origin()) + x).rgb;
}

// how thick the ink looks, saturating so dense cores read as smooth
fn thickness(p: vec2f) -> f32 {
   return 1.0 - exp(-2.0 * dot(ink_px(p), vec3f(1.0)));
}

@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let size = sunbird.resolution / sunbird.scale;
   let pt = pos.xy / sunbird.scale;
   let a = ink_px(pos.xy);
   let s = a.r + a.g + a.b;

   let depth = dot(pt / size, vec2f(0.35, 0.65)) + 0.4 * noised(pt / 600.0 + vec2f(0.011, -0.007) * sunbird.time).x;
   var c = mix(GROUND_HIGH, GROUND_LOW, smoothstep(0.2, 1.1, depth));

   let w = a * a * a * a + vec3f(1e-6);
   let share = w / (w.r + w.g + w.b);
   let thin = THIN * share;
   c = mix(c, thin, HALO * smoothstep(0.0, EDGE, s));

   let o = DYE_PX * 3.0;
   let slope = vec2f(thickness(pos.xy + vec2f(o, 0.0)) - thickness(pos.xy - vec2f(o, 0.0)), thickness(pos.xy + vec2f(0.0, o)) - thickness(pos.xy - vec2f(0.0, o)));
   let n = normalize(vec3f(-slope * RELIEF, 1.0));
   let shade = dot(n, normalize(vec3f(-0.5, -0.7, 0.6)));
   let sheen = pow(max(dot(n, normalize(vec3f(-0.3, -0.5, 1.0))), 0.0), 24.0);

   let edge = clamp((s - EDGE) / max(fwidth(s), 1e-3) + 0.5, 0.0, 1.0);
   let body = smoothstep(EDGE, 0.7, s);
   var ink = mix(thin, CORE * share, body);
   ink *= 0.75 + 0.45 * shade;
   ink += SHEEN * sheen * body;
   c = mix(c, ink, edge);

   c += (hash(pos.xy + fract(sunbird.time)) - 0.5) / 255.0;
   return vec4f(c, 1.0);
}
