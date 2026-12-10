#version 300 es
// ============================================================================
// rain.fs — Rainglass's rain, for the Asgard phone app (rain.js draws it, one
// full-screen triangle behind the cards).
//
// A WebGL2 port of Resources/Rainglass/rain.frag, the shader that rains on
// Sisyphus's desktop: the same drops, trails, condensation, rain outside and
// drift, with the Qt plumbing swapped for plain uniforms and a cover() that
// fits the picture to the phone the way a wallpaper would. ⚠ Retune the look
// in Resources/Rainglass/preview.html, settle it in rain.frag, then copy the
// change here — this copy is not the source of the look.
//
// Glass units: 1.0 = the screen's height, so drops are the same size on any
// screen. Coordinates are y-UP.
// ============================================================================
precision highp float;

uniform sampler2D uTexA;   // current wallpaper (mipmapped)
uniform sampler2D uTexB;   // incoming wallpaper during a crossfade
uniform vec2 uSizeA;
uniform vec2 uSizeB;
uniform float uLodA;       // mip level where one texel ~ one screen pixel
uniform float uLodB;
uniform float uMix;        // 0 = A, 1 = B
uniform vec2 uRes;
uniform float uTime;       // speed-scaled seconds
uniform float uRain;       // 0..1 water on the glass
uniform float uFog;        // 0..1 condensation
uniform float uSize;       // drop scale
uniform float uWind;       // -1..1
uniform float uOutside;    // 0..1 streaks behind the glass
uniform float uGloom;      // 0..1 overcast dimming
uniform float uFlash;      // 0..1 lightning
uniform vec2 uShift;       // parallax: how far the scene behind the glass is shifted
uniform float uDepth;      // 0..1 how much of it the rain outside takes
out vec4 fragColor;

// Hashes: Dave Hoskins, "Hash without Sine" (MIT).
float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash12(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * .1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
vec4 hash42(vec2 p) { vec4 p4 = fract(vec4(p.xyxy) * vec4(.1031, .1030, .0973, .1099)); p4 += dot(p4, p4.wzxy + 33.33); return fract((p4.xxyz + p4.yzzw) * p4.zywx); }

float vnoise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(hash12(i), hash12(i + vec2(1., 0.)), f.x),
             mix(hash12(i + vec2(0., 1.)), hash12(i + vec2(1., 1.)), f.x), f.y);
}
float fbm(vec2 p) {
  float s = 0., a = .5;
  for (int i = 0; i < 4; i++) { s += a * vnoise(p); p = p * 2.03 + 17.17; a *= .5; }
  return s;
}

// Fill the screen the way the wallpaper does (cover, centred).
vec2 cover(vec2 uv, vec2 tex) {
  float sa = uRes.x / uRes.y, ta = tex.x / tex.y;
  vec2 s = sa > ta ? vec2(1., ta / sa) : vec2(sa / ta, 1.);
  return (uv - .5) * s + .5;
}
// The one place the picture behind the glass is read, which is why the parallax
// lives here: it moves the wallpaper, the condensation's taps and the inside of
// every drop together, while the glass stays nailed to the monitor. Shifting uv
// before cover() keeps the travel in screen units, the same as rain.frag, where
// the picture arrives already fitted.
vec3 scene(vec2 uv, float lod) {
  uv += uShift;
  vec3 c = textureLod(uTexA, cover(uv, uSizeA), uLodA + lod).rgb;
  if (uMix > .001) c = mix(c, textureLod(uTexB, cover(uv, uSizeB), uLodB + lod).rgb, uMix);
  return c;
}
// Frosted glass: a mip level plus a ring of taps to round off the blocks.
vec3 frosted(vec2 uv, float amt) {
  if (amt < .01) return scene(uv, 0.);
  float lod = amt * 4.5;
  vec2 rr = exp2(lod) * 1.6 / uRes;
  // Rotate the taps per pixel so the mip texels never line up into a grid.
  float j = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(.06711056, .00583715))));
  vec3 c = vec3(0.);
  for (int i = 0; i < 9; i++) {
    float fi = float(i);
    float a = (fi + j) * 2.39996;
    float rad = sqrt((fi + .5) / 9.);
    c += scene(uv + vec2(cos(a), sin(a)) * rr * rad, lod - .5);
  }
  return c / 9.;
}

