package com.fitcommit.app.models;

import android.graphics.Bitmap;
import java.util.Collections;
import java.util.List;

public final class ChatMessage {
    public final String content;
    public final boolean fromUser;
    public final Bitmap photo;
    public final long serverId;
    public final List<ClosetItem> items;
    public final List<String> choices;

    public ChatMessage(String content, boolean fromUser) {
        this(content, fromUser, null);
    }

    public ChatMessage(String content, boolean fromUser, Bitmap photo) {
        this(content, fromUser, photo, 0, Collections.emptyList(), Collections.emptyList());
    }

    public ChatMessage(String content, boolean fromUser, Bitmap photo, long serverId,
                       List<ClosetItem> items, List<String> choices) {
        this.photo = photo;
        this.content = content;
        this.fromUser = fromUser;
        this.serverId = serverId;
        this.items = items;
        this.choices = choices;
    }
}
