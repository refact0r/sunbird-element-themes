// Folds: ribbons of saturated colour that twist, overlap and slide over a dark ground, bent by the pointer.
// Seven sheets, back to front, each a band around a wandering centre line whose width is its twist seen
// from above: where a ribbon turns past edge-on it pinches to a fold and shows its darker back. Every
// sheet casts a soft shadow on those below. A tiny state pass keeps a damped spring per sheet, so the
// pointer presses and flicks the sheet under it, and a click sends a wave along every ribbon.

const N = 7;
const BEND_REACH = 210.0;
const SHADOW = vec2f(10.0, 26.0);
const LIGHT = vec3f(-0.42, -0.62, 0.66);
const WAVE_SPEED = 620.0;

const GROUND_TOP = vec3f(0.040, 0.040, 0.130);
const GROUND_LOW = vec3f(0.090, 0.025, 0.095);

const DEEP = vec3f(0.06, 0.10, 0.55);
const VIOLET = vec3f(0.38, 0.12, 0.80);
const MAGENTA = vec3f(0.88, 0.10, 0.52);
const ORANGE = vec3f(1.00, 0.32, 0.12);
const AMBER = vec3f(1.00, 0.62, 0.16);

struct Sheet {
   dir: vec2f,
   offset: f32,
   width: f32,
   amp: f32,
   freq: f32,
   speed: f32,
   twist: f32,
   phase: f32,
}

// back to front
const SHEETS = array<Sheet, N>(
   Sheet(vec2f(0.905, -0.426), -585.0, 164.0, 115.0, 0.00210, 0.140, 1.97, 0.00),
   Sheet(vec2f(0.957, -0.289), -390.0, 177.0, 123.0, 0.00184, -0.188, 1.17, 1.31),
   Sheet(vec2f(0.832, -0.555), -195.0, 136.0, 99.0, 0.00255, 0.166, 0.79, 2.62),
   Sheet(vec2f(0.906, -0.423), 0.0, 134.0, 138.0, 0.00160, -0.106, 2.10, 3.93),
   Sheet(vec2f(0.957, -0.290), 195.0, 176.0, 86.0, 0.00249, 0.096, 0.74, 5.24),
   Sheet(vec2f(0.831, -0.556), 390.0, 167.0, 148.0, 0.00193, -0.151, 1.25, 6.55),
   Sheet(vec2f(0.907, -0.421), 585.0, 127.0, 80.0, 0.00200, 0.190, 1.93, 7.86),
);

// the palette, from the back sheet to the front one
fn ramp(k: f32) -> vec3f {
   let x = clamp(k, 0.0, 1.0) * 4.0;
   var c = mix(DEEP, VIOLET, smoothstep(0.0, 1.0, x));
   c = mix(c, MAGENTA, smoothstep(1.0, 2.0, x));
   c = mix(c, ORANGE, smoothstep(2.0, 3.0, x));
   return mix(c, AMBER, smoothstep(3.0, 4.0, x));
}

fn hash(p: vec2f) -> f32 {
   return fract(sin(dot(p, vec2f(127.1, 311.7))) * 43758.5453);
}

// rounds as the half-float buffer will, so a still pointer reads as still
fn as_half(v: vec2f) -> vec2f {
   let step = exp2(floor(log2(max(abs(v), vec2f(1e-3)))) - 10.0);
   return round(v / step) * step;
}

fn perp(d: vec2f) -> vec2f {
   return vec2f(-d.y, d.x);
}

struct Hit {
   along: f32,
   across: f32,
   dist: f32,
   half_width: f32,
   twist: f32,
}

