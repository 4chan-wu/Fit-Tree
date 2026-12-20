package com.fitcommit.app.models;

import java.util.Collections;
import java.util.List;

public final class ChatMessage {
    public final String content;
    public final boolean fromUser;
    public final byte[] photo;
    public final long serverId;
    // Main-thread state lives with the message rather than a recycled row.
    public boolean canRate;
    public String rating;
    public boolean reported;
    public boolean savingReview;
    public int reviewNotice;
    public Review retry;
    public record Review(boolean report, String rating, String reason, String details) {}
    public final List<ClosetItem> items;
    public final List<String> choices;

    public boolean beginReview(Review action) {
        if (!canRate || fromUser || serverId <= 0 || savingReview || (action.report() && reported)) return false;
        savingReview = true;
        reviewNotice = 0;
        retry = null;
        return true;
    }

    public void reviewSaved(Review action) {
        if (action.report()) reported = true;
        else rating = action.rating();
        savingReview = false;
    }

    public void reviewFailed(Review action) {
        retry = action;
        savingReview = false;
    }

    public ChatMessage(String content, boolean fromUser) {
        this(content, fromUser, null);
    }

    public ChatMessage(String content, boolean fromUser, byte[] photo) {
        this(content, fromUser, photo, 0, Collections.emptyList(), Collections.emptyList());
    }

    public ChatMessage(String content, boolean fromUser, byte[] photo, long serverId,
                       List<ClosetItem> items, List<String> choices) {
        this.photo = photo;
        this.content = content;
        this.fromUser = fromUser;
        this.serverId = serverId;
        this.items = items;
        this.choices = choices;
    }
}
