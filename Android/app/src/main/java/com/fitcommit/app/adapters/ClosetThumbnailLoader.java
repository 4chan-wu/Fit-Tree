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

    // A single byte budget across the closet, chat and outfits. Never cache an Activity or View.
    private static final Object[] LOCKS = new Object[32];
    static { java.util.Arrays.setAll(LOCKS, i -> new Object()); }
    private static volatile int session;
    private static volatile int generation;
    private final int initialSession = session;
    private final String owner;
    private final ClothesBackendService photos;
    private static final LruCache<Key, Bitmap> cache = new LruCache<>(
            (int) Math.max(1, Math.min(24 * 1024, Runtime.getRuntime().maxMemory() / (12 * 1024)))) {
        @Override protected int sizeOf(Key key, Bitmap value) {
            return Math.max(1, (value.getAllocationByteCount() + 1023) / 1024);
        }
    };

    public ClosetThumbnailLoader(Context context) {
        photos = new ClothesBackendService(context);
        owner = new com.fitcommit.app.services.TokenManager(context).getUserId();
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

    public static synchronized void trim() {
        generation++;
        cache.evictAll();
    }

    public static synchronized void clearAccount() {
        session++;
        trim();
    }

    private Bitmap decode(String path, int edge, int epoch) {
        File file = new File(path);
        long modified = file.lastModified();
        long size = file.length();
        if (size == 0) return null;
        Key key = new Key(owner, path, modified, size, edge);
        Bitmap cached = cache.get(key);
        if (cached != null) return cached;

        try {
            Bitmap thumbnail = BackgroundRemover.loadOrientedBitmap(path, edge);
            synchronized (ClosetThumbnailLoader.class) {
                if (epoch == generation && initialSession == session) cache.put(key, thumbnail);
            }
            return thumbnail;
        } catch (Exception ignored) {
            // The card retains its placeholder for an unavailable or unreadable local photo.
            return null;
        }
    }

    private record Key(String owner, String path, long modified, long bytes, int edge) {}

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
            if (cancelled || work != null || initialSession != session) return;
            image.removeOnLayoutChangeListener(this);
            int length = Math.max(image.getWidth(), image.getHeight());
            int edge = Math.min(MAX_EDGE, ((length + SIZE_STEP - 1) / SIZE_STEP) * SIZE_STEP);
            work = new FutureTask<>(() -> {
                int epoch = generation;
                int hash = java.util.Objects.hash(owner, item.imagePath, item.cutoutImageStoragePath,
                        item.originalImageStoragePath);
                Bitmap bitmap;
                // Serialise the cache miss for the same file, not the UI or all downloads.
                synchronized (LOCKS[hash & (LOCKS.length - 1)]) {
                    if (cancelled || initialSession != session) return null;
                    String path = photos.resolvePhoto(
                            item.imagePath, item.cutoutImageStoragePath, item.originalImageStoragePath);
                    bitmap = path.isEmpty() || cancelled ? null : decode(path, edge, epoch);
                }
                if (bitmap != null && !cancelled) {
                    MAIN.post(() -> {
                        if (!cancelled && initialSession == session) onLoaded.accept(bitmap);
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
