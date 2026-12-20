package com.fitcommit.app.views;

import android.animation.Keyframe;
import android.animation.PropertyValuesHolder;
import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.util.AttributeSet;
import android.view.View;
import android.view.animation.LinearInterpolator;

import androidx.core.content.ContextCompat;

import com.fitcommit.app.R;

/** Draws the current condition with the Fitcommit mascot beside it. */
public final class WeatherArtworkView extends View {
    private final Drawable mascot;
    private final Paint sparkPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path spark = new Path();
    private Drawable badge;
    private ValueAnimator tap;
    private float mascotOffset;
    private float mascotOpacity = 1;
    private float badgeScale = 1;
    private float sparkOpacity;

    public WeatherArtworkView(Context context, AttributeSet attrs) {
        super(context, attrs);
        mascot = ContextCompat.getDrawable(context, R.drawable.weather_fitcommit_mascot);
        setBadge(R.drawable.weather_badge_partly_cloudy);
        sparkPaint.setColor(0xFFFFE0A6);
        spark.moveTo(0, -1);
        spark.lineTo(0.28f, -0.28f);
        spark.lineTo(1, 0);
        spark.lineTo(0.28f, 0.28f);
        spark.lineTo(0, 1);
        spark.lineTo(-0.28f, 0.28f);
        spark.lineTo(-1, 0);
        spark.lineTo(-0.28f, -0.28f);
        spark.close();
    }

    public void setBadge(int resource) {
        badge = ContextCompat.getDrawable(getContext(), resource);
        invalidate();
    }

    public void playTap() {
        stopTap();
        if (Build.VERSION.SDK_INT >= 26 && !ValueAnimator.areAnimatorsEnabled()) return;
        tap = ValueAnimator.ofPropertyValuesHolder(
                PropertyValuesHolder.ofKeyframe("offset",
                        Keyframe.ofFloat(0, 0.12f), Keyframe.ofFloat(0.35f, 0),
                        Keyframe.ofFloat(0.56f, -0.075f), Keyframe.ofFloat(0.82f, 0.015f),
                        Keyframe.ofFloat(1, 0)),
                PropertyValuesHolder.ofKeyframe("mascotOpacity",
                        Keyframe.ofFloat(0, 0), Keyframe.ofFloat(0.30f, 1), Keyframe.ofFloat(1, 1)),
                PropertyValuesHolder.ofKeyframe("badgeScale",
                        Keyframe.ofFloat(0, 1), Keyframe.ofFloat(0.35f, 1),
                        Keyframe.ofFloat(0.56f, 0.92f), Keyframe.ofFloat(0.82f, 1.025f),
                        Keyframe.ofFloat(1, 1)),
                PropertyValuesHolder.ofKeyframe("sparkOpacity",
                        Keyframe.ofFloat(0, 0), Keyframe.ofFloat(0.5f, 0),
                        Keyframe.ofFloat(0.56f, 1), Keyframe.ofFloat(0.9f, 0), Keyframe.ofFloat(1, 0)));
        tap.setDuration(680);
        tap.setInterpolator(new LinearInterpolator());
        tap.addUpdateListener(animation -> {
            mascotOffset = (float) animation.getAnimatedValue("offset");
            mascotOpacity = (float) animation.getAnimatedValue("mascotOpacity");
            badgeScale = (float) animation.getAnimatedValue("badgeScale");
            sparkOpacity = (float) animation.getAnimatedValue("sparkOpacity");
            invalidate();
        });
        tap.start();
    }

    public void stopTap() {
        if (tap != null) {
            tap.cancel();
            tap = null;
        }
        mascotOffset = 0;
        mascotOpacity = 1;
        badgeScale = 1;
        sparkOpacity = 0;
        invalidate();
    }

    @Override protected void onDetachedFromWindow() {
        stopTap();
        super.onDetachedFromWindow();
    }

    @Override protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        float size = Math.min(getWidth(), getHeight());
        canvas.save();
        canvas.translate((getWidth() - size) / 2, (getHeight() - size) / 2);
        drawArtwork(canvas, badge, size * 0.38f, size * 0.41f, size * 0.75f * badgeScale, 255);
        drawArtwork(canvas, mascot, size * (0.73f + mascotOffset), size * 0.70f,
                size * 0.54f, Math.round(255 * mascotOpacity));
        if (sparkOpacity > 0) {
            canvas.translate(size * 0.59f, size * 0.59f);
            canvas.scale(size * 0.06f, size * 0.06f);
            sparkPaint.setAlpha(Math.round(255 * sparkOpacity));
            canvas.drawPath(spark, sparkPaint);
        }
        canvas.restore();
    }

    private static void drawArtwork(Canvas canvas, Drawable artwork, float x, float y, float size, int alpha) {
        if (artwork == null || alpha == 0) return;
        float radius = size / 2;
        artwork.setBounds(Math.round(x - radius), Math.round(y - radius),
                Math.round(x + radius), Math.round(y + radius));
        artwork.setAlpha(alpha);
        artwork.draw(canvas);
    }
}
