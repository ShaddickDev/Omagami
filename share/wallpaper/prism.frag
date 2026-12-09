#version 330 core
// Omagami's live wallpaper: Prism, the Omagami mark, as clear glass in one of
// five lights. The glass has no colour of its own; every colour in it is light
// from the scene, reflected and refracted (three wavelengths, each bent its own
// amount, with internal bounces). The scene is linear, scene-referred light:
// tone-mapped to sRGB for SDR, passed through as scRGB for HDR.
out vec4 fragColor;

uniform vec2  uRes;
uniform float uTime;
uniform mat3  uRot;        // the stone's orientation
uniform vec2  uPos;        // its centre, world units at z = 0
uniform int   uPlaneCount;
uniform vec4  uPlanes[24]; // outward normal xyz, offset w (stone space)
uniform vec3  uSparks[13]; // corners that can catch the light (stone space)

uniform int   uLightA;     // the light, and the one it is fading to
uniform int   uLightB;
uniform float uLightMix;

// The Dark Side light's beam, traced through the stone on the CPU each frame
uniform vec2  uSource;     // screen units
uniform vec2  uEntry;      // where it strikes the stone
uniform vec2  uExit;       // where the spectrum leaves it
uniform vec2  uFanA;       // the spectrum's red edge, a screen direction
uniform vec2  uFanB;       // its violet edge
uniform float uBeamHit;    // 1 when the beam meets the stone, 0 when it passes

uniform int   uOutput;     // 0 SDR (tone-mapped sRGB), 1 HDR (linear scRGB)
uniform float uExposure;

// The mark: the stone alone, framed tight, on nothing (premultiplied alpha).
// The app and the bar show it under the Omagami Prism theme.
uniform int   uMark;
uniform vec2  uMarkCentre; // screen units at the middle of the frame
uniform float uMarkSpan;   // screen units across the frame's height
uniform float uLinePx;     // the edges' width, in pixels

const float CAM_Z = 6.0;
const float FOCAL = 2.6;
const vec3  IOR = vec3(1.500, 1.520, 1.548);

const int DARK_SIDE = 0, STUDIO = 1, AURORA = 2, EMBER = 3, NEON = 4;

vec3 gBeamDir;
vec2 gFanMid;

// ---------------------------------------------------------------- helpers

vec3 toLinear(vec3 c) { return pow(c, vec3(2.2)); }
vec2 project(vec3 p) { return p.xy * FOCAL / (CAM_Z - p.z); }

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 4; ++i) { v += a * noise(p); p = p * 2.03 + 17.0; a *= 0.5; }
    return v;
}

float segment(vec2 p, vec2 a, vec2 b) {
    vec2 ab = b - a;
    float h = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
    return length(p - a - ab * h);
}

vec3 spectrum(float u) {
    const vec3 bands[6] = vec3[6](vec3(1.00, 0.16, 0.20), vec3(1.00, 0.50, 0.08), vec3(1.00, 0.86, 0.14),
                                  vec3(0.18, 0.84, 0.42), vec3(0.14, 0.48, 1.00), vec3(0.50, 0.28, 0.98));
    float x = clamp(u, 0.0, 0.9999) * 6.0;
    int i = int(floor(x));
    return toLinear(mix(bands[i], bands[min(i + 1, 5)], smoothstep(0.86, 1.0, fract(x))));
}

// Across the spectrum from p, measured from its red edge (0) to its violet edge (1).
float fanCoordinate(vec2 rel, out float along) {
    along = dot(rel, gFanMid);
    float a = atan(rel.y, rel.x);
    float aA = atan(uFanA.y, uFanA.x), aB = atan(uFanB.y, uFanB.x);
    float span = aB - aA;
    span = span - 6.2831853 * floor((span + 3.14159265) / 6.2831853);
    float off = a - aA;
    off = off - 6.2831853 * floor((off + 3.14159265) / 6.2831853);
    return off / span;
}

// ---------------------------------------------------------------- the lights

