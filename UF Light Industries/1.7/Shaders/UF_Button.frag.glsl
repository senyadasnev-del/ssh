#version 450

// UF_Button — 超级工作台自定义按钮（移植自 1.6 ShaderLab/CG 版 UFButton.shader）
// 视觉：rgba(60,90,160,0.75) 纯色方角实底 + 白色内嵌文字（文字仍由 C# 层绘制）。
// 动画：悬停提亮 + 斜向流光；点击中心亮闪 + 扩散光环。
// 与 1.6 的差异：
//   1. 删除 _GUIClipTexture / unity_GUIClipTextureMatrix —— 裁剪交给 ImGui 的 ClipRect scissor。
//   2. _Time.y → _AgeSecs（UFButtonPainter 逐材质注入）。
//   3. HLSL → GLSL：frac → fract、lerp → mix、saturate → clamp、fwidth 保留。
// 颜色统一由 C#（UFButtonPainter）以向量注入，shader 默认值仅作兜底 —— 两端须同步（ADR 0017/0021）。
// 注意：Waylith 无独立 alpha 混合通道（仅 blendSrcFactor/blendDstFactor），
//       1.6 的 "Blend SrcAlpha OneMinusSrcAlpha, One OneMinusSrcAlpha" 退化为 Alpha 模式。

layout(location = 0) in vec4 vColor;
layout(location = 1) in vec2 vUv;

layout(location = 0) out vec4 outColor;

layout(set = 2, binding = 0) uniform MaterialUniforms
{
    vec4  _TopColor;    // @color @default = vec4(0.235, 0.353, 0.706, 0.75)
    vec4  _BaseColor;   // @color @default = vec4(0.235, 0.353, 0.706, 0.75)
    vec4  _BottomColor; // @color @default = vec4(0.235, 0.353, 0.706, 0.75)
    vec4  _BorderColor; // @color @default = vec4(0.604, 0.722, 1.000, 1.0)
    float _Hover;       // @default = 0.0
    float _Press;       // @default = 0.0
    float _SweepOffset; // @default = 0.0
    float _AgeSecs;     // @default = 0.0
} u;

void main()
{
    vec2 uv = vUv;

    // 方角直边：整个 quad 即按钮，无圆角/切角。
    // 纯色底：三色常量同值（保留三段插值以兼容历史注入管线）。
    vec3 col = (uv.y > 0.5)
        ? mix(u._BaseColor.rgb, u._TopColor.rgb, (uv.y - 0.5) * 2.0)
        : mix(u._BottomColor.rgb, u._BaseColor.rgb, uv.y * 2.0);

    // 悬停：提亮 + 轻微上光。
    col *= 1.0 + u._Hover * 0.22;
    col += u._Hover * 0.03;

    // 1px 屏幕像素描边（fwidth 抗锯齿），悬停时向 _BorderColor 靠拢。
    vec2 px = fwidth(uv) + 1e-5;
    float bx = min(uv.x, 1.0 - uv.x) / px.x;
    float by = min(uv.y, 1.0 - uv.y) / px.y;
    float border = clamp(1.0 - min(bx, by), 0.0, 1.0);
    col = mix(col, u._BorderColor.rgb, border * (0.35 + 0.65 * u._Hover));

    // 流光：斜向高光带自左向右循环扫过（仅悬停可见）。
    float t = fract(u._AgeSecs / 1.4 + u._SweepOffset);
    float sweepX = t * 1.5 - 0.25;
    float skew = (uv.y - 0.5) * 0.35;
    float sweep = exp(-abs((uv.x - sweepX - skew) / 0.16)) * u._Hover;
    col += sweep * 0.38;

    // 点击：中心亮闪 + 扩散光环（_Press 1→0 时环半径 0→0.85）。
    float r = length(uv - 0.5);
    float ringR = (1.0 - u._Press) * 0.85;
    float ring = clamp(1.0 - abs(r - ringR) * 9.0, 0.0, 1.0) * u._Press * u._Press;
    float flash = u._Press * u._Press * 0.45 * (1.0 - r);
    col += u._BorderColor.rgb * (ring * 0.9 + flash);

    // 纯色半透明：输出 alpha 乘底色 alpha，与 CPU 回退 rgba(60,90,160,0.75) 观感一致。
    outColor = vec4(col, u._BaseColor.a);
}
