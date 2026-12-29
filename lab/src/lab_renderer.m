// CloverShader Offline GLSL Lab - Native macOS OpenGL 4.1 Core Headless Renderer
// Zero external dependencies: CGL/OpenGL + CoreGraphics + CoreText + ImageIO.
// Directly compiles GLSL #version 410 core shaders on the actual GPU (AMD Renoir OpenGL 4.1).

#define GL_SILENCE_DEPRECATION
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl3.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <sys/time.h>

static double nowMs(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec * 1000.0 + tv.tv_usec / 1000.0;
}

static char *loadFileText(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "Cannot open file: %s\n", path); return NULL; }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *buf = calloc((size_t)sz + 1, 1);
    fread(buf, 1, (size_t)sz, f);
    fclose(f);
    return buf;
}

// Simple #include "/path" expander relative to shadersRoot
static char *expandIncludes(const char *src, const char *includeRoot, int depth) {
    if (depth > 8) return strdup(src);
    size_t cap = strlen(src) + 1024;
    size_t len = 0;
    char *out = malloc(cap);
    out[0] = '\0';

    const char *p = src;
    while (*p) {
        const char *eol = strchr(p, '\n');
        size_t lineLen = eol ? (size_t)(eol - p + 1) : strlen(p);
        if (strncmp(p, "#include \"", 10) == 0) {
            const char *q1 = p + 10;
            const char *q2 = strchr(q1, '"');
            if (q2 && q2 < p + lineLen) {
                char incPath[1024];
                size_t relLen = (size_t)(q2 - q1);
                char rel[512];
                if (relLen >= sizeof(rel)) relLen = sizeof(rel) - 1;
                memcpy(rel, q1, relLen);
                rel[relLen] = '\0';
                snprintf(incPath, sizeof(incPath), "%s/%s", includeRoot, rel[0] == '/' ? rel + 1 : rel);
                char *incRaw = loadFileText(incPath);
                if (incRaw) {
                    char *incExp = expandIncludes(incRaw, includeRoot, depth + 1);
                    size_t add = strlen(incExp);
                    while (len + add + 2 > cap) { cap *= 2; out = realloc(out, cap); }
                    memcpy(out + len, incExp, add);
                    len += add;
                    out[len++] = '\n';
                    out[len] = '\0';
                    free(incExp);
                    free(incRaw);
                    p += lineLen;
                    continue;
                }
            }
        }
        while (len + lineLen + 2 > cap) { cap *= 2; out = realloc(out, cap); }
        memcpy(out + len, p, lineLen);
        len += lineLen;
        out[len] = '\0';
        p += lineLen;
    }
    return out;
}

static GLuint compileShader(GLenum type, const char *src, const char *label) {
    GLuint s = glCreateShader(type);
    glShaderSource(s, 1, &src, NULL);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[4096];
        glGetShaderInfoLog(s, sizeof(log), NULL, log);
        fprintf(stderr, "GLSL compile error [%s]:\n%s\n", label, log);
        return 0;
    }
    return s;
}

static const char *kFullscreenVert =
    "#version 410 core\n"
    "out vec2 vUV;\n"
    "void main() {\n"
    "    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);\n"
    "    vUV = p;\n"
    "    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n"
    "}\n";

static GLuint buildProgramFromFile(const char *fshPath, const char *includeRoot) {
    char *raw = loadFileText(fshPath);
    if (!raw) return 0;
    char *exp = expandIncludes(raw, includeRoot, 0);
    free(raw);

    GLuint vs = compileShader(GL_VERTEX_SHADER, kFullscreenVert, "fullscreen.vert");
    GLuint fs = compileShader(GL_FRAGMENT_SHADER, exp, fshPath);
    free(exp);
    if (!vs || !fs) return 0;

    GLuint prog = glCreateProgram();
    glAttachShader(prog, vs);
    glAttachShader(prog, fs);
    glLinkProgram(prog);
    GLint ok = 0;
    glGetProgramiv(prog, GL_LINK_STATUS, &ok);
    if (!ok) {
        char log[4096];
        glGetProgramInfoLog(prog, sizeof(log), NULL, log);
        fprintf(stderr, "GLSL link error [%s]:\n%s\n", fshPath, log);
        return 0;
    }
    glDeleteShader(vs);
    glDeleteShader(fs);
    return prog;
}

