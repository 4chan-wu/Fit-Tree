package com.fitcommit.app.services;

import static org.junit.Assert.assertEquals;

import java.time.Instant;

import org.junit.Test;

public class ClosetTimestampTest {
    @Test public void remoteTimestampsKeepTheirDateAndMillisecondPrecision() {
        long second = Instant.parse("2026-12-04T11:42:10Z").toEpochMilli();
        assertEquals(second + 12, ClothesBackendService.parseCreatedAt("2026-12-04T20:42:10.012345+09:00"));
        assertEquals(second + 120, ClothesBackendService.parseCreatedAt("2026-12-04T11:42:10.12+00"));
        assertEquals(second + 300, ClothesBackendService.parseCreatedAt("2026-12-04T11:42:10.3Z"));
        assertEquals(second, ClothesBackendService.parseCreatedAt("2026-12-04T11:42:10+00:00"));
    }

    @Test public void missingAndInvalidDatesDoNotLookLikeNewClothes() {
        assertEquals(1L, ClothesBackendService.parseCreatedAt(""));
        assertEquals(1L, ClothesBackendService.parseCreatedAt("2026-02-30T11:42:10Z"));
    }
}
