package com.fitcommit.app.views;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.AttributeSet;
import android.view.View;

import com.fitcommit.app.R;
import com.fitcommit.app.utils.UiUtils;

import java.text.NumberFormat;

public final class MeasurementTrendView extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final NumberFormat numbers = NumberFormat.getNumberInstance();
    private float[] values = new float[0];

    public MeasurementTrendView(Context context, AttributeSet attrs) {
        super(context, attrs);
        numbers.setMaximumFractionDigits(1);
    }

    public void showValues(String label, float[] values) {
        this.values = values;
        StringBuilder summary = new StringBuilder(label);
        for (float value : values) summary.append(", ").append(numbers.format(value)).append(" cm");
        setContentDescription(summary);
        invalidate();
    }

    @Override protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        if (values.length < 2) return;
        float low = values[0], high = values[0];
        for (float value : values) {
            low = Math.min(low, value);
            high = Math.max(high, value);
        }
        if (high - low < 2) {
            low -= 1;
            high += 1;
        }

        float top = dp(12), bottom = getHeight() - dp(12);
        float left = dp(46), right = getWidth() - dp(8);
        paint.setTextSize(11 * getResources().getDisplayMetrics().scaledDensity);
        paint.setStrokeWidth(dp(1));
        for (int i = 0; i < 3; i++) {
            float y = top + (bottom - top) * i / 2;
            paint.setColor(getContext().getColor(R.color.fit_border));
            canvas.drawLine(left, y, right, y, paint);
            paint.setColor(getContext().getColor(R.color.fit_text_secondary));
            canvas.drawText(numbers.format(high - (high - low) * i / 2), 0, y + dp(4), paint);
        }

        paint.setColor(getContext().getColor(R.color.fit_primary_dark));
        paint.setStrokeWidth(dp(2));
        float previousX = left, previousY = bottom;
        for (int i = 0; i < values.length; i++) {
            float x = left + (right - left) * i / (values.length - 1);
            float y = bottom - (values[i] - low) / (high - low) * (bottom - top);
            if (i > 0) canvas.drawLine(previousX, previousY, x, y, paint);
            canvas.drawCircle(x, y, dp(3), paint);
            previousX = x;
            previousY = y;
        }
    }

    private int dp(int value) { return UiUtils.dp(getContext(), value); }
}
