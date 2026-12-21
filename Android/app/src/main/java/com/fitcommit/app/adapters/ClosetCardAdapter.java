package com.fitcommit.app.adapters;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.recyclerview.widget.AsyncListDiffer;
import androidx.recyclerview.widget.DiffUtil;
import androidx.recyclerview.widget.RecyclerView;

import com.fitcommit.app.R;
import com.fitcommit.app.models.ClosetItem;
import com.fitcommit.app.utils.UiUtils;
import com.fitcommit.app.services.ApiClient;
import com.fitcommit.app.utils.ColorSearchUtils;

import java.util.List;
import java.util.Locale;
import java.util.Objects;

/**
 * Fits real garment photos to adaptive closet cards.
 */
public class ClosetCardAdapter extends RecyclerView.Adapter<ClosetCardAdapter.ClothingViewHolder> {
    public interface OnItemActionListener {
        void onOpen(ClosetItem item);
        void onManage(ClosetItem item);
    }

    private final Context context;
    private final ClosetThumbnailLoader thumbnails;
    private final OnItemActionListener actionListener;
    private final AsyncListDiffer<ClosetItem> items = new AsyncListDiffer<>(this, new DiffUtil.ItemCallback<>() {
        @Override
        public boolean areItemsTheSame(@NonNull ClosetItem oldItem, @NonNull ClosetItem newItem) {
            return oldItem.remoteId.isEmpty() || newItem.remoteId.isEmpty()
                    ? oldItem.localId.equals(newItem.localId)
                    : oldItem.remoteId.equals(newItem.remoteId);
        }

        @Override
        public boolean areContentsTheSame(@NonNull ClosetItem oldItem, @NonNull ClosetItem newItem) {
            return Objects.equals(oldItem.name, newItem.name)
                    && Objects.equals(oldItem.category, newItem.category)
                    && Objects.equals(oldItem.color, newItem.color)
                    && Objects.equals(oldItem.season, newItem.season)
                    && Objects.equals(oldItem.wardrobeId, newItem.wardrobeId)
                    && Objects.equals(oldItem.note, newItem.note)
                    && Objects.equals(oldItem.localId, newItem.localId)
                    && Objects.equals(oldItem.remoteId, newItem.remoteId)
                    && Objects.equals(oldItem.imagePath, newItem.imagePath)
                    && Objects.equals(oldItem.originalImageStoragePath, newItem.originalImageStoragePath)
                    && Objects.equals(oldItem.cutoutImageStoragePath, newItem.cutoutImageStoragePath)
                    && Objects.equals(oldItem.analysisStatus, newItem.analysisStatus)
                    && Objects.equals(oldItem.syncStatus, newItem.syncStatus)
                    && oldItem.createdAt == newItem.createdAt;
        }
    });

    public ClosetCardAdapter(Context context, OnItemActionListener actionListener) {
        this.context = context;
        this.actionListener = actionListener;
        this.thumbnails = new ClosetThumbnailLoader(context);
    }

    public void submitList(List<ClosetItem> newItems, Runnable afterCommit) {
        items.submitList(newItems, afterCommit);
    }

