package com.fitcommit.app.utils;

/** Keep the OKLab boundaries in sync with iOS GarmentHistogram. L ranges from 0 to 100. */
public final class GarmentColors {
    public final String main;
    public final String accent;

    private GarmentColors(String main, String accent) {
        this.main = main;
        this.accent = accent;
    }

    public static final GarmentColors DEFAULT = new GarmentColors("gray", null);
    private enum Shade { black, white, gray, navy, blue, brown, beige, red, pink, green, yellow, purple, orange;

        boolean isNeutral() { return this == black || this == white || this == gray; }
    }

    private static final double[] LINEAR = new double[256];
    static {
        for (int i = 0; i < LINEAR.length; i++) {
            double x = i / 255.0;
            LINEAR[i] = x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4);
        }
    }

    private static Shade classify(double light, double a, double b) {
        double chroma = Math.hypot(a, b);
        if (light < 16 || chroma < (light >= 83 ? 3.3 : 2.6)) {
            return light < 37 ? Shade.black : light >= 83 ? Shade.white : Shade.gray;
        }
        double hue = Math.toDegrees(Math.atan2(b, a));
        if (hue < 0) hue += 360;
        if (hue >= 335 || hue < 35) {
            if ((light >= 68 && chroma < 19) || (hue >= 335 && light >= 53)
                    || (light >= 60 && hue < 18 && chroma < 14)) return Shade.pink;
            if (hue >= 24 && hue < 35 && chroma < 10) return Shade.brown;
            return Shade.red;
        }
        if (hue < 108) {
            if (light >= 65 && chroma < 10) return Shade.beige;
            if (light < 56 || chroma < 9) return Shade.brown;
            return hue < 78 ? Shade.orange : Shade.yellow;
        }
        if (hue < 190) return Shade.green;
        if (hue < 285) return light < 43 && chroma < 17 ? Shade.navy : Shade.blue;
        return Shade.purple;
    }

    private static final class Bin {
        int count;
        boolean hasPatch;
        double light, a, b;
    }

    private static Bin add(Bin[] bins, int pixel) {
        double r = LINEAR[(pixel >> 16) & 255], g = LINEAR[(pixel >> 8) & 255], b = LINEAR[pixel & 255];
        double l = Math.cbrt(0.41222147*r + 0.53633254*g + 0.05144599*b);
        double m = Math.cbrt(0.21190350*r + 0.68069955*g + 0.10739696*b);
        double s = Math.cbrt(0.08830246*r + 0.28171884*g + 0.62997870*b);
        double light = 100 * (0.21045426*l + 0.79361779*m - 0.00407205*s);
        double axisA = 100 * (1.97799850*l - 2.42859220*m + 0.45059371*s);
        double axisB = 100 * (0.02590404*l + 0.78277177*m - 0.80867577*s);
        Bin bin = bins[classify(light, axisA, axisB).ordinal()];
        bin.count++;
        bin.light += light;
        bin.a += axisA;
        bin.b += axisB;
        return bin;
    }

    public static GarmentColors sample(int[] pixels, int width, int height, boolean cutout) {
        Shade[] shades = Shade.values();
        Bin[] bins = new Bin[shades.length];
        for (int i = 0; i < bins.length; i++) bins[i] = new Bin();
        int edgeX = cutout ? 0 : width / 4, edgeY = cutout ? 0 : height / 4;
        int total = 0;
        // A contiguous 2x2 patch distinguishes a small motif from scattered noise.
        Bin[] previousRow = new Bin[width];
        for (int y = edgeY; y < height - edgeY; y++) {
            Bin upperLeft = null;
            for (int x = edgeX; x < width - edgeX; x++) {
                int pixel = pixels[y * width + x];
                Bin bin = (pixel >>> 24) >= 192 ? add(bins, pixel) : null;
                if (bin != null) {
                    total++;
                    if (x > edgeX && upperLeft == bin && previousRow[x] == bin && previousRow[x - 1] == bin) {
                        bin.hasPatch = true;
                    }
                }
                upperLeft = previousRow[x];
                previousRow[x] = bin;
            }
        }
        int area = (width - 2 * edgeX) * (height - 2 * edgeY);
        if (total == 0 || total * 1000 < area * 15) return DEFAULT;
        int main = 0;
        for (int i = 0; i < bins.length; i++) {
            Bin bin = bins[i];
            if (bin.count > bins[main].count) main = i;
            if (bin.count == 0) continue;
            bin.light /= bin.count;
            bin.a /= bin.count;
            bin.b /= bin.count;
        }
        // A large shaded region can outvote the lit part of the same white fabric.
        Bin gray = bins[Shade.gray.ordinal()], white = bins[Shade.white.ordinal()];
        if (main == Shade.gray.ordinal() && gray.light >= 65 && white.count * 4 >= total
                && white.light - gray.light < 24) main = Shade.white.ordinal();
        Bin base = bins[main];
        String accent = null;
        double bestScore = 0;
        boolean hasColor = false;
        for (int i = 0; cutout && i < bins.length; i++) {
            Bin bin = bins[i];
            if (i == main || bin.count == 0) continue;
            double chromaDelta = Math.hypot(bin.a - base.a, bin.b - base.b);
            double lightDelta = Math.abs(bin.light - base.light);
            double chroma = Math.hypot(bin.a, bin.b);
            // Reject neighboring hues (within ~32 degrees) on chromatic fabric.
            boolean similarHue = bin.a * base.a + bin.b * base.b > 0.85 * chroma * Math.hypot(base.a, base.b);
            boolean colorful = !shades[i].isNeutral() && chroma >= 4
                    && (shades[main].isNeutral() ? chromaDelta >= 4 : !similarHue && chromaDelta >= 8);
            boolean smallPatch = colorful && bin.hasPatch && bin.count * 200 >= total;
            if (bin.count * 50 < total && !smallPatch) continue;
            // Prefer a chromatic motif over black outlines, retaining monochrome prints.
            if (!colorful && (!shades[i].isNeutral() || lightDelta < 48 || hasColor)) continue;
            double score = (chromaDelta + lightDelta * 0.2) * Math.sqrt(bin.count);
            if ((colorful && !hasColor) || score > bestScore) {
                hasColor = colorful;
                bestScore = score;
                accent = shades[i].name();
            }
        }
        return new GarmentColors(shades[main].name(), accent);
    }
}