// Smooth 0 -> 1 that starts and ends with zero speed and zero acceleration.
float ease(float t) { t = clamp(t, 0., 1.); return t * t * t * (t * (t * 6. - 15.) + 10.); }
float easeD(float t) { return (t <= 0. || t >= 1.) ? 0. : 30. * t * t * (1. - t) * (1. - t); }

// Give a drop its outline. Small drops are held round by surface tension; big ones
// sag and go irregular. q: offset from the centre in radii (screen orientation, y up).
// h: per-drop randoms. tail: 0 at rest, 1 while sliding. px: radius in screen pixels.
// Returns (lens.xy, mask); lens has length 1 at the edge.
vec3 dropShape(vec2 q, vec4 h, float tail, float px) {
  float irr = smoothstep(3., 14., px);
  q.x *= mix(1., mix(.86, 1.1, h.x), irr);
  q.y *= mix(1., mix(.72, .45, h.y), tail * smoothstep(-.4, 1., q.y));   // a tail while it slides
  q.y *= 1. + .08 * (1. - tail) * irr * smoothstep(0., 1., q.y);         // resting drops sag
  float a = atan(q.y, q.x + 1e-6);
  float edge = 1. + irr * (.06 * sin(a * 2. + h.z * 6.283) + .04 * sin(a * 3. + h.w * 6.283) + .02 * sin(a * 5. + h.x * 12.57));
  vec2 lens = q / edge;
  return vec3(lens, smoothstep(1., 1. - clamp(1. / max(px, .5), .03, .6), length(lens)));
}

// Drops stuck to the glass, on a grid turned to `angle` so no two layers line up.
// Each cell is a spot where rain lands now and then, and every landing is a new drop:
// new position, size and shape. `cap` keeps them small enough to cling: anything bigger
// would slide, so big drops only ever appear as runners.
// Returns (lens.xy, mask, radius in glass units).
// `fall`: how fast this layer drifts down the glass, in glass units per second.
vec4 beads(vec2 p, float scale, float amount, float seed, float angle, float cap, float fall) {
  vec2 p0 = p;
  p.y += uTime * fall;                                               // the whole layer drifts slowly down
  float cs = cos(angle), sn = sin(angle);
  vec2 g = vec2(cs * p.x - sn * p.y, sn * p.x + cs * p.y) * scale + seed;
  vec2 id = floor(g);
  vec2 f = fract(g) - .5;
  vec4 r = hash42(id + seed * 7.31);
  // Each landing lives 4 to 12 s: it fades in, clings, then fades and shrinks away
  // while new drops land elsewhere, so the glass keeps changing as if it's still raining.
  float lt = uTime * (.08 + r.w * .17) + r.z;
  float cyc = floor(lt);
  float life = fract(lt);
  vec4 q = hash42(id * 1.7 + cyc * 9.13 + seed);
  vec4 h = hash42(id * 2.3 + cyc * 4.71 + seed + 1.1);
  float patchy = vnoise(p0 * 2.7 + seed * 3.1);                      // some areas hold more water
  float vis = smoothstep(q.w, q.w + .15, amount * (.35 + patchy * 1.1));
  float arrive = smoothstep(0., .05, life);
  float leave = smoothstep(.55, 1., life);
  float rMax = mix(.07, cap, q.z * q.z * q.z);                        // mostly tiny, a few larger
  float rad = rMax * vis * mix(.6, 1., arrive) * (1. - .35 * leave);
  if (rad < .01) return vec4(0.);
  // The bigger ones sag a few pixels down the glass over their life; tiny ones stay put.
  float room = .5 - 1.4 * rMax;                                      // how far the centre can go in its cell
  vec2 down = vec2(sn, -cs);                                         // screen-down, in this grid's turned coordinates
  float pxMax = rMax / scale * uSize * uRes.y;
  float creep = room * mix(.4, 1.3, h.w) * smoothstep(2., 5., pxMax) * ease(life);
  vec2 c = clamp((q.xy - .5) * 2. * room - down * room * .5 + down * creep, -room, room);
  vec2 d = f - c;
  d = vec2(cs * d.x + sn * d.y, -sn * d.x + cs * d.y);               // back to screen orientation
  float R = rad / scale;
  vec3 sh = dropShape(d / rad, h, 0., R * uSize * uRes.y);
  return vec4(sh.xy, sh.z * arrive * (1. - leave), R);
}

