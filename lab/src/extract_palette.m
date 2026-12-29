#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { double r, g, b; } RGB;

static void sampleRegionStats(const uint8_t *px, int w, int h,
                              double x0, double y0, double x1, double y1,
                              const char *label) {
    int ix0 = (int)(x0 * w), iy0 = (int)(y0 * h);
    int ix1 = (int)(x1 * w), iy1 = (int)(y1 * h);
    if (ix0 < 0) ix0 = 0; if (iy0 < 0) iy0 = 0;
    if (ix1 > w) ix1 = w; if (iy1 > h) iy1 = h;

    // Collect luminance-sorted pixels for highlight / mid / shadow quantiles
    int count = 0;
    int maxCap = ((ix1 - ix0) / 2 + 1) * ((iy1 - iy0) / 2 + 1);
    RGB *samples = calloc(maxCap, sizeof(RGB));
    double *lums = calloc(maxCap, sizeof(double));
    for (int y = iy0; y < iy1; y += 2) {
        for (int x = ix0; x < ix1; x += 2) {
            const uint8_t *p = px + (y * w + x) * 4;
            RGB c = { p[0] / 255.0, p[1] / 255.0, p[2] / 255.0 };
            samples[count] = c;
            lums[count] = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
            count++;
        }
    }
    if (count == 0) { free(samples); free(lums); return; }

    // Simple bucket average for 3 bands: shadow (10-30%), mid (40-60%), highlight (75-95%)
    RGB lo = {0}, md = {0}, hi = {0};
    int nlo = 0, nmd = 0, nhi = 0;
    double minL = 1.0, maxL = 0.0;
    for (int i = 0; i < count; i++) {
        if (lums[i] < minL) minL = lums[i];
        if (lums[i] > maxL) maxL = lums[i];
    }
    double t1 = minL + (maxL - minL) * 0.30;
    double t2 = minL + (maxL - minL) * 0.68;
    for (int i = 0; i < count; i++) {
        if (lums[i] <= t1) { lo.r += samples[i].r; lo.g += samples[i].g; lo.b += samples[i].b; nlo++; }
        else if (lums[i] <= t2) { md.r += samples[i].r; md.g += samples[i].g; md.b += samples[i].b; nmd++; }
        else { hi.r += samples[i].r; hi.g += samples[i].g; hi.b += samples[i].b; nhi++; }
    }
    printf("%-20s | ", label);
    if (nlo) printf("low=#%02X%02X%02X ", (int)(lo.r/nlo*255+0.5), (int)(lo.g/nlo*255+0.5), (int)(lo.b/nlo*255+0.5));
    if (nmd) printf("mid=#%02X%02X%02X ", (int)(md.r/nmd*255+0.5), (int)(md.g/nmd*255+0.5), (int)(md.b/nmd*255+0.5));
    if (nhi) printf("hi=#%02X%02X%02X",  (int)(hi.r/nhi*255+0.5), (int)(hi.g/nhi*255+0.5), (int)(hi.b/nhi*255+0.5));
    printf("\n");
    free(samples);
    free(lums);
}

int main(int argc, char **argv) {
    if (argc < 2) return 1;
    NSString *path = [NSString stringWithUTF8String:argv[1]];
    NSURL *url = [NSURL fileURLWithPath:path];
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    int w = (int)CGImageGetWidth(img);
    int h = (int)CGImageGetHeight(img);
    printf("Image: %dx%d\n", w, h);

    uint8_t *px = calloc((size_t)w * h * 4, 1);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, (size_t)w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), img);

    // Note: CGBitmapContext top-left origin corresponds to y=0 at top for loaded image
    // Wait: CoreGraphics draws image with y=0 at bottom when mapped, so pixel row 0 is top.
    sampleRegionStats(px, w, h, 0.30, 0.08, 0.68, 0.25, "Hair (Lilac)");
    sampleRegionStats(px, w, h, 0.39, 0.19, 0.48, 0.23, "Left Eye (Iris)");
    sampleRegionStats(px, w, h, 0.54, 0.19, 0.62, 0.23, "Right Eye (Iris)");
    sampleRegionStats(px, w, h, 0.25, 0.33, 0.70, 0.53, "Hoodie (Ice)");
    sampleRegionStats(px, w, h, 0.05, 0.45, 0.22, 0.60, "Shadow Concrete");
    sampleRegionStats(px, w, h, 0.12, 0.58, 0.32, 0.65, "Terminator Band");
    sampleRegionStats(px, w, h, 0.05, 0.72, 0.30, 0.90, "Sunlit Concrete");
    sampleRegionStats(px, w, h, 0.75, 0.52, 0.95, 0.68, "Cool Shadow Right");
    sampleRegionStats(px, w, h, 0.20, 0.26, 0.34, 0.34, "Glove (Charcoal)");

    // Sample warm-saturated terminator pixels specifically (where R > B + 0.08 and luminance 0.4..0.85)
    double tr=0, tg=0, tb=0; int tn=0;
    for (int y = (int)(0.54*h); y < (int)(0.68*h); y += 2) {
        for (int x = 0; x < (int)(0.35*w); x += 2) {
            const uint8_t *p = px + (y * w + x) * 4;
            double r = p[0]/255.0, g = p[1]/255.0, b = p[2]/255.0;
            double l = 0.2126*r + 0.7152*g + 0.0722*b;
            if (r - b > 0.09 && l > 0.45 && l < 0.85) {
                tr += r; tg += g; tb += b; tn++;
            }
        }
    }
    if (tn > 0) {
        printf("%-20s | avg=#%02X%02X%02X (n=%d)\n", "Peach Fringe",
               (int)(tr/tn*255+0.5), (int)(tg/tn*255+0.5), (int)(tb/tn*255+0.5), tn);
    }

    // Sample most saturated violet-blue iris pixels
    double er=0, eg=0, eb=0; int en=0;
    for (int y = (int)(0.18*h); y < (int)(0.24*h); y += 1) {
        for (int x = (int)(0.36*w); x < (int)(0.65*w); x += 1) {
            const uint8_t *p = px + (y * w + x) * 4;
            double r = p[0]/255.0, g = p[1]/255.0, b = p[2]/255.0;
            if (b - r > 0.16 && b > 0.45) {
                er += r; eg += g; eb += b; en++;
            }
        }
    }
    if (en > 0) {
        printf("%-20s | avg=#%02X%02X%02X (n=%d)\n", "Iris Vivid Blue",
               (int)(er/en*255+0.5), (int)(eg/en*255+0.5), (int)(eb/en*255+0.5), en);
    }

    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    free(px);
    CFRelease(img);
    CFRelease(src);
    return 0;
}
