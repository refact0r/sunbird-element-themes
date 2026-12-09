// Photo, Iceland: the braided glacial river of Midnight web background flavor printed as a crisp halftone in seven of its own inks, drifting slowly, lensed and lit by the pointer; a click rings through the dots.

const DOT = 3.0;
const MIXING = 0.8;
const SPREAD = 0.06;
const LENS = 0.22;
const LENS_RADIUS = 170.0;
const GLOW = 0.7;
const EXPOSURE = 0.93;
const CONTRAST = 1.15;
const PARALLAX = 0.012;
const RING_SPEED = 420.0;
const TAU = 6.2831853;

// basalt, slate, deep teal, teal, glacial blue-grey, pale glacier, moss
const INKS = array<vec3f, 7>(
   vec3f(0.04, 0.07, 0.09),
   vec3f(0.10, 0.20, 0.27),
   vec3f(0.10, 0.36, 0.44),
   vec3f(0.16, 0.52, 0.60),
   vec3f(0.36, 0.64, 0.72),
   vec3f(0.64, 0.82, 0.86),
   vec3f(0.52, 0.48, 0.14),
);
// the same inks in Oklab, as oklab() gives them
const LAB = array<vec3f, 7>(
   vec3f(0.1367, -0.0102, -0.0168),
   vec3f(0.2950, -0.0243, -0.0434),
   vec3f(0.4405, -0.0553, -0.0511),
   vec3f(0.5737, -0.0744, -0.0530),
   vec3f(0.6810, -0.0623, -0.0485),
   vec3f(0.8356, -0.0418, -0.0267),
   vec3f(0.5763, -0.0241, 0.1070),
);

fn oklab(c: vec3f) -> vec3f {
   let x = pow(max(c, vec3f(0.0)), vec3f(2.2));
   let lms = pow(vec3f(
      dot(x, vec3f(0.4122, 0.5363, 0.0514)),
      dot(x, vec3f(0.2119, 0.6807, 0.1074)),
      dot(x, vec3f(0.0883, 0.2817, 0.6300)),
   ), vec3f(1.0 / 3.0));
   return vec3f(
      dot(lms, vec3f(0.2105, 0.7936, -0.0041)),
      dot(lms, vec3f(1.9780, -2.4286, 0.4506)),
      dot(lms, vec3f(0.0259, 0.7828, -0.8087)),
   );
}

// a screen of DOT point cells turned 45 degrees and fixed to the window: a point in cells of the screen,
// and back
fn screen(p: vec2f) -> vec2f {
   return vec2f(p.x + p.y, p.y - p.x) * 0.70710678 / DOT;
}

fn unscreen(r: vec2f) -> vec2f {
   return vec2f(r.x - r.y, r.x + r.y) * 0.70710678 * DOT;
}

// where a cell of the screen keeps its inks in the buffer, below the first row
fn slot(cell: vec2f, size: vec2f) -> vec2i {
   return vec2i(cell) + vec2i(0, 1 + i32(ceil(size.x * 0.70710678 / DOT)));
}

// texel 0,0: the pointer in points, eased, how present it is, and the button last frame;
// texel 1,0: the last click in points, its age, and whether there has been one;
// below: each cell of the screen, its two inks, how far it leans to the second, and the ring over it
@fragment
fn state(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let q = vec2i(pos.xy);
   let size = sunbird.resolution / sunbird.scale;
   if (q.y > 0) {
      let cell = vec2f(q - slot(vec2f(0.0), size));
      let at = unscreen(cell + 0.5);
      if (any(at < vec2f(-DOT)) || any(at > size + DOT)) {
         return vec4f(0.0);
      }
      let wave = ring(at);
      var c = photo(at, size, sunbird.time);
      c.x += 0.2 * wave;
      return vec4f(pair(c), wave);
   }
   if (q.x > 1) {
      return vec4f(0.0);
   }
   let dt = clamp(sunbird.time / max(sunbird.frame, 1.0), 0.004, 0.05);
   let held = sunbird_texel(vec2i(0));
   let mouse = sunbird.mouse / sunbird.scale;
   let inside = mouse.x > -100.0;
   if (q.x == 1) {
      let click = sunbird_texel(q);
      if (inside && sunbird.mouse_down > 0.5 && held.w < 0.5) {
         return vec4f(mouse, 0.0, 1.0);
      }
      return vec4f(click.xy, min(click.z + dt, 100.0), click.w);
   }
   if (held.z == 0.0 && inside) {
      return vec4f(mouse, 1e-3, sunbird.mouse_down);
   }
   let follow = select(held.xy, mix(held.xy, mouse, 1.0 - exp(-4.0 * dt)), inside);
   let present = mix(held.z, f32(inside), 1.0 - exp(-2.0 * dt));
   return vec4f(follow, present, sunbird.mouse_down);
}

