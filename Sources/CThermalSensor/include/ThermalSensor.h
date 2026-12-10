// ThermalSensor.h — C interface for IOHIDEventSystemClient temperature reader
#pragma once

#include <stddef.h>
#include <stdint.h>

/// Read CPU and GPU temperatures via IOHIDEventSystemClient.
/// Returns -1 if sensor not available.
/// No sudo required on Apple Silicon.
void readThermalSensors(double *cpuTemp, double *gpuTemp);

/// Apply a brightness lookup table to the RGB bytes of an RGBA raster.
/// Kept in optimized C because doing three floating-point conversions per
/// channel in Swift was the largest always-on CPU hotspot.
void mactrMultiplyRGB(uint8_t *bytes, size_t pixelCount, double factor);

/// Copy the rectangle (x, y, w, h) of `src` into `dst`, optionally landing it
/// where a 180° rotation of the whole `width` × `height` raster would put it,
/// and applying the same brightness gain as mactrMultiplyRGB.
///
/// Both rasters are tightly packed RGBA (bytesPerRow == width * 4) with row 0
/// at the top. This is the per-frame path: the engine calls it only for the
/// parts of the frame that changed, so a frame in which one sprite moved
/// touches a few kilobytes instead of the whole 3.6 MB.
void mactrProcessRect(const uint8_t *src, uint8_t *dst,
                      size_t width, size_t height,
                      size_t x, size_t y, size_t w, size_t h,
                      int rotate180, double factor);

/// Rotate a tightly packed 4-byte-per-pixel raster 180° in place.
/// The raster must have no row padding (bytesPerRow == width * 4).
void mactrRotate180(uint8_t *bytes, size_t pixelCount);
