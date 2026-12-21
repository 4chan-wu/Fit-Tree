package com.fitcommit.app.utils;

import static org.junit.Assert.assertEquals;
import org.junit.Test;

public class ColorSearchUtilsTest {
    @Test public void paletteLabelsAndSwatchesAgree() {
        String[] colors = ColorSearchUtils.paletteValues();
        for (int i = 0; i < colors.length; i++) {
            assertEquals(i, ColorSearchUtils.labelIndex(colors[i]));
            assertEquals(0xff, ColorSearchUtils.swatch(colors[i], 0) >>> 24);
        }
        assertEquals("navy", colors[ColorSearchUtils.labelIndex("#14235A")]);
        assertEquals("gray", colors[ColorSearchUtils.labelIndex("회색")]);
        assertEquals("gray", colors[ColorSearchUtils.labelIndex("GREY")]);
        assertEquals("orange", colors[ColorSearchUtils.labelIndex("오렌지")]);
    }

    @Test public void oldColorsKeepExactSwatch() {
        assertEquals(0xffcccccc, ColorSearchUtils.swatch("#CCCCCC", 0));
        assertEquals(0xffabcdef, ColorSearchUtils.swatch("#80ABCDEF", 0));
        assertEquals(0xff112233, ColorSearchUtils.swatch("#123", 0));
        assertEquals(0xff123456, ColorSearchUtils.swatch("123456", 0));
        assertEquals(-1, ColorSearchUtils.labelIndex("unknown"));
        assertEquals(42, ColorSearchUtils.swatch(null, 42));
    }
}
