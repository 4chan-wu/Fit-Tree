package com.fitcommit.app.services;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.util.Base64;

import java.util.UUID;

public final class ProfileStorage {
    private ProfileStorage() {}

    public record Profile(String name, String nickname, String height, String weight,
                          String style, byte[] photo) {
        public Bitmap avatar() {
            return photo == null ? null : BitmapFactory.decodeByteArray(photo, 0, photo.length);
        }
    }

    private static SharedPreferences preferences(Context context, String accountID) {
        return context.getSharedPreferences("fitcommit_profile_" + UUID.fromString(accountID), Context.MODE_PRIVATE);
    }

    public static Profile read(Context context, String accountID) {
        SharedPreferences store = preferences(context, accountID);
        byte[] photo = null;
        String encoded = store.getString("photo", "");
        if (!encoded.isEmpty()) {
            try { photo = Base64.decode(encoded, Base64.DEFAULT); }
            catch (IllegalArgumentException ignored) { }
        }
        return new Profile(store.getString("name", ""), store.getString("nickname", ""),
                store.getString("height", ""), store.getString("weight", ""),
                store.getString("style", ""), photo);
    }

    public static boolean save(Context context, String accountID, Profile profile) {
        var edit = preferences(context, accountID).edit()
                .putString("name", profile.name())
                .putString("nickname", profile.nickname())
                .putString("height", profile.height())
                .putString("weight", profile.weight())
                .putString("style", profile.style());
        if (profile.photo() == null) edit.remove("photo");
        else edit.putString("photo", Base64.encodeToString(profile.photo(), Base64.NO_WRAP));
        return edit.commit();
    }

    public static String savedOutfit(Context context, String owner) {
        return preferences(context, owner).getString("patri.outfit", "");
    }

    public static void saveOutfit(Context context, String owner, String selection) {
        preferences(context, owner).edit().putString("patri.outfit", selection).apply();
    }

    public static void clearAccount(Context context, String accountID) {
        preferences(context, accountID).edit().clear().apply();
    }
}