    @NonNull
    @Override
    public ClothingViewHolder onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
        View view = LayoutInflater.from(parent.getContext())
                .inflate(R.layout.item_closet_card, parent, false);
        return new ClothingViewHolder(view);
    }

    @Override
    public void onBindViewHolder(@NonNull ClothingViewHolder holder, int position) {
        ClosetItem item = items.getCurrentList().get(position);
        holder.name.setText(displayName(item));
        holder.meta.setText(categoryLabel(item.category));

        int itemColor = ColorSearchUtils.swatch(item.color, Color.LTGRAY);
        GradientDrawable colorDot = new GradientDrawable();
        colorDot.setShape(GradientDrawable.OVAL);
        colorDot.setColor(itemColor);
        colorDot.setStroke(UiUtils.dp(context, 1), context.getColor(R.color.fit_border));
        holder.color.setBackground(colorDot);

        bindImage(holder, item, itemColor);

        boolean analysisFailed = ApiClient.ENABLE_AI_ANALYSIS && "failed".equals(item.analysisStatus);
        boolean analysisPending = ApiClient.ENABLE_AI_ANALYSIS && "pending".equals(item.analysisStatus);
        boolean syncFailed = "sync_failed".equals(item.syncStatus);
        if (analysisFailed || analysisPending || syncFailed) {
            holder.status.setVisibility(View.VISIBLE);
            holder.status.setText(syncFailed
                    ? R.string.item_sync_required
                    : analysisFailed ? R.string.item_review_required : R.string.item_saving);
        } else {
            holder.status.setVisibility(View.GONE);
        }

        holder.itemView.setOnClickListener(v -> actionListener.onOpen(item));
        holder.itemView.setOnLongClickListener(v -> {
            actionListener.onManage(item);
            return true;
        });
        holder.moreButton.setOnClickListener(v -> actionListener.onManage(item));
    }

    private int withSoftAlpha(int color) {
        return Color.argb(54, Color.red(color), Color.green(color), Color.blue(color));
    }

    private void bindImage(ClothingViewHolder holder, ClosetItem item, int color) {
        holder.cancelThumbnail();
        bindPlaceholder(holder, color);
        if ((item.imagePath == null || item.imagePath.isEmpty()) && item.originalImageStoragePath.isEmpty()
                && item.cutoutImageStoragePath.isEmpty()) return;
        holder.thumbnail = thumbnails.load(holder.image, item, bitmap -> showThumbnail(holder, bitmap));
    }

    private void showThumbnail(ClothingViewHolder holder, Bitmap bitmap) {
        int inset = UiUtils.dp(context, 10);
        holder.image.clearColorFilter();
        holder.image.setPadding(inset, inset, inset, inset);
        holder.image.setImageBitmap(bitmap);
        holder.image.setBackgroundResource(R.drawable.bg_image_tile);
    }

    @Override
    public void onViewRecycled(@NonNull ClothingViewHolder holder) {
        holder.cancelThumbnail();
        holder.image.setImageDrawable(null);
        super.onViewRecycled(holder);
    }

    private void bindPlaceholder(ClothingViewHolder holder, int itemColor) {
        holder.image.setColorFilter(context.getColor(R.color.fit_text_secondary));
        holder.image.setPadding(
                UiUtils.dp(context, 38),
                UiUtils.dp(context, 38),
                UiUtils.dp(context, 38),
                UiUtils.dp(context, 38)
        );
        holder.image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        holder.image.setImageResource(R.drawable.ic_garment);
        GradientDrawable placeholder = new GradientDrawable();
        placeholder.setColor(withSoftAlpha(itemColor));
        placeholder.setCornerRadius(UiUtils.dp(context, 14));
        holder.image.setBackground(placeholder);
    }

    private String displayName(ClosetItem item) {
        String name = item.name == null ? "" : item.name.trim();
        String normalized = name.toLowerCase(Locale.ROOT);
        if (name.isEmpty() || normalized.equals("top") || normalized.equals("bottom")
                || normalized.equals("outer") || normalized.equals("shoes")
                || normalized.equals("hat") || normalized.equals("bag")
                || normalized.equals("dress") || normalized.equals("accessory")) {
            return categoryLabel(item.category);
        }
        return name;
    }

    private String categoryLabel(String category) {
        String value = category == null ? "" : category.toLowerCase(Locale.ROOT);
        String[] labels = context.getResources().getStringArray(R.array.clothing_category_labels);
        if (value.contains("top") || value.contains("shirt") || value.contains("상의")) return labels[0];
        if (value.contains("bottom") || value.contains("pants") || value.contains("skirt") || value.contains("하의")) return labels[1];
        if (value.contains("outer") || value.contains("jacket") || value.contains("coat") || value.contains("아우터")) return labels[2];
        if (value.contains("shoe") || value.contains("신발")) return labels[3];
        if (value.contains("hat") || value.contains("모자")) return labels[4];
        if (value.contains("bag") || value.contains("가방")) return labels[5];
        if (value.contains("dress") || value.contains("원피스")) return labels[6];
        if (value.contains("access") || value.contains("소품")) return labels[7];
        return category == null || category.trim().isEmpty() ? context.getString(R.string.category_other) : category;
    }

    @Override
    public int getItemCount() {
        return items.getCurrentList().size();
    }

    static class ClothingViewHolder extends RecyclerView.ViewHolder {
        final ImageView image;
        final TextView status;
        final TextView name;
        final TextView meta;
        final TextView moreButton;
        final View color;
        ClosetThumbnailLoader.Request thumbnail;

        ClothingViewHolder(@NonNull View itemView) {
            super(itemView);
            image = itemView.findViewById(R.id.closetItemImage);
            status = itemView.findViewById(R.id.closetItemStatus);
            name = itemView.findViewById(R.id.closetItemName);
            meta = itemView.findViewById(R.id.closetItemMeta);
            moreButton = itemView.findViewById(R.id.closetItemMoreButton);
            color = itemView.findViewById(R.id.closetItemColor);
        }

        void cancelThumbnail() {
            if (thumbnail != null) {
                thumbnail.cancel();
                thumbnail = null;
            }
        }
    }
}
