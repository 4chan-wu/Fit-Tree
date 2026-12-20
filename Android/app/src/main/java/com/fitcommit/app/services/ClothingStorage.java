package com.fitcommit.app.services;

import android.content.Context;
import android.content.SharedPreferences;

import com.fitcommit.app.models.ClosetItem;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;

public final class ClothingStorage {
    private static final String PREF_NAME = "fitcommit_closet";
    private static final String KEY_ITEMS = "items";
    private static final String KEY_TRASHED_ITEMS = "trashed_items";

    private ClothingStorage() {
    }

    public static void save(Context context, ClosetItem item) {
        List<ClosetItem> items = load(context);
        items.add(0, item);
        persist(context, items);
    }

    public static void saveOrReplace(Context context, ClosetItem item) {
        List<ClosetItem> items = load(context);
        boolean replaced = false;
        for (int i = 0; i < items.size(); i++) {
            if (items.get(i).localId.equals(item.localId)) {
                items.set(i, item);
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            items.add(0, item);
        }
        persist(context, items);
    }

    public static ClosetItem findByLocalId(Context context, String localId) {
        for (ClosetItem item : load(context)) {
            if (item.localId.equals(localId)) {
                return item;
            }
        }
        return null;
    }

    public static void updateSync(Context context, String localId, String remoteId, String syncStatus, String syncError) {
        ClosetItem item = findByLocalId(context, localId);
        if (item == null) {
            return;
        }
        saveOrReplace(context, new ClosetItem(
                item.localId,
                remoteId == null ? item.remoteId : remoteId,
                item.wardrobeId,
                item.name,
                item.category,
                item.color,
                item.season,
                item.note,
                item.imagePath,
                item.analysisStatus,
                item.analysisError,
                item.needsAnalysis,
                syncStatus,
                syncError,
                item.createdAt,
                item.originalImageStoragePath,
                item.cutoutImageStoragePath
        ));
    }

    public static void updateAnalysis(Context context, String localId, ClosetItem updatedItem) {
        saveOrReplace(context, updatedItem);
    }

    public static void updateWardrobe(Context context, ClosetItem item, String wardrobeId) {
        if (item == null || item.localId == null || item.localId.trim().isEmpty()) {
            return;
        }
        saveOrReplace(context, new ClosetItem(
                item.localId,
                item.remoteId,
                wardrobeId,
                item.name,
                item.category,
                item.color,
                item.season,
                item.note,
                item.imagePath,
                item.analysisStatus,
                item.analysisError,
                item.needsAnalysis,
                item.syncStatus,
                item.syncError,
                item.createdAt,
                item.originalImageStoragePath,
                item.cutoutImageStoragePath
        ));
    }

    public static void delete(Context context, String localId, String remoteId) {
        List<ClosetItem> items = load(context);
        items.removeIf(item -> matches(item.localId, localId) || matches(item.remoteId, remoteId));
        persist(context, items);
    }

    public static void moveToTrash(Context context, String localId, String remoteId) {
        List<ClosetItem> activeItems = load(context);
        List<ClosetItem> trashedItems = loadFromKey(context, KEY_TRASHED_ITEMS);
        for (int i = activeItems.size() - 1; i >= 0; i--) {
            ClosetItem item = activeItems.get(i);
            if (matches(item.localId, localId) || matches(item.remoteId, remoteId)) {
                trashedItems.add(0, item);
                activeItems.remove(i);
            }
        }
        persist(context, activeItems, KEY_ITEMS);
        persist(context, trashedItems, KEY_TRASHED_ITEMS);
    }

    public static void reconcileActiveWithBackend(Context context, List<ClosetItem> backendItems) {
        List<ClosetItem> activeItems = load(context);
        List<ClosetItem> trashedItems = loadFromKey(context, KEY_TRASHED_ITEMS);
        Set<String> backendIds = new HashSet<>();
        for (ClosetItem item : backendItems) backendIds.add(item.remoteId);
        boolean changed = false;
        for (int i = activeItems.size() - 1; i >= 0; i--) {
            ClosetItem localItem = activeItems.get(i);
            if (localItem.remoteId == null || localItem.remoteId.trim().isEmpty()
                    || "sync_failed".equals(localItem.syncStatus)) {
                continue;
            }
            if (!backendIds.contains(localItem.remoteId)) {
                if (!contains(trashedItems, localItem.localId, localItem.remoteId)) {
                    trashedItems.add(0, localItem);
                }
                activeItems.remove(i);
                changed = true;
            }
        }
        if (changed) {
            persist(context, activeItems, KEY_ITEMS);
            persist(context, trashedItems, KEY_TRASHED_ITEMS);
        }
    }

    private static boolean contains(List<ClosetItem> items, String localId, String remoteId) {
        for (ClosetItem item : items) {
            if (matches(item.localId, localId) || matches(item.remoteId, remoteId)) {
                return true;
            }
        }
        return false;
    }

    private static boolean matches(String value, String target) {
        return value != null && target != null && !target.trim().isEmpty() && value.equals(target);
    }

    public static List<ClosetItem> load(Context context) {
        return loadFromKey(context, KEY_ITEMS);
    }

    public static boolean isCalendarConnected(Context context, String userId) {
        return userId != null && preferences(context, userId).getBoolean("home_calendar_connected", false);
    }

    public static void setCalendarConnected(Context context, String userId, boolean connected) {
        preferences(context, userId).edit().putBoolean("home_calendar_connected", connected).apply();
    }

    public static boolean isWeatherConnected(Context context, String userId) {
        return userId != null && preferences(context, userId).getBoolean("home_weather_connected", true);
    }

    public static void setWeatherConnected(Context context, String userId, boolean connected) {
        preferences(context, userId).edit().putBoolean("home_weather_connected", connected).apply();
    }

    private static List<ClosetItem> loadFromKey(Context context, String key) {
        List<ClosetItem> items = new ArrayList<>();
        String userId = new TokenManager(context).getUserId();
        if (userId == null) return items;
        SharedPreferences prefs = preferences(context, userId);
        String raw = prefs.getString(key, "[]");
        try {
            JSONArray array = new JSONArray(raw);
            for (int i = 0; i < array.length(); i++) {
                JSONObject object = array.getJSONObject(i);
                items.add(new ClosetItem(
                        object.optString("localId"),
                        object.optString("remoteId"),
                        object.optString("wardrobeId"),
                        object.optString("name"),
                        object.optString("category"),
                        object.optString("color"),
                        object.optString("season"),
                        object.optString("note"),
                        object.optString("imagePath"),
                        object.optString("analysisStatus", "completed"),
                        object.optString("analysisError", ""),
                        object.optBoolean("needsAnalysis", false),
                        object.optString("syncStatus", "local_only"),
                        object.optString("syncError", ""),
                        object.optLong("createdAt", System.currentTimeMillis()),
                        object.optString("originalImageStoragePath"),
                        object.optString("cutoutImageStoragePath")
                ));
            }
        } catch (Exception ignored) {
        }
        return items;
    }

    private static SharedPreferences preferences(Context context, String userId) {
        return context.getSharedPreferences(PREF_NAME + "_" + accountKey(userId), Context.MODE_PRIVATE);
    }

    private static String accountKey(String userId) {
        return UUID.fromString(userId).toString();
    }

    public static File accountImageDirectory(Context context, String folder) {
        String userId = new TokenManager(context).getUserId();
        if (userId == null) return null;
        return accountImageDirectory(context, folder, userId);
    }

    static File accountImageDirectory(Context context, String folder, String userId) {
        return new File(new File(context.getFilesDir(), folder), accountKey(userId));
    }

    public static void clearAccount(Context context, String userId) {
        preferences(context, userId).edit().clear().apply();
        for (String folder : new String[]{"closet_originals", "closet_remote_cache"}) {
            File directory = accountImageDirectory(context, folder, userId);
            File[] images = directory.listFiles();
            if (images == null) continue;
            for (File image : images) {
                if (image.isFile() && !image.delete()) {
                    android.util.Log.w("ClothingStorage", "Could not delete a local clothing image.");
                }
            }
            if (!directory.delete()) {
                android.util.Log.w("ClothingStorage", "Could not remove the account image directory.");
            }
        }
    }

    private static void persist(Context context, List<ClosetItem> items) {
        persist(context, items, KEY_ITEMS);
    }

    private static void persist(Context context, List<ClosetItem> items, String key) {
        String userId = new TokenManager(context).getUserId();
        if (userId == null) return;
        JSONArray array = new JSONArray();
        for (ClosetItem item : items) {
            JSONObject object = new JSONObject();
            try {
                object.put("name", item.name);
                object.put("localId", item.localId);
                object.put("remoteId", item.remoteId);
                object.put("wardrobeId", item.wardrobeId);
                object.put("category", item.category);
                object.put("color", item.color);
                object.put("season", item.season);
                object.put("note", item.note);
                object.put("imagePath", item.imagePath);
                object.put("originalImageStoragePath", item.originalImageStoragePath);
                object.put("cutoutImageStoragePath", item.cutoutImageStoragePath);
                object.put("analysisStatus", item.analysisStatus);
                object.put("analysisError", item.analysisError);
                object.put("needsAnalysis", item.needsAnalysis);
                object.put("syncStatus", item.syncStatus);
                object.put("syncError", item.syncError);
                object.put("createdAt", item.createdAt);
                array.put(object);
            } catch (Exception ignored) {
            }
        }
        preferences(context, userId)
                .edit()
                .putString(key, array.toString())
                .apply();
    }
}
