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
    float  cnt = 0.0;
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
    return sum / cnt;
}

// Lightweight CAS-style contrast adaptive sharpen
static float3 casSharpen(float3 center, float3 blur, float amount) {
    float3 diff = center - blur;
    float luma = dot(center, float3(0.2126, 0.7152, 0.0722));
    // Reduce sharpening in flat / dark regions
    float adaptive = smoothstep(0.05, 0.25, luma) * amount;
    return center + diff * adaptive;
}

kernel void enhanceKernel(
    texture2d<float, access::read>  inTex   [[texture(0)]],
    texture2d<float, access::read>  maskTex [[texture(1)]],
    texture2d<float, access::write> outTex  [[texture(2)]],
    constant EnhanceParams &p               [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]])
{
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;

    float4 src = inTex.read(gid);
    float  maskVal = maskTex.read(gid).r;   // 0 = protect, 1 = enhance
    float  m = smoothstep(0.0, max(p.feather, 0.001), maskVal);

    float3 blur = sampleBlur3(inTex, gid);
    float3 detail = src.rgb - blur;

    // Structure / CAS
    float structureAmt = p.localStructure * p.intensity * (0.55 + p.skinStrength * 0.45);
    float3 structured = casSharpen(src.rgb, blur, structureAmt);
    structured += detail * structureAmt * 0.35;

    // Local tone
    float3 tone = structured;
    float mid = 0.5;
    tone = tone + (tone - mid) * p.localTone * p.intensity * 0.55;

    // Colour
    float luma = dot(tone, float3(0.2126, 0.7152, 0.0722));
    float3 colored = mix(float3(luma), tone, 0.45 + p.colorStrength * 0.55);

    // Grain re-injection
    float3 grain = detail * p.grainPreserve * 0.65;
    float3 withGrain = colored + grain;

    // Face / skin protection
    float protect = mix(1.0, 1.0 - p.faceProtect, m);
    float3 protectedRGB = mix(src.rgb, withGrain, protect * p.intensity);

    // Tone preservation
    float3 finalRGB = mix(protectedRGB, src.rgb, p.tonePreserve * (1.0 - p.intensity * 0.5));

    // Soft clamp + tiny dither to reduce banding on 8-bit paths
    float dither = (fract(sin(dot(float2(gid), float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
    finalRGB = clamp(finalRGB + dither, 0.0, 1.0);

    outTex.write(float4(finalRGB, src.a), gid);
}
