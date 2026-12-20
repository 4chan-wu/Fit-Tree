package com.fitcommit.app.services;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.text.format.DateUtils;
import com.fitcommit.app.R;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

// Main-thread only. Keep categories, never event titles or coordinates.
public final class PatriHints {
    private record Hint(String owner, int label, long time) {
        boolean current(String user) {
            return user != null && user.equals(owner) && DateUtils.isToday(time)
                    && System.currentTimeMillis() - time < DateUtils.HOUR_IN_MILLIS;
        }
    }
    private static Hint event, weather;

    public static void updateWeather(String owner, int feels, Integer rain) {
        int label = rain != null && rain >= 60 ? R.string.patri_rain :
                feels <= 12 ? R.string.patri_cold : feels >= 26 ? R.string.patri_hot : 0;
        weather = label == 0 ? null : new Hint(owner, label, System.currentTimeMillis());
    }

    public static void clearSchedule() { event = null; }

    public static void considerEvent(String owner, String title) {
        if (event != null || title == null) return;
        String text = title.toLowerCase(Locale.ROOT);
        int label = text.matches(".*(회의|면접|출근|meeting|interview).*") ? R.string.patri_work :
                text.matches(".*(수업|강의|학교|class|lecture).*") ? R.string.patri_school : 0;
        if (label != 0) event = new Hint(owner, label, System.currentTimeMillis());
    }

    public static List<String> suggestions(Context context) {
        String user = new TokenManager(context).getUserId();
        List<String> result = new ArrayList<>();
        result.add(context.getString(R.string.patri_closet));
        if (event != null && event.current(user) && ClothingStorage.isCalendarConnected(context, user)
                && context.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED) {
            result.add(context.getString(event.label));
        }
        if (weather != null && weather.current(user) && ClothingStorage.isWeatherConnected(context, user)) {
            result.add(context.getString(weather.label));
        }
        result.add(context.getString(R.string.patri_occasion));
        result.add(context.getString(R.string.patri_quiz));
        return result;
    }
}
