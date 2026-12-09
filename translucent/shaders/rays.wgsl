// Rays: a warp tunnel of violet, electric blue, cyan and white light shafts bursting from a white-hot blue star at the top edge, dusty and flickering; the fan swings after the pointer and a click sends a pulse down it.
// Three layers of angular cells around a source on the top edge: wide soft violet bands, medium violet and
// blue shafts, and thin crisp white and cyan streaks. Each cell is one ray with its own width, colour,
// reach and flicker, broken along its length by drifting value noise so it reads as light through dust.
// A small state pass eases the pointer, which drags the source and brightens the rays aimed at it, and
// times the last click.

const TAU = 6.2831853;
const PULSE_SPEED = 0.9;

fn hash(x: u32) -> u32 {
   var h = x * 747796405u + 2891336453u;
   h = ((h >> ((h >> 28u) + 4u)) ^ h) * 277803737u;
   return (h >> 22u) ^ h;
}

fn unit(h: u32) -> f32 {
   return f32(h & 0xffffu) / 65535.0;
}

fn noise(x: f32, seed: u32) -> f32 {
   let i = floor(x);
   let f = x - i;
   let a = unit(hash(seed ^ u32(i32(i))));
   let b = unit(hash(seed ^ u32(i32(i) + 1)));
   return mix(a, b, f * f * (3.0 - 2.0 * f));
}

// texel 0,0: the pointer eased toward where it is, as an offset from the window centre in window heights
// (rg), how present it is (b), whether the button was down last frame (a); texel 1,0: seconds since the
// last click (r), whether there has been one (g)
@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let q = vec2i(pos.xy);
   if (q.y > 0 || q.x > 1) {
      return vec4f(0.0);
   }
   let size = sunbird.resolution;
   let dt = clamp(sunbird.time / max(sunbird.frame, 1.0), 0.004, 0.05);
   let held = sunbird_texel(vec2i(0));
   let inside = sunbird.mouse.x > -100.0;
   if (q.x == 1) {
      let click = sunbird_texel(q);
      if (inside && sunbird.mouse_down > 0.5 && held.a < 0.5) {
         return vec4f(0.0, 1.0, 0.0, 1.0);
      }
      return vec4f(min(click.r + dt, 100.0), click.g, 0.0, 1.0);
   }
   let at = (sunbird.mouse - 0.5 * size) / size.y;
   let aim = select(held.xy, at, inside);
   let follow = mix(held.xy, aim, 1.0 - exp(-1.6 * dt));
   let present = mix(held.z, select(0.0, 1.0, inside), 1.0 - exp(-1.5 * dt));
   return vec4f(follow, present, sunbird.mouse_down);
}

const LAVENDER = vec3f(0.65, 0.0, 1.0);
const VIOLET = vec3f(0.38, 0.0, 1.0);
const BLUE = vec3f(0.1, 0.25, 1.0);
const CYAN = vec3f(0.2, 1.0, 0.96);
const WHITE = vec3f(1.0, 0.97, 1.0);

// a ray colour for layer k (0 wide, 1 medium, 2 thin) from a random h
fn hue(k: i32, h: f32) -> vec3f {
   if (k == 0) {
      return select(0.45 * LAVENDER, 0.6 * VIOLET, h > 0.5);
   }
   if (k == 1) {
      if (h < 0.35) {
         return 0.7 * LAVENDER;
      }
      return select(VIOLET, BLUE, h > 0.7);
   }
   return select(WHITE, CYAN, h > 0.5);
}

