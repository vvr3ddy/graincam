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

extern "C" [[ stitchable ]] float4 grade(coreimage::sample_t pixel,
    float4 red, float4 green, float4 blue, float4 tone, float4 balance,
    float4 range, float4 curves, float4 lowMid, float4 high,
    float4 reds, float4 yellows, float4 greens, float4 cyans, float4 blues, float4 magentas) {
    float3 rgb = float3(dot(pixel.rgb, red.xyz), dot(pixel.rgb, green.xyz), dot(pixel.rgb, blue.xyz));
    rgb *= exp2(tone.x);
    rgb += float3(balance.x + balance.y, -balance.y, balance.y - balance.x) * rgb * (1 - rgb);
    float3 hsl = toHSL(saturate(rgb));
    float sector = hsl.x * 6;
    float3 bands[] = { reds.xyz, yellows.xyz, greens.xyz, cyans.xyz, blues.xyz, magentas.xyz, reds.xyz };
    int i = min(5, int(sector));
    float3 delta = mix(bands[i], bands[i+1], smoothstep(0.0f, 1.0f, fract(sector)));
    hsl.x += balance.z + delta.x / 6;
    hsl.z = saturate(hsl.z + hsl.y * delta.z * 0.5f);
    hsl.y = saturate(hsl.y * (1 + tone.z) * (1 + delta.y));
    rgb = fromHSL(hsl);
    float y = hsl.z;
    float mid = 4 * y * (1-y);
    rgb += wheel(lowMid.xy) * (1-y)*(1-y) + wheel(lowMid.zw) * mid + wheel(high.xy) * y*y;
    rgb = pow(saturate((rgb - 0.42f) * (1 + tone.y * 0.8f) + 0.42f), float3(exp2(-tone.w)));
    rgb += mid * (range.x * (1-y)*(1-y) + range.y * y*y) * 0.45f;
    rgb = bend(saturate(rgb), curves.xyz);
    rgb = bend(saturate(rgb), float3(curves.w));
    float3 shoulder = max(rgb - 0.72f, 0.0f);
    rgb -= shoulder - shoulder / (1 + shoulder * balance.w * 4);
    return float4(saturate(mix(float3(range.z), float3(range.w), rgb)), pixel.a);
}

// Finder aids run after grading. Never include these in still renders.
extern "C" [[ stitchable ]] float4 guides(coreimage::sample_t pixel, coreimage::sample_t edges,
                                        float2 enabled, coreimage::destination dest) {
    float2 xy = dest.coord();
    if (enabled.x > 0 && max(pixel.r, max(pixel.g, pixel.b)) >= 0.985f && fract((xy.x + xy.y)/18) < 0.5f)
        return float4(0.05f, 0.05f, 0.05f, 1);
    if (enabled.y > 0 && dot(edges.rgb,float3(0.2126f,0.7152f,0.0722f)) > 0.32f)
        return float4(1, 0.45f, 0.16f, 1);
    return pixel;
}
