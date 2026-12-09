// Strata: a cobalt and coral dawn of stacked ridges under a banded sun, drifting in parallax with the pointer; a click sends a ripple through the hills.

const LAYERS = 7;
const RIPPLE_SPEED = 0.55;

const SKY_TOP = vec3f(0.04, 0.08, 0.22);
const SKY_MID = vec3f(0.13, 0.26, 0.55);
const SKY_LOW = vec3f(0.90, 0.48, 0.48);
const HORIZON = vec3f(0.99, 0.76, 0.42);
const SUN = vec3f(1.00, 0.93, 0.74);
const MIST = vec3f(0.75, 0.80, 0.98);
const RIM = vec3f(1.00, 0.66, 0.45);

fn hash(p: vec2f) -> f32 {
   return fract(sin(dot(p, vec2f(127.1, 311.7))) * 43758.5453);
}

// row 0: the pointer, eased, as an offset from the window centre in window heights (rg), whether the
// button was down last frame (b), and the age of the last click plus one, 0 before any (a); texel 1,0
// holds where that click was. Rows 1 to LAYERS: each ridge, one texel per pixel column, as its
// height above its resting line (kept small for the half floats) and its slope.
@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let q = vec2i(pos.xy);
   let held = sunbird_texel(vec2i(0));
   if (q.y > LAYERS) {
      return vec4f(0.0);
   }
   if (q.y > 0) {
      return skyline(pos.x / sunbird.resolution.y, q.y - 1, held);
   }
   if (q.x > 1) {
      return vec4f(0.0);
   }
   let size = sunbird.resolution;
   let dt = clamp(sunbird.time / max(sunbird.frame, 1.0), 0.004, 0.05);
   var aim = (sunbird.mouse - 0.5 * size) / size.y;
   if (sunbird.mouse.x < -100.0) {
      aim = vec2f(0.0);
   }
   let clicked = sunbird.mouse_down > 0.5 && held.b < 0.5;
   if (q.x == 1) {
      if (clicked) {
         return vec4f(sunbird.mouse / size.y, 0.0, 1.0);
      }
      return sunbird_texel(vec2i(1, 0));
   }
   var age = held.a;
   if (clicked) {
      age = 1.0;
   } else if (age > 0.0) {
      age = select(age + dt, 0.0, age > 30.0);
   }
   return vec4f(mix(held.rg, aim, 1.0 - exp(-2.5 * dt)), sunbird.mouse_down, age);
}

fn rest(depth: f32) -> f32 {
   return mix(0.47, 0.86, pow(depth, 0.85));
}

// how far ridge i rises above its resting line at x, in window heights
fn ridge(x: f32, i: f32) -> f32 {
   let s = hash(vec2f(i, 3.7)) * 40.0;
   let depth = i / f32(LAYERS - 1);
   let f = mix(3.4, 2.4, depth);
   let w = sin(x * f * 0.6 + s);
   let peak = 1.0 - sqrt(w * w + 0.004);
   let roll = 0.6 * sin(x * f + s * 1.3) + 0.28 * sin(x * f * 2.3 + s * 0.7) + 0.12 * sin(x * f * 5.1 + s * 2.1);
   let shape = mix(1.6 * peak - 0.5 + 0.3 * roll, roll, smoothstep(0.2, 0.7, depth));
   return -mix(0.11, 0.075, depth) * shape;
}

// the ridge drifts, slides with the pointer and carries the ripple of the last click outward
fn skyline(u: f32, i: i32, held: vec4f) -> vec4f {
   let fi = f32(i);
   let depth = fi / f32(LAYERS - 1);
   let x = u + sunbird.time * mix(0.004, 0.022, depth * depth) + held.r * mix(0.012, 0.07, depth);
   let base = ridge(x, fi);
   var lift = base + held.g * mix(0.004, 0.03, depth);
   let age = held.a - 1.0;
   if (age >= 0.0) {
      let click = sunbird_texel(vec2i(1, 0)).xy;
      let d = abs(u - click.x) + 0.4 * abs(rest(depth) + lift - click.y) - RIPPLE_SPEED * age;
      lift += 0.035 * (0.4 + depth) * sin(d * 24.0) * exp(-d * d / 0.01) * exp(-age);
   }
   return vec4f(lift, (ridge(x + 0.004, fi) - base) / 0.004, 0.0, 1.0);
}

// far to near: coral, dusty rose, periwinkle, cobalt, ultramarine, navy, night
fn tone(i: i32) -> vec3f {
   switch i {
      case 0: { return vec3f(0.98, 0.64, 0.50); }
      case 1: { return vec3f(0.82, 0.48, 0.62); }
      case 2: { return vec3f(0.47, 0.43, 0.78); }
      case 3: { return vec3f(0.27, 0.34, 0.72); }
      case 4: { return vec3f(0.15, 0.23, 0.56); }
      case 5: { return vec3f(0.08, 0.14, 0.38); }
      default: { return vec3f(0.04, 0.07, 0.21); }
   }
}

