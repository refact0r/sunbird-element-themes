// Liquid marble: dense glossy bands of ultramarine, violet and magenta paint combed into folds, dragged by the pointer.
// The paint is poured in flat layers and combed by a series of sinusoidal shears, as in paper marbling, so bands
// stretch and fold without ever crossing. The state buffer holds how far the pointer has pushed the paint.

const UNIT = 300.0;
const BANDS = 24.0;
const SPREAD = 3.5;
const CELL_PX = 8.0;
const DRAG = 70.0;
const SWIRL = 5.0;
const SWIRL_SIZE = 140.0;
const RELAX = 0.35;

const TROUGH = vec3f(0.012, 0.006, 0.04);
const DEEP = vec3f(0.07, 0.03, 0.42);
const ROYAL = vec3f(0.12, 0.13, 0.93);
const VIOLET = vec3f(0.34, 0.09, 0.76);
const MAGENTA = vec3f(0.62, 0.08, 0.62);
const CYAN = vec3f(0.15, 0.72, 1.0);
const PINK = vec3f(1.0, 0.38, 0.8);
const LAVENDER = vec3f(0.62, 0.45, 1.0);

fn hash(n: f32) -> f32 {
   var p = fract(n * 0.1031);
   p *= p + 33.33;
   p *= p + p;
   return fract(p);
}

// a cheap sine, parabolic per half period, and its slope
fn wave(x: f32) -> f32 {
   let y = 2.0 * fract(x * 0.159155 + 0.5) - 1.0;
   return -4.0 * y * (1.0 - abs(y));
}

fn wave_slope(x: f32) -> f32 {
   let y = 2.0 * fract(x * 0.159155 + 0.5) - 1.0;
   return -1.27324 * (1.0 - 2.0 * abs(y));
}

struct Stirred {
   p: vec2f,
   jac: mat2x2f,
}

// each shear slides the paint along its wave fronts, large slow strokes first and finer ones after; the Jacobian
// rides along so band widths are known exactly per pixel, without the 2x2 blocks of fwidth
fn stir(p0: vec2f, t: f32) -> Stirred {
   let turn = mat2x2f(-0.7374, 0.6755, -0.6755, -0.7374);
   var p = p0;
   var jac = mat2x2f(1.0, 0.0, 0.0, 1.0);
   var dir = vec2f(0.921, 0.389);
   var freq = 2.0;
   for (var i = 0; i < 12; i++) {
      let fi = f32(i);
      let phase = fi * 1.7 + t * (0.06 + 0.016 * fi) * select(1.0, -1.0, i % 2 == 1);
      let amp = mix(1.7, 0.2, smoothstep(4.0, 11.0, fi)) / freq;
      let n = vec2f(-dir.y, dir.x);
      let x = freq * dot(dir, p) + phase;
      p += amp * n * wave(x);
      jac = (mat2x2f(1.0, 0.0, 0.0, 1.0) + amp * freq * wave_slope(x) * mat2x2f(n * dir.x, n * dir.y)) * jac;
      dir = turn * dir;
      freq *= 1.17;
   }
   return Stirred(p, jac);
}

fn rate() -> f32 {
   return clamp(60.0 * sunbird.time / max(sunbird.frame, 1.0), 0.5, 2.0);
}

// rounds as the half-float buffer will, so a still pointer reads as still
fn as_half(v: vec2f) -> vec2f {
   let step = exp2(floor(log2(max(abs(v), vec2f(1e-3)))) - 10.0);
   return round(v / step) * step;
}

// the buffer: texel 0,0 holds the pointer, 1,0 the last click, and from row 1 a grid of cells of CELL_PX
// pixels holding how far the paint there has been pushed, in points
fn cell_count() -> vec2f {
   return ceil(sunbird.resolution / CELL_PX);
}

fn pushed_at(px: vec2f) -> vec2f {
   let x = clamp(px / CELL_PX, vec2f(0.5), cell_count() - vec2f(0.5));
   return sunbird_buffer(x + vec2f(0.0, 1.0)).xy;
}

@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let q = vec2i(pos.xy);
   let dt = rate();
   let held = sunbird_texel(vec2i(0));
   let mouse = as_half(sunbird.mouse / sunbird.scale);
   var moved = (mouse - held.xy) / dt;
   if (mouse.x < -100.0 || held.x < -100.0 || (held.x == 0.0 && held.y == 0.0) || length(moved) > 150.0) {
      moved = vec2f(0.0);
   }
   let stroke = mix(held.zw, moved, 0.5);
   if (q.x == 0 && q.y == 0) {
      return vec4f(mouse, stroke);
   }
   let click = sunbird_texel(vec2i(1, 0));
   if (q.x == 1 && q.y == 0) {
      if (sunbird.frame < 1.5) {
         return vec4f(-1e4, -1e4, 100.0, 0.0);
      }
      if (sunbird.mouse_down > 0.5 && click.z > 0.3 && mouse.x > -100.0) {
         return vec4f(mouse, 0.0, (click.w + 1.0) % 999.0);
      }
      return vec4f(click.xy, min(click.z + dt / 60.0, 100.0), click.w);
   }
   let i = pos.xy - vec2f(0.0, 1.0);
   if (sunbird.frame < 1.5 || any(i < vec2f(0.0)) || any(i > cell_count())) {
      return vec4f(0.0);
   }
   // the pointer drags the paint near it, a click spins it; the push is carried along with the paint and fades
   let pt = i * CELL_PX / sunbird.scale;
   let near = pt - mouse;
   var vel = stroke * exp(-dot(near, near) / (DRAG * DRAG));
   let around = pt - click.xy;
   let turn = select(1.0, -1.0, click.w % 2.0 > 0.5);
   let spin = turn * SWIRL * 3.0 * exp(-3.0 * click.z) * exp(-dot(around, around) / (SWIRL_SIZE * SWIRL_SIZE)) / 60.0;
   vel = (vel + spin * vec2f(-around.y, around.x)) * dt;
   let pushed = (pushed_at((pt - vel) * sunbird.scale) + vel) * exp(-RELAX * dt / 60.0);
   return vec4f(pushed, 0.0, 1.0);
}