// Condensation is made of droplets too small to see one by one; this is their grain.
vec4 mist(vec2 p, float amount) {
  vec2 g = p * 230.;
  vec2 id = floor(g);
  vec4 r = hash42(id + 3.3);
  float rad = mix(.12, .3, r.z * r.z) * smoothstep(r.w, r.w + .1, amount);
  if (rad < .05) return vec4(0.);
  vec2 d = fract(g) - .5 - (r.xy - .5) * (1. - 2. * rad);
  float R = rad / 230.;
  float px = R * uSize * uRes.y;
  return vec4(d / rad, smoothstep(1., 1. - clamp(1. / max(px, .5), .03, .6), length(d) / rad) * .45, R);
}

// The line a drop takes down the glass, as x (cell fraction) for height y (cell fraction):
// straight stretches, then a sideways jog where it met another drop or a speck on the
// glass, with a slow meander over it. A function of height only, so the trail follows it.
float path(float y, vec4 r) {
  float yy = y * (1.2 + r.x * 1.8) + r.y * 10.;     // one to three jogs a cell
  float seg = floor(yy);
  float a = hash11(seg * 1.73 + r.z * 91.) - .5;
  float b = hash11((seg + 1.) * 1.73 + r.z * 91.) - .5;
  float jog = mix(a, b, smoothstep(.55, 1., fract(yy)));
  float meander = sin(y * 4.3 + r.w * 6.283) * .4 + sin(y * 11.3 + r.x * 6.283) * .1;
  return .5 + .2 * (jog + meander * .5);
}

// How far along its run a drop is (x) and how fast it is going (y, 1 = its average).
// It sets off from rest, speeds up and slows down a few times at random, and comes to
// rest at the end, always on a curve, never jumping from one speed to another.
vec2 slipSlide(float k, float seed) {
  float m = .35 * ease(k), dm = .35 * easeD(k), total = .35;
  for (int i = 0; i < 3; i++) {
    float fi = float(i);
    float len = .25 + hash11(seed + fi * 3.71 + 11.) * .25;    // each surge takes 25-50% of the run
    float at = (1. - len) * (fi + hash11(seed + fi * 7.13)) / 3.;
    float c = hash11(seed + fi * 5.37 + 23.);
    float w = .3 + c * c * .8;
    float t = (k - at) / len;
    m += w * ease(t);
    dm += w * easeD(t) / len;
    total += w;
  }
  return vec2(m, dm) / total;
}

