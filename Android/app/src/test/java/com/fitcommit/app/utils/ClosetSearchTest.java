package com.fitcommit.app.utils;

import com.fitcommit.app.models.ClosetItem;
import org.junit.Test;
import static org.junit.Assert.*;

public class ClosetSearchTest {
    @Test public void fallIsNotAllSeason() {
        assertTrue(ClosetSearch.matchesSeason("fall", "fall"));
        assertFalse(ClosetSearch.matchesSeason("fall", "spring"));
        assertFalse(ClosetSearch.matchesSeason("Fall/Winter", "summer"));
        assertTrue(ClosetSearch.matchesSeason("Fall/Winter", "winter"));
        assertTrue(ClosetSearch.matchesSeason("All-Season", "summer"));
        assertTrue(ClosetSearch.matchesSeason("사계절", "spring"));
        assertTrue(ClosetSearch.matchesSeason("autumn", "fall"));
        assertTrue(ClosetSearch.matchesSeason(null, "all"));
        String text = ClosetSearch.searchableText(new ClosetItem("시티 클럽", "top", "black", "fall"));
        assertTrue(text.contains("가을"));
        assertFalse(text.contains("사계절"));
        assertFalse(text.contains("여름"));
    }

    @Test public void localAndRemoteItemsIncludeOnlySearchableNoteValues() {
        for (String prefix : new String[]{"", "source=backend; status=completed; "}) {
            ClosetItem item = new ClosetItem("시티 클럽", "top", "black", "fall",
                    prefix + "subcategory=후드티; style_tags=미니멀,Casual", "");
            String text = ClosetSearch.searchableText(item);
            assertTrue(text.contains("후드티"));
            assertTrue(text.contains("미니멀"));
            assertTrue(text.contains("casual"));
            assertFalse(text.contains("completed"));
            assertTrue(text.contains("블랙"));
        }
    }
}