// What lies behind the stone, on screen.
vec3 backdrop(int L, vec2 sp) {
    float r2 = dot(sp, sp);
    if (L == DARK_SIDE)
        return vec3(0.0010, 0.0011, 0.0019) * (1.0 - 0.4 * r2);
    if (L == STUDIO) {
        vec3 c = vec3(0.0035, 0.0036, 0.0040);
        c += vec3(0.030, 0.030, 0.032) * exp(-dot(sp - vec2(0.0, 0.06), sp - vec2(0.0, 0.06)) / 0.09);
        c += vec3(0.006) * smoothstep(-0.20, -0.50, sp.y);                       // a floor, faintly
        return c * (1.0 - 0.35 * r2);
    }
    if (L == AURORA) {
        vec3 c = mix(vec3(0.0008, 0.0012, 0.0030), vec3(0.0020, 0.0040, 0.0110), smoothstep(-0.5, 0.5, sp.y));
        float t = uTime * 0.035;
        float curtain = fbm(vec2(sp.x * 2.2 + t, t * 0.6));
        float base = 0.02 + 0.22 * curtain;                                       // the curtain's lower edge
        float rise = sp.y - base;
        float glow = smoothstep(-0.02, 0.05, rise) * exp(-max(rise, 0.0) * 4.5);
        float streak = 0.6 + 0.4 * noise(vec2(sp.x * 40.0 + t * 8.0, 0.0));
        vec3 green = vec3(0.10, 0.95, 0.55), violet = vec3(0.55, 0.25, 0.95);
        c += mix(green, violet, smoothstep(0.0, 0.35, rise)) * glow * streak * 0.16;
        float star = step(0.9985, hash(floor(sp * 420.0))) * smoothstep(0.0, 0.08, rise - 0.12);
        c += vec3(0.6) * star;
        return c;
    }
    if (L == EMBER) {
        float horizon = -0.20;
        vec2 sun = vec2(0.58, -0.13);
        vec3 c;
        if (sp.y > horizon) {
            float hgt = sp.y - horizon;
            c = mix(vec3(0.30, 0.060, 0.012), vec3(0.0015, 0.0008, 0.0012), smoothstep(0.0, 0.55, hgt));
            c += vec3(0.9, 0.35, 0.08) * 0.10 * exp(-hgt / 0.05);
        } else {
            c = vec3(0.010, 0.0035, 0.0015) * (1.0 + 2.0 * exp(-(horizon - sp.y) / 0.04));
        }
        float ds = length(sp - sun);
        c += vec3(1.0, 0.55, 0.22) * (6.0 * smoothstep(0.034, 0.030, ds) * step(horizon, sp.y) + 0.35 * exp(-ds / 0.06) + 0.06 * exp(-ds / 0.25));
        return c;
    }
    // NEON
    vec3 c = vec3(0.0015, 0.0012, 0.0022);
    c += vec3(1.00, 0.08, 0.55) * 0.14 * exp(-dot(sp - vec2(-0.72, 0.02), sp - vec2(-0.72, 0.02)) / 0.06);
    c += vec3(0.05, 0.75, 1.00) * 0.14 * exp(-dot(sp - vec2(0.72, 0.08), sp - vec2(0.72, 0.08)) / 0.06);
    float floorLine = exp(-abs(sp.y + 0.34) / 0.004) * (0.5 + 0.5 * sin(uTime * 0.7));
    c += mix(vec3(1.0, 0.1, 0.6), vec3(0.1, 0.8, 1.0), smoothstep(-0.6, 0.6, sp.x)) * 0.05 * floorLine;
    return c;
}

