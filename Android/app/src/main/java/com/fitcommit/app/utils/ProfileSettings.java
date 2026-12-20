package com.fitcommit.app.utils;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;

public final class ProfileSettings {
    public enum Appearance { SYSTEM, LIGHT, DARK }

    private static boolean activeProcessSession;

    private ProfileSettings() {}

    public static void markSignedIn() { activeProcessSession = true; }

    public static boolean mayOpenRestoredActivity(Context context) {
        return autoLogin(context) || activeProcessSession;
    }

    private static SharedPreferences preferences(Context context) {
        return context.getSharedPreferences("fitcommit_profile_settings", Context.MODE_PRIVATE);
    }

    public static Appearance appearance(Context context) {
        return Appearance.valueOf(preferences(context).getString("appearance", Appearance.SYSTEM.name()));
    }

    public static void setAppearance(Context context, Appearance appearance) {
        preferences(context).edit().putString("appearance", appearance.name()).apply();
    }

    public static Context themedContext(Context context) {
        Appearance appearance = appearance(context);
        if (appearance == Appearance.SYSTEM) return context;
        Configuration config = new Configuration();
        config.uiMode = (context.getResources().getConfiguration().uiMode & ~Configuration.UI_MODE_NIGHT_MASK)
                | (appearance == Appearance.DARK ? Configuration.UI_MODE_NIGHT_YES : Configuration.UI_MODE_NIGHT_NO);
        return context.createConfigurationContext(config);
    }

    public static boolean autoLogin(Context context) {
        return preferences(context).getBoolean("auto_login", true);
    }

    public static void setAutoLogin(Context context, boolean enabled) {
        preferences(context).edit().putBoolean("auto_login", enabled).apply();
    }

    public static boolean protectsHistory(Context context) {
        return preferences(context).getBoolean("protect_history", false);
    }

    public static void setProtectsHistory(Context context, boolean enabled) {
        preferences(context).edit().putBoolean("protect_history", enabled).apply();
    }
}
