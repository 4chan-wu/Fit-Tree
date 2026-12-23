package com.fitcommit.app.views;

import android.animation.AnimatorSet;
import android.animation.ObjectAnimator;
import android.animation.PropertyValuesHolder;
import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.util.AttributeSet;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewTreeObserver;
import android.view.animation.DecelerateInterpolator;
import android.widget.LinearLayout;

import com.fitcommit.app.R;
import com.fitcommit.app.utils.UiUtils;

public final class HomeWardrobeBanner extends LinearLayout {
    private final View artwork;
    private final View[] artworkIcons;
    private final Rect artworkBounds = new Rect();
    private final ViewTreeObserver.OnScrollChangedListener artworkObserver = this::playArtworkWhenVisible;
    private final ViewTreeObserver.OnGlobalLayoutListener artworkLayoutObserver = this::playArtworkWhenVisible;
    private boolean artworkHasPlayed;
    private AnimatorSet artworkMotion;

    public HomeWardrobeBanner(Context context, AttributeSet attrs) {
        super(context, attrs);
        setOrientation(VERTICAL);
        LayoutInflater.from(context).inflate(R.layout.home_wardrobe_banner, this, true);
        artwork = findViewById(R.id.outfitArtwork);
        artworkIcons = new View[]{findViewById(R.id.outfitJacketArt), findViewById(R.id.outfitCapArt),
                findViewById(R.id.outfitSneakerArt)};
        setArtworkColors(R.id.outfitJacketTile, 0xFF3255C3, 0xFF192D76);
        setArtworkColors(R.id.outfitCapTile, 0xFFE0E3FF, 0xFFC0CAFF);
        setArtworkColors(R.id.outfitSneakerTile, 0xFFA8BDFA, 0xFF7091EB);
    }

    public void setOnStyleOutfit(Runnable styleOutfit) {
        findViewById(R.id.outfitCloset).setOnClickListener(v -> styleOutfit.run());
    }

    @Override protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        if (!artworkHasPlayed) {
            getViewTreeObserver().addOnScrollChangedListener(artworkObserver);
            getViewTreeObserver().addOnGlobalLayoutListener(artworkLayoutObserver);
        }
    }

    @Override protected void onDetachedFromWindow() {
        stopObservingArtwork();
        if (artworkMotion != null) {
            artworkMotion.end();
            artworkMotion = null;
        }
        super.onDetachedFromWindow();
    }

    private void setArtworkColors(int tile, int start, int end) {
        findViewById(tile).setBackground(new GradientDrawable(
                GradientDrawable.Orientation.TL_BR, new int[]{start, end}));
    }

    private void playArtworkWhenVisible() {
        if (artworkHasPlayed || !isAttachedToWindow() || artwork.getHeight() == 0
                || !artwork.getGlobalVisibleRect(artworkBounds)
                || artworkBounds.height() < artwork.getHeight() * 0.45f) return;
        artworkHasPlayed = true;
        stopObservingArtwork();
        if (Build.VERSION.SDK_INT >= 26 && !ValueAnimator.areAnimatorsEnabled()) return;
        ObjectAnimator[] motions = new ObjectAnimator[artworkIcons.length];
        int travel = UiUtils.dp(getContext(), 14);
        for (int index = 0; index < artworkIcons.length; index++) {
            View icon = artworkIcons[index];
            float tilt = icon.getRotation();
            ObjectAnimator motion = ObjectAnimator.ofPropertyValuesHolder(icon,
                    PropertyValuesHolder.ofFloat(View.TRANSLATION_Y, 0, travel * 0.5f, -travel, 0),
                    PropertyValuesHolder.ofFloat(View.ROTATION, tilt, tilt * 0.4f, tilt * 2, tilt),
                    PropertyValuesHolder.ofFloat(View.SCALE_X, 1, 0.95f, 1.10f, 1),
                    PropertyValuesHolder.ofFloat(View.SCALE_Y, 1, 0.95f, 1.10f, 1));
            motion.setDuration(1280);
            motion.setStartDelay(index * 150L);
            motion.setInterpolator(new DecelerateInterpolator());
            motions[index] = motion;
        }
        artworkMotion = new AnimatorSet();
        artworkMotion.playTogether(motions);
        artworkMotion.start();
    }

    private void stopObservingArtwork() {
        ViewTreeObserver observer = getViewTreeObserver();
        observer.removeOnScrollChangedListener(artworkObserver);
        observer.removeOnGlobalLayoutListener(artworkLayoutObserver);
    }
}
