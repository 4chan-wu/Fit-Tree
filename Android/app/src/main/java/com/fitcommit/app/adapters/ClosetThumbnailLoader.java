package com.fitcommit.app.adapters;

import android.graphics.Bitmap;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.util.LruCache;
import android.view.View;

import com.fitcommit.app.services.BackgroundRemover;
import com.fitcommit.app.services.ClothesBackendService;
import com.fitcommit.app.models.ClosetItem;

import java.io.File;
import java.util.concurrent.FutureTask;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;

/** Loads card-sized photos without blocking RecyclerView's layout and bind passes. */
public final class ClosetThumbnailLoader {
    private static final int MAX_EDGE = 1024;
    private static final int SIZE_STEP = 64;
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final ThreadPoolExecutor DECODERS = new ThreadPoolExecutor(
            3, 3, 30, TimeUnit.SECONDS, new LinkedBlockingQueue<>());

    static {
        DECODERS.allowCoreThreadTimeOut(true);
    }

    // Each adapter owns its cache, so photos do not stay cached in a different account's wardrobe.
    private final ClothesBackendService photos;
    private final LruCache<Key, Bitmap> cache = new LruCache<>(
            (int) Math.max(1, Math.min(24 * 1024, Runtime.getRuntime().maxMemory() / (12 * 1024)))) {
        @Override protected int sizeOf(Key key, Bitmap value) {
            return Math.max(1, value.getAllocationByteCount() / 1024);
        }
    };

    public ClosetThumbnailLoader(Context context) {
        photos = new ClothesBackendService(context);
    }

    public Request load(View image, ClosetItem item, Consumer<Bitmap> onLoaded) {
        Request request = new Request(image, item, onLoaded);
        if (image.isLaidOut() && !image.isLayoutRequested() && image.getWidth() > 0) {
            request.start();
        } else {
            image.addOnLayoutChangeListener(request);
        }
        return request;
    }

    private Bitmap decode(String path, int edge) {
        File file = new File(path);
        long modified = file.lastModified();
        long size = file.length();
        if (size == 0) return null;
        Key key = new Key(path, modified, size, edge);
        Bitmap cached = cache.get(key);
        if (cached != null) return cached;

        try {
            Bitmap thumbnail = BackgroundRemover.loadOrientedBitmap(path, edge);
            cache.put(key, thumbnail);
            return thumbnail;
        } catch (Exception ignored) {
            // The card retains its placeholder for an unavailable or unreadable local photo.
            return null;
        }
    }

    private record Key(String path, long modified, long bytes, int edge) {}

    public final class Request implements View.OnLayoutChangeListener {
        private final View image;
        private final ClosetItem item;
        private final Consumer<Bitmap> onLoaded;
        private volatile boolean cancelled;
        private FutureTask<Void> work;

        Request(View image, ClosetItem item, Consumer<Bitmap> onLoaded) {
            this.image = image;
            this.item = item;
            this.onLoaded = onLoaded;
        }

        @Override public void onLayoutChange(View view, int left, int top, int right, int bottom,
                                            int oldLeft, int oldTop, int oldRight, int oldBottom) {
            if (view.getWidth() > 0 && view.getHeight() > 0) start();
        }

        void start() {
            image.removeOnLayoutChangeListener(this);
            int length = Math.max(image.getWidth(), image.getHeight());
            int edge = Math.min(MAX_EDGE, ((length + SIZE_STEP - 1) / SIZE_STEP) * SIZE_STEP);
            work = new FutureTask<>(() -> {
                String path = photos.resolvePhoto(
                        item.imagePath, item.cutoutImageStoragePath, item.originalImageStoragePath);
                Bitmap bitmap = path.isEmpty() || cancelled ? null : decode(path, edge);
                if (bitmap != null && !cancelled) {
                    MAIN.post(() -> {
                        if (!cancelled) onLoaded.accept(bitmap);
                    });
                }
                return null;
            });
            DECODERS.execute(work);
        }

        public void cancel() {
            cancelled = true;
            image.removeOnLayoutChangeListener(this);
            if (work != null) {
                work.cancel(false);
                DECODERS.remove(work);
            }
        }
    }
}