static GLuint makeColorTex(int w, int h, GLenum internalFmt, GLenum fmt, GLenum type) {
    GLuint t = 0;
    glGenTextures(1, &t);
    glBindTexture(GL_TEXTURE_2D, t);
    glTexImage2D(GL_TEXTURE_2D, 0, internalFmt, w, h, 0, fmt, type, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    return t;
}

static GLuint makeFBO(GLuint tex) {
    GLuint fbo = 0;
    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
    GLenum st = glCheckFramebufferStatus(GL_FRAMEBUFFER);
    if (st != GL_FRAMEBUFFER_COMPLETE) {
        fprintf(stderr, "FBO incomplete: 0x%x\n", st);
    }
    return fbo;
}

static void saveRGBA8PNG(const uint8_t *rgba, int w, int h, const char *outPath) {
    // OpenGL glReadPixels is bottom-up; flip into top-down buffer for CoreGraphics.
    uint8_t *flipped = malloc((size_t)w * h * 4);
    for (int y = 0; y < h; y++) {
        memcpy(flipped + (size_t)y * w * 4, rgba + (size_t)(h - 1 - y) * w * 4, (size_t)w * 4);
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(flipped, w, h, 8, (size_t)w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:outPath]];
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL((__bridge CFURLRef)url, (__bridge CFStringRef)@"public.png", 1, NULL);
    CGImageDestinationAddImage(dest, img, NULL);
    CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CGImageRelease(img);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    free(flipped);
}

// Render GPU image into RGBA8 buffer (bottom-up)
static uint8_t *renderProgramToRGBA(GLuint prog, int w, int h, GLuint vao,
                                    int mode, float sunElevDeg, float splitRatio,
                                    double *outElapsedMs) {
    GLuint tex = makeColorTex(w, h, GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE);
    GLuint fbo = makeFBO(tex);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glViewport(0, 0, w, h);
    glUseProgram(prog);

    GLint uRes = glGetUniformLocation(prog, "uResolution");
    if (uRes >= 0) glUniform2f(uRes, (float)w, (float)h);
    GLint uMode = glGetUniformLocation(prog, "uMode");
    if (uMode >= 0) glUniform1i(uMode, mode);
    GLint uSun = glGetUniformLocation(prog, "uSunElevDeg");
    if (uSun >= 0) glUniform1f(uSun, sunElevDeg);
    GLint uSplit = glGetUniformLocation(prog, "uSplitRatio");
    if (uSplit >= 0) glUniform1f(uSplit, splitRatio);

    glBindVertexArray(vao);
    // Warmup pass so timings reflect steady-state GPU execution (not driver first-draw compilation)
    glDrawArrays(GL_TRIANGLES, 0, 3);
    glFinish();
    double t0 = nowMs();
    glDrawArrays(GL_TRIANGLES, 0, 3);
    glFinish();
    double t1 = nowMs();
    if (outElapsedMs) *outElapsedMs = t1 - t0;

    uint8_t *buf = malloc((size_t)w * h * 4);
    glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, buf);

    glDeleteFramebuffers(1, &fbo);
    glDeleteTextures(1, &tex);
    return buf;
}