// Drops that slide. Each cell gets at most one run per cycle, with its own start time,
// length, line and rhythm; whole lanes wake and sleep slowly so the same columns don't
// always run. `trail` is how clear the glass is behind the drop.
vec4 runners(vec2 p, vec2 grid, float amount, float seed, out float trail) {
  trail = 0.;
  vec2 g = p * grid;
  float column = floor(g.x);
  g.y += hash11(column * 1.37 + seed) * 7.;
  vec2 id = floor(g);
  vec2 f = fract(g);
  vec2 cell = 1. / grid;
  vec4 r = hash42(id + seed);
  float period = 10. + r.w * 10.;
  float ph = uTime / period + r.z;
  float cyc = floor(ph);
  float u = fract(ph);
  vec4 rc = hash42(id * 1.31 + cyc * 13.17 + seed);
  vec4 rd = hash42(id * 2.71 + cyc * 7.91 + seed + 5.3);
  float lane = vnoise(vec2(column * .61 + seed, uTime * .03 + seed));
  float on = smoothstep(rc.x, rc.x + .12, amount * (.35 + lane * 1.2) * 1.4);
  if (on <= 0.) return vec4(0.);

  // Each run has its own pace: 2.5-6% of the screen height per second on average.
  // A run that wouldn't finish in time at that pace is cut short rather than sped up.
  float t0 = .03 + rd.y * .15;                      // gathers for a moment, then lets go
  float pace = mix(.025, .06, rd.x);
  float top = .6 + rd.z * .28;
  float bot = max(.05, top - mix(.25, .8, rd.w));   // some runs stop halfway
  float runT = (top - bot) * cell.y * uSize / pace;
  float avail = (.88 - t0) * period;
  if (runT > avail) { runT = avail; bot = top - avail * pace / (cell.y * uSize); }
  float dur = runT / period;
  float k = clamp((u - t0) / dur, 0., 1.);
  vec2 mv = slipSlide(k, rc.z * 113. + rd.x * 7.);
  float dy = mix(top, bot, mv.x);
  vec4 pr = vec4(rc.y, rd.z, rc.w, rd.w);
  float dx = path(dy, pr);
  float px = path(f.y, pr);
  // which way the line is heading here, in glass units, so the tail leans into a jog
  float slope = (path(dy + .01, pr) - path(dy - .01, pr)) / .02 * cell.x / cell.y;

  float R0 = .13 * cell.x * mix(.45, 1., rc.w * rc.w) * on;
  float born = smoothstep(t0 - .05, t0, u);
  float done = t0 + dur;
  float R = R0 * born * (1. - .35 * k) * (1. - smoothstep(done, done + .1, u));
  float moving = smoothstep(.3, 2., mv.y);          // a tail only while it's really moving
  vec4 res = vec4(0.);
  if (R > 1e-5) {
    vec2 lp = (f - vec2(dx, dy)) * cell;
    lp.x -= lp.y * slope;
    vec3 sh = dropShape(lp / R, rd.wzyx, moving, R * uSize * uRes.y);
    res = vec4(sh.xy, sh.z, R);
  }

  float above = f.y - dy;
  if (above > 0. && f.y < top && u > t0) {
    float tdx = (f.x - px) * cell.x;
    float yy = (id.y + f.y) * cell.y;
    float w = R0 * (.22 + .25 * vnoise(vec2(yy * 60., column * 3.7 + seed)));   // narrow, uneven
    // How long ago the drop passed here, in seconds; the glass fogs back over in ~3 s,
    // and from where it came to rest once it has stopped.
    float age = above * cell.y * uSize / pace + max(0., u - done) * period;
    float fade = 1. - smoothstep(.3, 3., age);
    trail = smoothstep(w, w * .3, abs(tdx)) * fade * .8;

    // a few tiny drops left behind, unevenly spaced
    float spacing = R0 * 2.4;
    float s = above * cell.y / max(spacing, 1e-5);
    float sid = floor(s);
    vec4 rb = hash42(vec2(sid, id.x * 3.1 + id.y * 7.7 + cyc * 1.3 + seed));
    vec2 bl = vec2(tdx - (rb.x - .5) * R0 * .5, (fract(s) - .5 - (rb.w - .5) * .4) * spacing);
    float bR = R0 * mix(.18, .4, rb.y * rb.y) * step(.45, rb.z) * step(1., sid)
             * (1. - smoothstep(2., 6., age)) * (1. - smoothstep(done, 1., u));
    if (bR > 1e-5) {
      vec3 sb = dropShape(bl / bR, rb.yzwx, 0., bR * uSize * uRes.y);
      if (sb.z > res.z) res = vec4(sb.xy, sb.z, bR);
    }
  }
  return res;
}

// Rain falling outside, behind the glass.
float streaks(vec2 p, float t) {
  float s = 0.;
  for (int i = 0; i < 2; i++) {
    float fi = float(i);
    float sc = mix(70., 130., fi);
    vec2 q = p * vec2(sc, sc * .05);
    float column = floor(q.x);
    float r = hash11(column * 3.7 + fi * 19.1);
    q.y += t * mix(5., 3.5, fi) * (.8 + r * .4) + r * 13.;
    vec2 id = vec2(column, floor(q.y));
    float on = step(.6, hash12(id + fi * 7.));
    float cx = fract(q.x) - .5 - (hash12(id + 3.) - .5) * .6;
    float cy = fract(q.y);
    s += smoothstep(.06, 0., abs(cx)) * smoothstep(0., .25, cy) * smoothstep(1., .5, cy) * on * mix(1., .55, fi);
  }
  return s;
}

