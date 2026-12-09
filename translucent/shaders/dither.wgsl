// Dither: a glowing, flowing gradient printed in five inks as a crisp ordered dither, lit by the pointer; a click sends a ring through it.
// A smooth source (drifting glows through a slow domain warp and swirl) is mapped along a ramp of five
// colours (night, indigo, electric blue, violet, peach) and quantised cell by cell on a fixed grid of
// 3 point cells with an 8x8 Bayer threshold: the pattern never moves, only the thresholds. A tiny state
// pass eases the pointer, which lights and swells the source, and keeps the last click, which rings out.

const CELL = 3.0;
const SHARP = 1.4;
const RING_SPEED = 0.5;

// the ramp, dark to light: night, indigo, electric blue, violet, peach
fn ink(i: i32) -> vec3f {
   switch i {
      case 0: { return vec3f(0.027, 0.024, 0.065); }
      case 1: { return vec3f(0.12, 0.08, 0.36); }
      case 2: { return vec3f(0.15, 0.25, 0.9); }
      case 3: { return vec3f(0.62, 0.32, 1.0); }
      default: { return vec3f(1.0, 0.70, 0.56); }
   }
}

// texel 0,0: the pointer eased toward where it is, as an offset from the window centre in window heights
// (rg), how present it is (b), whether the button was down last frame (a); texel 1,0: the last click,
// where (rg), how long ago (b), and whether there has been one (a)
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
   let at = (sunbird.mouse - 0.5 * size) / size.y;
   let clicked = inside && sunbird.mouse_down > 0.5 && held.a < 0.5;
   if (q.x == 1) {
      let click = sunbird_texel(q);
      if (clicked) {
         return vec4f(at, 0.0, 1.0);
      }
      return vec4f(click.xy, min(click.z + dt, 100.0), click.a);
   }
   let aim = select(held.xy, at, inside);
   let follow = mix(held.xy, aim, 1.0 - exp(-3.0 * dt));
   let present = mix(held.z, select(0.0, 1.0, inside), 1.0 - exp(-2.0 * dt));
   return vec4f(follow, present, sunbird.mouse_down);
}

fn glow(q: vec2f, at: vec2f, radius: f32) -> f32 {
   let d = q - at;
   return exp(-dot(d, d) / (radius * radius));
}

// the smooth image, 0 to 1, at u in window heights from the centre
fn source(u: vec2f, t: f32) -> f32 {
   let pointer = sunbird_texel(vec2i(0));
   let click = sunbird_texel(vec2i(1, 0));

   let toward = u - pointer.xy;
   let near = glow(u, pointer.xy, 0.2) * pointer.z;
   var q = u - 0.4 * near * toward;

   q += 0.11 * vec2f(sin(2.3 * q.y + 0.31 * t) + 0.6 * sin(3.7 * q.y - 0.23 * t + 1.7), sin(2.1 * q.x - 0.27 * t + 0.4) + 0.6 * sin(3.3 * q.x + 0.19 * t + 2.9));
   q += 0.05 * vec2f(sin(4.9 * q.y + 1.3 * q.x + 0.37 * t), sin(5.3 * q.x - 1.1 * q.y - 0.41 * t));

   let eye = vec2f(0.25 * sin(0.13 * t), 0.15 * cos(0.11 * t));
   let r = q - eye;
   let a = 1.4 * sin(0.17 * t + 1.0) * exp(-dot(r, r) / 0.12);
   q = eye + vec2f(cos(a) * r.x - sin(a) * r.y, sin(a) * r.x + cos(a) * r.y);

   let ribbon = q.y - 0.16 * sin(1.6 * q.x + 0.21 * t) - 0.07 * sin(3.4 * q.x - 0.33 * t + 1.0) + 0.04;
   var v = 0.75 * exp(-ribbon * ribbon / 0.01) * (0.6 + 0.4 * sin(2.2 * q.x - 0.25 * t));
   v += 0.9 * glow(q, vec2f(-0.5 + 0.16 * sin(0.21 * t), 0.18 + 0.12 * cos(0.17 * t)), 0.28);
   v += 0.75 * glow(q, vec2f(0.45 + 0.2 * cos(0.15 * t + 1.0), -0.24 + 0.12 * sin(0.23 * t + 2.0)), 0.22);
   v += 0.55 * glow(q, vec2f(0.1 + 0.35 * sin(0.11 * t + 4.0), 0.32 * cos(0.19 * t + 0.5)), 0.15);
   v += 0.5 * glow(q, vec2f(-0.15 + 0.45 * cos(0.09 * t + 2.5), -0.36 + 0.08 * sin(0.27 * t)), 0.1);
   v = pow(1.0 - exp(-1.6 * v), 1.3);

   v += 0.5 * near * (1.0 - v);
   if (click.a > 0.5 && click.z < 6.0) {
      let d = length(u - click.xy) - RING_SPEED * click.z;
      v += 0.45 * exp(-d * d / 0.003) * exp(-0.6 * click.z);
   }
   // held below the top ink so peach stays a dotted highlight, never a flat field
   return clamp(v, 0.0, 0.88);
}

fn bayer(c: vec2i) -> f32 {
   let x = c.x & 7;
   let y = c.y & 7;
   let z = x ^ y;
   let k = ((z & 1) << 5u) | ((y & 1) << 4u) | ((z & 2) << 2u) | ((y & 2) << 1u) | ((z & 4) >> 1u) | ((y & 4) >> 2u);
   return (f32(k) + 0.5) / 64.0;
}

@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let size = sunbird.resolution / sunbird.scale;
   let pt = pos.xy / sunbird.scale;
   let cell = floor(pt / CELL);
   let v = source(((cell + 0.5) * CELL - 0.5 * size) / size.y, sunbird.time) * 4.0;
   let f = clamp(SHARP * (v - floor(v) - 0.5) + 0.5, 0.0, 1.0);
   return vec4f(ink(i32(floor(v)) + select(0, 1, f > bayer(vec2i(cell)))), 1.0);
}