// the photo in Oklab at a point of the window: drifting, leaning toward the pointer, magnified and lit under it
fn photo(p: vec2f, size: vec2f, t: f32) -> vec3f {
   let pointer = sunbird_texel(vec2i(0));
   let toward = p - pointer.xy;
   let near = pointer.z * exp(-dot(toward, toward) / (LENS_RADIUS * LENS_RADIUS));
   let seen = pointer.xy + toward * (1.0 - LENS * near);

   let zoom = 1.15 + 0.04 * sin(TAU * t / 64.0);
   let pan = vec2f(0.035 * sin(TAU * t / 58.0), 0.03 * sin(TAU * t / 76.0 + 1.0));
   let lean = PARALLAX * pointer.z * (pointer.xy - 0.5 * size) / size.y;
   let uv = 0.5 + (sunbird_cover(seen * sunbird.scale) - 0.5) / zoom + pan - lean;
   let c = oklab(sunbird_image(uv).rgb * (1.0 + GLOW * near));

   // shadows lose chroma with lightness, so a shade stays between inks of its own hue
   let v = (p / size - 0.5) * vec2f(0.8, 1.0);
   let l = max((0.6 + CONTRAST * (c.x - 0.6)) * EXPOSURE * (1.0 - 0.4 * dot(v, v)), 0.0);
   return vec3f(l, c.yz * sqrt(min(l / max(c.x, 1e-3), 1.0)));
}

// how strongly the last click ring passes over p, 0 to 1
fn ring(p: vec2f) -> f32 {
   let click = sunbird_texel(vec2i(1, 0));
   let x = (length(p - click.xy) - RING_SPEED * click.z) / 48.0;
   return click.w * exp(-x * x) * exp(-0.6 * click.z);
}

// the two inks whose blend comes nearest c, and how far from the first to the second; a pair is
// penalised by how much it would speckle, mostly for two hues, a little for far apart shades
fn pair(c: vec3f) -> vec3f {
   var best = vec3f(0.0);
   var least = 1e9;
   for (var i = 0; i < 6; i++) {
      for (var j = i + 1; j < 7; j++) {
         let a = LAB[i];
         let d = LAB[j] - a;
         let k = clamp(dot(c - a, d) / dot(d, d), 0.0, 1.0);
         let e = c - a - k * d;
         let cost = dot(e, e) + k * (1.0 - k) * (MIXING * dot(d.yz, d.yz) + SPREAD * d.x * d.x);
         if (cost < least) {
            least = cost;
            best = vec3f(f32(i), f32(j), k);
         }
      }
   }
   return best;
}

// each cell prints a round dot of its second ink on its first, growing until the dots join; the ring
// flattens the screen as it passes, each cell printing solid in whichever ink it leans to
@fragment
fn main(@builtin(position) pos: vec4f) -> @location(0) vec4f {
   let r = screen(pos.xy / sunbird.scale);
   let cell = floor(r);
   let f = r - cell - 0.5;
   let inks = sunbird_texel(slot(cell, sunbird.resolution / sunbird.scale));
   let threshold = mix(clamp(2.0 * dot(f, f), 0.0, 1.0), 0.5, min(1.2 * inks.w, 1.0));
   return vec4f(INKS[i32(select(inks.x, inks.y, inks.z > threshold) + 0.5)], 1.0);
}