// CoreGraphics helper: draw bottom-up OpenGL RGBA buffer into CGContext (with top-left logical coords via flip helper)
static CGImageRef imageFromBottomUpRGBA(const uint8_t *rgba, int w, int h) {
    uint8_t *flipped = malloc((size_t)w * h * 4);
    for (int y = 0; y < h; y++) {
        memcpy(flipped + (size_t)y * w * 4, rgba + (size_t)(h - 1 - y) * w * 4, (size_t)w * 4);
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(flipped, w, h, 8, (size_t)w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    free(flipped);
    return img;
}

static void drawRoundedRect(CGContextRef ctx, CGRect r, CGFloat rad,
                            CGFloat cr, CGFloat cg, CGFloat cb, CGFloat ca) {
    CGPathRef p = CGPathCreateWithRoundedRect(r, rad, rad, NULL);
    CGContextSetRGBFillColor(ctx, cr, cg, cb, ca);
    CGContextAddPath(ctx, p);
    CGContextFillPath(ctx);
    CGPathRelease(p);
}

static void drawText(CGContextRef ctx, const char *utf8, CGFloat x, CGFloat yBottomUp,
                     CGFloat size, int bold, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    NSString *str = [NSString stringWithUTF8String:utf8];
    NSString *fontName = bold ? @"PingFangSC-Semibold" : @"PingFangSC-Regular";
    CTFontRef font = CTFontCreateWithName((__bridge CFStringRef)fontName, size, NULL);
    if (!font) font = CTFontCreateWithName(CFSTR("Helvetica"), size, NULL);

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[4] = { r, g, b, a };
    CGColorRef col = CGColorCreate(cs, comps);
    NSDictionary *attrs = @{
        (__bridge NSString *)kCTFontAttributeName: (__bridge id)font,
        (__bridge NSString *)kCTForegroundColorAttributeName: (__bridge id)col,
    };
    NSAttributedString *as = [[NSAttributedString alloc] initWithString:str attributes:attrs];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)as);
    CGContextSetTextPosition(ctx, x, yBottomUp);
    CTLineDraw(line, ctx);
    CFRelease(line);
    CGColorRelease(col);
    CGColorSpaceRelease(cs);
    CFRelease(font);
}

static void drawHexRect(CGContextRef ctx, CGRect r, uint32_t hex, CGFloat rad) {
    CGFloat rr = ((hex >> 16) & 0xFF) / 255.0;
    CGFloat gg = ((hex >> 8) & 0xFF) / 255.0;
    CGFloat bb = (hex & 0xFF) / 255.0;
    drawRoundedRect(ctx, r, rad, rr, gg, bb, 1.0);
}

static void saveCGContextPNG(CGContextRef ctx, const char *outPath) {
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:outPath]];
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL((__bridge CFURLRef)url, (__bridge CFStringRef)@"public.png", 1, NULL);
    CGImageDestinationAddImage(dest, img, NULL);
    CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CGImageRelease(img);
}

static CGContextRef newCanvas(int W, int H) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, W, H, 8, (size_t)W * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    // Deep CloverIris indigo-slate presentation backdrop (#181722)
    CGContextSetRGBFillColor(ctx, 0.094, 0.090, 0.133, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, W, H));
    return ctx;
}