fn sky(uv: vec2f, sun: vec2f, warmth: f32, t: f32, look: vec2f, aa: f32) -> vec3f {
   var c = mix(SKY_TOP, SKY_MID, smoothstep(0.0, 0.32, uv.y));
   c = mix(c, SKY_LOW, smoothstep(0.25, 0.5, uv.y));
   c = mix(c, HORIZON, smoothstep(0.42, 0.58, uv.y) * (0.6 + 0.4 * warmth));
   let glow = exp(-distance(uv * vec2f(1.0, 1.6), sun * vec2f(1.0, 1.6)) / (0.22 + 0.05 * warmth));
   let swell = fract(t * 0.08);
   c = mix(c, mix(HORIZON, SUN, 0.4), 0.55 * max(floor(glow * 6.0 + swell) - swell, 0.0) / 6.0);
   c = mix(c, SUN, 1.0 - smoothstep(0.055 - aa, 0.055 + aa, distance(uv, sun)));

   let near_sun = exp(-abs(uv.x - sun.x) * 2.0);
   for (var k = 0; k < 5; k++) {
      let fk = f32(k);
      let cy = 0.07 + 0.075 * fk + 0.01 * sin(t * 0.2 + fk);
      if (abs(uv.y - cy) > 0.03) {
         continue;
      }
      let period = 1.3 + 0.4 * hash(vec2f(fk, 1.1));
      let cx = uv.x + t * (0.010 + 0.006 * fk) + period * hash(vec2f(fk, 2.3)) + look.x * 0.01;
      let along = (fract(cx / period) - 0.5) * period / (0.25 + 0.2 * hash(vec2f(fk, 4.9)));
      let th = (0.016 + 0.014 * hash(vec2f(fk, 6.1))) * (1.0 - along * along);
      if (th <= 0.0) {
         continue;
      }
      let inside = smoothstep(cy - th - aa, cy - th + aa, uv.y) * (1.0 - smoothstep(cy + 0.3 * th - aa, cy + 0.3 * th + aa, uv.y));
      let lip = smoothstep(cy - 0.1 * th - aa, cy - 0.1 * th + aa, uv.y);
      let body = mix(c, mix(SKY_MID, SKY_LOW, 0.3 + 0.15 * fk), 0.55);
      let lit = mix(body, mix(SKY_LOW, HORIZON, near_sun), 0.35 + 0.4 * near_sun);
      c = mix(c, mix(body, lit, lip), inside);
   }
   return c;
}

// drawn near to far, stopping once a layer hides everything behind it
@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let t = sunbird.time;
   let h = sunbird.resolution.y;
   let uv = pos.xy / h;
   let aa = 0.75 / h;
   let look = sunbird_texel(vec2i(0)).rg;
   let sun = vec2f(0.64 * sunbird.resolution.x / h + 0.05 * sin(t * 0.031), 0.40 + 0.045 * sin(t * 0.047)) - look * 0.02;
   let warmth = 0.5 + 0.5 * sin(t * 0.07);

   var c = vec3f(0.0);
   var keep = 1.0;
   for (var i = LAYERS - 1; i >= 0 && keep > 0.002; i--) {
      if (i == 2) {
         let mist = 0.64 + 0.012 * sin(uv.x * 7.0 - t * 0.35) + 0.006 * sin(uv.x * 19.0 + t * 0.5) + 0.01 * sin(t * 0.21);
         let m = 0.28 * smoothstep(mist - aa, mist + aa, uv.y) * (1.0 - smoothstep(0.0, 0.12, uv.y - mist));
         c += keep * m * MIST;
         keep *= 1.0 - m;
      }
      let depth = f32(i) / f32(LAYERS - 1);
      let edge = sunbird_texel(vec2i(i32(pos.x), i + 1)).xy;
      let top = rest(depth) + edge.x;
      let below = uv.y - top;
      let cover = smoothstep(-aa, aa, below);
      if (cover <= 0.0) {
         continue;
      }
      var col = mix(tone(i), tone(i + 1), 0.6 * smoothstep(0.0, 0.22, below));
      if (below < 0.12) {
         let facing = smoothstep(0.0, 0.8, -edge.y * sign(sun.x - uv.x)) * exp(-below * 45.0);
         col = mix(col, RIM, (0.35 - 0.25 * depth) * facing * (0.6 + 0.4 * warmth));
      }
      col = mix(col, HORIZON, 0.3 * exp(-distance(uv, sun) * 3.0) * (1.0 - depth));
      c += keep * cover * col;
      keep *= 1.0 - cover;
   }
   if (keep > 0.002) {
      c += keep * sky(uv, sun, warmth, t, look, aa);
   }

   c += (hash(pos.xy + fract(t)) - 0.5) / 255.0;
   return vec4f(c, 1.0);
}
