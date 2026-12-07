// SpreadWave —— 动态扩散（波纹）着色器
// 四种扩散模式，共用同一套波峰/颜色/衰减模型:
//   Radial     径向, 石子入水: 半径方向 0 -> 1
//   Linear     线性, 等相位面是垂直于 _Angle 的直线, 从一侧扫到另一侧
//   Symmetric  对称, 从中轴线 (过 _Center、方向 _Angle) 同时向两侧扩散
//   Fan        扇形, 以 _Angle 为中心、_FanAngle 度数的扇区里做径向扩散, 扇区外没有波峰
//              (_FanAngle = 360 时退化成整个圆, 等同 Radial)
//
// 反向 _Reverse 会把扩散坐标整体翻成 1 - d:
//   径向   -> 从外往里收，颜色贴图的左端对应最外圈
//   线性   -> 从右往左扫
//   对称   -> 两侧同时往中轴收
//
// 时间推进: travel = (seg + lerp(frac, ease(frac), _EaseAmount)) * _EaseCycle
//   每 _EaseCycle 秒一段，段内按 _EaseMode 的速度曲线推进，段与段之间位置连续，
//   _EaseAmount = 0 时退化成匀速。
//
// 两层合成:
//   第一层 主纹理 _MainTex, 原样保留(RGB × _BaseLevel), A 通道决定透明度
//   第二层 扩散亮度层, 波峰处按 _ColorA/_ColorB(或 _ColorTex) 叠加提亮, 越外越暗
//   亮度分三级: _BaseLevel 管主纹理层, _GlowBrightness 管扩散层, _Brightness 管整体输出
//   亮度层遮罩 _GlowMaskTex: 按主纹理 UV 采样 R 通道, 只让贴图上的亮区出现波峰
//   (_GlowMaskStrength = 0 时遮罩不生效, 与旧材质行为一致)
//   最终 col = (主纹理 + 亮度层) × _Brightness × _ColorMul
//   波峰不会抹掉主纹理, 只是把它提亮
//
// 中心: 默认取 UV 中间(_CenterX/_CenterY), 赋了 _CenterTex 就取贴图里不透明像素的位置。
//   判据是 alpha(颜色随意), 在顶点着色器里做 mip 金字塔搜索: 先用最模糊的 mip 12x12
//   粗搜(小点会被 mip 平均放大, 采得到), 再三级 8x8 细化, 精度约 0.1% UV。
//   中心贴图需要开启 Generate Mip Maps(默认就开), 并且不要有 alpha 裁剪。
//
// Unity 内置管线 (5.6 / 2019 均可)。默认透明队列 + SrcAlpha OneMinusSrcAlpha，
// 想要叠加光效把 Pass 里的 Blend 改成 Blend SrcAlpha One 即可。
Shader "SpreadWave"
{
    Properties
    {
        // ---------------- 颜色 / 主纹理层 ----------------
        _MainTex ("Main Texture (RGB) Alpha (A)", 2D) = "white" {}
        _BaseLevel ("Main Texture Level", Range(0, 2)) = 1
        _ColorTex ("Color Ramp (U = spread position)", 2D) = "white" {}
        _ColorTexStrength ("Color Ramp Strength", Range(0, 1)) = 0
        _ColorA ("Glow Inner / Start", Color) = (1, 1, 1, 1)
        _ColorB ("Glow Outer / End", Color) = (1, 1, 1, 1)
        _ColorMul ("Tint", Color) = (1, 1, 1, 1)
        _Brightness ("Total Brightness", Range(0, 3)) = 1
        _GlowBrightness ("Glow Layer Brightness", Range(0, 3)) = 1
        _GlowMaskTex ("Glow Layer Mask (R = show glow)", 2D) = "white" {}
        _GlowMaskStrength ("Glow Layer Mask Strength", Range(0, 1)) = 0
        _HuePreserve ("Keep Hue When Bright", Range(0, 1)) = 0.85
        _Opacity ("Opacity", Range(0, 1)) = 1

        // ---------------- 扩散 ----------------
        [Enum(Radial,0,Linear,1,Symmetric,2,Fan,3)] _Mode ("Spread Mode", Float) = 0
        _CenterTex ("Center Map (R = origin)", 2D) = "black" {}
        _CenterTexStrength ("Center Map Strength", Range(0, 1)) = 1
        _Reverse ("Reverse Direction", Range(0, 1)) = 0
        _Speed ("Spread Speed", Range(0, 8)) = 0.1
        [Enum(Linear,0,EaseIn,1,EaseOut,2,Smooth,3)] _EaseMode ("Speed Ease", Float) = 3
        _EaseAmount ("Ease Amount", Range(0, 1)) = 0
        _EaseCycle ("Ease Cycle (sec)", Range(0.05, 20)) = 2
        _Phase ("Phase", Range(0, 1)) = 0
        _CenterX ("Center X (UV)", Range(0, 1)) = 0.5
        _CenterY ("Center Y (UV)", Range(0, 1)) = 0.5
        _Radius ("Spread Range", Range(0.02, 2)) = 0.5
        _Angle ("Direction (deg)", Range(0, 360)) = 0
        _FanAngle ("Fan Angle (deg, 360 = full)", Range(0.5, 360)) = 90

        // ---------------- 波峰（亮度层） ----------------
        _Pulse ("Breath Amount", Range(0, 1)) = 0
        _PulseSpeed ("Breath Speed (Hz)", Range(0, 5)) = 0.5
        _RingFreq ("Peak Frequency", Range(0, 64)) = 8
        _RingWidth ("Peak Width", Range(0.02, 1)) = 0.4
        _RingGap ("Peak Gap", Range(0, 1)) = 0
        _RingSharpness ("Peak Edge (0=soft 1=hard)", Range(0, 1)) = 0.4
        _PeakProfile ("Peak Shape (0=flat 1=mountain)", Range(0, 1)) = 0
        _RingStrength ("Peak Strength", Range(0, 3)) = 1.2
        _WaveAlpha ("Alpha From Peak", Range(0, 1)) = 0

        // ---------------- 亮度衰减 ----------------
        _Decay ("Brightness Decay", Range(0, 1)) = 0.6
        _DecayPower ("Decay Curve", Range(0.1, 4)) = 1.5
    }

    SubShader
    {
        Tags
        {
            "Queue" = "Transparent"
            "RenderType" = "Transparent"
            "IgnoreProjector" = "True"
            "PreviewType" = "Plane"
        }
        LOD 100
        ZWrite Off
        Cull Off
        Blend SrcAlpha OneMinusSrcAlpha

        Pass
        {
            Name "FORWARD"

            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #pragma target 3.0
            #pragma exclude_renderers d3d9

            #include "UnityCG.cginc"

            sampler2D _ColorTex;
            sampler2D _MainTex;
            sampler2D _CenterTex;
            sampler2D _GlowMaskTex;
            float4 _MainTex_ST;
            float _CenterTexStrength;
            float4 _ColorA;
            float4 _ColorB;
            float4 _ColorMul;
            float _CenterX;
            float _CenterY;
            float _ColorTexStrength;
            float _Brightness;
            float _Opacity;
            float _Mode;
            float _Reverse;
            float _Speed;
            float _EaseMode;
            float _EaseAmount;
            float _EaseCycle;
            float _Phase;
            float _Radius;
            float _Angle;
            float _FanAngle;
            float _RingFreq;
            float _RingWidth;
            float _RingGap;
            float _RingSharpness;
            float _GlowBrightness;
            float _GlowMaskStrength;
            float _HuePreserve;
            float _Pulse;
            float _PulseSpeed;
            float _PeakProfile;
            float _RingStrength;
            float _BaseLevel;
            float _WaveAlpha;
            float _Decay;
            float _DecayPower;

            struct appdata
            {
                float4 vertex : POSITION;
                float2 uv : TEXCOORD0;
            };

            struct v2f
            {
                float4 pos : SV_POSITION;
                float2 uv : TEXCOORD0;
                float2 center : TEXCOORD1;
            };

            // 在 c 周围 ±span/2 的窗口里做 8x8 alpha 加权质心采样
            float2 RefineCenter(float2 c, float span, float lod)
            {
                float2 sum = 0.0;
                float wsum = 0.0;
                [unroll]
                for (int y = 0; y < 8; y++)
                {
                    [unroll]
                    for (int x = 0; x < 8; x++)
                    {
                        float2 p = c + ((float2(x, y) + 0.5) / 8.0 - 0.5) * span;
                        float a = tex2Dlod(_CenterTex, float4(p, 0.0, lod)).a;
                        sum += p * a;
                        wsum += a;
                    }
                }
                return (wsum > 0.0001) ? (sum / wsum) : c;
            }

            // 在中心贴图里找标记位置, 返回 float3(xy = 中心 uv, z = 是否命中 0/1)
            // 判据是 alpha: 任何颜色, 只要不透明就算中心(透明区域不算)
            // 金字塔搜索: 先用最模糊的 mip 粗搜(小点被 mip 平均放大, 一定采得到),
            //             再逐级降低 mip 收紧窗口, 最终精度约 0.1% UV
            // 在顶点着色器算一次再插值给片元, 开销只跟顶点数有关
            float3 FindCenterTex()
            {
                float2 sum = 0.0;
                float wsum = 0.0;
                [unroll]
                for (int y = 0; y < 12; y++)
                {
                    [unroll]
                    for (int x = 0; x < 12; x++)
                    {
                        float2 p = (float2(x, y) + 0.5) * (1.0 / 12.0);
                        float a = tex2Dlod(_CenterTex, float4(p, 0.0, 6.0)).a;
                        sum += p * a;
                        wsum += a;
                    }
                }

                // 整张图全透明(没赋中心贴图)时返回未命中, 交给 CenterX / CenterY 滑块
                if (wsum <= 0.0005)
                    return float3(0.5, 0.5, 0.0);

                float2 c = sum / wsum;
                // 逐级细化: 窗口从 1/6 收到 1/96, mip 从 4 -> 2 -> 0
                c = RefineCenter(c, 1.0 / 6.0, 4.0);
                c = RefineCenter(c, 1.0 / 48.0, 2.0);
                c = RefineCenter(c, 1.0 / 384.0, 0.0);

                return float3(saturate(c), 1.0);
            }

            v2f vert(appdata v)
            {
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = v.uv;

                // 中心: 默认贴图中间, 赋了中心贴图就取它不透明像素的位置
                float3 fc = FindCenterTex();
                float useTex = saturate(_CenterTexStrength) * fc.z;
                o.center = lerp(float2(_CenterX, _CenterY), fc.xy, useTex);
                return o;
            }

            // 0..1 的速度曲线，两端固定为 0 / 1，保证段与段之间位置连续不跳
            float EaseShape(float x, float mode)
            {
                x = saturate(x);
                if (mode < 0.5) return x;                                   // 匀速
                if (mode < 1.5) return x * x;                               // 慢起快收
                if (mode < 2.5) return 1.0 - (1.0 - x) * (1.0 - x);          // 快起慢收
                return x * x * (3.0 - 2.0 * x);                             // 两端慢, 段边界速度也连续
            }

            half4 frag(v2f i) : SV_Target
            {
                float2 uv = i.uv;
                float2 p = uv - i.center;
                float rad = max(_Radius, 0.001);
                float angRad = radians(_Angle);
                float2 dir = float2(cos(angRad), sin(angRad));

                // ---- 扩散坐标: 0 = 起点, 1 = 终点 ----
                float d;
                if (_Mode < 0.5)
                {
                    d = length(p) / rad;                    // 径向: 中心 -> 外缘
                }
                else if (_Mode < 1.5)
                {
                    d = dot(p, dir) / rad + 0.5;            // 线性: 中心在中间, 沿 dir 正向扫过
                }
                else if (_Mode < 2.5)
                {
                    d = abs(dot(p, dir)) / rad;             // 对称: 中轴线向两侧
                }
                else
                {
                    d = length(p) / rad;                    // 扇形: 距离同径向, 再乘角度遮罩
                }

                // ---- 扇形角度遮罩: 只保留以 Angle 为中心、FanAngle 度数的扇区 ----
                float fanMask = 1.0;
                if (_Mode > 2.5)
                {
                    if (_FanAngle >= 359.5)
                    {
                        fanMask = 1.0;                      // 360 度 = 整个圆, 等同径向
                    }
                    else
                    {
                        float rel = atan2(p.y, p.x) - angRad;
                        // 折回 -PI..PI
                        rel -= 6.2831853 * floor(rel / 6.2831853 + 0.5);
                        float halfFan = radians(clamp(_FanAngle, 0.5, 360.0)) * 0.5;
                        float soft = max(halfFan * 0.25, 0.01);
                        fanMask = 1.0 - smoothstep(halfFan - soft, halfFan + soft, abs(rel));
                    }
                }

                if (_Reverse > 0.5)
                    d = 1.0 - d;

                float c = saturate(d);

                // ---- 时间推进 + 速度缓动 ----
                float cyc = max(_EaseCycle, 0.01);
                float tt = _Time.y * max(_Speed, 0.0);
                float q = tt / cyc;
                float seg = floor(q);
                float fr = q - seg;
                float eased = lerp(fr, EaseShape(fr, _EaseMode), saturate(_EaseAmount));
                float travel = (seg + eased) * cyc;

                // ---- 波峰 ----
                // travel 是扩散坐标 d 上的推进量, 所以改 RingFreq 只改密度、不改视觉速度
                float phase = (d - travel) * max(_RingFreq, 0.0001) - _Phase;
                float k = frac(phase);
                // 波峰宽度占周期比例, Gap 越大波峰越窄、空隙越宽
                float halfW = 0.5 * max(_RingWidth, 0.002) * (1.0 - saturate(_RingGap) * 0.9);
                float x = abs(k - 0.5) / max(halfW, 0.0001);
                // Sharpness 0 = 从峰心就开始柔和衰减, 1 = 平顶 + 接近硬边
                float edge = lerp(0.90, 0.05, saturate(_RingSharpness));
                float peak = saturate(1.0 - smoothstep(1.0 - edge, 1.0, x));
                // Peak Shape: 0 = 峰内一样亮(平顶), 1 = 中间最亮、往两侧渐暗(山形)
                peak *= lerp(1.0, saturate(1.0 - x), saturate(_PeakProfile));
                // 扇形之外没有波峰
                peak *= fanMask;

                // ---- 亮度衰减: 起点最亮, 到终点按 DecayPower 压暗 ----
                float decay = lerp(1.0, pow(saturate(1.0 - c), max(_DecayPower, 0.01)), saturate(_Decay));

                // ---- 颜色: 两色渐变, 或按扩散位置采样颜色贴图的 U 轴 ----
                half3 ramp = tex2D(_ColorTex, float2(c, 0.5)).rgb;
                half3 grad = lerp(lerp(_ColorA.rgb, _ColorB.rgb, c), ramp, saturate(_ColorTexStrength));

                // ================= 两层合成 =================
                // 第一层: 主纹理, 原样保留(带 alpha 的贴图直接生效), 波峰不会把它抹掉
                half4 mainTex = tex2D(_MainTex, uv * _MainTex_ST.xy + _MainTex_ST.zw);
                half3 baseCol = mainTex.rgb * _BaseLevel;

                // 第二层: 扩散亮度层, 只在波峰处叠加提亮, 越靠外越暗
                // 呼吸: 波峰层亮度按正弦起伏, 0 = 不呼吸
                float breath = 1.0 + _Pulse * sin(_Time.y * max(_PulseSpeed, 0.001) * 6.2831853);
                half3 glow = grad * (peak * _RingStrength) * _GlowBrightness * decay * max(breath, 0.0);

                // ---- 亮度层遮罩: 按主纹理 UV 采样, R 通道决定这块地方能出多少亮度层 ----
                // 白 = 全亮(默认), 黑 = 完全没有波峰, 灰 = 按比例减弱; Strength = 0 时不生效
                half gmask = tex2D(_GlowMaskTex, uv * _MainTex_ST.xy + _MainTex_ST.zw).r;
                glow *= lerp(1.0, gmask, saturate(_GlowMaskStrength));

                half3 col = (baseCol + glow) * _Brightness * _ColorMul.rgb;

                // ---- 过曝保色相: 亮度拉高时不要让颜色先变成白 ----
                // 超出 1 的部分改成"该颜色最饱和的版本"(最大通道 = 1, 其余通道按原比例),
                // HuePreserve = 1 完全保色相, 0 = 原来的直接截断(会偏白)
                half mx = max(max(col.r, col.g), col.b);
                half3 clipCol = saturate(col);
                half3 hueCol = (mx > 1.0) ? (col / mx) : col;
                col = lerp(clipCol, hueCol, saturate(_HuePreserve));

                // ---- 透明度: 只由主贴图 alpha 与 Opacity 决定;
                //      Alpha From Peak > 0 时波峰也会控制透明度(默认 0 = 纯亮度叠加) ----
                half alpha = _Opacity * mainTex.a * lerp(1.0, saturate(peak * _RingStrength), saturate(_WaveAlpha));

                return half4(col, alpha);
            }
            ENDCG
        }
    }
    Fallback Off
}
