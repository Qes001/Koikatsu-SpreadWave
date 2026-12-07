# SpreadWave

动态扩散（波纹）着色器。把扩散当成**加在主纹理上的亮度层**：主纹理原样显示，只有扩散波峰经过的地方变亮，波峰不会把主纹理抹掉、也不会改透明度。

- `Radial` 径向：石子入水，从中心向外（默认）
- `Linear` 线性：等相位面是垂直于 `Angle` 的直线，从一侧扫到另一侧
- `Symmetric` 对称：从中轴线向两侧同时扩散
- `Fan` 扇形：只在以 `Angle` 为中心、`FanAngle` 度数的扇区里做径向扩散，扇区外没有波峰

细节参数见 [参数说明.md](参数说明.md)。

## 两层结构

```hlsl
base = MainTex.rgb × BaseLevel                       // 第一层: 主纹理, 带 alpha 的贴图直接用
glow = gradient(c) × peak × RingStrength × GlowBrightness × decay × breath   // 第二层: 亮度波峰, 越外越暗, breath = 1 + Pulse × sin(...)
glow = glow × lerp(1, GlowMaskTex.R, GlowMaskStrength)   // 亮度层遮罩: 按主纹理 UV 采样, 只让贴图亮区出现波峰
col  = (base + glow) × Brightness × ColorMul
col  = lerp(saturate(col), col / max(col), HuePreserve)   // 过曝时保色相, 亮部不冲成白
alpha = Opacity × MainTex.a × lerp(1, peak × RingStrength, WaveAlpha)
```

`WaveAlpha = 0`（默认）时透明度完全由主纹理 alpha 决定，波峰只负责提亮。

## 下载

[Releases](../../releases/latest) 附件选一个：

| 文件 | 游戏 |
|---|---|
| `SpreadWave.zipmod` | Koikatsu（Unity 5.6.2f1） |
| `SpreadWave_KKS.zipmod` | Koikatsu Sunshine（Unity 2019.4.9f1） |

## 目录

```
SpreadWave.shader          着色器源码
参数说明.md                全参数表与调法
zipmod/                     KK manifest + abdata/chara/spreadwave.unity3d
zipmod_KKS/                 KKS 版
UnityProject/               KK 打包工程
UnityProject_KKS/           KKS 打包工程
out/ out_kks/               打包输出与日志（含 .zipmod 成品，不入库）
```

## 安装

把对应的 `.zipmod` 丢进游戏 `mods` 目录，重启。MaterialEditor 的 Shader 下拉里出现 `SpreadWave`，面板分四组：`1 颜色` / `2 扩散` / `3 波峰` / `4 亮度衰减`。

## 重新打包

改完 `SpreadWave.shader` 后要同步到两个工程的 `Assets/`，否则打包用的是旧副本。

```powershell
# KK (Unity 5.6.2f1)
E:\Unity\5.6.2f1\Editor\Unity.exe -batchmode -quit `
  -projectPath E:\Dowond\001\UnityProject `
  -executeMethod BuildBundle.Build -logFile E:\Dowond\001\out\build_kk.log

# KKS (Unity 2019.4.9f1)
E:\Unity\2019.4.9f1\Editor\Unity.exe -batchmode -nographics -quit `
  -projectPath E:\Dowond\001\UnityProject_KKS `
  -executeMethod BuildBundle.Build -logFile E:\Dowond\001\out_kks\build_kks.log
```

打包脚本会自动创建 `SpreadWave.mat`、把 shader 加进 Always Included Shaders、构建 `spreadwave.unity3d` 并回读验证 `isSupported`。产物在 `out/` `out_kks/`，复制到 `zipmod*/abdata/chara/` 后压成 zipmod。

## 已知限制

- 中心贴图按 **alpha** 判定（任何颜色，不透明的像素就是中心），靠顶点着色器里的 mip 金字塔搜索定位（lod 6 的 12×12 粗搜 + 三级 8×8 细化，共 336 次采样/顶点，最终精度约 0.1% UV）。所以要求贴图**开启 Generate Mip Maps**，否则小点会采不到、退回 `CenterX` / `CenterY` 滑块。
- 只支持 Unity 内置前向管线（KK / KKS 都是）。URP / HDRP 不可用。
- 透明队列、`ZWrite Off`、双面（`Cull Off`）。需要写入深度时自行改 Pass。
- `_Time.y` 驱动，材质预览面板里不会动，进场景/游戏才会跑。
