package com.fitcommit.app.views;

import android.app.Activity;
import android.app.AlertDialog;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.LayerDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.text.TextWatcher;
import android.text.Editable;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;

import com.fitcommit.app.R;
import com.fitcommit.app.utils.ColorSearchUtils;
import com.fitcommit.app.utils.UiUtils;

import java.util.Arrays;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Set;

/** Only selections are stored here. The grid can reflow without changing their storage keys. */
public final class ClothingChoices {
    private static final String[] CATEGORIES = {"top", "bottom", "outer", "shoes", "hat", "bag", "dress", "accessory"};
    private static final String[] SEASONS = {"spring", "summer", "fall", "winter"};
    private static final String[] PALETTE = {"black", "gray", "white", "beige", "brown", "navy", "blue",
            "green", "yellow", "orange", "red", "pink", "purple"};
    private final Activity activity;
    private final String[] colorLabels;
    private final LinearLayout categories, colors, seasons;
    private final Set<String> selectedSeasons = new LinkedHashSet<>();
    private String category = "top", color = "gray";
    private boolean manualColor;
    private String accent;
    private boolean enabled;
    private final Runnable onCategoryChanged;
    private final EditText nameField, typeField;
    private final Button useName;

    public ClothingChoices(Activity activity, Runnable onCategoryChanged) {
        this.onCategoryChanged = onCategoryChanged;
        this.activity = activity;
        colorLabels = activity.getResources().getStringArray(R.array.clothing_color_labels);
        nameField = activity.findViewById(R.id.clothingNameEditText);
        typeField = activity.findViewById(R.id.subcategoryEditText);
        useName = activity.findViewById(R.id.applySuggestedName);
        useName.setOnClickListener(v -> {
            if (!nameField.getText().toString().trim().isEmpty()) return;
            nameField.setText(suggestedName());
            typeField.clearFocus();
        });
        TextWatcher watcher = new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {}
            @Override public void afterTextChanged(Editable s) { refreshName(); }
        };
        nameField.addTextChangedListener(watcher);
        typeField.addTextChangedListener(watcher);
        categories = activity.findViewById(R.id.categoryGrid);
        colors = activity.findViewById(R.id.colorGrid);
        seasons = activity.findViewById(R.id.seasonGroup);
        String[] labels = activity.getResources().getStringArray(R.array.clothing_category_labels);
        String[] seasonLabels = {activity.getString(R.string.ui_020), activity.getString(R.string.ui_021),
                activity.getString(R.string.ui_022), activity.getString(R.string.ui_023)};
        grid(categories, labels, CATEGORIES);
        grid(seasons, seasonLabels, SEASONS);
        grid(colors, null, Arrays.copyOf(PALETTE, PALETTE.length + 1));
    }

    private String suggestedName() {
        return label(color) + " " + typeField.getText().toString().trim();
    }

    private void refreshName() {
        boolean show = enabled && !color.isEmpty() && !typeField.getText().toString().trim().isEmpty()
                && nameField.getText().toString().trim().isEmpty();
        useName.setVisibility(show ? View.VISIBLE : View.GONE);
        if (show) useName.setText(activity.getString(R.string.entry_suggestion, suggestedName()));
    }

    static int missingField(String category, String type, String color, String season, String name) {
        if (!Arrays.asList(CATEGORIES).contains(category)) return R.string.entry_missing_category;
        if (type.trim().isEmpty()) return R.string.entry_missing_type;
        if (color.trim().isEmpty()) return R.string.entry_missing_color;
        if (name.trim().isEmpty()) return R.string.entry_missing_name;
        if (season.isEmpty()) return R.string.entry_missing_season;
        return 0;
    }

    public int missingField(String type) {
        return missingField(category, type, color, season(), nameField.getText().toString());
    }

    public int typeOptions() {
        switch (category) {
            case "top": return R.array.entry_top_types;
            case "bottom": return R.array.entry_bottom_types;
            case "outer": return R.array.entry_outer_types;
            case "shoes": return R.array.entry_shoes_types;
            case "hat": return R.array.entry_hat_types;
            case "bag": return R.array.entry_bag_types;
            case "dress": return R.array.entry_dress_types;
            case "accessory": return R.array.entry_accessory_types;
            default: return 0;
        }
    }

    public String category() { return category; }
    public String color() { return color; }
    public boolean manualColor() { return manualColor; }
    public String season() { return android.text.TextUtils.join("/", selectedSeasons); }

    public void bind(String category, String color, boolean manual, String season) {
        this.category = category;
        this.color = color;
        manualColor = manual;
        selectedSeasons.clear();
        String normalized = season == null ? "" : season.toLowerCase(Locale.ROOT);
        for (String key : SEASONS) {
            if (normalized.contains(key) || normalized.contains("all-season")) selectedSeasons.add(key);
        }
        refresh();
    }

    public void setAccent(String value) {
        accent = value;
        refresh();
    }

    public void updateSample(String value) {
        if (!manualColor) {
            color = value;
            refresh();
        }
    }

    public void setEnabled(boolean value) {
        enabled = value;
        refresh();
    }

    private int dp(int size) { return UiUtils.dp(activity, size); }

    private void grid(LinearLayout parent, String[] labels, String[] keys) {
        parent.addOnLayoutChangeListener((v, l, t, r, b, oldL, oldT, oldR, oldB) -> {
            if (r - l == oldR - oldL || r == l) return;
            int width = r - l;
            boolean swatches = parent == colors;
            float scale = activity.getResources().getConfiguration().fontScale;
            boolean english = "en".equals(activity.getResources().getConfiguration().getLocales().get(0).getLanguage());
            int columns = swatches ? Math.min(7, Math.max(1, width / dp(48)))
                    : scale > 1.55 ? 1 : (english || scale > 1.1 || width < dp(296) ? 2 : 4);
            parent.post(() -> {
                if (parent.getWidth() != width || activity.isDestroyed()) return;
                parent.removeAllViews();
                for (int start = 0; start < keys.length; start += columns) {
                    LinearLayout row = new LinearLayout(activity);
                    row.setWeightSum(columns);
                    parent.addView(row);
                    for (int i = start; i < Math.min(start + columns, keys.length); i++) {
                        String key = keys[i];
                        Button button = new Button(activity, null, 0);
                        button.setAllCaps(false);
                        button.setGravity(Gravity.CENTER);
                        button.setTextSize(swatches ? 18 : 14);
                        button.setMinHeight(dp(48));
                        button.setPadding(0, 0, 0, 0);
                        button.setTag(key);
                        button.setContentDescription(swatches ? key == null
                                ? activity.getString(R.string.entry_color) : label(key) : labels[i]);
                        button.setOnClickListener(view -> choose(parent, key));
                        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0,
                                swatches ? dp(48) : LinearLayout.LayoutParams.WRAP_CONTENT, 1);
                        if (!swatches && i != start) params.setMarginStart(dp(7));
                        if (!swatches && start > 0) params.topMargin = dp(7);
                        row.addView(button, params);
                    }
                }
                refresh();
            });
        });
    }

    private void choose(LinearLayout group, String key) {
        if (group == categories) {
            if (!key.equals(category)) {
                category = key;
                onCategoryChanged.run();
            }
        } else if (group == seasons) {
            if (!selectedSeasons.add(key)) selectedSeasons.remove(key);
        } else if (key == null) {
            customColor();
            return;
        } else {
            color = key;
            manualColor = true;
        }
        refresh();
    }

    private String label(String value) {
        int index = ColorSearchUtils.labelIndex(value);
        return index < 0 ? activity.getString(R.string.clothing_other_color) : colorLabels[index];
    }

    private void refresh() {
        refreshName();
        TextView hint = activity.findViewById(R.id.entryAccent);
        if (accent == null || accent.equals(color)) {
            hint.setVisibility(View.GONE);
        } else {
            hint.setVisibility(View.VISIBLE);
            hint.setText(activity.getString(R.string.entry_accent, label(accent)));
            hint.setCompoundDrawablesRelativeWithIntrinsicBounds(dot(accent, 16), null, null, null);
        }
        TextView title = activity.findViewById(R.id.entryColorName);
        title.setText(label(color));
        title.setCompoundDrawablesRelativeWithIntrinsicBounds(dot(color, 16), null, null, null);
        for (LinearLayout group : new LinearLayout[]{categories, colors, seasons}) {
            for (int r = 0; r < group.getChildCount(); r++) {
                LinearLayout row = (LinearLayout) group.getChildAt(r);
                for (int i = 0; i < row.getChildCount(); i++) {
                    Button button = (Button) row.getChildAt(i);
                    String key = (String) button.getTag();
                    button.setEnabled(enabled);
                    if (group == colors) {
                        boolean selected = key == null ? !Arrays.asList(PALETTE).contains(color) : key.equals(color);
                        swatch(button, key, selected);
                    } else {
                        chip(button, group == categories ? key.equals(category) : selectedSeasons.contains(key));
                    }
                }
            }
        }
    }

    private void chip(Button button, boolean selected) {
        button.setSelected(selected);
        button.setText(selected ? activity.getString(R.string.entry_selected, button.getContentDescription())
                : button.getContentDescription());
        button.setTextColor(activity.getColor(selected ? R.color.fit_primary_dark : R.color.fit_text));
        button.setTypeface(null, selected ? Typeface.BOLD : Typeface.NORMAL);
        GradientDrawable shape = new GradientDrawable();
        shape.setCornerRadius(dp(14));
        shape.setColor(activity.getColor(selected ? R.color.fit_primary_soft : R.color.fit_surface));
        shape.setStroke(dp(selected ? 2 : 1), activity.getColor(selected ? R.color.fit_primary : R.color.fit_border));
        button.setBackground(shape);
    }

    private GradientDrawable dot(String key, int size) {
        GradientDrawable dot = new GradientDrawable();
        dot.setShape(GradientDrawable.OVAL);
        dot.setSize(dp(size), dp(size));
        dot.setColor(ColorSearchUtils.swatch(key, activity.getColor(R.color.fit_surface)));
        dot.setStroke(dp(1), 0x24000000);
        return dot;
    }

    private void swatch(Button button, String key, boolean selected) {
        String value = key == null && selected ? color : key;
        GradientDrawable outer = dot(null, 40);
        outer.setColor(Color.TRANSPARENT);
        outer.setStroke(dp(2), selected ? activity.getColor(R.color.fit_primary) : Color.TRANSPARENT);
        LayerDrawable layers = new LayerDrawable(new GradientDrawable[]{outer, dot(value, 32)});
        for (int i = 0; i < 2; i++) layers.setLayerGravity(i, Gravity.CENTER);
        button.setBackground(layers);
        button.setSelected(selected);
        button.setText(selected ? "✓" : key == null ? "+" : "");
        int rgb = ColorSearchUtils.swatch(value, Color.WHITE);
        button.setTextColor(key == null && !selected ? activity.getColor(R.color.fit_text)
                : Color.luminance(rgb) > 0.32 ? Color.BLACK : Color.WHITE);
    }

    private void customColor() {
        LinearLayout panel = new LinearLayout(activity);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(dp(24), dp(8), dp(24), 0);
        TextView sample = new TextView(activity);
        sample.setGravity(Gravity.CENTER);
        panel.addView(sample, -1, dp(48));
        int initial = ColorSearchUtils.swatch(color, Color.GRAY);
        int[] rgb = {Color.red(initial), Color.green(initial), Color.blue(initial)};
        String[] channels = {"red", "green", "blue"};
        Runnable preview = () -> {
            int value = Color.rgb(rgb[0], rgb[1], rgb[2]);
            sample.setBackgroundColor(value);
            sample.setTextColor(Color.luminance(value) > 0.32 ? Color.BLACK : Color.WHITE);
            sample.setText(label(hex(rgb)));
        };
        for (int i = 0; i < 3; i++) {
            final int index = i;
            SeekBar seek = new SeekBar(activity);
            seek.setContentDescription(label(channels[i]));
            seek.setProgressTintList(android.content.res.ColorStateList.valueOf(ColorSearchUtils.swatch(channels[i], initial)));
            seek.setMax(255);
            seek.setProgress(rgb[i]);
            seek.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
                public void onProgressChanged(SeekBar bar, int progress, boolean user) {
                    rgb[index] = progress;
                    preview.run();
                }
                public void onStartTrackingTouch(SeekBar bar) {}
                public void onStopTrackingTouch(SeekBar bar) {}
            });
            panel.addView(seek, -1, dp(48));
        }
        preview.run();
        new AlertDialog.Builder(activity).setTitle(R.string.entry_color).setView(panel)
                .setNegativeButton(R.string.action_cancel, null)
                .setPositiveButton(R.string.action_confirm, (dialog, which) -> choose(colors, hex(rgb))).show();
    }

    private static String hex(int[] rgb) {
        return String.format(Locale.ROOT, "#%02X%02X%02X", rgb[0], rgb[1], rgb[2]);
    }
}
