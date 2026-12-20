package com.fitcommit.app.models;

import java.util.Collections;
import org.junit.Test;
import static org.junit.Assert.*;

public class ChatMessageReviewTest {
    private ChatMessage message(boolean user) {
        ChatMessage row = new ChatMessage("fixture", user, null, 42, Collections.emptyList(), Collections.emptyList());
        row.canRate = !user;
        return row;
    }
    private final ChatMessage.Review up = new ChatMessage.Review(false, "up", null, null);
    private final ChatMessage.Review down = new ChatMessage.Review(false, "down", "taste", null);
    private final ChatMessage.Review report = new ChatMessage.Review(true, null, "privacy", "fixture");

    @Test public void restoredRatingSurvivesNetworkErrorAndReport() {
        ChatMessage row = message(false);
        row.rating = "up";
        assertTrue(row.beginReview(down));
        assertFalse(row.beginReview(up));
        row.reviewFailed(down);
        assertEquals("up", row.rating);
        assertEquals(down, row.retry);
        assertTrue(row.beginReview(row.retry));
        row.reviewSaved(down);
        assertNull(row.retry);
        assertTrue(row.beginReview(report));
        row.reviewSaved(report);
        assertFalse(row.beginReview(report));
        assertEquals("down", row.rating);
        ChatMessage.Review cancel = new ChatMessage.Review(false, null, null, null);
        assertTrue(row.beginReview(cancel));
        row.reviewSaved(cancel);
        assertNull(row.rating);
        assertTrue(row.reported);
    }

    @Test public void welcomeAndUserMessagesHaveNoActions() {
        assertFalse(new ChatMessage("welcome", false).beginReview(report));
        assertFalse(message(true).beginReview(up));
    }
}
