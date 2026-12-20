package com.fitcommit.app.views;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.time.Instant;
import java.util.TimeZone;

public class HomeSchedulePanelTest {
    @Test
    public void allDayEventsFollowCalendarDateRatherThanLocalMidnightUtcOffset() {
        HomeSchedulePanel.DayBounds day = HomeSchedulePanel.DayBounds.of(
                epoch("2026-12-04T16:00:00Z"), TimeZone.getTimeZone("Asia/Seoul"));
        long previous = epoch("2026-12-04T00:00:00Z");
        long today = epoch("2026-12-05T00:00:00Z");
        long tomorrow = epoch("2026-12-06T00:00:00Z");
        assertFalse(day.contains(previous, today, true));
        assertTrue(day.contains(today, tomorrow, true));
        assertFalse(day.contains(tomorrow, epoch("2026-12-07T00:00:00Z"), true));
    }

    @Test
    public void timedEventsUseTheLocalDayAndHonorDaylightSaving() {
        HomeSchedulePanel.DayBounds day = HomeSchedulePanel.DayBounds.of(
                epoch("2026-03-08T16:00:00Z"), TimeZone.getTimeZone("America/New_York"));
        assertEquals(23 * 3_600_000, day.localEnd - day.localStart);
        assertTrue(day.contains(day.localStart - 1_000, day.localStart + 1_000, false));
        assertFalse(day.contains(day.localStart - 1_000, day.localStart, false));
        assertTrue(day.contains(day.localStart, day.localStart, false));
        assertFalse(day.contains(day.localEnd, day.localEnd + 1_000, false));
    }

    private static long epoch(String value) {
        return Instant.parse(value).toEpochMilli();
    }
}
