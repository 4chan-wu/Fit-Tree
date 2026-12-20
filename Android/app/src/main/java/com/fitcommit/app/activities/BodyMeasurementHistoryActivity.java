package com.fitcommit.app.activities;

import android.app.AlertDialog;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.view.LayoutInflater;
import android.view.View;
import android.view.WindowManager;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.LinearLayout;
import android.widget.Spinner;
import android.widget.TextView;

import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

import com.fitcommit.app.R;
import com.fitcommit.app.models.BodyMeasurement;
import com.fitcommit.app.services.BodyMeasurementService;
import com.fitcommit.app.services.BodyMeasurementStorage;
import com.fitcommit.app.services.TokenManager;
import com.fitcommit.app.utils.ProfileSettings;
import com.fitcommit.app.utils.UiUtils;
import com.fitcommit.app.views.MeasurementTrendView;

import java.text.DateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Locale;

public final class BodyMeasurementHistoryActivity extends ThemedActivity {
    private final int[] metricLabels = {R.string.profile_metric_height, R.string.profile_metric_shoulder,
            R.string.profile_metric_hip};
    private String accountID;
    private BodyMeasurementService service;
    private List<BodyMeasurement> measurements = Collections.emptyList();
    private CancellationSignal authentication;
    private boolean busy;
    private LinearLayout historyList;
    private TextView syncStatus;
    private View retry;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        accountID = new TokenManager(this).getUserId();
        if (accountID == null) { finish(); return; }
        if (ProfileSettings.protectsHistory(this)) {
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
            if (!HistoryBiometrics.isAvailable(this)) {
                UiUtils.toast(this, getString(R.string.profile_biometric_unavailable));
                finish();
                return;
            }
            authentication = HistoryBiometrics.request(this, this::openHistory, this::finish);
        } else {
            openHistory();
        }
    }

    @Override protected void onDestroy() {
        if (authentication != null) authentication.cancel();
        super.onDestroy();
    }

    private boolean sameAccount() {
        return accountID.equals(new TokenManager(this).getUserId());
    }

    private void openHistory() {
        if (!sameAccount()) { finish(); return; }
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        setContentView(R.layout.activity_body_measurement_history);
        View root = findViewById(R.id.bodyHistoryRoot);
        ViewCompat.setOnApplyWindowInsetsListener(root, (view, insets) -> {
            var bars = insets.getInsets(WindowInsetsCompat.Type.systemBars());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return insets;
        });
        ViewCompat.requestApplyInsets(root);

        service = new BodyMeasurementService(this);
        historyList = findViewById(R.id.bodyHistoryList);
        syncStatus = findViewById(R.id.bodyHistorySyncStatus);
        retry = findViewById(R.id.bodyHistoryRetry);
        retry.setOnClickListener(v -> refresh());
        setText(root, R.id.historyTitle, getString(R.string.profile_history));
        findViewById(R.id.historyBackButton).setOnClickListener(v -> finish());

        Spinner metrics = findViewById(R.id.bodyHistoryMetric);
        var choices = new ArrayList<String>();
        for (int label : metricLabels) choices.add(getString(label));
        var adapter = new ArrayAdapter<>(this, android.R.layout.simple_spinner_item, choices);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        metrics.setAdapter(adapter);
        metrics.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(AdapterView<?> parent, View view, int index, long id) {
                renderChart(index);
            }

            @Override public void onNothingSelected(AdapterView<?> parent) {}
        });

        measurements = BodyMeasurementStorage.all(this);
        render();
        refresh();
    }

    private void refresh() {
        if (busy || !sameAccount()) return;
        if (!service.isConfigured()) {
            showSyncStatus(R.string.body_history_local_only, false);
            return;
        }
        showSyncStatus(R.string.body_history_loading, false);
        busy = true;
        List<BodyMeasurement> local = measurements;
        new Thread(() -> {
            try {
                List<BodyMeasurement> merged = service.fetchAndSyncLocal(local);
                if (sameAccount()) BodyMeasurementStorage.replaceAllForAccount(this, accountID, merged);
                runOnUiThread(() -> {
                    busy = false;
                    if (isFinishing() || isDestroyed()) return;
                    if (!sameAccount()) { finish(); return; }
                    measurements = merged;
                    render();
                    boolean pending = merged.stream().anyMatch(record -> record.recordId.isEmpty());
                    showSyncStatus(pending ? R.string.body_history_local_only : 0, pending);
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    busy = false;
                    if (!isFinishing() && !isDestroyed()) showSyncStatus(R.string.body_history_sync_failed, true);
                });
            }
        }).start();
    }

    private void showSyncStatus(int text, boolean mayRetry) {
        if (text != 0) syncStatus.setText(text);
        syncStatus.setVisibility(text == 0 ? View.GONE : View.VISIBLE);
        retry.setVisibility(mayRetry ? View.VISIBLE : View.GONE);
    }

    private void render() {
        historyList.removeAllViews();
        boolean empty = measurements.isEmpty();
        findViewById(R.id.bodyHistoryEmptyText).setVisibility(empty ? View.VISIBLE : View.GONE);
        View latestCard = findViewById(R.id.bodyHistorySummaryCard);
        latestCard.setVisibility(empty ? View.GONE : View.VISIBLE);
        boolean hasPrevious = measurements.size() > 1;
        findViewById(R.id.bodyHistoryTrendCard).setVisibility(hasPrevious ? View.VISIBLE : View.GONE);
        findViewById(R.id.bodyHistoryPreviousHeading).setVisibility(hasPrevious ? View.VISIBLE : View.GONE);
        if (empty) return;

        BodyMeasurement latest = measurements.get(0);
        DateFormat date = DateFormat.getDateInstance(DateFormat.LONG, getResources().getConfiguration().getLocales().get(0));
        setText(latestCard, R.id.bodyHistoryLatestDate, date.format(new Date(latest.measuredAt)));
        setText(latestCard, R.id.bodyHistoryLatestMetrics, getString(R.string.body_history_latest_metrics,
                latest.heightMeters * 100f, latest.shoulderWidthMeters * 100f, latest.hipWidthMeters * 100f));
        setText(latestCard, R.id.bodyHistoryLatestChange, shapeLabel(latest.bodyShape));
        latestCard.setOnClickListener(v -> showDetails(latest));
        latestCard.setFocusable(true);
        latestCard.setOnLongClickListener(v -> { confirmDelete(latest); return true; });

        LayoutInflater inflater = LayoutInflater.from(this);
        for (int index = 1; index < measurements.size(); index++) {
            BodyMeasurement record = measurements.get(index);
            View row = inflater.inflate(R.layout.item_history_entry, historyList, false);
            setText(row, R.id.historyItemTitle, timestamp(record));
            setText(row, R.id.historyItemSubtitle, shapeLabel(record.bodyShape));
            row.setOnClickListener(v -> showDetails(record));
            row.setFocusable(true);
            row.setOnLongClickListener(v -> { confirmDelete(record); return true; });
            historyList.addView(row);
        }
        renderChart(((Spinner) findViewById(R.id.bodyHistoryMetric)).getSelectedItemPosition());
    }

    private void renderChart(int metric) {
        if (metric < 0) return;
        int count = Math.min(5, measurements.size());
        float[] values = new float[count];
        for (int i = 0; i < count; i++) {
            BodyMeasurement record = measurements.get(count - i - 1);
            values[i] = 100f * switch (metric) {
                case 1 -> record.shoulderWidthMeters;
                case 2 -> record.hipWidthMeters;
                default -> record.heightMeters;
            };
        }
        ((MeasurementTrendView) findViewById(R.id.bodyHistoryChart)).showValues(getString(metricLabels[metric]), values);
    }

    private void showDetails(BodyMeasurement record) {
        String metrics = getString(R.string.body_history_item_metrics, record.heightMeters * 100f,
                record.shoulderWidthMeters * 100f, record.hipWidthMeters * 100f,
                record.armLengthMeters * 100f, record.legLengthMeters * 100f);
        new AlertDialog.Builder(this).setTitle(R.string.profile_measurement_detail)
                .setMessage(timestamp(record) + "\n" + shapeLabel(record.bodyShape) + "\n\n" + metrics)
                .setNeutralButton(R.string.action_delete, (dialog, which) -> confirmDelete(record))
                .setPositiveButton(android.R.string.ok, null).show();
    }

    private void confirmDelete(BodyMeasurement record) {
        if (busy) {
            UiUtils.toast(this, getString(R.string.body_history_loading));
            return;
        }
        new AlertDialog.Builder(this).setTitle(R.string.profile_measurement_delete)
                .setNegativeButton(R.string.action_cancel, null)
                .setPositiveButton(R.string.action_delete, (dialog, which) -> delete(record)).show();
    }

    private void delete(BodyMeasurement record) {
        if (busy || !sameAccount()) return;
        busy = true;
        List<BodyMeasurement> remaining = new ArrayList<>(measurements);
        remaining.remove(record);
        new Thread(() -> {
            try {
                if (!record.recordId.isEmpty()) service.delete(record.recordId, accountID);
                if (sameAccount()) BodyMeasurementStorage.replaceAllForAccount(this, accountID, remaining);
                runOnUiThread(() -> {
                    busy = false;
                    if (isFinishing() || isDestroyed()) return;
                    if (!sameAccount()) { finish(); return; }
                    measurements = remaining;
                    render();
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    busy = false;
                    if (!isFinishing() && !isDestroyed()) UiUtils.toast(this, getString(R.string.profile_measurement_delete_failed));
                });
            }
        }).start();
    }

    private String timestamp(BodyMeasurement record) {
        Locale locale = getResources().getConfiguration().getLocales().get(0);
        return DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT, locale).format(new Date(record.measuredAt));
    }

    private String shapeLabel(String value) {
        return getString(switch (value) {
            case "inverted_triangle", "역삼각형" -> R.string.body_shape_inverted_triangle;
            case "triangle", "삼각형" -> R.string.body_shape_triangle;
            case "rectangle", "직사각형/스탠다드" -> R.string.body_shape_rectangle;
            default -> R.string.body_shape_unknown;
        });
    }

    private void setText(View root, int id, String value) {
        ((TextView) root.findViewById(id)).setText(value);
    }
}
