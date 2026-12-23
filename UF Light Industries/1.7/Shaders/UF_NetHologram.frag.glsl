#version 450

// UF_NetHologram — 全息网络背景（移植自 1.6 ShaderLab/CG 版 NetHologram.shader，
// 其本身是 Shadertoy GLSL 的移植，此处回到原生 GLSL 450）
// 与 1.6 的差异：
//   1. _ScreenParams.xy → gl_FragCoord.xy（配合 _ScreenSize 做居中/纵横比换算）。
//      Vulkan 的 gl_FragCoord 原点在左上、y 向下，而 1.6 的 ComputeScreenPos 是 y 向上，
//      故先按 _ScreenSize.y 翻转 y，保持与 1.6 逐像素一致。
//   2. _Time.y → _AgeSecs（引擎无全局时间，由 HologramPainter 逐材质注入）。
//   3. HLSL → GLSL：frac → fract、lerp → mix、mul(rot, uv) 展开为显式表达式，
//      内置 smoothstep 换成本文件的 S()，以支持 S(a>b) 这种反向 edge（内置版本此时为 UB）。
// 可视化原型：docs/ui-prototype/net-hologram-preview.html（与本文件逐行同源）

layout(location = 0) in vec4 vColor;
layout(location = 1) in vec2 vUv;

layout(location = 0) out vec4 outColor;

layout(set = 2, binding = 0) uniform MaterialUniforms
{
    vec4  _BackgroundColor; // @color @default = vec4(0.1255, 0.1725, 0.2667, 0.65)
    vec4  _NetColor;        // @color @default = vec4(0.2980, 0.4627, 0.7804, 1.0)
    vec4  _ScreenSize;      // @default = vec4(1920.0, 1080.0, 0.0, 0.0)
    float _NetIntensity;    // @default = 0.15
    float _Speed;           // @default = 0.2
    float _AgeSecs;         // @default = 0.0
} u;

#define NUM_LAYERS 4

// 支持反向 edge 的 smoothstep（HLSL 语义）。
float S(float a, float b, float t)
{
    float x = clamp((t - a) / (b - a), 0.0, 1.0);
    return x * x * (3.0 - 2.0 * x);
}

float N21(vec2 p)
{
    vec3 a = fract(vec3(p.xyx) * vec3(213.897, 653.453, 253.098));
    a += dot(a, a.yzx + 79.76);
    return fract((a.x + a.y) * a.z);
}

vec2 GetPos(vec2 id, vec2 offs, float t)
{
    float n = N21(id + offs);
    float n1 = fract(n * 10.0);
    float n2 = fract(n * 100.0);
    float a = t + n;
    return offs + vec2(sin(a * n1), cos(a * n2)) * 0.4;
}

float df_line(vec2 a, vec2 b, vec2 p)
{
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

float NetLine(vec2 a, vec2 b, vec2 uv)
{
    float r1 = 0.04;
    float r2 = 0.01;

    float d = df_line(a, b, uv);
    float d2 = length(a - b);
    float fade = S(1.5, 0.5, d2);

    fade += S(0.05, 0.02, abs(d2 - 0.75));
    return S(r1, r2, d) * fade;
}

float NetLayer(vec2 st, float n, float t)
{
    vec2 id = floor(st) + n;

    st = fract(st) - 0.5;

    vec2 p[9];
    for (int y = -1; y <= 1; y++)
    {
        for (int x = -1; x <= 1; x++)
        {
            p[(y + 1) * 3 + (x + 1)] = GetPos(id, vec2(float(x), float(y)), t);
        }
    }

    float m = 0.0;
    float sparkle = 0.0;

    for (int i = 0; i < 9; i++)
    {
        m += NetLine(p[4], p[i], st);

        float d = length(st - p[i]);

        float s = 0.005 / (d * d);
        s *= S(1.0, 0.7, d);
        float pulse = sin((fract(p[i].x) + fract(p[i].y) + t) * 5.0) * 0.4 + 0.6;
        pulse = pow(pulse, 20.0);

        s *= pulse;
        sparkle += s;
    }

    m += NetLine(p[1], p[3], st);
    m += NetLine(p[1], p[5], st);
    m += NetLine(p[7], p[5], st);
    m += NetLine(p[7], p[3], st);

    float sPhase = (sin(t + n) + sin(t * 0.1)) * 0.25 + 0.5;
    sPhase += pow(sin(t * 0.1) * 0.5 + 0.5, 50.0) * 5.0;
    m += sparkle * sPhase;

    return m;
}

void main()
{
    // gl_FragCoord 原点左上、y 向下 → 翻转回 1.6 的 y 向上。
    vec2 fragCoord = vec2(gl_FragCoord.x, u._ScreenSize.y - gl_FragCoord.y);
    vec2 uv = (fragCoord - u._ScreenSize.xy * 0.5) / u._ScreenSize.y;

    float timeRaw = u._AgeSecs * u._Speed;
    float t = timeRaw * 0.1;

    float s = sin(t);
    float c = cos(t);
    // 1.6: mul(float2x2(c,-s,s,c), uv) —— 行主序 [[c,-s],[s,c]]，此处显式展开。
    vec2 st = vec2(c * uv.x - s * uv.y, s * uv.x + c * uv.y);

    float m = 0.0;
    for (int k = 0; k < NUM_LAYERS; k++)
    {
        float fi = k / float(NUM_LAYERS);
        float z = fract(t + fi);
        float size = mix(15.0, 1.0, z);
        float fade = S(0.0, 0.6, z) * S(1.0, 0.8, z);

        m += fade * NetLayer(st * size, fi, timeRaw);
    }

    // 暗角只压网络层，背景保持固定色。
    m *= clamp(1.0 - dot(uv, uv), 0.0, 1.0);

    float blend = clamp(m * u._NetIntensity, 0.0, 1.0);
    vec3  rgb = mix(u._BackgroundColor.rgb, u._NetColor.rgb, blend);
    float a   = mix(u._BackgroundColor.a, 1.0, blend);

    outColor = vec4(rgb, a);
}
