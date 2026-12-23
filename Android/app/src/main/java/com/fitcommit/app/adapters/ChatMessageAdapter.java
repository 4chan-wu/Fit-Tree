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
import com.fitcommit.app.services.PreviewImages;
import com.fitcommit.app.models.ChatMessage;
import com.fitcommit.app.utils.UiUtils;

import java.util.List;
import androidx.recyclerview.widget.RecyclerView;

/** Inflate photos only for visible messages. A recycled row cancels its own thumbnail requests. */
public final class ChatMessageAdapter extends RecyclerView.Adapter<ChatMessageAdapter.Row> {
    private final Context context;
    private final ClosetThumbnailLoader images;
    private List<ChatMessage> entries = java.util.Collections.emptyList();
    private View footer;

    private final java.util.function.BiConsumer<ChatMessage,ChatMessage.Review> onReview;

    public ChatMessageAdapter(Context context, java.util.function.BiConsumer<ChatMessage,ChatMessage.Review> onReview) {
        this.onReview = onReview;
        this.context = context;
        images = new ClosetThumbnailLoader(context);
    }

    public static final class Row extends RecyclerView.ViewHolder {
        final LinearLayout container;
        ReplyActions review;
        ImageView attachment;
        final List<ClosetThumbnailLoader.Request> requests = new ArrayList<>();
        Row(LinearLayout view) { super(view); container = view; }
        void clear() {
            for (var request : requests) request.cancel();
            requests.clear();
            if (attachment != null) PreviewImages.cancel(attachment);
            attachment = null;
            container.removeAllViews();
            review = null;
        }
    }

    public void refreshReview(ChatMessage message) {
        int position = entries.indexOf(message);
        if (position >= 0) notifyItemChanged(position, message);
    }

    @Override public void onBindViewHolder(Row holder, int position, List<Object> payloads) {
        if (!payloads.isEmpty() && payloads.get(0) == entries.get(position)
                && holder.review != null && holder.review.bound == entries.get(position)) {
            holder.review.render();
        } else onBindViewHolder(holder, position);
    }

    @Override public int getItemCount() { return entries.size(); }
    @Override public Row onCreateViewHolder(ViewGroup parent, int type) {
        LinearLayout view = new LinearLayout(context);
        view.setOrientation(LinearLayout.VERTICAL);
        view.setLayoutParams(new RecyclerView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));
        return new Row(view);
    }

    public void submit(List<ChatMessage> messages, View choices) {
        // History is append-only. The last row also hosts transient actions.
        int prefix = 0;
        while (prefix < Math.min(entries.size(), messages.size()) - 1
                && (prefix == 0 || entries.get(prefix) == messages.get(prefix))) prefix++;
        int old = entries.size();
        entries = messages;
        footer = choices;
        if (old > prefix) notifyItemRangeRemoved(prefix, old - prefix);
        if (entries.size() > prefix) notifyItemRangeInserted(prefix, entries.size() - prefix);
    }

    @Override public void onViewRecycled(Row holder) { holder.clear(); }

    @Override public void onBindViewHolder(Row holder, int position) {
        holder.clear();
        LinearLayout container = holder.container;
        ChatMessage message = entries.get(position);
        if (message.photo != null) {
            ImageView image = new ImageView(context);
            holder.attachment = image;
            PreviewImages.show(image, message.photo, null);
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
            int size = UiUtils.dp(context, position == 0 ? 50 : 40);
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(size, size);
            params.setMarginEnd(UiUtils.dp(context, 10));
            row.addView(avatar, params);
        }
        row.addView(createBubble(message), ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        container.addView(row, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        if (!message.items.isEmpty()) bindCard(container, message, holder.requests);
        if (message.canRate && !message.fromUser && message.serverId > 0) {
            holder.review = new ReplyActions(context, message, onReview);
            container.addView(holder.review);
        }
        if (position == entries.size() - 1 && footer != null) {
            if (footer.getParent() instanceof ViewGroup parent) parent.removeView(footer);
            container.addView(footer);
        }
    }

    private void bindCard(LinearLayout container, ChatMessage message, List<ClosetThumbnailLoader.Request> requests) {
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
