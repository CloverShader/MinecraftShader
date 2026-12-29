#ifndef CLOVER_SETTINGS_GLSL
#define CLOVER_SETTINGS_GLSL

// ---- 缓冲区格式与清空策略（macOS OpenGL 4.1 兼容） ----
/*
const int colortex0Format = R11F_G11F_B10F;
const int colortex1Format = RGBA8;
const int colortex2Format = RGB10_A2;
const int colortex3Format = RGBA8;
const int colortex4Format = RGBA16F;
const bool colortex4Clear = false;
*/

// ---- 阴影配置 ----
const int shadowMapResolution = 2048; // [1024 2048 4096]
const float shadowDistance = 96.0;    // [64.0 96.0 128.0 160.0]
const float shadowIntervalSize = 2.0;
const float sunPathRotation = -28.0;  // [-60.0 -45.0 -28.0 -15.0 0.0 15.0 28.0 45.0]
const bool shadowHardwareFiltering = true;

// ---- 功能开关（M0 为基础骨架，后续里程碑逐项接入） ----
// #define ENABLE_GI
#define ENABLE_CLOUDS
#define ENABLE_HEIGHT_FOG

// ---- 材质与后期参数 ----
#define WATER_ABSORPTION 1.0 // [0.4 0.7 1.0 1.3 1.6]
#define EXPOSURE 1.0         // [0.5 0.75 1.0 1.25 1.5]

// ---- 材质 ID 约定（写入 colortex3.a） ----
const float MAT_TERRAIN  = 0.0;
const float MAT_WATER    = 0.5;
const float MAT_EMISSIVE = 1.0;

#endif
