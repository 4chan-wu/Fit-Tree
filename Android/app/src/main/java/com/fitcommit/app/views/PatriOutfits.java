package com.fitcommit.app.views;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Typeface;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import com.fitcommit.app.R;
import com.fitcommit.app.activities.AIChatActivity;
import com.fitcommit.app.adapters.ClosetThumbnailLoader;
import com.fitcommit.app.models.ClosetItem;
import com.fitcommit.app.services.ChatService;
import com.fitcommit.app.services.ProfileStorage;
import com.fitcommit.app.services.TokenManager;
import com.fitcommit.app.utils.UiUtils;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static android.view.ViewGroup.LayoutParams.MATCH_PARENT;
import static android.view.ViewGroup.LayoutParams.WRAP_CONTENT;

public final class PatriOutfits {
    private final Activity activity;
    private final LinearLayout panel;
    private final ScrollView scroll;
    private final Runnable openCloset, history;
    private final String owner;
    private final ClosetThumbnailLoader images;
    private final List<ClosetThumbnailLoader.Request> requests = new ArrayList<>();
    private final Map<String, List<ClosetItem>> groups = new HashMap<>();
    private final List<ClosetItem> pieces = new ArrayList<>();
    private String occasion, style;
    private boolean dress, restoring;
    private int generation;

    public PatriOutfits(Activity activity, View view, Runnable openCloset, Runnable history) {
        this.activity = activity;
        this.scroll = (ScrollView) view;
        this.panel = view.findViewById(R.id.outfitPanel);
        this.openCloset = openCloset;
        this.history = history;
        this.images = new ClosetThumbnailLoader(activity);
        owner = new TokenManager(activity).getUserId();
    }

    private int dp(int value) { return UiUtils.dp(activity, value); }
    private String text(int id) { return activity.getString(id); }

    private TextView label(String value, int size, boolean bold) {
        TextView view = new TextView(activity);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(activity.getColor(bold ? R.color.fit_text : R.color.fit_text_secondary));
        if (bold) view.setTypeface(Typeface.DEFAULT_BOLD);
        return view;
    }

    private Button button(int title, boolean primary, Runnable action) {
        Button view = new Button(activity, null, 0, primary ? R.style.FitButton_Primary : R.style.FitButton_Tertiary);
        view.setText(title);
        view.setTextColor(activity.getColor(primary ? R.color.fit_on_dark : R.color.fit_text));
        view.setMinHeight(dp(primary ? 56 : 50));
        view.setPadding(dp(12), dp(12), dp(12), dp(12));
        view.setOnClickListener(v -> action.run());
        return view;
    }