// The light arriving along world direction d at the stone.
vec3 environment(int L, vec3 d) {
    if (L == DARK_SIDE) {
        vec3 c = vec3(0.02) * smoothstep(-0.3, 1.0, d.y);
        c += vec3(0.9) * smoothstep(0.80, 0.92, d.y) * smoothstep(0.55, 0.2, abs(d.x));
        c += vec3(0.30) * pow(max(dot(d, normalize(vec3(0.55, 0.65, -0.5))), 0.0), 4.0);
        c += vec3(0.10) * pow(max(dot(d, normalize(vec3(-0.7, 0.3, 0.65))), 0.0), 6.0);
        float s = dot(d, -gBeamDir);
        c += vec3(90.0) * smoothstep(0.99930, 0.99995, s) + vec3(2.0) * pow(max(s, 0.0), 300.0);
        if (uBeamHit > 0.5 && length(d.xy) > 0.3) {
            float along;
            float u = fanCoordinate(d.xy, along);
            if (along > 0.0 && u > -0.05 && u < 1.05)
                c += spectrum(clamp(u, 0.0, 1.0)) * 1.6 * smoothstep(0.7, 0.0, abs(d.z));
        }
        return c;
    }
    if (L == STUDIO) {
        vec3 c = vec3(0.015) * smoothstep(-0.4, 1.0, d.y);
        // two tall strip boxes either side in front, a big softbox overhead
        c += vec3(3.0) * smoothstep(0.10, 0.04, abs(d.x - 0.72)) * smoothstep(0.55, 0.45, abs(d.y)) * step(0.0, d.z);
        c += vec3(2.2) * smoothstep(0.10, 0.04, abs(d.x + 0.72)) * smoothstep(0.55, 0.45, abs(d.y)) * step(0.0, d.z);
        c += vec3(1.6) * smoothstep(0.80, 0.90, d.y) * smoothstep(0.6, 0.4, abs(d.x));
        return c;
    }
    if (L == AURORA) {
        vec3 c = vec3(0.003, 0.006, 0.014) * smoothstep(-0.2, 0.6, d.y);
        float t = uTime * 0.035;
        float curtain = fbm(vec2(d.x * 2.2 + t + d.z, t * 0.6));
        float band = smoothstep(0.05, 0.25, d.y) * smoothstep(0.95, 0.5, d.y);
        vec3 green = vec3(0.10, 0.95, 0.55), violet = vec3(0.55, 0.25, 0.95);
        c += mix(green, violet, smoothstep(0.3, 0.8, d.y + curtain * 0.3)) * band * (0.3 + 1.6 * curtain * curtain);
        return c;
    }
    if (L == EMBER) {
        vec3 sunDir = normalize(vec3(0.85, -0.06, -0.52));
        vec3 c;
        if (d.y > -0.05) c = mix(vec3(0.9, 0.22, 0.05), vec3(0.004, 0.002, 0.003), smoothstep(-0.05, 0.6, d.y));
        else c = vec3(0.03, 0.012, 0.006);
        float s = dot(d, sunDir);
        c += vec3(1.0, 0.55, 0.22) * (60.0 * smoothstep(0.9990, 0.9997, s) + 1.5 * pow(max(s, 0.0), 60.0));
        return c;
    }
    // NEON
    vec3 c = vec3(0.004);
    c += vec3(1.00, 0.08, 0.55) * 6.0 * pow(max(dot(d, normalize(vec3(-0.85, 0.10, 0.45))), 0.0), 30.0);
    c += vec3(0.05, 0.75, 1.00) * 6.0 * pow(max(dot(d, normalize(vec3(0.85, 0.25, -0.30))), 0.0), 30.0);
    c += vec3(1.00, 0.08, 0.55) * 0.25 * smoothstep(-0.2, -0.8, d.x);
    c += vec3(0.05, 0.75, 1.00) * 0.25 * smoothstep(0.2, 0.8, d.x);
    return c;
}

vec3 scene(vec3 d) {
    vec3 a = environment(uLightA, d);
    if (uLightMix <= 0.001) return a;
    return mix(a, environment(uLightB, d), uLightMix);
}

// ---------------------------------------------------------------- the glass

bool hitStone(vec3 ro, vec3 rd, out float tIn, out float tOut, out int fIn, out int fOut) {
    tIn = -1e9; tOut = 1e9; fIn = -1; fOut = -1;
    for (int i = 0; i < uPlaneCount; ++i) {
        vec3 n = uPlanes[i].xyz;
        float den = dot(n, rd);
        float num = uPlanes[i].w - dot(n, ro);
        if (abs(den) < 1e-6) { if (num < 0.0) return false; continue; }
        float t = num / den;
        if (den < 0.0) { if (t > tIn) { tIn = t; fIn = i; } }
        else if (t < tOut) { tOut = t; fOut = i; }
    }
    return tIn < tOut && tOut > 0.0;
}

