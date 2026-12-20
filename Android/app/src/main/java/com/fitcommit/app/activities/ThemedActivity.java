package com.fitcommit.app.activities;

import android.app.Activity;
import android.content.Context;

import com.fitcommit.app.utils.ProfileSettings;

public abstract class ThemedActivity extends Activity {
    @Override protected void attachBaseContext(Context base) {
        super.attachBaseContext(ProfileSettings.themedContext(base));
    }
}
