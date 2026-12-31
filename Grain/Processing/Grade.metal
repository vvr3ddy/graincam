#include <metal_stdlib>
#include <CoreImage/CoreImage.h>
using namespace metal;

// Components are display-referred sRGB. Hue wraps at 1.0.
static float3 toHSL(float3 rgb) {
    float hi = max3(rgb.r, rgb.g, rgb.b);
    float lo = min3(rgb.r, rgb.g, rgb.b);
    float diff = hi - lo;
    float light = (hi + lo) * 0.5f;
    if (diff < 0.00001f) return float3(0, 0, light);
    float hue = hi == rgb.r ? (rgb.g - rgb.b) / diff :
                hi == rgb.g ? 2 + (rgb.b - rgb.r) / diff : 4 + (rgb.r - rgb.g) / diff;
    return float3(fract(hue / 6), diff / max(0.00001f, 1 - abs(2 * light - 1)), light);
}

static float3 fromHSL(float3 hsl) {
    float3 ramp = abs(fract(hsl.x + float3(0, 2.0f/3, 1.0f/3)) * 6 - 3);
    return hsl.z + (saturate(ramp - 1) - 0.5f) * (1 - abs(2*hsl.z - 1)) * hsl.y;
}

static float3 wheel(float2 xy) {
    return 0.24f * float3(xy.x, -0.5f * xy.x + 0.8660254f * xy.y, -0.5f * xy.x - 0.8660254f * xy.y);
}

// Quadratic Bezier through a draggable midpoint. The control point is
// recovered from the requested value at x=0.5.
static float3 bend(float3 rgb, float3 midpoint) {
    return rgb + midpoint * rgb * (1 - rgb);
}

static float luminance(float3 rgb) {
    return dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
}

static float3 adjustHSL(float3 rgb, float3 reds, float3 yellows, float3 greens,
                        float3 cyans, float3 blues, float3 magentas,
                        float hue, float saturation) {
    float3 hsl = toHSL(saturate(rgb));
    float sector = hsl.x * 6;
    float3 bands[] = { reds, yellows, greens, cyans, blues, magentas, reds };
    int i = min(5, int(sector));
    float3 delta = mix(bands[i], bands[i + 1], smoothstep(0.0f, 1.0f, fract(sector)));
    hsl.x = fract(hsl.x + hue + delta.x / 6);
    hsl.y = saturate(hsl.y * (1 + saturation) * (1 + delta.y));
    hsl.z = saturate(hsl.z + hsl.y * delta.z * 0.5f);
    return fromHSL(hsl);
}

// Two monotone half-range bends compose with the original midpoint curve.
// Zero local bends preserve the single-handle rendering of older recipes.
static float3 curve(float3 x, float3 lower, float3 center, float3 upper) {
    float3 segment = step(0.5f, x);
    float3 local = bend(2 * x - segment, mix(lower, upper, segment));
    return bend(0.5f * (local + segment), center);
}

// Preserve the fifteen-vector ABI in Engine.uniforms. high.z carries film fade.
extern "C" [[ stitchable ]] float4 grade(coreimage::sample_t pixel,
    float4 red, float4 green, float4 blue, float4 tone, float4 balance,
    float4 range, float4 curves, float4 lowMid, float4 high,
    float4 reds, float4 yellows, float4 greens, float4 cyans, float4 blues, float4 magentas) {
    float3 rgb = float3(dot(pixel.rgb, red.xyz), dot(pixel.rgb, green.xyz), dot(pixel.rgb, blue.xyz));
    rgb *= exp2(tone.x);
    // Retain highlight headroom through the bounded HSL and curve transforms.
    float3 excess = max(rgb - 1.0f, 0.0f);
    rgb = saturate(rgb);
    rgb += float3(balance.x + balance.y, -balance.y, balance.y - balance.x) * rgb * (1 - rgb);
    rgb = adjustHSL(rgb, reds.xyz, yellows.xyz, greens.xyz, cyans.xyz, blues.xyz,
                    magentas.xyz, balance.z, tone.z);

    float y = saturate(luminance(rgb));
    float low = (1 - y) * (1 - y);
    float mid = 4 * y * (1 - y);
    float bright = y * y;
    rgb += wheel(lowMid.xy) * low + wheel(lowMid.zw) * mid + wheel(high.xy) * bright;

    y = saturate(luminance(rgb));
    rgb += range.x * (1-y) * (1-y) * 0.45f;
    rgb -= range.y * y * y * 0.35f;
    rgb = curve(saturate(rgb), float3(red.w, green.w, blue.w), curves.xyz,
                float3(reds.w, greens.w, blues.w));
    rgb = curve(rgb, float3(high.w), float3(curves.w), float3(magentas.w));
    rgb = (rgb - 0.42f) * exp2(tone.y * 0.8f) + 0.42f;

    // Gamma acts on display values in [0,1]. The shoulder receives the excess.
    excess += max(rgb - 1.0f, 0.0f);
    rgb = pow(saturate(rgb), float3(exp2(-tone.w))) + excess;
    y = saturate(luminance(rgb));
    float toe = 1 - smoothstep(0.0f, 0.45f, y);
    float tip = smoothstep(0.55f, 1.0f, y);
    rgb -= clamp(range.z, -0.15f, 0.15f) * toe;
    rgb -= clamp(range.w - 1, -0.15f, 0.15f) * tip;
    rgb += high.z * 0.15f * (1 - smoothstep(0.0f, 0.7f, y));
    float3 shoulder = max(rgb - 0.72f, 0.0f);
    rgb -= shoulder - shoulder / (1 + shoulder * saturate(balance.w) * 4);
    return float4(saturate(rgb), pixel.a);
}

// Integer cell coordinates in the crop, independent of CI tile order and frame time.
static float3 grainSample(uint2 cell, uint seed) {
    uint3 bits = (cell.x * 1597334677u ^ cell.y * 3812015801u ^ seed)
                 + uint3(113u, 773u, 1607u);
    bits = (bits ^ (bits >> 16)) * 0x7feb352du;
    bits = (bits ^ (bits >> 15)) * 0x846ca68bu;
    bits ^= bits >> 16;
    return float3(bits >> 8) * (1.0f / 16777216.0f) - 0.5f;
}

extern "C" [[ stitchable ]] float4 filmGrain(coreimage::sample_t pixel, float4 geometry,
                                            float2 response, coreimage::destination dest) {
    float2 position = max((dest.coord() - geometry.xy) / geometry.z, 0.0f);
    uint2 cell = uint2(floor(position));
    float3 n = grainSample(cell, uint(geometry.w));
    float3 grain = mix(float3(n.r), n, response.y);
    float y = saturate(luminance(pixel.rgb));
    float amount = response.x * (0.04f + 0.52f * y * (1-y));
    return float4(saturate(pixel.rgb + grain * amount), pixel.a);
}

// Finder aids run after grading. Never include these in still renders.
extern "C" [[ stitchable ]] float4 guides(coreimage::sample_t pixel, coreimage::sample_t edges,
                                        float2 enabled, coreimage::destination dest) {
    float2 xy = dest.coord();
    if (enabled.x > 0 && max(pixel.r, max(pixel.g, pixel.b)) >= 0.985f && fract((xy.x + xy.y)/18) < 0.5f)
        return float4(0.05f, 0.05f, 0.05f, 1);
    if (enabled.y > 0 && luminance(edges.rgb) > 0.32f)
        return float4(1, 0.45f, 0.16f, 1);
    return pixel;
}
