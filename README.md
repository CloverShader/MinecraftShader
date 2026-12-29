# CloverShader

面向 **Minecraft 1.21.1 + Sodium + Iris Shaders** 的原创光影包（Shader Pack）工程。

> 仓库目标：`https://github.com/CloverShader/MinecraftShader`

## 当前本地开发环境

| 项目 | 详情 |
| --- | --- |
| 启动器 / 游戏目录 | HMCL (`/Applications/HMCL.jar`) → `/Applications/.minecraft/versions/1.21.1-NeoForge` |
| 游戏版本 / 加载器 | Minecraft `1.21.1` / NeoForge `21.1.269` |
| 已安装模组 | `iris-neoforge-1.8.14-beta.1+mc1.21.1.jar`、`sodium-neoforge-0.8.15+mc1.21.1.jar` |
| 系统 / 硬件 | macOS `15.8.3` (`x86_64`) / AMD Ryzen 7 5700U / Radeon RX Renoir Graphics (2 GB VRAM, 2560×1440) |
| **图形 API 上限** | **OpenGL `4.1 ATI-7.0.26` (Core Profile)** |

> **关键约束**：macOS 驱动锁定在 OpenGL 4.1，**不支持 Compute Shader (`.csh`)、SSBO 和 `imageLoad`/`imageStore` 原子操作**。因此 CloverShader 的主线管线必须基于 `#version 330 compatibility`（由 Iris 的 `glsl-transformer` 自动转换为 Core Profile）及标准 MRT 渲染目标（`colortex0`–`colortex15`）实现，确保在本机 macOS 与 Windows/Linux 上均可运行。

## 目录结构

```text
CloverShader/
├── docs/
│   ├── architecture.md   # Iris 渲染管线、缓冲区规划与 macOS GL4.1 策略
│   └── roadmap.md        # 效果设计与算法讨论稿（GI / 大气 / 云 / 水 / 雾）
├── scripts/
│   └── link_shaderpack.sh # 软链接到 MC shaderpacks 目录并支持打包 zip
└── shaders/
    ├── shaders.properties # 缓冲格式、Iris 特性开关与选项界面
    ├── lang/              # 中英文选项本地化
    ├── lib/               # 公共设置与数学/空间工具函数
    ├── shadow.*           # 阴影贴图通道
    ├── gbuffers_terrain.* # 不透明地形 G-Buffer
    ├── gbuffers_skybasic.*# 天空/大气基础通道
    ├── gbuffers_water.*   # 水体与半透明通道
    ├── deferred.*         # 延迟光照通道（不透明几何）
    ├── composite.*        # 合成通道（大气/云/雾/后处理准备）
    └── final.*            # 色调映射与最终输出
```

## 快速开始

1. 运行脚本，将工程软链接到 Minecraft 的 `shaderpacks/` 目录：
   ```bash
   chmod +x scripts/link_shaderpack.sh
   ./scripts/link_shaderpack.sh
   ```
2. 通过 HMCL 启动 `1.21.1-NeoForge`，在视频设置 → 光影包中选择 **CloverShader**。
3. 开发调试快捷键：
   - `R`：热重载光影包（在游戏内随时生效）
   - `Cmd + D`（macOS）/ `Ctrl + D`（Win/Linux）：在光影选择界面开启 Iris 调试模式，查看 GLSL 编译日志。

## 打包发布

```bash
./scripts/link_shaderpack.sh --pack
```
会在 `dist/CloverShader.zip` 生成可直接分发的压缩包（根级包含 `shaders/`）。

## 参考文档

- Iris 官方文档：https://docs.irisshaders.dev
- Iris ShaderDoc 规范：https://shaders.properties
- ShaderLab 社区 Wiki：https://shaderlabs.org/wiki
