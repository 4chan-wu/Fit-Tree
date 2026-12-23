package com.fitcommit.app.utils;

import org.junit.Test;
import java.util.Arrays;
import static org.junit.Assert.*;

public class GarmentColorsTest {
    @Test public void transparentAndSoftEdgesDoNotAffectLogo() {
        int[] pixels = new int[400];
        Arrays.fill(pixels, 0, 300, 0x6600ff00);
        Arrays.fill(pixels, 300, 394, 0xff000000);
        Arrays.fill(pixels, 394, 400, 0xffff0000);
        GarmentColors colors = GarmentColors.sample(pixels, 20, 20, true);
        assertEquals("black", colors.main);
        assertEquals("red", colors.accent);
    }

    @Test public void excludesBackgroundShadingAndNoise() {
        int[] pixels = new int[100];
        Arrays.fill(pixels, 0xffe38236);
        pixels[0] = 0xff000000;
        GarmentColors colors = GarmentColors.sample(pixels, 10, 10, true);
        assertEquals("orange", colors.main);
        assertNull(colors.accent);
        Arrays.fill(pixels, 0, 20, 0xff000000);
        assertNull(GarmentColors.sample(pixels, 10, 10, false).accent);
        Arrays.fill(pixels, 0, 20, 0xffdc2828);
        assertNull(GarmentColors.sample(pixels, 10, 10, true).accent);
        assertNull(GarmentColors.sample(new int[100], 10, 10, true).accent);
    }

    @Test public void garmentShadesUnderVaryingLight() {
        assertShade(0xff393b40, "black");
        assertShade(0xff303030, "black");
        assertShade(0xff666666, "gray");
        assertShade(0xff939699, "gray");
        assertShade(0xffe4e0d8, "white");
        assertShade(0xffd1d2d3, "white");
        assertShade(0xff151f35, "navy");
        assertShade(0xff26354f, "navy");
        assertShade(0xff82b5dc, "blue");
        assertShade(0xff5d7ea3, "blue");
        assertShade(0xff304fa0, "blue");
        assertShade(0xff214834, "green");
        assertShade(0xff80854b, "green");
        assertShade(0xffb5d5bf, "green");
        assertShade(0xff573977, "purple");
        assertShade(0xffb19dd9, "purple");
        assertShade(0xff452d20, "brown");
        assertShade(0xffe4cfaa, "beige");
        assertShade(0xff861828, "red");
        assertShade(0xffaf2540, "red");
        assertShade(0xffe38236, "orange");
        assertShade(0xfff6d662, "yellow");
        assertShade(0xfff3baca, "pink");
    }

    private static void assertShade(int pixel, String expected) {
        assertEquals(Integer.toHexString(pixel), expected, GarmentColors.sample(new int[] {pixel}, 1, 1, true).main);
    }

    @Test public void pinkPrintOutranksBlackOutline() {
        int[] pixels = new int[1600];
        Arrays.fill(pixels, 0xfff5f5f5);
        Arrays.fill(pixels, 0, 400, 0xff141414);
        assertEquals("black", GarmentColors.sample(pixels, 40, 40, true).accent);
        for (int i = 0; i < 32; i += 2) pixels[640 + i] = 0xffffc0cb;
        assertEquals("black", GarmentColors.sample(pixels, 40, 40, true).accent);
        Arrays.fill(pixels, 640, 672, 0xfff5f5f5);
        for (int y = 16; y < 20; y++) Arrays.fill(pixels, y * 40 + 16, y * 40 + 20, 0xffffc0cb);
        GarmentColors colors = GarmentColors.sample(pixels, 40, 40, true);
        assertEquals("white", colors.main);
        assertEquals("pink", colors.accent);
        Arrays.fill(pixels, 0, 1040, 0xffb0b0b0);
        GarmentColors shadow = GarmentColors.sample(pixels, 40, 40, true);
        assertEquals("white", shadow.main);
        assertNull(shadow.accent);
    }
}