float edgeDistance(vec3 p, int f) {
    vec3 nf = uPlanes[f].xyz;
    float best = 1e9;
    for (int i = 0; i < uPlaneCount; ++i) {
        if (i == f) continue;
        vec3 n = uPlanes[i].xyz;
        float c = dot(nf, n);
        float d = (uPlanes[i].w - dot(n, p)) / sqrt(max(1.0 - c * c, 1e-4));
        if (d > -1e-4) best = min(best, d);
    }
    return best;
}

float fresnel(float cosi, float n) {
    float r0 = (1.0 - n) / (1.0 + n);
    r0 *= r0;
    return r0 + (1.0 - r0) * pow(1.0 - clamp(cosi, 0.0, 1.0), 5.0);
}

float traceGlass(int ch, vec3 p, vec3 rd, vec3 nIn) {
    float n = IOR[ch];
    float F = fresnel(dot(-rd, nIn), n);
    float L = F * scene(uRot * reflect(rd, nIn))[ch];
    vec3 d = refract(rd, nIn, 1.0 / n);
    float through = 1.0 - F;
    for (int bounce = 0; bounce < 6; ++bounce) {
        float tMin = 1e9; int fe = -1;
        for (int i = 0; i < uPlaneCount; ++i) {
            float den = dot(uPlanes[i].xyz, d);
            if (den > 1e-5) {
                float t = (uPlanes[i].w - dot(uPlanes[i].xyz, p)) / den;
                if (t > 1e-5 && t < tMin) { tMin = t; fe = i; }
            }
        }
        if (fe < 0) break;
        p += d * tMin;
        vec3 ne = uPlanes[fe].xyz;
        vec3 o = refract(d, -ne, n);
        float F2 = dot(o, o) < 1e-6 ? 1.0 : fresnel(dot(o, ne), n);
        if (F2 < 1.0)
            L += through * (1.0 - F2) * scene(uRot * o)[ch];
        through *= F2;
        if (through < 0.01) break;
        d = reflect(d, -ne);
    }
    return L;
}

// ---------------------------------------------------------------- output

