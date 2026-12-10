// ThermalSensor.m — IOHIDEventSystemClient-based temperature reader
//
// Reads CPU and GPU temperature on Apple Silicon without sudo.
// Based on fermion-star/apple_sensors (BSD 3-Clause License).
// Uses private IOKit HID API: IOHIDEventSystemClient.
//
// IMPORTANT: IOHIDEventSystemClient is created ONCE and reused
// to prevent memory leak (~4GB over hours of 0.5s polling).

#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include <Foundation/Foundation.h>
#include <math.h>
#include "ThermalSensor.h"

// Private IOKit declarations (not in public headers)
typedef struct __IOHIDEvent *IOHIDEventRef;
#ifdef __LP64__
typedef double IOHIDFloat;
#else
typedef float IOHIDFloat;
#endif

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef match);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef, int64_t, int32_t, int64_t);
extern IOHIDFloat IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef);

#define IOHIDEventFieldBase(type) (type << 16)
#define kIOHIDEventTypeTemperature 15

// Persistent state — created once, reused across calls
static IOHIDEventSystemClientRef _system = NULL;
static CFDictionaryRef _match = NULL;

static void ensureInitialized(void) {
    if (_system) return;

    int page = 0xff00;
    int usage = 0x0005;
    CFNumberRef nums[2];
    CFStringRef keys[2];
    keys[0] = CFStringCreateWithCString(0, "PrimaryUsagePage", 0);
    keys[1] = CFStringCreateWithCString(0, "PrimaryUsage", 0);
    nums[0] = CFNumberCreate(0, kCFNumberSInt32Type, &page);
    nums[1] = CFNumberCreate(0, kCFNumberSInt32Type, &usage);
    _match = CFDictionaryCreate(0, (const void**)keys, (const void**)nums, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(keys[0]); CFRelease(keys[1]);
    CFRelease(nums[0]); CFRelease(nums[1]);

    _system = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    IOHIDEventSystemClientSetMatching(_system, _match);
}

void readThermalSensors(double *cpuTemp, double *gpuTemp) {
    *cpuTemp = -1;
    *gpuTemp = -1;

    ensureInitialized();
    if (!_system) return;

    CFArrayRef services = IOHIDEventSystemClientCopyServices(_system);
    if (!services) return;

    long count = CFArrayGetCount(services);
    double cpuMax = 0, gpuMax = 0;
    int cpuFound = 0, gpuFound = 0;

    for (int i = 0; i < count; i++) {
        IOHIDServiceClientRef sc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        IOHIDEventRef event = IOHIDServiceClientCopyEvent(sc, kIOHIDEventTypeTemperature, 0, 0);
        if (!event) continue;

        double temp = IOHIDEventGetFloatValue(event, IOHIDEventFieldBase(kIOHIDEventTypeTemperature));
        CFRelease(event);

        if (temp <= 0 || temp > 150) continue;

        CFStringRef name = IOHIDServiceClientCopyProperty(sc, CFSTR("Product"));
        if (!name) continue;

        NSString *sensorName = (__bridge NSString *)name;

        if ([sensorName containsString:@"PMU tdie"] ||
            [sensorName containsString:@"CPU"] ||
            [sensorName containsString:@"pACC"] ||
            [sensorName containsString:@"eACC"]) {
            if (temp > cpuMax) cpuMax = temp;
            cpuFound = 1;
        }
        else if ([sensorName containsString:@"GPU"] ||
                 ([sensorName hasPrefix:@"PMU TP"] && [sensorName hasSuffix:@"g"])) {
            if (temp > gpuMax) gpuMax = temp;
            gpuFound = 1;
        }

        CFRelease(name);
    }

    if (cpuFound) *cpuTemp = cpuMax;
    if (gpuFound) *gpuTemp = gpuMax;

    CFRelease(services);
}

/// Per-peak gain table shared by the brightness passes; see mactrMultiplyRGB.
///
/// The gain a pixel gets depends on its brightest channel, and is one number
/// for all three, so hue and saturation survive whatever the curve does.
///
/// The curve is a tone curve, not a multiplier. It used to be `factor` for
/// everything, capped where a channel would pass 255 — and the dashboard is
/// light text on dark cards, so that brightened the wrong half of it: the
/// card went from (20,23,34) to (50,58,85) at level 6 while white text, with
/// nowhere to go, stayed where it was. Measured on a frame sent at level 6,
/// body text fell from 5.2:1 against its background to 3.4:1 and the two
/// greys of the text hierarchy ended up 1.14:1 apart.
///
///   shadows   (peak up to 40)   a third of the lift: the background stays
///                               the background.
///   the rest  (peak from 110)   255·(p/255)^(1/factor), a gamma curve. It
///                               lifts the middle of the range most and
///                               still has a slope at white, so two greys
///                               near the top stay two greys — which a
///                               multiply-and-clip, or a curve that flattens
///                               into white, does not leave them.
///   between                     a smoothstep from one to the other.
///
/// No pixel gains more than `factor`, the curve only rises, and it never
/// passes 255, so anti-aliased edges stay in order and nothing needs
/// clamping afterwards.
static void mactrFillGainTable(double gainForPeak[256], double factor) {
    const double shadowShare = 0.3;
    const double shadowEnd = 40.0;
    const double liftStart = 110.0;
    if (factor < 1.0) factor = 1.0;
    double shadowGain = 1.0 + (factor - 1.0) * shadowShare;

    gainForPeak[0] = shadowGain;
    for (size_t peak = 1; peak < 256; peak++) {
        double p = (double)peak;
        double held = p * shadowGain;
        double lifted = 255.0 * pow(p / 255.0, 1.0 / factor);
        if (lifted > p * factor) lifted = p * factor;
        double t = (p - shadowEnd) / (liftStart - shadowEnd);
        if (t < 0.0) t = 0.0;
        if (t > 1.0) t = 1.0;
        double blend = t * t * (3.0 - 2.0 * t);
        double out = held + (lifted - held) * blend;
        if (out > 255.0) out = 255.0;
        gainForPeak[peak] = out / p;
    }
}

void mactrProcessRect(const uint8_t *src, uint8_t *dst,
                      size_t width, size_t height,
                      size_t x, size_t y, size_t w, size_t h,
                      int rotate180, double factor) {
    if (!src || !dst || x >= width || y >= height) return;
    if (w > width - x) w = width - x;
    if (h > height - y) h = height - y;
    if (w == 0 || h == 0) return;

    int brighten = factor > 1.0;
    double gainForPeak[256];
    if (brighten) mactrFillGainTable(gainForPeak, factor);

    // Same flat-run shortcut as mactrMultiplyRGB: identical neighbours reuse
    // the previous pixel's result.
    uint32_t previousIn = 0;
    uint32_t previousOut = 0;
    int havePrevious = 0;

    for (size_t row = y; row < y + h; row++) {
        const uint8_t *in = src + (row * width + x) * 4;
        // Rotating the raster 180° sends (row, column) to
        // (height-1-row, width-1-column): the source row is written backwards
        // into the mirrored row.
        uint8_t *out = rotate180
            ? dst + ((height - 1 - row) * width + (width - 1 - x)) * 4
            : dst + (row * width + x) * 4;
        ptrdiff_t step = rotate180 ? -4 : 4;

        for (size_t column = 0; column < w; column++, in += 4, out += step) {
            uint32_t pixel;
            memcpy(&pixel, in, sizeof pixel);
            if (!brighten) {
                memcpy(out, &pixel, sizeof pixel);
                continue;
            }
            if (havePrevious && pixel == previousIn) {
                memcpy(out, &previousOut, sizeof previousOut);
                continue;
            }

            uint8_t rgba[4];
            memcpy(rgba, &pixel, sizeof rgba);
            uint8_t peak = rgba[0] > rgba[1] ? rgba[0] : rgba[1];
            if (rgba[2] > peak) peak = rgba[2];
            if (peak != 0) {
                double gain = gainForPeak[peak];
                rgba[0] = (uint8_t)((double)rgba[0] * gain + 0.5);
                rgba[1] = (uint8_t)((double)rgba[1] * gain + 0.5);
                rgba[2] = (uint8_t)((double)rgba[2] * gain + 0.5);
            }
            memcpy(out, rgba, sizeof rgba);

            previousIn = pixel;
            memcpy(&previousOut, rgba, sizeof previousOut);
            havePrevious = 1;
        }
    }
}

void mactrMultiplyRGB(uint8_t *bytes, size_t pixelCount, double factor) {
    if (!bytes || pixelCount == 0 || factor <= 1.0) return;

    // One gain per pixel, looked up by its brightest channel.
    //
    // Scaling each channel independently and clipping drains saturation: a
    // channel already above 255/factor stops at the ceiling while the darker
    // channels keep climbing, so every vivid colour slides toward white. At the
    // default factor of 2.2 that turned the accent red (239,68,68) into a pale
    // (255,152,128) and a soft pink (244,150,174) into pure white —
    // which is exactly how it looked on the panel while the preview window,
    // which never runs this pass, stayed correct.
    //
    // A single gain preserves the ratios between channels, and therefore hue
    // and saturation. What that gain is for each brightness is the table's
    // business; see mactrFillGainTable.
    double gainForPeak[256];
    mactrFillGainTable(gainForPeak, factor);

    // The dashboard is mostly flat colour — backgrounds, panels, bars — so a
    // pixel is very often identical to the one before it. Reusing the previous
    // answer for those skips the floating-point work without changing a single
    // output byte, and this pass runs on every frame sent to the panel.
    uint32_t previousIn = 0;
    uint32_t previousOut = 0;
    int havePrevious = 0;

    for (size_t pixel = 0; pixel < pixelCount; pixel++) {
        uint8_t *rgba = bytes + pixel * 4;
        uint32_t in;
        memcpy(&in, rgba, sizeof in);
        if (havePrevious && in == previousIn) {
            memcpy(rgba, &previousOut, sizeof previousOut);
            continue;
        }

        uint8_t peak = rgba[0] > rgba[1] ? rgba[0] : rgba[1];
        if (rgba[2] > peak) peak = rgba[2];
        if (peak != 0) {
            double gain = gainForPeak[peak];
            rgba[0] = (uint8_t)((double)rgba[0] * gain + 0.5);
            rgba[1] = (uint8_t)((double)rgba[1] * gain + 0.5);
            rgba[2] = (uint8_t)((double)rgba[2] * gain + 0.5);
        }

        previousIn = in;
        memcpy(&previousOut, rgba, sizeof previousOut);
        havePrevious = 1;
    }
}

void mactrRotate180(uint8_t *bytes, size_t pixelCount) {
    if (!bytes || pixelCount < 2) return;

    // Turning a raster upside down is reversing its pixels: the first becomes
    // the last. Works on whole 4-byte pixels, so channel order is untouched.
    uint8_t *head = bytes;
    uint8_t *tail = bytes + (pixelCount - 1) * 4;
    while (head < tail) {
        uint32_t a, b;
        memcpy(&a, head, sizeof a);
        memcpy(&b, tail, sizeof b);
        memcpy(head, &b, sizeof b);
        memcpy(tail, &a, sizeof a);
        head += 4;
        tail -= 4;
    }
}
