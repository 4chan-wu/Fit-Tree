package com.fitcommit.app.utils;

/** Quantize foreground pixels into the same 13 searchable colors as the iOS closet. */
public final class GarmentColors {
    public final String main;
    public final String accent;

    private GarmentColors(String main, String accent) {
        this.main = main;
        this.accent = accent;
    }

    public static final GarmentColors DEFAULT = new GarmentColors("gray", null);

    public static GarmentColors sample(int[] pixels, int width, int height, boolean cutout) {
        String[] names = ColorSearchUtils.paletteValues();
        int[] count = new int[names.length];
        int[] red = new int[names.length], green = new int[names.length], blue = new int[names.length];
        int edgeX = cutout ? 0 : width / 4, edgeY = cutout ? 0 : height / 4;
        int total = 0;
        for (int y = edgeY; y < height - edgeY; y++) {
            for (int x = edgeX; x < width - edgeX; x++) {
                int pixel = pixels[y * width + x];
                if ((pixel >>> 24) < 192) continue;
                int i = ColorSearchUtils.nearestIndex(pixel);
                count[i]++;
                red[i] += (pixel >> 16) & 255;
                green[i] += (pixel >> 8) & 255;
                blue[i] += pixel & 255;
                total++;
            }
        }
        int area = (width - 2 * edgeX) * (height - 2 * edgeY);
        if (total == 0 || total * 1000 < area * 15) return DEFAULT;
        int main = 0;
        for (int i = 0; i < names.length; i++) {
            if (count[i] > count[main]) main = i;
            if (count[i] == 0) continue;
            red[i] /= count[i];
            green[i] /= count[i];
            blue[i] /= count[i];
        }
        String accent = null;
        long bestScore = 0;
        // Require at least 2% of the garment and a clear contrast with its main color.
        for (int i = 0; cutout && i < names.length; i++) {
            if (i == main || count[i] * 50 < total) continue;
            int dr = red[i] - red[main], dg = green[i] - green[main], db = blue[i] - blue[main];
            int contrast = dr * dr + dg * dg + db * db;
            long score = (long) contrast * count[i];
            if (contrast >= 165 * 165 && score > bestScore) {
                bestScore = score;
                accent = names[i];
            }
        }
        return new GarmentColors(names[main], accent);
    }
}
