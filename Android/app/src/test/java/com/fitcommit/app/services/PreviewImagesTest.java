package com.fitcommit.app.services;

import static org.junit.Assert.assertEquals;

import org.junit.Test;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

public class PreviewImagesTest {
    @Test public void discardedPreviewSkipsDecodeWithoutDroppingOtherJobs() throws Exception {
        CountDownLatch busy = new CountDownLatch(2);
        CountDownLatch resume = new CountDownLatch(1);
        CountDownLatch done = new CountDownLatch(1);
        AtomicBoolean decoded = new AtomicBoolean();
        try {
            for (int i = 0; i < 2; i++) PreviewImages.execute(() -> {
                busy.countDown();
                try { resume.await(5, TimeUnit.SECONDS); }
                catch (InterruptedException e) { Thread.currentThread().interrupt(); }
            });
            org.junit.Assert.assertTrue(busy.await(3, TimeUnit.SECONDS));
            PreviewImages.Request request = new PreviewImages.Request();
            request.start(() -> decoded.set(true));
            request.discard();
            PreviewImages.execute(done::countDown);
        } finally {
            resume.countDown();
        }
        org.junit.Assert.assertTrue(done.await(3, TimeUnit.SECONDS));
        org.junit.Assert.assertFalse(decoded.get());
    }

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