vec3 aces(vec3 x) { return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0); }
vec3 encodeSrgb(vec3 c) {
    return mix(12.92 * c, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

void main() {
    vec2 frag = gl_FragCoord.xy;
    bool mark = uMark == 1;
    float px = (mark ? uMarkSpan : 1.0) / uRes.y;
    vec2 sp = (mark ? uMarkCentre : vec2(0.0)) + (frag - 0.5 * uRes) * px;

    gBeamDir = vec3(normalize(uEntry - uSource), 0.0);
    gFanMid = normalize(uFanA + uFanB);
    float beamWeight = (uLightA == DARK_SIDE ? 1.0 - uLightMix : 0.0) + (uLightB == DARK_SIDE ? uLightMix : 0.0);
    if (uLightA == DARK_SIDE && uLightB == DARK_SIDE) beamWeight = 1.0;

    vec3 col = mark ? vec3(0.0) : mix(backdrop(uLightA, sp), backdrop(uLightB, sp), uLightMix);

    vec3 ro = vec3(0.0, 0.0, CAM_Z);
    vec3 rd = normalize(vec3(sp, -FOCAL));
    mat3 Rt = transpose(uRot);
    vec3 lro = Rt * (ro - vec3(uPos, 0.0));
    vec3 lrd = Rt * rd;
    float tIn, tOut; int fIn, fOut;
    bool stone = hitStone(lro, lrd, tIn, tOut, fIn, fOut);

    // The Dark Side's beam and spectrum, hidden by the stone so they stop and
    // start exactly at its edges
    if (beamWeight > 0.001 && !stone && !mark) {
        vec2 beamEnd = uBeamHit > 0.5 ? uEntry : uSource + normalize(uEntry - uSource) * 4.0;
        float db = segment(sp, uSource, beamEnd);
        col += beamWeight * vec3(1.0) * (6.0 * exp(-pow(db / (1.3 * px), 2.0)) + 0.35 * exp(-db / 0.006) + 0.05 * exp(-db / 0.03));
        if (uBeamHit > 0.5) {
            float along;
            float u = fanCoordinate(sp - uExit, along);
            if (along > 0.0 && u > -0.5 && u < 1.5) {
                // soft at its edges by a pixel or two, whatever its width
                float soft = 1.5 * px / max(along * abs(atan(uFanB.y, uFanB.x) - atan(uFanA.y, uFanA.x)), 1e-4);
                float inside = smoothstep(-soft, 0.0, u) * (1.0 - smoothstep(1.0, 1.0 + soft, u));
                col += beamWeight * spectrum(clamp(u, 0.0, 1.0)) * 1.25 * inside;
            }
        }
    }

    if (stone) {
        vec3 lp = lro + lrd * tIn;
        vec3 nL = uPlanes[fIn].xyz;
        vec3 glass = vec3(traceGlass(0, lp, lrd, nL), traceGlass(1, lp, lrd, nL), traceGlass(2, lp, lrd, nL));

        // The edges: the back ones straight through the glass, then the front
        // ones and the outline, as lines of light above white
        float w = uLinePx * 1.2 * (CAM_Z / FOCAL) * px;
        vec3 lb = lro + lrd * tOut;
        glass += vec3(1.0) * 0.9 * (1.0 - smoothstep(0.0, 1.4 * w, edgeDistance(lb, fOut) - 0.4 * w));
        glass += vec3(1.0) * 2.4 * (1.0 - smoothstep(0.0, 1.4 * w, edgeDistance(lp, fIn) - 0.6 * w));
        glass += vec3(1.0) * 2.6 * (1.0 - smoothstep(0.0, 0.020, tOut - tIn));
        col = glass;
    }

    // Where the beam strikes: a star of light
    if (beamWeight > 0.001 && uBeamHit > 0.5 && !mark) {
        vec2 d = sp - uEntry;
        float star = exp(-abs(d.x) / 0.010) * exp(-abs(d.y) / (1.2 * px)) + exp(-abs(d.y) / 0.010) * exp(-abs(d.x) / (1.2 * px));
        col += beamWeight * vec3(1.0) * (star * 1.2 + 6.0 * exp(-length(d) / 0.0018) + 0.08 * exp(-length(d) / 0.012));
    }

    // Corners that catch the light, in the light's own colour
    for (int i = 0; i < 13; ++i) {
        vec3 world = uRot * uSparks[i] + vec3(uPos, 0.0);
        vec3 nw = normalize(uRot * (uSparks[i] * vec3(1.0, 0.6, 1.0)));
        vec3 vw = normalize(vec3(0.0, 0.0, CAM_Z) - world);
        if (dot(nw, vw) < 0.05) continue;
        vec3 catchLight = scene(reflect(-vw, nw));
        float s = clamp(dot(catchLight, vec3(0.2126, 0.7152, 0.0722)) / 6.0, 0.0, 1.0);
        if (s < 0.02) continue;
        vec3 tint = catchLight / max(max(catchLight.r, max(catchLight.g, catchLight.b)), 1e-4);
        vec2 d = sp - project(world);
        float arm = 0.016 * s;
        float star = exp(-abs(d.x) / arm) * exp(-abs(d.y) / (1.4 * px)) + exp(-abs(d.y) / arm) * exp(-abs(d.x) / (1.4 * px));
        col += tint * s * (2.5 * star + 4.0 * exp(-length(d) / 0.0025));
    }

    col *= uExposure;
    if (mark) {
        // Glass is opaque here; the sparks around it are light added over
        // whatever is behind, so their alpha is their brightness.
        vec3 c = encodeSrgb(aces(col));
        fragColor = vec4(c, stone ? 1.0 : max(c.r, max(c.g, c.b)));
    } else if (uOutput == 1) {
        fragColor = vec4(col, 1.0);                    // scRGB: 1.0 is SDR white
    } else {
        vec3 c = encodeSrgb(aces(col));
        c += (hash(frag + fract(uTime)) - 0.5) / 255.0;  // dither the dark gradients
        fragColor = vec4(c, 1.0);
    }
}