    private void add(View view) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT);
        params.topMargin = dp(12);
        panel.addView(view, params);
    }

    public void release() {
        generation++;
        for (var request : requests) request.cancel();
        requests.clear();
    }

    private void header() {
        release();
        panel.removeAllViews();
        pieces.clear();
        LinearLayout bar = new LinearLayout(activity);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        View start = occasion == null ? label(text(R.string.ui_002), 18, true)
                : button(R.string.look_back, false, this::back);
        bar.addView(start);
        bar.addView(new View(activity), new LinearLayout.LayoutParams(0, 1, 1));
        bar.addView(button(R.string.look_history, false, history));
        add(bar);
        if (occasion != null) {
            TextView context = label(contextLabel(), 15, true);
            context.setTextColor(activity.getColor(R.color.fit_primary_dark));
            add(context);
        }
    }

    private void back() {
        if (style == null || restoring) occasion = null;
        style = null;
        restoring = false;
        show();
    }

    public void show() {
        header();
        scroll.scrollTo(0, 0);
        if (occasion == null) {
            add(label(text(R.string.look_where), 28, true));
            add(label(text(R.string.look_intro), 16, false));
            choices("school", "work");
            choices("date", "walk");
            add(button(R.string.look_auto, true, () -> {
                occasion = "auto";
                style = "auto";
                load();
            }));
            if (owner != null && !ProfileStorage.savedOutfit(activity, owner).isEmpty()) {
                add(button(R.string.look_open, false, () -> {
                    String[] saved = ProfileStorage.savedOutfit(activity, owner).split("[|]");
                    if (saved.length < 3) return;
                    occasion = saved[0];
                    style = saved[1];
                    restoring = true;
                    load();
                }));
            }
        } else {
            add(label(text(R.string.look_mood), 28, true));
            choices("clean", "relaxed");
            choices("bold", "auto");
        }
        chat();
    }

    private void choices(String left, String right) {
        LinearLayout row = new LinearLayout(activity);
        boolean stacked = activity.getResources().getConfiguration().fontScale > 1.45f;
        row.setOrientation(stacked ? LinearLayout.VERTICAL : LinearLayout.HORIZONTAL);
        for (String key : Arrays.asList(left, right)) {
            Button tile = button(title(key), false, () -> {
                if (occasion == null) {
                    occasion = key;
                    show();
                } else {
                    style = key;
                    load();
                }
            });
            tile.setGravity(Gravity.CENTER);
            tile.setMinHeight(dp(96));
            tile.setTextSize(17);
            tile.setBackgroundResource(R.drawable.bg_card);
            tile.setCompoundDrawablesRelativeWithIntrinsicBounds(0, icon(key), 0, 0);
            tile.setCompoundDrawableTintList(android.content.res.ColorStateList.valueOf(activity.getColor(R.color.fit_primary_dark)));
            tile.setCompoundDrawablePadding(dp(10));
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(stacked ? MATCH_PARENT : 0, WRAP_CONTENT, stacked ? 0 : 1);
            if (key.equals(right)) {
                if (stacked) params.topMargin = dp(12);
                else params.setMarginStart(dp(12));
            }
            row.addView(tile, params);
        }
        add(row);
    }

    private void load() {
        header();
        scroll.scrollTo(0, 0);
        add(label(text(R.string.look_loading), 16, false));
        int current = generation;
        String event = occasion;
        String mood = style;
        ChatService service = new ChatService(activity);
        new Thread(() -> {
            try {
                List<ClosetItem> rows = service.outfits(event, mood);
                activity.runOnUiThread(() -> {
                    if (current != generation || !panel.isAttachedToWindow()) return;
                    groups.clear();
                    for (ClosetItem item : rows) groups.computeIfAbsent(item.category, key -> new ArrayList<>()).add(item);
                    dress = !both() && groups.containsKey("dress");
                    if (restoring) restore();
                    result();
                });
            } catch (Exception e) {
                activity.runOnUiThread(() -> {
                    if (current != generation || !panel.isAttachedToWindow()) return;
                    header();
                    add(label(text(R.string.look_error), 16, false));
                    add(button(R.string.patri_retry, true, this::load));
                    chat();
                });
            }
        }).start();
    }

    private void restore() {
        List<String> saved = Arrays.asList(ProfileStorage.savedOutfit(activity, owner).split("[|]"));
        for (var group : groups.values()) {
            for (int i = 0; i < group.size(); i++) {
                if (saved.contains(group.get(i).remoteId)) {
                    Collections.rotate(group, -i);
                    if (group.get(0).category.equals("dress")) dress = true;
                    break;
                }
            }
        }
    }

    private boolean both() { return groups.containsKey("top") && groups.containsKey("bottom"); }

    private void result() {
        header();
        if (!dress && !both()) {
            add(label(text(R.string.look_missing), 18, true));
            add(button(R.string.look_closet, true, openCloset));
            chat();
            return;
        }
        add(label(text(R.string.look_result), 26, true));
        if (dress) piece("dress");
        else { piece("top"); piece("bottom"); }
        piece("shoes");
        piece("outer");
        StringBuilder signature = new StringBuilder(occasion).append('|').append(style);
        boolean alternative = both() && groups.containsKey("dress");
        for (ClosetItem item : pieces) {
            signature.append('|').append(item.remoteId);
            if (groups.get(item.category).size() > 1) alternative = true;
        }
        boolean saved = signature.toString().equals(ProfileStorage.savedOutfit(activity, owner));
        if (restoring && !saved) add(label(text(R.string.look_gone), 15, false));
        add(button(saved ? R.string.look_saved : R.string.look_save, true, () -> {
            ProfileStorage.saveOutfit(activity, owner, signature.toString());
            result();
        }));
        if (alternative) add(button(R.string.look_shuffle, false, () -> {
            restoring = false;
            for (ClosetItem item : pieces) Collections.rotate(groups.get(item.category), -1);
            if (both() && groups.containsKey("dress")) dress = !dress;
            result();
        }));
        chat();
    }

    private void piece(String slot) {
        List<ClosetItem> group = groups.get(slot);
        if (group == null) return;
        ClosetItem item = group.get(0);
        pieces.add(item);
        LinearLayout card = new LinearLayout(activity);
        card.setBackgroundResource(R.drawable.bg_card);
        card.setGravity(Gravity.CENTER_VERTICAL);
        ImageView image = new ImageView(activity);
        image.setImageResource(R.drawable.ic_garment);
        image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        card.addView(image, dp(68), dp(76));
        requests.add(images.load(image, item, image::setImageBitmap));
        LinearLayout info = new LinearLayout(activity);
        info.setOrientation(LinearLayout.VERTICAL);
        info.setPadding(dp(12), 0, dp(6), 0);
        info.addView(label(text(title(slot)), 13, false));
        info.addView(label(item.name, 16, true));
        card.addView(info, new LinearLayout.LayoutParams(0, WRAP_CONTENT, 1));
        if (group.size() > 1) {
            Button swap = button(R.string.look_swap, false, () -> {
                restoring = false;
                Collections.rotate(group, -1);
                result();
            });
            swap.setContentDescription(text(title(slot)) + " " + text(R.string.look_swap));
            card.addView(swap);
        }
        add(card);
    }

    private String contextLabel() {
        if (style == null || occasion.equals("auto")) return text(title(occasion));
        return text(title(occasion)) + " · " + text(title(style));
    }

    private void chat() {
        add(button(pieces.isEmpty() ? R.string.look_chat : R.string.look_ask, false, () -> {
            Intent intent = new Intent(activity, AIChatActivity.class);
            if (!pieces.isEmpty()) {
                StringBuilder draft = new StringBuilder(contextLabel());
                for (ClosetItem item : pieces) draft.append(" · ").append(item.name);
                intent.putExtra(Intent.EXTRA_TEXT, draft + "\n" + text(R.string.look_question));
            }
            activity.startActivity(intent);
        }));
    }

    private int icon(String key) {
        return switch (key) {
            case "work" -> R.drawable.ic_look_work;
            case "school" -> R.drawable.ic_look_school;
            case "clean" -> R.drawable.ic_garment;
            case "date" -> R.drawable.ic_look_date;
            case "walk" -> R.drawable.ic_look_walk;
            case "relaxed" -> R.drawable.ic_look_cup;
            case "bold" -> R.drawable.ic_look_bold;
            default -> R.drawable.ic_tab_sparkles;
        };
    }

    private int title(String key) {
        return switch (key) {
            case "work" -> R.string.look_work;
            case "school" -> R.string.look_school;
            case "date" -> R.string.look_date;
            case "walk" -> R.string.look_walk;
            case "clean" -> R.string.look_clean;
            case "relaxed" -> R.string.look_relaxed;
            case "bold" -> R.string.look_bold;
            case "top" -> R.string.look_top;
            case "bottom" -> R.string.look_bottom;
            case "shoes" -> R.string.look_shoes;
            case "outer" -> R.string.look_outer;
            case "dress" -> R.string.look_dress;
            default -> R.string.look_auto;
        };
    }
}