static void drawClippedImage(CGContextRef ctx, CGImageRef img, CGRect dst, CGFloat rad) {
    CGContextSaveGState(ctx);
    CGPathRef p = CGPathCreateWithRoundedRect(dst, rad, rad, NULL);
    CGContextAddPath(ctx, p);
    CGContextClip(ctx);
    CGContextDrawImage(ctx, dst, img);
    CGPathRelease(p);
    CGContextRestoreGState(ctx);
    // subtle hairline border
    CGPathRef bp = CGPathCreateWithRoundedRect(dst, rad, rad, NULL);
    CGContextSetRGBStrokeColor(ctx, 0.78, 0.76, 0.88, 0.22);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextAddPath(ctx, bp);
    CGContextStrokePath(ctx);
    CGPathRelease(bp);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *projectRoot = argc > 1 ? argv[1] : ".";
        char shadersDir[512], labShadersDir[512], outDir[512];
        snprintf(shadersDir, sizeof(shadersDir), "%s/shaders", projectRoot);
        snprintf(labShadersDir, sizeof(labShadersDir), "%s/lab/shaders", projectRoot);
        snprintf(outDir, sizeof(outDir), "%s/lab/out", projectRoot);

        // Create headless OpenGL 4.1 Core context (prefers real hardware GPU!)
        CGLPixelFormatAttribute attrs[] = {
            kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_3_2_Core,
            kCGLPFAColorSize, (CGLPixelFormatAttribute)24,
            kCGLPFAAlphaSize, (CGLPixelFormatAttribute)8,
            kCGLPFAAccelerated,
            (CGLPixelFormatAttribute)0
        };
        CGLPixelFormatObj pix = NULL;
        GLint npix = 0;
        CGLError err = CGLChoosePixelFormat(attrs, &pix, &npix);
        if (err != kCGLNoError || !pix) {
            fprintf(stderr, "CGLChoosePixelFormat failed: %d\n", err);
            return 1;
        }
        CGLContextObj glctx = NULL;
        err = CGLCreateContext(pix, NULL, &glctx);
        CGLDestroyPixelFormat(pix);
        if (err != kCGLNoError || !glctx) {
            fprintf(stderr, "CGLCreateContext failed: %d\n", err);
            return 1;
        }
        CGLSetCurrentContext(glctx);

        printf("GL_VENDOR   : %s\n", glGetString(GL_VENDOR));
        printf("GL_RENDERER : %s\n", glGetString(GL_RENDERER));
        printf("GL_VERSION  : %s\n", glGetString(GL_VERSION));
        printf("GLSL_VERSION: %s\n", glGetString(GL_SHADING_LANGUAGE_VERSION));

        GLuint vao = 0;
        glGenVertexArrays(1, &vao);
        glBindVertexArray(vao);

        char fshTonemap[512], fshShowcase[512], fshRC[512];
        snprintf(fshTonemap, sizeof(fshTonemap), "%s/tonemap_ablation.fsh", labShadersDir);
        snprintf(fshShowcase, sizeof(fshShowcase), "%s/voxel_showcase.fsh", labShadersDir);
        snprintf(fshRC, sizeof(fshRC), "%s/radiance_cascades.fsh", labShadersDir);

        // ============================================================
        // FIGURE 1: Palette Swatches + Tonemapping Ablation (1600x920)
        // ============================================================
        GLuint pTone = buildProgramFromFile(fshTonemap, shadersDir);
        if (!pTone) return 2;

        {
            const int W = 1600, H = 920;
            CGContextRef ctx = newCanvas(W, H);

            drawText(ctx, "CloverShader — 设定图提取色板 & 色调映射消融对比", 48, H - 56, 26, 1, 0.94, 0.92, 0.96, 1.0);
            drawText(ctx, "物理基线：Natural Physical Lighting  |  渲染验证：真实本机 AMD Radeon RX Renoir OpenGL 4.1 Core", 48, H - 84, 14, 0, 0.70, 0.69, 0.80, 1.0);

            struct Swatch { uint32_t hex; const char *name; const char *hexStr; const char *role; } swatches[] = {
                { 0xEEE3E0, "Sunlit Cream",      "#EEE3E0", "阳光高光 / 云亮面" },
                { 0xE3D1DE, "Lilac Silver",      "#E3D1DE", "银紫高光 / 远雾辉光" },
                { 0x9F8EB4, "Lilac Mid",         "#9F8EB4", "晨昏臭氧散射辅助" },
                { 0x7064A1, "Iris Vivid Blue",   "#7064A1", "主视觉强调 / 深水" },
                { 0x9091BC, "Hoodie Ice Blue",   "#9091BC", "冰蓝环境漫反射" },
                { 0xBBA0A0, "Terminator Peach",  "#BBA0A0", "明暗交界暖粉过渡" },
                { 0x5D5D77, "Cool Slate",        "#5D5D77", "冷岩灰阴影中调" },
                { 0x2B283D, "Deep Indigo",       "#2B283D", "暗部底色（不死黑）" },
            };
            int nSw = 8;
            CGFloat pad = 48, gap = 14;
            CGFloat cardW = (W - pad * 2 - gap * (nSw - 1)) / nSw;
            CGFloat cardY = H - 295;
            for (int i = 0; i < nSw; i++) {
                CGFloat cx = pad + i * (cardW + gap);
                drawRoundedRect(ctx, CGRectMake(cx, cardY, cardW, 175), 10, 0.145, 0.141, 0.20, 1.0);
                drawHexRect(ctx, CGRectMake(cx + 8, cardY + 66, cardW - 16, 100), swatches[i].hex, 7);
                drawText(ctx, swatches[i].name, cx + 10, cardY + 46, 13, 1, 0.94, 0.92, 0.97, 1.0);
                drawText(ctx, swatches[i].hexStr, cx + 10, cardY + 28, 12, 0, 0.72, 0.74, 0.88, 1.0);
                drawText(ctx, swatches[i].role, cx + 10, cardY + 11, 11, 0, 0.63, 0.62, 0.74, 1.0);
            }

            drawText(ctx, "Tonemapping & 明暗交界消融实验（统一物理 HDR 场景，仅更换映射曲线）", 48, H - 340, 18, 1, 0.91, 0.89, 0.96, 1.0);

            const char *tNames[4] = {
                "A. Linear Clamp (基线)",
                "B. Reinhard",
                "C. ACES Filmic (中性)",
                "D. CloverIris Tuned Filmic"
            };
            const char *tDesc[4] = {
                "高光死白过曝，暗部层次丢失",
                "高光发灰，立体对比偏平",
                "层次清晰，但强高光偏暖硬",
                "柔滑奶油高光 + 暖桃交界 + 靛紫冷影"
            };
            CGFloat pw = (W - pad * 2 - 18 * 3) / 4.0;
            CGFloat ph = 420;
            CGFloat py = 74;
            for (int m = 0; m < 4; m++) {
                double ms = 0;
                uint8_t *rgba = renderProgramToRGBA(pTone, (int)pw, (int)ph, vao, m, 18.0f, 0.0f, &ms);
                CGImageRef img = imageFromBottomUpRGBA(rgba, (int)pw, (int)ph);
                free(rgba);
                CGFloat px = pad + m * (pw + 18);
                drawClippedImage(ctx, img, CGRectMake(px, py + 48, pw, ph - 48), 10);
                CGImageRelease(img);
                drawText(ctx, tNames[m], px + 4, py + 24, 14, 1, m == 3 ? 0.88 : 0.90, m == 3 ? 0.82 : 0.89, 0.97, 1.0);
                drawText(ctx, tDesc[m], px + 4, py + 5, 11.5, 0, 0.66, 0.65, 0.77, 1.0);
            }

            drawText(ctx, "CloverShader Offline Lab  ·  Figure 01  ·  palette.glsl shared with Minecraft Iris shader pack", 48, 26, 11.5, 0, 0.50, 0.49, 0.62, 1.0);

            char outPath[512];
            snprintf(outPath, sizeof(outPath), "%s/01_palette_and_grading_card.png", outDir);
            saveCGContextPNG(ctx, outPath);
            CGContextRelease(ctx);
            printf("Wrote %s\n", outPath);
        }

        // ============================================================
        // FIGURE 2: Voxel Showcase + Split Compare + Time-of-Day Sweep
        // ============================================================
        GLuint pShow = buildProgramFromFile(fshShowcase, shadersDir);
        if (!pShow) return 3;

        {
            const int W = 1600, H = 1080;
            CGContextRef ctx = newCanvas(W, H);

            drawText(ctx, "CloverShader — 自然物理体素海湾展示 & 全天候大气散射扫描", 48, H - 52, 25, 1, 0.94, 0.92, 0.96, 1.0);

            double heroMs = 0;
            int heroW = 1504, heroH = 600;
            // splitRatio = 0.27 -> left 27% flat vanilla-like baseline, right 73% CloverShader full shading
            uint8_t *heroBuf = renderProgramToRGBA(pShow, heroW, heroH, vao, 0, 13.0f, 0.27f, &heroMs);
            CGImageRef heroImg = imageFromBottomUpRGBA(heroBuf, heroW, heroH);
            free(heroBuf);

            char sub[256];
            snprintf(sub, sizeof(sub), "真实 GPU 耗时：%.1f ms @ %dx%d（AMD Renoir OpenGL 4.1 Core） | 左侧：平淡基线  vs  右侧：物理大气 + 臭氧层紫调 + 体积云影 + 水体吸收/菲涅尔/焦散 + 高度雾", heroMs, heroW, heroH);
            drawText(ctx, sub, 48, H - 79, 13, 0, 0.72, 0.71, 0.84, 1.0);

            drawClippedImage(ctx, heroImg, CGRectMake(48, H - 702, heroW, heroH), 12);
            CGImageRelease(heroImg);

            // Overlay clean divider labels
            drawRoundedRect(ctx, CGRectMake(64, H - 144, 188, 28), 6, 0.10, 0.10, 0.15, 0.72);
            drawText(ctx, "Vanilla Baseline (无光影)", 76, H - 135, 12, 1, 0.92, 0.90, 0.95, 1.0);
            drawRoundedRect(ctx, CGRectMake(48 + heroW * 0.27 + 16, H - 144, 240, 28), 6, 0.16, 0.14, 0.26, 0.78);
            drawText(ctx, "CloverShader — Natural Physical", 48 + heroW * 0.27 + 28, H - 135, 12, 1, 0.95, 0.90, 0.98, 1.0);

            // Time-of-day sweep (4 panels)
            drawText(ctx, "物理大气散射昼夜扫描（Rayleigh + Mie + Chappuis 臭氧吸收，无假滤镜）", 48, H - 742, 17, 1, 0.91, 0.89, 0.96, 1.0);

            float elevs[4] = { 5.5f, 48.0f, 2.2f, -4.5f };
            const char *tLabels[4] = {
                "日出 / Sunrise (5.5°)",
                "正午 / High Noon (48°)",
                "黄昏 / Golden Hour (2.2°)",
                "蓝调暮光 / Blue Hour (-4.5°)"
            };
            CGFloat gap = 16;
            CGFloat sw = (W - 96 - gap * 3) / 4.0;
            CGFloat sh = 240;
            for (int i = 0; i < 4; i++) {
                double ms = 0;
                uint8_t *b = renderProgramToRGBA(pShow, (int)sw, (int)sh, vao, 1, elevs[i], 0.0f, &ms);
                CGImageRef im = imageFromBottomUpRGBA(b, (int)sw, (int)sh);
                free(b);
                CGFloat x = 48 + i * (sw + gap);
                drawClippedImage(ctx, im, CGRectMake(x, 78, sw, sh), 10);
                CGImageRelease(im);
                drawText(ctx, tLabels[i], x + 4, 54, 13, 1, 0.92, 0.90, 0.97, 1.0);
            }

            drawText(ctx, "CloverShader Offline Lab  ·  Figure 02  ·  注：离线展示为纯逐像素体素光线追踪，实际 MC 栅格化管线耗时远低于此", 48, 22, 11.5, 0, 0.52, 0.51, 0.65, 1.0);

            char outPath[512];
            snprintf(outPath, sizeof(outPath), "%s/02_atmosphere_and_showcase.png", outDir);
            saveCGContextPNG(ctx, outPath);
            CGContextRelease(ctx);
            printf("Wrote %s (hero=%.2f ms)\n", outPath, heroMs);
        }

        // ============================================================
        // FIGURE 3: 2D Radiance Cascades GI Ablation (1600x920)
        // ============================================================
        GLuint pRC = buildProgramFromFile(fshRC, shadersDir);
        if (!pRC) return 4;

        {
            const int W = 1600, H = 940;
            CGContextRef ctx = newCanvas(W, H);

            drawText(ctx, "CloverShader — 级联辐射 GI（Radiance Cascades）纯 Fragment Shader 实验对比", 48, H - 52, 24, 1, 0.94, 0.92, 0.96, 1.0);
            drawText(ctx, "验证结论：无需 Compute Shader / SSBO，在 macOS OpenGL 4.1 亦可实现近乎无噪的柔和间接光与色溢（洞穴/室内方块光测试场景）", 48, H - 79, 13, 0, 0.72, 0.71, 0.84, 1.0);

            const char *titles[4] = {
                "A. Direct Only (仅直接光照 / 0-Bounce)",
                "B. Naive Monte Carlo (8 射线/像素 随机采样)",
                "C. Radiance Cascades (4 级联 / 近乎无噪)",
                "D. 级联探针网格 & 间接光增益可视化"
            };
            const char *notes[4] = {
                "遮挡后方完全死黑，无色彩反弹（色溢）",
                "明显高频蒙特卡洛噪点，需要昂贵降噪器",
                "平滑色溢 + 锐利接触软影，零随机噪声（可见低角分辨率扇形条纹）",
                "Cascade 0–2 探针分布示意 + 暖橙/鸢尾蓝反弹场"
            };

            CGFloat pad = 48, gx = 20, gy = 54;
            CGFloat pw = (W - pad * 2 - gx) / 2.0;
            CGFloat ph = 335;
            double times[4] = {0};

            for (int i = 0; i < 4; i++) {
                int col = i % 2;
                int row = i / 2;
                uint8_t *b = renderProgramToRGBA(pRC, (int)pw, (int)ph, vao, i, 0.0f, 0.0f, &times[i]);
                CGImageRef im = imageFromBottomUpRGBA(b, (int)pw, (int)ph);
                free(b);
                CGFloat x = pad + col * (pw + gx);
                CGFloat y = (row == 0) ? (H - 108 - ph) : (82);
                drawClippedImage(ctx, im, CGRectMake(x, y, pw, ph), 10);
                CGImageRelease(im);

                char tline[256];
                snprintf(tline, sizeof(tline), "%s  [%.1f ms]", titles[i], times[i]);
                drawText(ctx, tline, x + 4, y - 22, 13.5, 1, i == 2 ? 0.89 : 0.92, i == 2 ? 0.84 : 0.90, 0.97, 1.0);
                drawText(ctx, notes[i], x + 4, y - 40, 11.5, 0, 0.66, 0.65, 0.77, 1.0);
            }

            drawText(ctx, "注：Panel C 演示单通道 RC 核心原理（实际 MC 管线可拆为多级 RGBA16F 图集乒乓合并 + 半分辨率时域重投影以进一步降本）", 48, 18, 11.5, 0, 0.54, 0.53, 0.67, 1.0);

            char outPath[512];
            snprintf(outPath, sizeof(outPath), "%s/03_radiance_cascades_ablation.png", outDir);
            saveCGContextPNG(ctx, outPath);
            CGContextRelease(ctx);
            printf("Wrote %s (A=%.1fms B=%.1fms C=%.1fms D=%.1fms)\n", outPath, times[0], times[1], times[2], times[3]);
        }

        // Also save standalone high-res hero showcase image (1280x720) with no split line!
        {
            double ms = 0;
            uint8_t *heroClean = renderProgramToRGBA(pShow, 1280, 720, vao, 0, 12.5f, 0.0f, &ms);
            char outPath[512];
            snprintf(outPath, sizeof(outPath), "%s/04_hero_1280x720_clean.png", outDir);
            saveRGBA8PNG(heroClean, 1280, 720, outPath);
            free(heroClean);
            printf("Wrote %s (1280x720 clean=%.2f ms, est %.1f FPS)\n", outPath, ms, ms > 0.01 ? 1000.0 / ms : 0.0);
        }

        glDeleteProgram(pTone);
        glDeleteProgram(pShow);
        glDeleteProgram(pRC);
        glDeleteVertexArrays(1, &vao);
        CGLSetCurrentContext(NULL);
        CGLDestroyContext(glctx);
        return 0;
    }
}
