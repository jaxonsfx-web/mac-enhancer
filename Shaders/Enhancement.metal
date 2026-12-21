#include <metal_stdlib>
using namespace metal;

struct EnhanceParams {
    float intensity;
    float localTone;
    float localStructure;
    float skinStrength;
    float colorStrength;
    float tonePreserve;
    float grainPreserve;
    float faceProtect;
    float feather;
};

static float3 sampleBlur3(texture2d<float, access::read> tex, uint2 gid) {
    float3 sum = float3(0.0);
    float cnt = 0.0;
    int w = int(tex.get_width());
    int h = int(tex.get_height());
    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            int x = clamp(int(gid.x) + dx, 0, w - 1);
            int y = clamp(int(gid.y) + dy, 0, h - 1);
            sum += tex.read(uint2(x, y)).rgb;
            cnt += 1.0;
        }
    }
    return sum / max(cnt, 1.0);
}

static float3 sampleBlur5(texture2d<float, access::read> tex, uint2 gid) {
    float3 sum = float3(0.0);
    float cnt = 0.0;
    int w = int(tex.get_width());
    int h = int(tex.get_height());
    for (int dy = -2; dy <= 2; dy++) {
        for (int dx = -2; dx <= 2; dx++) {
            float weight = 1.0 / (1.0 + float(abs(dx) + abs(dy)));
            int x = clamp(int(gid.x) + dx, 0, w - 1);
            int y = clamp(int(gid.y) + dy, 0, h - 1);
            sum += tex.read(uint2(x, y)).rgb * weight;
            cnt += weight;
        }
    }
    return sum / max(cnt, 1.0);
}

kernel void enhanceKernel(
    texture2d<float, access::read>  inTex   [[texture(0)]],
    texture2d<float, access::read>  maskTex [[texture(1)]],
    texture2d<float, access::write> outTex  [[texture(2)]],
    constant EnhanceParams &p               [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]])
{
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;

    float4 src4 = inTex.read(gid);
    float3 src = src4.rgb;
    float maskVal = maskTex.read(gid).r;
    float m = smoothstep(0.0, max(p.feather, 0.001), maskVal);

    float3 blur3 = sampleBlur3(inTex, gid);
    float3 blur5 = sampleBlur5(inTex, gid);
    float3 detail = src - blur3;
    float3 wideDetail = src - blur5;

    // Sharpen luminance edges gently; avoid amplifying chroma noise and film grain.
    float detailLuma = dot(detail, float3(0.2126, 0.7152, 0.0722));
    float edge = smoothstep(0.010, 0.055, abs(detailLuma));
    float structure = clamp(p.localStructure * p.intensity, 0.0, 1.0);
    float3 sharpened = src
        + detail * (structure * 0.42 * edge)
        + wideDetail * (structure * 0.06);

    // Keep local contrast subtle to avoid crushed highlights and harsh shadows.
    float toneAmount = clamp(p.localTone * p.intensity * 0.16, 0.0, 0.12);
    float3 toned = sharpened + (sharpened - 0.5) * toneAmount;

    float luma = dot(toned, float3(0.2126, 0.7152, 0.0722));
    float saturation = 1.0 + clamp(p.colorStrength, 0.0, 1.0) * 0.10;
    float3 colored = mix(float3(luma), toned, saturation);

    // Grain preservation means retaining source texture, not inventing extra grain.
    float3 withTexture = mix(colored, src + detail * 0.10, clamp(p.grainPreserve, 0.0, 1.0) * 0.12);

    float faceMask = 1.0 - m;
    float protection = clamp(p.faceProtect, 0.0, 1.0) * faceMask;
    float enhanceMix = clamp(p.intensity * m * (1.0 - protection), 0.0, 0.65);
    float3 enhanced = mix(src, withTexture, enhanceMix);

    // Tone preservation keeps the result close to the original colour and exposure.
    float preserve = clamp(p.tonePreserve, 0.0, 0.95);
    float3 finalRGB = mix(enhanced, src, preserve * 0.45);
    finalRGB = clamp(finalRGB, 0.0, 1.0);

    float dither = (fract(sin(dot(float2(gid), float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
    finalRGB = clamp(finalRGB + dither, 0.0, 1.0);

    outTex.write(float4(finalRGB, src4.a), gid);
}
