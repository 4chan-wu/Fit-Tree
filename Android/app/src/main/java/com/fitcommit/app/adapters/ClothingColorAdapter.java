package com.fitcommit.app.adapters;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.TextView;

import com.fitcommit.app.R;
import com.fitcommit.app.utils.ColorSearchUtils;
import com.fitcommit.app.utils.UiUtils;

import java.util.ArrayList;
import java.util.Arrays;

/** Spinner values are storage keys. Labels and swatches are presentation only. */
public final class ClothingColorAdapter extends ArrayAdapter<String> {
    private final String[] labels;

    public ClothingColorAdapter(Context context, String current) {
        super(context, android.R.layout.simple_spinner_item,
                new ArrayList<>(Arrays.asList(ColorSearchUtils.paletteValues())));
        labels = context.getResources().getStringArray(R.array.clothing_color_labels);
        if (getPosition(current) < 0) add(current);
    }

    @Override
    public View getView(int position, View recycled, ViewGroup parent) {
        return row(position, recycled, parent, false);
    }

    @Override
    public View getDropDownView(int position, View recycled, ViewGroup parent) {
        return row(position, recycled, parent, true);
    }

    private View row(int position, View recycled, ViewGroup parent, boolean dropdown) {
        Context context = getContext();
        TextView view = (TextView) super.getView(position, recycled, parent);
        String value = getItem(position);
        int index = ColorSearchUtils.labelIndex(value);
        view.setText(index >= 0 && index < labels.length
                ? labels[index] : context.getString(R.string.clothing_other_color));
        view.setTextColor(context.getColor(R.color.fit_text));
        view.setTextSize(16);
        view.setGravity(android.view.Gravity.START | android.view.Gravity.CENTER_VERTICAL);
        int inset = dropdown ? UiUtils.dp(context, 16) : 0;
        view.setPaddingRelative(inset, 0, inset, 0);
        view.setMinHeight(UiUtils.dp(context, 48));
        GradientDrawable dot = new GradientDrawable();
        dot.setShape(GradientDrawable.OVAL);
        dot.setColor(ColorSearchUtils.swatch(value, context.getColor(R.color.fit_input)));
        dot.setStroke(UiUtils.dp(context, 1), context.getColor(R.color.fit_border));
        int size = UiUtils.dp(context, 20);
        dot.setSize(size, size);
        view.setCompoundDrawablesRelativeWithIntrinsicBounds(dot, null, null, null);
        view.setCompoundDrawablePadding(UiUtils.dp(context, 10));
        return view;
    }
}
