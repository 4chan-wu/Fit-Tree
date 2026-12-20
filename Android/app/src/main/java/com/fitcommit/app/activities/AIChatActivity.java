package com.fitcommit.app.activities;

import android.os.Bundle;
import android.view.View;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;

import com.fitcommit.app.R;
import com.fitcommit.app.adapters.ChatMessageAdapter;
import com.fitcommit.app.models.ChatMessage;
import com.fitcommit.app.services.ChatService;
import com.fitcommit.app.utils.UiUtils;

import java.util.ArrayList;
import java.util.List;

/**
 * iOS AIChatView에 대응하는 패트리 채팅 화면입니다.
 * 첨부/전송 UI를 유지하되 실제 파일 업로드는 추후 API 연결 지점으로 남겨둡니다.
 */
public class AIChatActivity extends ThemedActivity {
    private final List<ChatMessage> messages = new ArrayList<>();
    private final ChatService chatService = new ChatService();
    private ChatMessageAdapter adapter;
    private LinearLayout messageContainer;
    private ScrollView chatScroll;
    private EditText messageEditText;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_ai_chat);

        adapter = new ChatMessageAdapter(this);
        messageContainer = findViewById(R.id.messageContainer);
        chatScroll = findViewById(R.id.chatScroll);
        messageEditText = findViewById(R.id.messageEditText);

        findViewById(R.id.backText).setOnClickListener(v -> finish());
        findViewById(R.id.attachButton).setOnClickListener(v -> UiUtils.toast(this, getString(R.string.ai_attachment_later)));
        findViewById(R.id.sendButton).setOnClickListener(v -> sendMessage());

        messages.add(new ChatMessage(getString(R.string.ai_greeting), false));
        renderMessages();
    }

    /**
     * 사용자 메시지를 추가하고 ChatService를 통해 더미 AI 응답을 이어 붙입니다.
     */
    private void sendMessage() {
        String text = messageEditText.getText().toString().trim();
        if (text.isEmpty()) {
            return;
        }

        messageEditText.setText("");
        messages.add(new ChatMessage(text, true));
        messages.add(new ChatMessage(chatService.askPatri(text), false));
        renderMessages();
    }

    private void renderMessages() {
        adapter.bind(messageContainer, messages);
        chatScroll.post(() -> chatScroll.fullScroll(View.FOCUS_DOWN));
    }

}