void main() {
  vec2 uv = gl_FragCoord.xy / uRes;
  vec2 p = gl_FragCoord.xy / uRes.y;
  vec2 gp = vec2(p.x + p.y * uWind * .4, p.y) / uSize;

  // Three sets of lanes at sizes that never line up, so no regular columns show.
  float t1, t2, t3;
  vec4 d = runners(gp, vec2(5.9, 1.3), uRain, 1.7, t1);
  vec4 e = runners(gp + vec2(.031, .37), vec2(8.9, 2.1), uRain, 8.3, t2);
  if (e.z > d.z) d = e;
  e = runners(gp + vec2(.017, .71), vec2(13.8, 3.3), uRain * .8, 4.9, t3);
  if (e.z > d.z) d = e;
  float trail = max(t1, max(t2, t3));
  float sweep = 1. - clamp(trail * 1.6, 0., 1.);       // runners sweep up the beads in their way
  // Drops that cling: at most ~5 px radius on a 1080-line screen.
  // ...and drift down: biggest ~5 px/s, middle ~3, tiniest ~1 (at drop size 0.75, 1080 lines).
  e = beads(gp, 34., uRain * .8, 0., .52, .17, .006);
  e.z *= sweep; if (e.z > d.z) d = e;
  e = beads(gp + .5, 58., uRain, 3., -.91, .28, .004);
  e.z *= sweep; if (e.z > d.z) d = e;
  e = beads(gp + .25, 101., uRain * .8, 6., 1.73, .36, .0015);
  e.z *= sweep; if (e.z > d.z) d = e;
  e = mist(p / uSize, uFog * .9 * smoothstep(0., .3, uRain));
  e.z *= sweep; if (e.z > d.z) d = e;

  // Condensation, wiped clear by drops and their trails.
  float clearing = clamp(trail + d.z, 0., 1.);
  float n = fbm(p * 2.5 + vec2(3.1, uTime * .003));
  float edge = smoothstep(.4, 0., uv.y) * .3 + pow(abs(uv.x - .5) * 2., 4.) * .15;
  float fog = clamp(uFog * (.45 + n * .9 + edge), 0., 1.) * (1. - clearing);

  vec3 bg = frosted(uv, fog);
  float lum = dot(bg, vec3(.299, .587, .114));
  // The rain outside hangs between the glass and the wallpaper, so it slides by
  // less: glass (fixed) → streaks → wallpaper is what gives the view depth.
  vec2 shiftP = uShift * vec2(uRes.x / uRes.y, 1.) * uDepth;
  float st = streaks(vec2(p.x + p.y * uWind * .7, p.y) + shiftP, uTime) * uOutside * (1. - fog * .75);
  bg += st * .12 * (.45 + lum);
  bg = mix(bg, vec3(lum) * .8 + .1, fog * .38);

  // Each drop: a tiny fisheye showing the world sharp and upside down.
  vec2 nrm = d.xy;
  float R = d.w * uSize;
  float l = length(nrm);
  float flatness = smoothstep(.006, .022, R);           // big drops sit flatter on the glass
  // Each drop is a wide-angle lens: it holds a small, upside-down copy of a big piece
  // of the scene around it (fov, in screen heights), squeezed hardest at the rim.
  float fov = mix(.2, .11, flatness);
  vec2 off = -nrm * fov * (.45 + .55 * l * l);
  float shrink = log2(max(1., fov / max(R, 1e-4))) - .8;      // mip level for the squeeze
  // A lens held off-axis moves its image more than the scene behind it: half of
  // uShift again puts the drop's content a touch ahead of the wallpaper.
  vec3 dc = scene(uv + off * vec2(uRes.y / uRes.x, 1.) + uShift * .5, clamp(shrink, 0., 7.));
  dc = mix(vec3(dot(dc, vec3(.299, .587, .114))), dc, 1.12);     // water looks a touch more vivid
  // No drawn outline: the rim just loses light, most along the top,
  // and light focused through the drop pools in a faint crescent inside the bottom.
  dc *= 1. - smoothstep(.72, 1., l) * (.1 + .2 * smoothstep(-.2, .8, nrm.y));
  dc += smoothstep(.45, .85, l) * (1. - smoothstep(.85, .98, l)) * smoothstep(.1, .9, -nrm.y) * .09 * (.4 + lum);
  // On bigger drops, a faint glint along the upper-left inner edge.
  float glint = smoothstep(.7, .86, l) * (1. - smoothstep(.86, .95, l)) * smoothstep(.55, .95, dot(nrm / max(l, 1e-4), vec2(-.55, .83)));
  dc += glint * smoothstep(.004, .015, R) * .16 * (.5 + lum);
  vec3 col = mix(bg, dc, d.z);

  col = mix(col, vec3(dot(col, vec3(.299, .587, .114))), uGloom * .25) * (1. - uGloom * .3);
  col += uFlash * (col * .8 + vec3(.09, .1, .13));
  fragColor = vec4(col, 1.);
}