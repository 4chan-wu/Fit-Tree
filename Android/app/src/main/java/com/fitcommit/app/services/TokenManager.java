package com.fitcommit.app.services;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import android.util.Log;

import org.json.JSONObject;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.security.Key;
import java.util.Arrays;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

public class TokenManager {
    private static final String PREFS_NAME = "fitcommit_auth";
    private static final String KEY_ENCRYPTED_SESSION = "session_aes_gcm_v1";
    private static final String KEY_ALIAS = "fitcommit.auth.session.v1";
    private static final String KEYSTORE = "AndroidKeyStore";
    private static final String CIPHER = "AES/GCM/NoPadding";
    private static final int IV_BYTES = 12;
    private static final int TAG_BITS = 128;
    private static final String KEY_ACCESS_TOKEN = "access_token";
    private static final String KEY_REFRESH_TOKEN = "refresh_token";
    private static final String KEY_EXPIRES_AT = "expires_at";
    private static final String KEY_USER_ID = "user_id";
    private static final String KEY_AUTH_SOURCE = "auth_source";
    private static final Object SESSION_LOCK = new Object();

    private final SharedPreferences preferences;

    public TokenManager(Context context) {
        preferences = context.getApplicationContext()
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);

        synchronized (SESSION_LOCK) {
            migrateLegacySession();
        }
    }

    public boolean saveSupabaseSession(String accessToken, String refreshToken, long expiresAtEpochSeconds, String userId) {
        synchronized (SESSION_LOCK) {
            try {
                if (!hasValue(accessToken) || !hasValue(refreshToken)) return false;
                JSONObject session = new JSONObject()
                        .put(KEY_ACCESS_TOKEN, accessToken)
                        .put(KEY_REFRESH_TOKEN, refreshToken)
                        .put(KEY_EXPIRES_AT, expiresAtEpochSeconds)
                        .put(KEY_USER_ID, userId);
                byte[] encrypted = encrypt(session.toString().getBytes(StandardCharsets.UTF_8), sessionKey(true));
                if (!java.util.Objects.equals(userId, getUserId())) {
                    com.fitcommit.app.adapters.ClosetThumbnailLoader.clearAccount();
                }
                return preferences.edit().clear()
                        .putString(KEY_ENCRYPTED_SESSION, Base64.encodeToString(encrypted, Base64.NO_WRAP))
                        .commit();
            } catch (Exception error) {
                Log.w("FitcommitAuth", "Could not protect the stored session.");
                return false;
            }
        }
    }

    private void migrateLegacySession() {
        if (!preferences.contains(KEY_ACCESS_TOKEN) && !preferences.contains(KEY_REFRESH_TOKEN)) return;
        if (preferences.contains(KEY_ENCRYPTED_SESSION)) {
            preferences.edit().remove(KEY_ACCESS_TOKEN).remove(KEY_REFRESH_TOKEN).commit();
            return;
        }
        if (!"supabase".equals(preferences.getString(KEY_AUTH_SOURCE, ""))
                || !saveSupabaseSession(preferences.getString(KEY_ACCESS_TOKEN, null),
                        preferences.getString(KEY_REFRESH_TOKEN, null),
                        preferences.getLong(KEY_EXPIRES_AT, 0L), preferences.getString(KEY_USER_ID, null))) {
            clear();
        }
    }

    private JSONObject readSession() {
        synchronized (SESSION_LOCK) {
            String encrypted = preferences.getString(KEY_ENCRYPTED_SESSION, null);
            if (encrypted == null) return null;
            try {
                byte[] plaintext = decrypt(Base64.decode(encrypted, Base64.NO_WRAP), sessionKey(false));
                return new JSONObject(new String(plaintext, StandardCharsets.UTF_8));
            } catch (Exception error) {
                clear();
                Log.w("FitcommitAuth", "Stored session was unreadable; sign-in is required.");
                return null;
            }
        }
    }

    private static SecretKey sessionKey(boolean create) throws Exception {
        KeyStore store = KeyStore.getInstance(KEYSTORE);
        store.load(null);
        Key existing = store.getKey(KEY_ALIAS, null);
        if (existing instanceof SecretKey) {
            return (SecretKey) existing;
        }
        if (!create) throw new GeneralSecurityException("Missing session key");
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE);
        generator.init(new KeyGenParameterSpec.Builder(KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build());
        return generator.generateKey();
    }

    static byte[] encrypt(byte[] plaintext, SecretKey key) throws GeneralSecurityException {
        Cipher cipher = Cipher.getInstance(CIPHER);
        cipher.init(Cipher.ENCRYPT_MODE, key);
        byte[] iv = cipher.getIV();
        if (iv.length != IV_BYTES) throw new GeneralSecurityException("Invalid session IV length");
        byte[] ciphertext = cipher.doFinal(plaintext);
        return ByteBuffer.allocate(iv.length + ciphertext.length).put(iv).put(ciphertext).array();
    }

    static byte[] decrypt(byte[] encrypted, SecretKey key) throws GeneralSecurityException {
        if (encrypted.length <= IV_BYTES + TAG_BITS / 8) {
            throw new GeneralSecurityException("Invalid encrypted session");
        }
        Cipher cipher = Cipher.getInstance(CIPHER);
        cipher.init(Cipher.DECRYPT_MODE, key,
                new GCMParameterSpec(TAG_BITS, Arrays.copyOf(encrypted, IV_BYTES)));
        return cipher.doFinal(encrypted, IV_BYTES, encrypted.length - IV_BYTES);
    }

    public String getAccessToken() {
        JSONObject session = readSession();
        return session == null ? null : session.optString(KEY_ACCESS_TOKEN, null);
    }

    public String getTokenType() {
        return "bearer";
    }

    public String getRefreshToken() {
        JSONObject session = readSession();
        return session == null ? null : session.optString(KEY_REFRESH_TOKEN, null);
    }

    public long getExpiresAtEpochSeconds() {
        JSONObject session = readSession();
        return session == null ? 0L : session.optLong(KEY_EXPIRES_AT, 0L);
    }

    public String getUserId() {
        JSONObject session = readSession();
        if (session == null) return null;
        String stored = session.optString(KEY_USER_ID, null);
        if (hasValue(stored)) return stored;
        try {
            String token = session.optString(KEY_ACCESS_TOKEN, "");
            String[] parts = token.split("\\.");
            if (parts.length != 3) return null;
            String json = new String(Base64.decode(parts[1], Base64.URL_SAFE | Base64.NO_WRAP), StandardCharsets.UTF_8);
            return new JSONObject(json).optString("sub", null);
        } catch (Exception ignored) {
            return null;
        }
    }

    private static boolean hasValue(String value) {
        return value != null && !value.trim().isEmpty();
    }

    public boolean hasSupabaseSession() {
        return hasValue(getAccessToken());
    }

    public boolean hasRestorableSession() {
        return hasValue(getRefreshToken());
    }

    boolean saveRefreshedSession(String previousRefreshToken, String accessToken, String refreshToken,
                                 long expiresAtEpochSeconds, String userId) {
        synchronized (SESSION_LOCK) {
            return previousRefreshToken.equals(getRefreshToken()) && userId.equals(getUserId())
                    && saveSupabaseSession(accessToken, refreshToken, expiresAtEpochSeconds, userId);
        }
    }

    void clearIfCurrentSession(String refreshToken) {
        synchronized (SESSION_LOCK) {
            if (refreshToken.equals(getRefreshToken())) clear();
        }
    }

    public boolean isAccessTokenUsable(long minimumValiditySeconds) {
        JSONObject session = readSession();
        if (session == null || !hasValue(session.optString(KEY_ACCESS_TOKEN, null))) return false;
        long nowEpochSeconds = System.currentTimeMillis() / 1000L;
        return session.optLong(KEY_EXPIRES_AT, 0L) > nowEpochSeconds + Math.max(0L, minimumValiditySeconds);
    }

    public void clear() {
        synchronized (SESSION_LOCK) {
            com.fitcommit.app.adapters.ClosetThumbnailLoader.clearAccount();
            preferences.edit().clear().commit();
        }
    }
}