// one band of paint across its width, f from 0 to 1: a flat body that bulges a little, a dark seam at its edges
// and, on some bands, a thin bright line of a lighter tint
fn band(u: f32, fw: f32, mag: f32, vio: f32) -> vec3f {
   let c = floor(u);
   let f = u - c;
   let h1 = hash(c);
   let h2 = hash(c + 31.7);
   let h3 = hash(c + 57.1);
   let is_mag = step(h2, 0.09 * mag);
   let is_vio = step(h2, 0.09 * mag + 0.28 * vio) - is_mag;
   let base = mix(mix(DEEP, ROYAL, h1), VIOLET, is_vio) * (1.0 - is_mag) + MAGENTA * is_mag;
   let tint = mix(mix(CYAN, LAVENDER, is_vio), PINK, is_mag);
   let tube = f * (1.0 - f) * 4.0;
   let sw = 0.05 + 0.1 * h3;
   let seam = mix(1.0, smoothstep(0.0, max(sw, fw), min(f, 1.0 - f)), step(0.45, h3));
   let col = base * (0.6 + 0.6 * h1) * (0.7 + 0.3 * tube) * (0.4 + 0.6 * seam);
   let w = 0.04 + 0.05 * h1;
   let lw = max(w, fw);
   let gw = max(4.0 * w, fw);
   let d = abs(f - 0.15 - 0.7 * h3);
   let line = (smoothstep(lw, 0.0, d) * w / lw + 0.3 * smoothstep(gw, 0.0, d) * 4.0 * w / gw) * step(0.3, h1);
   let fwd = max(0.035, fw);
   let fine = smoothstep(fwd, 0.0, abs(f - 0.9 + 0.5 * h1)) * 0.035 / fwd * step(0.5, h3);
   return col + (line * (0.5 + 0.6 * h2) + fine * 0.5) * tint;
}

@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let t = sunbird.time;
   let pt = pos.xy / sunbird.scale;
   let pushed = pushed_at(pos.xy);
   let dpushed = mat2x2f(pushed_at(pos.xy + vec2f(CELL_PX, 0.0)) - pushed, pushed_at(pos.xy + vec2f(0.0, CELL_PX)) - pushed) * (sunbird.scale / CELL_PX);
   let squash = vec2f(0.55, 1.0) / UNIT;
   let stirred = stir((pt - pushed) * squash, t);
   let p = stirred.p;

   let layer = vec2f(0.25, 1.0);
   let v = dot(p, layer) + 0.012 * t;
   // bands crowd together and spread apart across the layers, so fine lines run beside wide ones
   let u = BANDS * v + SPREAD * wave(3.0 * v);
   // how v changes per point on screen, through the stirring, the squash and the push
   let gv = transpose(mat2x2f(1.0, 0.0, 0.0, 1.0) - dpushed) * (squash * (transpose(stirred.jac) * layer));
   let fw = max((BANDS + 3.0 * SPREAD * wave_slope(3.0 * v)) * (abs(gv.x) + abs(gv.y)) / sunbird.scale, 1e-4);

   let along = dot(p, vec2f(1.0, -0.25));
   let mag = 0.5 + 0.5 * wave(v * 1.3 + 1.4 * wave(along * 0.6 + 0.8) + 2.0);
   let vio = 0.5 + 0.5 * wave(v * 0.8 - 1.1 * wave(along * 0.45 + 2.6));
   let dark = smoothstep(0.72, 0.97, wave(v * 2.1 + 1.2 * wave(along * 0.7 + 4.0) + 1.0));

   // where a pixel straddles the edge between two bands, blend in the neighbour by how much of the pixel it covers
   let edge = round(u);
   let cover = clamp(0.5 + abs(u - edge) / fw, 0.5, 1.0);
   var filtered = band(u, fw, mag, vio);
   if (cover < 1.0) {
      filtered = mix(band(2.0 * edge - u, fw, mag, vio), filtered, cover);
   }
   let mean = mix(mix(DEEP, ROYAL, 0.5), VIOLET, 0.3 * vio) * 0.7 + 0.04 * CYAN;
   var col = mix(filtered, mean, smoothstep(0.3, 0.7, fw));

   // gloss: the surface rises and falls broadly with groups of bands, and each band bulges by an amount that
   // shrinks with it, so its highlight never gets thinner than the band can show
   let across = gv / max(length(gv), 1e-6);
   let broad = min(0.3 * UNIT * length(gv), 2.0) * wave(v * 4.0 + 0.5 * wave(along * 1.3) + 1.57);
   let bulge = 0.7 * (1.0 - 2.0 * fract(u)) * smoothstep(0.25, 0.1, fw);
   let slope = across * (broad + bulge);
   let n = normalize(vec3f(-slope, 1.0));
   let sheen = pow(max(dot(n, normalize(vec3f(-0.3, -0.5, 1.0))), 0.0), 30.0);
   col += sheen * vec3f(0.5, 0.6, 1.0) * 0.5;

   col = mix(col, TROUGH, dark * 0.85);
   return vec4f(col, 1.0);
}
