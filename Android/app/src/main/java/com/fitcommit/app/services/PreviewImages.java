package com.fitcommit.app.services;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.widget.ImageView;

import java.lang.ref.WeakReference;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/** Display-only decode. Never write these pixels back to the source or pass them to ML. */
public final class PreviewImages {
    private PreviewImages() {}

    private static final ThreadPoolExecutor WORKERS = new ThreadPoolExecutor(
            2, 2, 20, TimeUnit.SECONDS, new LinkedBlockingQueue<>());
    static { WORKERS.allowCoreThreadTimeOut(true); }

    public static void execute(Runnable work) { WORKERS.execute(work); }

    static int sample(int width, int height, int edge) {
        int factor = 1;
        int longest = Math.max(width, height);
        while (longest / factor / 2 >= Math.max(1, edge)) factor *= 2;
        return factor;
    }

    public static Bitmap decode(byte[] data, int edge) {
        if (data == null || data.length == 0 || edge <= 0) return null;
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeByteArray(data, 0, data.length, options);
        if (options.outWidth <= 0 || options.outHeight <= 0) return null;
        options.inSampleSize = sample(options.outWidth, options.outHeight, edge);
        options.inJustDecodeBounds = false;
        return BitmapFactory.decodeByteArray(data, 0, data.length, options);
    }

    public static void show(ImageView view, byte[] bytes, String path) {
        Object request = new Object();
        view.setTag(request);
        WeakReference<ImageView> target = new WeakReference<>(view);
        view.post(() -> {
            if (view.getTag() != request || !view.isAttachedToWindow()) return;
            int edge = Math.max(view.getWidth(), view.getHeight());
            if (edge < 1) return;
            execute(() -> {
                try {
                    Bitmap bitmap = path == null ? decode(bytes, edge)
                            : BackgroundRemover.loadOrientedBitmap(path, edge);
                    ImageView image = target.get();
                    if (bitmap == null || image == null) return;
                    image.post(() -> {
                        if (image.getTag() != request || !image.isAttachedToWindow()) return;
                        image.setImageTintList(null);
                        image.setPadding(0, 0, 0, 0);
                        image.setImageBitmap(bitmap);
                    });
                } catch (Exception ignored) {
                    // Leave the placeholder intact if the local file disappeared.
                }
            });
        });
    }
}
