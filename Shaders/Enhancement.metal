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

    float amt = clamp(p.localStructure * p.intensity * 1.35, 0.0, 1.75);
    float3 sharpened = src + detail * amt + wideDetail * amt * 0.25;
    sharpened += detail * p.skinStrength * p.intensity * 0.4;

    float mid = 0.5;
    float3 toned = sharpened + (sharpened - mid) * p.localTone * p.intensity * 0.7;

    float luma = dot(toned, float3(0.2126, 0.7152, 0.0722));
    float sat = 1.0 + p.colorStrength * p.intensity * 0.45;
    float3 colored = mix(float3(luma), toned, sat);

    float3 grain = detail * p.grainPreserve * 0.85;
    float3 withGrain = colored + grain;

    float enhanceMix = clamp(p.intensity * (0.55 + m * 0.45), 0.0, 1.0);
    enhanceMix *= mix(1.0, 1.0 - p.faceProtect * 0.85, 1.0 - m);
    float3 enhanced = mix(src, withGrain, enhanceMix);

    float preserve = clamp(p.tonePreserve * (1.0 - p.intensity * 0.35), 0.0, 0.85);
    float3 finalRGB = mix(enhanced, src, preserve);

    float dither = (fract(sin(dot(float2(gid), float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
    finalRGB = clamp(finalRGB + dither, 0.0, 1.0);

    outTex.write(float4(finalRGB, src4.a), gid);
}
