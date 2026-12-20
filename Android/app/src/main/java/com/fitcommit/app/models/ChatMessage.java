package com.fitcommit.app.models;

/**
 * AIChatView의 Message 구조를 Android 채팅 화면에서 사용하기 위한 모델입니다.
 */
public class ChatMessage {
    public final String content;
    public final boolean fromUser;
    public final android.graphics.Bitmap photo;

    public ChatMessage(String content, boolean fromUser) {
        this(content, fromUser, null);
    }

    public ChatMessage(String content, boolean fromUser, android.graphics.Bitmap photo) {
        this.photo = photo;
        this.content = content;
        this.fromUser = fromUser;
    }
}
