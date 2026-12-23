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
}
