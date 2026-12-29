# CloverShader 架构与缓冲区规划

## 1. 平台与 Iris 管线约束

- **目标加载器**：Iris Shaders 1.8.x（MC 1.21.1），兼容 OptiFine 基础规范。
- **GLSL 目标版本**：`#version 330 compatibility` + `/* RENDERTARGETS: ... */` + `layout(location = N) out vec4`。
  - Iris 在 macOS OpenGL 4.1 Core Profile 下会通过 `glsl-transformer` 将 legacy 变量/输出转换到 Core Profile。
  - **禁止在主线路径强依赖** OpenGL 4.2+/4.3+ 特性（`.csh` compute、SSBO、image load/store、atomic counters），确保 AMD Renoir macOS 上可直接运行。
  - 若未来增加 Windows/Linux 高配可选增强路径，可通过 `MC_GL_VERSION >= 430` 或 Iris 可选特性开关隔离。
- **性能预算参考**：本机为核显 Renoir (2 GB 共享显存) @ 2560×1440。
  - 尽量使用 `R11F_G11F_B10F`（HDR 颜色）与 `RGB10_A2` / `RGBA8` / `RG16F` 等紧凑格式。
  - 体积云、体积雾、SSGI/屏幕空间辐射级联必须支持 **半分辨率或 1/4 分辨率 + 时间/空间降噪**。
  - 严格控制 `colortex` 数量和纹理采样带宽。

## 2. Iris 管线执行顺序

```text
shadow          -> 渲染太阳/月亮视角阴影深度图 (shadowtex0/1, shadowcolor0)
gbuffers_*      -> 写入 G-Buffer (Albedo, Normal, Lightmap, MaterialID)
deferred        -> 对不透明场景进行延迟直接光、环境光、GI 与天空合成
gbuffers_water  -> 半透明水体、玻璃、水下折射/反射/焦散准备
composite       -> 雾气、水下散射、泛光、体积效果合成
final           -> 曝光、ACES 色调映射、Gamma/输出
```

## 3. 初始缓冲区规划（草案，可随 GI 方案调整）

| 缓冲区 | 格式 | 清空 | 用途 |
| --- | --- | --- | --- |
| `colortex0` | `R11F_G11F_B10F` | true | 主 HDR 场景颜色（Deferred/Composite/Final 流转） |
| `colortex1` | `RGBA8` | true | G-Buffer 反射率（`rgb`: Albedo，后期可压缩）+ `a`: Alpha/标记 |
| `colortex2` | `RGB10_A2` (后续可改 `RG16F` 八面体编码) | true | 视图/世界空间法线（当前用 `[0,1]` 编码）+ 材质标记 `a` |
| `colortex3` | `RGBA8` | true | `r`: BlockLight, `g`: SkyLight, `b`: AO/Roughness 预留, `a`: MaterialID（水=0.5, 发光=1.0 等） |
| `colortex4` | `RGBA16F` (预留) | false | 历史帧 / 时域积累（TAA、GI 时域稳定、体积云时域重投影） |
| `colortex5`–`colortex7` | 按需启用 | - | 预留给 **屏幕空间辐射级联（RC）** 的级联图集 / 乒乓缓冲与大气 LUT（Transmittance / Multi-Scattering） |

> 提示：Iris 在 macOS 上允许最多 16 个 `colortex`（`colortex0`–`colortex15`），但考虑到 2 GB VRAM 与带宽，建议核心管线控制在 6–8 个以内，并在需要时让半分辨率 LUT/RC 复用缓冲区。

## 4. 目录职责约定

- `shaders/lib/settings.glsl`：面向玩家/调试的 `#define` 宏（如阴影分辨率、GI 开关、云质量、大气开关）。
- `shaders/lib/common.glsl`：通用数学、色彩空间转换、深度线性化、坐标变换。
- 后续模块建议拆分：
  - `shaders/lib/atmosphere.glsl`：Hillaire 2020 大气 LUT 与天空/太阳盘
  - `shaders/lib/clouds.glsl`：2D/3D 体积云与云影
  - `shaders/lib/gi_rc.glsl`：屏幕空间 / 2.5D 级联辐射 GI
  - `shaders/lib/water.glsl`：水波法线、菲涅尔、SSR、Beer-Lambert 水下吸收与焦散
  - `shaders/lib/fog.glsl`：高度雾、体积光/丁达尔、雨雾
  - `shaders/lib/tonemap.glsl`：自动曝光、ACES/AgX、泛光