// one layer of n rays at angle a and distance r, e the width of a pixel in radians there; edge is how
// soft a ray is, as a share of its width
fn layer(k: i32, a: f32, r: f32, e: f32, t: f32, n: f32, spin: f32, wide: vec2f, edge: f32, gain: f32, density: f32, reach: f32) -> vec3f {
   let c = a / TAU * n + spin;
   let id = floor(c);
   let f = abs(c - id - 0.5);
   let seed = hash(u32(i32(id - n * floor(id / n))) + u32(k) * 7919u);
   let h1 = hash(seed);
   let h2 = hash(h1);
   if (unit(seed) > density) {
      return vec3f(0.0);
   }
   let w = mix(wide.x, wide.y, pow(unit(seed >> 16u), 1.5));
   let px = e * n / TAU;
   let cover = clamp((w - f) / max(px, edge * w) + 0.5, 0.0, 1.0) * min(1.0, 2.0 * w / px);
   let core = 1.0 - 0.4 * f / w;

   let s = 0.5 + 0.5 * sin(t * (0.4 + 0.9 * unit(h1)) + TAU * unit(h1 >> 16u));
   let flicker = 0.15 + 0.85 * smoothstep(0.1, 0.9, s);
   let fade = exp(-r / (reach * mix(0.5, 1.5, unit(h2))));
   let drift = r - t * 0.06 * (1.0 + unit(h2 >> 16u));
   let dust = 0.5 * noise(drift * (5.0 + 6.0 * unit(h1)), h2) + 0.5 * noise(drift * 23.0, h1);
   let spots = 0.2 + 1.1 * smoothstep(0.2, 0.85, dust);
   let bright = gain * (0.4 + 0.6 * unit(hash(h2))) * flicker * fade * spots;
   return hue(k, unit(hash(h2 + 1u))) * bright * cover * core;
}

@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let size = sunbird.resolution / sunbird.scale;
   let u = (pos.xy / sunbird.scale - 0.5 * size) / size.y;
   let t = sunbird.time;
   let pointer = sunbird_texel(vec2i(0));
   let click = sunbird_texel(vec2i(1, 0));

   let src = vec2f(0.03 * sin(0.07 * t), -0.49) + pointer.z * vec2f(0.14 * pointer.x, 0.03 * pointer.y);
   let d = u - src;
   let r = length(d);
   let a = atan2(d.x, d.y);
   let e = 1.0 / (sunbird.scale * size.y * r);

   let breathe = 1.0 + 0.12 * sin(0.23 * t);
   let sway = 0.025 * sin(0.09 * t);
   var rays = layer(0, a, r, e, t, 56.0, 0.004 * t + sway * 56.0 / TAU, vec2f(0.22, 0.48), 0.9, 1.0, 1.0, 1.1 * breathe);
   rays += layer(1, a, r, e, t, 160.0, -0.006 * t + sway * 160.0 / TAU, vec2f(0.08, 0.36), 0.35, 1.0, 0.9, 1.0 * breathe);
   rays += layer(2, a, r, e, t, 380.0, 0.009 * t + sway * 380.0 / TAU, vec2f(0.05, 0.16), 0.0, 1.7, 0.6, 0.8 * breathe);

   let bundle = smoothstep(-0.8, 0.9, sin(5.0 * a + 0.11 * t) * sin(3.1 * a - 0.07 * t + 1.0) + 0.35 * sin(9.0 * a + 0.05 * t));
   rays *= 0.55 + 0.9 * bundle;

   let toward = pointer.xy - src;
   let off = a - atan2(toward.x, toward.y);
   rays *= 1.0 + 0.4 * pointer.z * exp(-off * off / 0.02);

   var pulse = 0.0;
   if (click.g > 0.5 && click.r < 6.0) {
      let front = (r - 0.1 - PULSE_SPEED * click.r) / 0.07;
      pulse = exp(-front * front) * exp(-0.4 * click.r) + 0.35 * exp(-3.0 * click.r);
   }
   rays *= 1.0 + 2.5 * pulse;

   let glow = (1.0 + 0.6 * pulse) * (WHITE * 1.6 * exp(-r / 0.025) + vec3f(0.04, 0.06, 1.0) * 1.3 * exp(-r / 0.2) + VIOLET * 0.25 * exp(-r / 0.5));
   let c = 1.0 - exp(-(rays + glow));
   return vec4f(c, 1.0);
}
