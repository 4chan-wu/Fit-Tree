package com.fitcommit.app.adapters;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ImageView;
import android.widget.TextView;

import com.fitcommit.app.R;
import com.fitcommit.app.models.ChatMessage;
import com.fitcommit.app.utils.UiUtils;

import java.util.List;

/**
 * AIChatView의 말풍선 UI를 LinearLayout에 렌더링하는 간단한 어댑터입니다.
 */
public class ChatMessageAdapter {
    private final Context context;

    public ChatMessageAdapter(Context context) {
        this.context = context;
    }

    public void bind(LinearLayout container, List<ChatMessage> messages) {
        container.removeAllViews();
        for (ChatMessage message : messages) {
            if (message.photo != null) {
                ImageView image = new ImageView(context);
                image.setImageBitmap(message.photo);
                image.setAdjustViewBounds(true);
                image.setMaxHeight(UiUtils.dp(context, 200));
                LinearLayout.LayoutParams photo = new LinearLayout.LayoutParams(
                        UiUtils.dp(context, 180), ViewGroup.LayoutParams.WRAP_CONTENT);
                photo.gravity = Gravity.END;
                photo.bottomMargin = UiUtils.dp(context, 6);
                container.addView(image, photo);
            }
            LinearLayout row = new LinearLayout(context);
            row.setGravity(message.fromUser ? Gravity.END : Gravity.START);
            row.setPadding(0, 0, 0, UiUtils.dp(context, 12));
            if (!message.fromUser) {
                ImageView avatar = new ImageView(context);
                avatar.setImageResource(R.drawable.patri_avatar);
                avatar.setOutlineProvider(android.view.ViewOutlineProvider.BACKGROUND);
                avatar.setBackgroundResource(R.drawable.bg_patri_avatar);
                avatar.setClipToOutline(true);
                avatar.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
                int size = UiUtils.dp(context, container.getChildCount() == 0 ? 50 : 40);
                LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(size, size);
                params.setMarginEnd(UiUtils.dp(context, 10));
                row.addView(avatar, params);
            }
            row.addView(createBubble(message), ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            container.addView(row, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        }
    }

    private TextView createBubble(ChatMessage message) {
        TextView bubble = new TextView(context);
        bubble.setText(message.content);
        bubble.setTextSize(15);
        // 채팅 말풍선은 여러 줄 대화라 읽기 편하도록 왼쪽 정렬을 유지합니다.
        bubble.setTextAlignment(View.TEXT_ALIGNMENT_VIEW_START);
        bubble.setLineSpacing(UiUtils.dp(context, 3), 1.0f);
        bubble.setPadding(UiUtils.dp(context, 16), UiUtils.dp(context, 12), UiUtils.dp(context, 16), UiUtils.dp(context, 12));
        bubble.setBackgroundResource(message.fromUser ? R.drawable.bg_chat_user : R.drawable.bg_chat_ai);
        bubble.setTextColor(message.fromUser ? 0xFFFFFFFF : context.getColor(R.color.fit_text));

        bubble.setMaxWidth(UiUtils.dp(context, 300));
        return bubble;
    }
}