// where p (points from the window centre) sits on sheet i. State texel i+1 holds its spring
// (bend, bend speed, tilt, tilt speed), the row below where along the sheet it was last touched,
// and texel 0,1 the last click (where, how long ago)
fn locate(i: i32, p: vec2f, t: f32, click: vec4f) -> Hit {
   let s = SHEETS[i];
   let x = dot(p, s.dir);
   let y = dot(p, perp(s.dir));
   let spring = sunbird_texel(vec2i(i + 1, 0));
   let k = (x - sunbird_texel(vec2i(i + 1, 1)).x) / BEND_REACH;
   let reach = exp(-k * k);

   let a = x * s.freq + s.speed * t + s.phase;
   let b = x * s.freq * 2.3 - 0.7 * s.speed * t + 2.0 * s.phase;
   var centre = s.offset + 30.0 * sin(0.07 * t + s.phase) + s.amp * (sin(a) + 0.35 * sin(b)) + spring.x * reach;
   var slope = s.amp * s.freq * (cos(a) + 0.8 * cos(b)) - 2.0 * spring.x * reach * k / BEND_REACH;
   var twist = s.twist * sin(x * 0.0019 + 0.11 * t + 1.7 * s.phase) + 0.35 + spring.z * reach;

   // a click sends a wave both ways along every ribbon, weaker on those far from it
   if (click.z < 5.0) {
      let c = click.xy - 0.5 * sunbird.resolution / sunbird.scale;
      let ahead = abs(x - dot(c, s.dir)) - WAVE_SPEED * click.z;
      let wave = exp(-abs(dot(c, perp(s.dir)) - s.offset) / 520.0 - 1.1 * click.z - ahead * ahead / 30000.0);
      centre += 40.0 * wave * sin(ahead * 0.016);
      slope += 0.64 * wave * cos(ahead * 0.016);
      twist += 0.7 * wave * cos(ahead * 0.016);
   }

   let half_width = s.width * abs(cos(twist));
   let across = y - centre;
   return Hit(x, across, abs(across) * inverseSqrt(1.0 + slope * slope) - half_width, half_width, twist);
}

// a bent strip lit from the top left: its tilt is the twist plus a curl across its width; the back,
// seen past a fold, is a deeper hue of the sheet before it, and the shading falls toward a dark hue
// of the sheet behind rather than toward grey
fn shade(i: i32, h: Hit, t: f32, px: f32) -> vec3f {
   let s = SHEETS[i];
   let c = cos(h.twist);
   let lean = h.twist + 0.45 * clamp(h.across / (s.width * c), -1.0, 1.0);
   let n = sign(c) * vec3f(0.0, -sin(lean), cos(lean));
   let side = perp(s.dir);
   let l = normalize(vec3f(dot(LIGHT.xy, s.dir), dot(LIGHT.xy, side), LIGHT.z));
   let lit = dot(n, l);
   let gloss = pow(max(dot(n, normalize(l + vec3f(0.0, 0.0, 1.0))), 0.0), 28.0);

   let k = f32(i) / f32(N - 1);
   var base = mix(ramp(k), ramp(k + 0.2), smoothstep(-0.7, 0.7, sin(h.along * 0.0017 + 0.09 * t + s.phase)));
   if (c < 0.0) {
      base = 0.6 * ramp(k - 0.22);
   }
   let light = 0.4 + 0.75 * max(lit, 0.0) + 0.15 * min(lit, 0.0);
   var col = base * mix(0.55 * ramp(k - 0.45), vec3f(1.0), min(light, 1.0)) * max(light, 1.0);
   col += gloss * 0.3 * mix(base, vec3f(1.0, 0.92, 0.86), 0.5);
   // a hairline of light on the edge that faces it
   let rim = exp(h.dist * px / 1.6) * step(0.0, -h.across * sign(dot(LIGHT.xy, side)));
   return col + 0.22 * rim * mix(base, vec3f(1.0), 0.6);
}

