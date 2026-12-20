package com.fitcommit.app.services;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

public class PreviewImagesTest {
    @Test public void sampleKeepsEnoughPixelsInBothOrientations() {
        assertEquals(8, PreviewImages.sample(4032, 3024, 480));
        assertEquals(8, PreviewImages.sample(3024, 4032, 480));
        assertEquals(4, PreviewImages.sample(4000, 3000, 1000));
        assertEquals(2, PreviewImages.sample(3999, 3000, 1000));
    }

    @Test public void neverUpsamplesOrChangesNormalisedAnalysisInputs() {
        assertEquals(1, PreviewImages.sample(96, 96, 480));
        assertEquals(1, PreviewImages.sample(2000, 1200, 2000));
    }
}
