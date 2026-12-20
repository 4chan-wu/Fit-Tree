package com.fitcommit.app;

import android.app.Application;

import com.fitcommit.app.utils.LanguageManager;

public class FitcommitApplication extends Application {
    @Override
    public void onTrimMemory(int level) {
        super.onTrimMemory(level);
        if (level >= TRIM_MEMORY_UI_HIDDEN || level == TRIM_MEMORY_RUNNING_LOW ||
                level == TRIM_MEMORY_RUNNING_CRITICAL) {
            com.fitcommit.app.adapters.ClosetThumbnailLoader.trim();
        }
    }

    @Override
    public void onCreate() {
        super.onCreate();
        LanguageManager.applySavedLanguage(this);
    }
}
