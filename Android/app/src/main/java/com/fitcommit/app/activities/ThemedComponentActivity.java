package com.fitcommit.app.activities;

import android.content.Context;

import androidx.activity.ComponentActivity;

import com.fitcommit.app.utils.ProfileSettings;

public abstract class ThemedComponentActivity extends ComponentActivity {
    @Override protected void attachBaseContext(Context base) {
        super.attachBaseContext(ProfileSettings.themedContext(base));
    }
}