// front to back, so sheets under an opaque one cost nothing: how much still shows through, and how
// much the shadows of the sheets above darken it
fn paint(p: vec2f, t: f32, px: f32) -> vec3f {
   let size = sunbird.resolution / sunbird.scale;
   let centred = p - 0.5 * size;
   let click = sunbird_texel(vec2i(0, 1));
   var col = vec3f(0.0);
   var through = 1.0;
   var shadowed = 1.0;
   for (var i = N - 1; i >= 0; i--) {
      let h = locate(i, centred, t, click);
      let cover = clamp(0.5 - h.dist * px, 0.0, 1.0);
      if (cover > 0.0) {
         col += through * shadowed * cover * shade(i, h, t, px);
         through *= 1.0 - cover;
         if (through < 0.004) {
            return col;
         }
      }
      let edge = abs(h.across - dot(SHADOW, perp(SHEETS[i].dir))) - h.half_width;
      shadowed *= 1.0 - 0.55 * (1.0 - smoothstep(-12.0, 48.0, edge));
   }
   let q = p / size;
   return col + through * shadowed * mix(GROUND_TOP, GROUND_LOW, q.y + 0.2 * q.x);
}

@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let q = vec2i(pos.xy);
   if (q.y > 1 || q.x > N) {
      return vec4f(0.0);
   }
   let t = sunbird.time;
   let dt = clamp(t / max(sunbird.frame, 1.0), 0.004, 0.05);
   let held = sunbird_texel(vec2i(0, 0));
   let click = sunbird_texel(vec2i(0, 1));
   let fresh = held.w < 0.5;
   let mouse = as_half(sunbird.mouse / sunbird.scale);
   let present = mouse.x > -100.0 && !fresh;

   if (q.x == 0) {
      if (q.y == 0) {
         return vec4f(mouse, sunbird.mouse_down, 1.0);
      }
      if (fresh) {
         return vec4f(0.0, 0.0, 100.0, 0.0);
      }
      if (sunbird.mouse_down > 0.5 && held.z < 0.5) {
         return vec4f(mouse, 0.0, 0.0);
      }
      return vec4f(click.xy, min(click.z + dt, 100.0), 0.0);
   }

   // the pointer parts the sheets: the one it is on and those in front of it, nearer ones more,
   // are pushed away from it, the one it is on tips its near side down, a moving pointer drags
   // them along, and a damped spring brings each back
   let centred = mouse - 0.5 * sunbird.resolution / sunbird.scale;
   var under = -1;
   for (var j = N - 1; j >= 0; j--) {
      if (locate(j, centred, t, click).dist < 0.0) {
         under = j;
         break;
      }
   }
   let i = q.x - 1;
   let h = locate(i, centred, t, click);
   let w = select(0.0, exp(-max(h.dist, 0.0) / 110.0), i >= under && present);
   if (q.y == 1) {
      let touched = sunbird_texel(q).x;
      return vec4f(mix(touched, h.along, min(1.0, 12.0 * dt * w)), 0.0, 0.0, 0.0);
   }

   var vel = (mouse - held.xy) / dt;
   if (!present || held.x < -100.0 || length(vel) > 9000.0) {
      vel = vec2f(0.0);
   }
   let s = sunbird_texel(q);
   let away = -sign(h.across);
   let depth = select(0.0, 1.0 - abs(h.across) / max(h.half_width, 1.0), i == under);
   var bend_v = s.y + (60.0 * (w * away * 56.0 - s.x) - 3.2 * s.y) * dt;
   bend_v += (0.8 * dot(vel, perp(SHEETS[i].dir)) - bend_v) * w * min(1.0, 5.0 * dt);
   let bend = clamp(s.x + bend_v * dt, -150.0, 150.0);
   let tilt_v = s.w + (45.0 * (-1.1 * w * away * depth - s.z) - 2.6 * s.w) * dt;
   let tilt = clamp(s.z + tilt_v * dt, -1.3, 1.3);
   return vec4f(bend, bend_v, tilt, tilt_v);
}

@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   var c = paint(pos.xy / sunbird.scale, sunbird.time, sunbird.scale);
   c += (hash(pos.xy + fract(sunbird.time)) - 0.5) / 255.0;
   return vec4f(c, 1.0);
}
