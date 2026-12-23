#version 450

// UF_Ring — 进度环（移植自 1.6 ShaderLab/CG 版 Ring.shader）
// 与 1.6 的差异：
//   1. 删除 _GUIClipTexture / unity_GUIClipTextureMatrix —— Waylith 的 IMGUI 由 ImGui 承载，
//      材质绘制挂在 ImGui draw list 上，裁剪由 draw command 的 ClipRect（scissor）完成。
//   2. 删除顶点阶段（UnityObjectToClipPos），省略 vertexShaderFileName 走默认顶点阶段，
//      默认阶段提供 vColor(location 0) / vUv(location 1)。
//   3. HLSL → GLSL：atan2(y,x) → atan(y,x)、saturate → clamp、fwidth 保留。
// UV 约定与 1.6 一致：vUv.y = 1 为 Graphics.DrawTexture 源矩形顶部。

layout(location = 0) in vec4 vColor;
layout(location = 1) in vec2 vUv;

layout(location = 0) out vec4 outColor;

layout(set = 2, binding = 0) uniform MaterialUniforms
{
    vec4  _ArcColor;   // @color @default = vec4(1.0, 1.0, 1.0, 1.0)
    vec4  _TrackColor; // @color @default = vec4(0.220, 0.239, 0.267, 1.0)
    float _Fraction;   // @default = 0.5
} u;

const float TAU = 6.28318530718;

void main()
{
    vec2  p = (vUv - 0.5) * 64.0;
    float radius = length(p);
    float halfWidth = 3.0;
    float ringDistance = abs(radius - 27.0) - halfWidth;
    float aa = max(fwidth(radius), 0.001);
    float track = clamp(0.5 - ringDistance / aa, 0.0, 1.0);

    float angle = atan(p.x, p.y);
    if (angle < 0.0)
        angle += TAU;

    float fraction = clamp(u._Fraction, 0.0, 1.0);
    float end = fraction * TAU;
    vec2  endpoint = vec2(sin(end), cos(end)) * 27.0;
    float caps = min(length(p - vec2(0.0, 27.0)), length(p - endpoint)) - halfWidth;
    float arcDistance = (angle <= end) ? ringDistance : caps;
    float arc = (fraction <= 0.0) ? 0.0
              : ((fraction >= 1.0) ? track
              : clamp(0.5 - arcDistance / aa, 0.0, 1.0));

    // 弧线压轨道一次（直通 alpha），避免出现双重混合的暗边。
    float arcAlpha   = arc * u._ArcColor.a;
    float trackAlpha = track * u._TrackColor.a * (1.0 - arcAlpha);
    float alpha = arcAlpha + trackAlpha;
    vec3  rgb = (u._ArcColor.rgb * arcAlpha + u._TrackColor.rgb * trackAlpha) / max(alpha, 0.00001);

    outColor = vec4(rgb, alpha);
}
