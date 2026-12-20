package com.fitcommit.app.adapters;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.HorizontalScrollView;
import java.util.ArrayList;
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
    private final ClosetThumbnailLoader images;
    private final List<ClosetThumbnailLoader.Request> requests = new ArrayList<>();

    public ChatMessageAdapter(Context context) {
        this.context = context;
        images = new ClosetThumbnailLoader(context);
    }

    public void bind(LinearLayout container, List<ChatMessage> messages) {
        cancelImages();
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
            if (!message.items.isEmpty()) bindCard(container, message);
        }
    }

    public void cancelImages() {
        for (var request : requests) request.cancel();
        requests.clear();
    }

    private void bindCard(LinearLayout container, ChatMessage message) {
        HorizontalScrollView scroll = new HorizontalScrollView(context);
        scroll.setBackgroundResource(R.drawable.bg_card);
        LinearLayout pieces = new LinearLayout(context);
        int gap = UiUtils.dp(context, 8);
        pieces.setPadding(gap, gap, gap, gap);
        for (var item : message.items) {
            LinearLayout tile = new LinearLayout(context);
            tile.setOrientation(LinearLayout.VERTICAL);
            tile.setGravity(Gravity.CENTER_HORIZONTAL);
            ImageView photo = new ImageView(context);
            photo.setImageResource(R.drawable.ic_garment);
            photo.setScaleType(ImageView.ScaleType.FIT_CENTER);
            tile.addView(photo, UiUtils.dp(context, 72), UiUtils.dp(context, 80));
            requests.add(images.load(photo, item, photo::setImageBitmap));
            TextView name = new TextView(context);
            name.setText(item.name);
            name.setGravity(Gravity.CENTER);
            name.setMaxLines(2);
            name.setTextSize(13);
            name.setTextColor(context.getColor(R.color.fit_text));
            tile.addView(name);
            pieces.addView(tile, UiUtils.dp(context, 92), ViewGroup.LayoutParams.WRAP_CONTENT);
        }
        scroll.addView(pieces);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        params.setMarginStart(UiUtils.dp(context, 50));
        params.bottomMargin = gap;
        container.addView(scroll, params);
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
