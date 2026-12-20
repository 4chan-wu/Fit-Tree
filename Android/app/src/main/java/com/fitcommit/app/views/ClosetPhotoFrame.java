package com.fitcommit.app.views;

import android.content.Context;
import android.util.AttributeSet;
import android.widget.FrameLayout;

/** Keeps the photo stage in proportion to its column width. */
public final class ClosetPhotoFrame extends FrameLayout {
    public ClosetPhotoFrame(Context context, AttributeSet attrs) {
        super(context, attrs);
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        int width = MeasureSpec.getSize(widthMeasureSpec);
        super.onMeasure(widthMeasureSpec, MeasureSpec.makeMeasureSpec(Math.round(width * 1.25f), MeasureSpec.EXACTLY));
    }
}
