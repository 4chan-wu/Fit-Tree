package com.fitcommit.app.activities;

import android.Manifest;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Bundle;
import android.provider.Settings;
import android.view.View;
import android.widget.Button;
import android.widget.TextView;

import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

import com.fitcommit.app.R;
import com.fitcommit.app.services.ClothingStorage;
import com.fitcommit.app.services.TokenManager;

public final class ServiceConnectionsActivity extends ThemedComponentActivity {
    private String account;
    private View weatherRow, calendarRow;
    private boolean askedWeather, askedCalendar;
    private ActivityResultLauncher<String[]> weatherPermission;
    private ActivityResultLauncher<String> calendarPermission;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        account = new TokenManager(this).getUserId();
        if (account == null) {
            finish();
            return;
        }
        askedWeather = state != null && state.getBoolean("askedWeather");
        askedCalendar = state != null && state.getBoolean("askedCalendar");
        weatherPermission = registerForActivityResult(new ActivityResultContracts.RequestMultiplePermissions(),
                result -> render());
        calendarPermission = registerForActivityResult(new ActivityResultContracts.RequestPermission(),
                granted -> render());

        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        setContentView(R.layout.screen_service_connections);
        View root = findViewById(R.id.serviceConnectionsRoot);
        ViewCompat.setOnApplyWindowInsetsListener(root, (view, insets) -> {
            Insets bars = insets.getInsets(WindowInsetsCompat.Type.systemBars());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return insets;
        });
        ViewCompat.requestApplyInsets(root);
        findViewById(R.id.serviceConnectionsBack).setOnClickListener(v -> finish());
        weatherRow = findViewById(R.id.serviceWeatherConnection);
        calendarRow = findViewById(R.id.serviceCalendarConnection);
        setRowText(weatherRow, R.string.service_weather_title, R.string.service_weather_description);
        setRowText(calendarRow, R.string.service_calendar_title, R.string.service_calendar_description);
    }

    @Override protected void onResume() {
        super.onResume();
        if (weatherRow != null) render();
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putBoolean("askedWeather", askedWeather);
        state.putBoolean("askedCalendar", askedCalendar);
    }

    private void render() {
        if (!account.equals(new TokenManager(this).getUserId())) {
            finish();
            return;
        }
        boolean weatherAllowed = hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION);
        boolean calendarAllowed = hasPermission(Manifest.permission.READ_CALENDAR);
        boolean weatherNeedsSettings = askedWeather && !shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_COARSE_LOCATION);
        boolean calendarNeedsSettings = askedCalendar && !shouldShowRequestPermissionRationale(Manifest.permission.READ_CALENDAR);
        renderRow(weatherRow, ClothingStorage.isWeatherConnected(this, account), weatherAllowed, weatherNeedsSettings,
                this::connectWeather, () -> {
                    ClothingStorage.setWeatherConnected(this, account, false);
                    render();
                });
        renderRow(calendarRow, ClothingStorage.isCalendarConnected(this, account), calendarAllowed, calendarNeedsSettings,
                this::connectCalendar, () -> {
                    ClothingStorage.setCalendarConnected(this, account, false);
                    render();
                });
    }

    private void setRowText(View row, int title, int detail) {
        ((TextView) row.findViewById(R.id.serviceConnectionName)).setText(title);
        ((TextView) row.findViewById(R.id.serviceConnectionDetail)).setText(detail);
    }

    private void renderRow(View row, boolean connected, boolean permission, boolean needsSettings,
                           Runnable connect, Runnable disconnect) {
        TextView status = row.findViewById(R.id.serviceConnectionStatus);
        status.setText(!connected ? R.string.service_connection_off
                : permission ? R.string.service_connection_on : R.string.service_connection_permission);
        Button enable = row.findViewById(R.id.serviceConnectionEnable);
        enable.setVisibility(connected && permission ? View.GONE : View.VISIBLE);
        enable.setText(!connected ? R.string.service_connection_enable
                : needsSettings ? R.string.service_connection_settings : R.string.service_connection_allow);
        enable.setOnClickListener(v -> connect.run());
        Button disable = row.findViewById(R.id.serviceConnectionDisable);
        disable.setVisibility(connected ? View.VISIBLE : View.GONE);
        disable.setOnClickListener(v -> disconnect.run());
    }

    private void connectWeather() {
        ClothingStorage.setWeatherConnected(this, account, true);
        if (!hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION)) {
            if (askedWeather && !shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_COARSE_LOCATION)) {
                openSettings();
            } else {
                askedWeather = true;
                weatherPermission.launch(new String[]{Manifest.permission.ACCESS_FINE_LOCATION,
                        Manifest.permission.ACCESS_COARSE_LOCATION});
            }
        }
        render();
    }

    private void connectCalendar() {
        ClothingStorage.setCalendarConnected(this, account, true);
        if (!hasPermission(Manifest.permission.READ_CALENDAR)) {
            if (askedCalendar && !shouldShowRequestPermissionRationale(Manifest.permission.READ_CALENDAR)) {
                openSettings();
            } else {
                askedCalendar = true;
                calendarPermission.launch(Manifest.permission.READ_CALENDAR);
            }
        }
        render();
    }

    private boolean hasPermission(String permission) {
        return checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private void openSettings() {
        startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())));
    }
}
