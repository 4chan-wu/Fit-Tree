package com.fitcommit.app.activities;

import android.Manifest;
import android.app.AlertDialog;
import android.app.DatePickerDialog;
import android.app.TimePickerDialog;
import android.content.ActivityNotFoundException;
import android.content.ContentUris;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.provider.CalendarContract;
import android.provider.CalendarContract.Calendars;
import android.provider.CalendarContract.Events;
import android.provider.Settings;
import android.text.format.DateFormat;
import android.view.View;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.Spinner;
import android.widget.TextView;

import androidx.activity.OnBackPressedCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.lifecycle.ViewModel;
import androidx.lifecycle.ViewModelProvider;

import com.fitcommit.app.R;
import com.fitcommit.app.services.ClothingStorage;
import com.fitcommit.app.services.TokenManager;
import com.fitcommit.app.utils.UiUtils;

import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.TimeZone;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Supplier;

public final class ScheduleEditorActivity extends ThemedComponentActivity {
    private static final long DEFAULT_DURATION = 60 * 60 * 1000L;
    private static final long NO_EVENT = -1;
    private static final String EVENT_ID = "schedule_event_id";
    private static final TimeZone UTC = TimeZone.getTimeZone("UTC");
    private static final String WRITE_PERMISSION = Manifest.permission.WRITE_CALENDAR;
    private static final String WRITABLE_VISIBLE = CalendarContract.Calendars.VISIBLE + " = 1 AND "
            + CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL + " >= ?";
    private EditorWork work;
    private String account;
    private long eventId;
    private long start, end;
    private ExistingEvent existing;
    private boolean initialized;
    private EditText title, location, companion, notes;
    private Spinner calendar;
    private Button startButton, endButton, saveButton, cancelButton, settingsButton, openCalendarButton;
    private Button deleteButton;
    private TextView heading, feedback, calendarName;
    private ActivityResultLauncher<String> writePermission;
    private boolean requestingWrite;
    private WriteAction pendingWrite;

    public static Intent createIntent(Context context) {
        return new Intent(context, ScheduleEditorActivity.class);
    }

    public static Intent editIntent(Context context, long id, long begin, long end) {
        return createIntent(context).putExtra(EVENT_ID, id)
                .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, begin)
                .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, end);
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        account = new TokenManager(this).getUserId();
        if (!ClothingStorage.isCalendarConnected(this, account)
                || checkSelfPermission(Manifest.permission.READ_CALENDAR) != PackageManager.PERMISSION_GRANTED) {
            finish();
            return;
        }

        work = new ViewModelProvider(this).get(EditorWork.class);
        eventId = getIntent().getLongExtra(EVENT_ID, NO_EVENT);
        initialized = state != null && state.getBoolean("initialized");
        Calendar now = Calendar.getInstance();
        now.set(Calendar.SECOND, 0);
        now.set(Calendar.MILLISECOND, 0);
        start = state == null ? now.getTimeInMillis() : state.getLong("start");
        end = state == null ? start + DEFAULT_DURATION : state.getLong("end");
        long selected = state == null ? -1 : state.getLong("calendar", -1);
        requestingWrite = state != null && state.getBoolean("requestingWrite");
        String pendingAction = state == null ? null : state.getString("pendingWrite");
        pendingWrite = pendingAction == null ? null : WriteAction.valueOf(pendingAction);

        writePermission = registerForActivityResult(new ActivityResultContracts.RequestPermission(), granted -> {
            requestingWrite = false;
            updateControls();
            if (granted) {
                finishPermissionWriteIfReady();
            } else {
                pendingWrite = null;
                showPermissionError();
            }
        });
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        setContentView(R.layout.screen_schedule_editor);
        View root = findViewById(R.id.scheduleEditorRoot);
        ViewCompat.setOnApplyWindowInsetsListener(root, (view, insets) -> {
            Insets bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.ime());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return insets;
        });
        ViewCompat.requestApplyInsets(root);
        title = findViewById(R.id.scheduleEditorTitle);
        location = findViewById(R.id.scheduleEditorLocation);
        companion = findViewById(R.id.scheduleEditorCompanion);
        notes = findViewById(R.id.scheduleEditorNotes);
        calendar = findViewById(R.id.scheduleEditorCalendar);
        startButton = findViewById(R.id.scheduleEditorStart);
        endButton = findViewById(R.id.scheduleEditorEnd);
        saveButton = findViewById(R.id.scheduleEditorSave);
        deleteButton = findViewById(R.id.scheduleEditorDelete);
        cancelButton = findViewById(R.id.scheduleEditorCancel);
        settingsButton = findViewById(R.id.scheduleEditorSettings);
        openCalendarButton = findViewById(R.id.scheduleEditorOpenCalendar);
        heading = findViewById(R.id.scheduleEditorHeading);
        feedback = findViewById(R.id.scheduleEditorError);
        calendarName = findViewById(R.id.scheduleEditorCalendarName);
        if (eventId != NO_EVENT) {
            heading.setText(R.string.schedule_edit_event);
            calendar.setVisibility(View.GONE);
        }
        openCalendarButton.setOnClickListener(v -> openCalendarEditor());
        startButton.setOnClickListener(v -> pickDateTime(true));
        endButton.setOnClickListener(v -> pickDateTime(false));
        saveButton.setOnClickListener(v -> saveEvent());
        deleteButton.setOnClickListener(v -> new AlertDialog.Builder(this)
                .setTitle(R.string.schedule_editor_delete_title)
                .setMessage(R.string.schedule_editor_delete_description)
                .setNegativeButton(R.string.action_cancel, null)
                .setPositiveButton(R.string.schedule_editor_delete_confirm, (dialog, which) -> deleteEvent())
                .show());
        cancelButton.setOnClickListener(v -> finish());
        settingsButton.setOnClickListener(v -> startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:" + getPackageName()))));
        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override public void handleOnBackPressed() {
                if (work.change == null) finish();
            }
        });
        updateTimes();
        if (work.change != null) observeChange();
        updateControls();
        loadEditor(selected);
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        if (calendar == null) return;
        state.putLong("start", start);
        state.putLong("end", end);
        state.putBoolean("initialized", initialized);
        state.putBoolean("requestingWrite", requestingWrite);
        if (pendingWrite != null) state.putString("pendingWrite", pendingWrite.name());
        CalendarChoice choice = (CalendarChoice) calendar.getSelectedItem();
        if (choice != null) state.putLong("calendar", choice.id);
    }

    private void loadEditor(long selected) {
        if (work.data == null) {
            work.data = CompletableFuture.supplyAsync(() -> eventId == NO_EVENT
                    ? new EditorData(readCalendars(), null)
                    : new EditorData(Collections.emptyList(), readExistingEvent()), work.executor);
        }
        work.data.whenComplete((data, error) ->
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    if (eventId != NO_EVENT) {
                        if (error != null || data.event == null) {
                            saveButton.setVisibility(View.GONE);
                            showError(R.string.schedule_editor_load_failed);
                        } else {
                            showExistingEvent(data.event);
                        }
                    } else if (error != null || data.calendars.isEmpty()) {
                        showError(R.string.schedule_editor_no_calendar);
                    } else {
                        showCalendars(data.calendars, selected);
                    }
                    updateControls();
                    finishPermissionWriteIfReady();
                }));
    }

    private void showCalendars(List<CalendarChoice> choices, long selected) {
        ArrayAdapter<CalendarChoice> adapter = new ArrayAdapter<>(this, android.R.layout.simple_spinner_item, choices);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        calendar.setAdapter(adapter);
        for (int i = 0; i < choices.size(); i++) {
            if (choices.get(i).id == selected) {
                calendar.setSelection(i);
                break;
            }
        }
    }

    private void showExistingEvent(ExistingEvent event) {
        existing = event;
        if (!initialized) {
            title.setText(event.title);
            location.setText(event.location);
            companion.setText(event.details.companion);
            notes.setText(event.details.notes);
            start = event.start;
            end = event.end;
            initialized = true;
        }
        calendarName.setText(event.calendar.label);
        calendarName.setVisibility(View.VISIBLE);
        updateTimes();
        saveButton.setVisibility(event.canEditHere() ? View.VISIBLE : View.GONE);
        deleteButton.setVisibility(event.canEditHere() ? View.VISIBLE : View.GONE);
        openCalendarButton.setVisibility(event.editable && event.recurring ? View.VISIBLE : View.GONE);
        if (!event.editable) {
            heading.setText(R.string.schedule_editor_details);
            cancelButton.setText(R.string.schedule_editor_close);
            showFeedback(R.string.schedule_editor_read_only, R.color.fit_text_secondary);
        } else if (event.recurring) {
            showFeedback(R.string.schedule_editor_recurring, R.color.fit_text_secondary);
        }
    }

    private ExistingEvent readExistingEvent() {
        String[] columns = {Events.CALENDAR_ID, Events.TITLE, Events.EVENT_LOCATION, Events.DESCRIPTION,
                Events.DTSTART, Events.DTEND, Events.ALL_DAY, Events.RRULE, Events.RDATE,
                Events.ORIGINAL_ID, Events.ORIGINAL_SYNC_ID};
        try (Cursor cursor = getContentResolver().query(eventUri(), columns,
                Events.DELETED + " = 0 AND (" + Events.STATUS + " IS NULL OR " + Events.STATUS + " != ?)",
                new String[]{String.valueOf(Events.STATUS_CANCELED)}, null)) {
            if (cursor == null || !cursor.moveToFirst()) return null;
            long calendarId = cursor.getLong(0);
            try (Cursor calendarCursor = getContentResolver().query(
                    ContentUris.withAppendedId(Calendars.CONTENT_URI, calendarId),
                    new String[]{Calendars.CALENDAR_DISPLAY_NAME, Calendars.CALENDAR_ACCESS_LEVEL},
                    Calendars.VISIBLE + " = 1", null, null)) {
                if (calendarCursor == null || !calendarCursor.moveToFirst()) return null;
                boolean editable = calendarCursor.getInt(1) >= Calendars.CAL_ACCESS_CONTRIBUTOR;
                CalendarChoice source = new CalendarChoice(calendarId, text(calendarCursor.getString(0)));
                long displayedEnd = getIntent().getLongExtra(CalendarContract.EXTRA_EVENT_END_TIME, 0);
                long displayedStart = getIntent().getLongExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, 0);
                boolean recurring = !text(cursor.getString(7)).isEmpty() || !text(cursor.getString(8)).isEmpty()
                        || !cursor.isNull(9) || !text(cursor.getString(10)).isEmpty();
                long eventStart = recurring ? displayedStart : cursor.getLong(4);
                long eventEnd = recurring || cursor.isNull(5) ? displayedEnd : cursor.getLong(5);
                return new ExistingEvent(source, text(cursor.getString(1)), text(cursor.getString(2)),
                        EventDetails.parse(text(cursor.getString(3))), eventStart, eventEnd, cursor.getInt(6) != 0,
                        editable, recurring);
            }
        }
    }

    private Uri eventUri() {
        return ContentUris.withAppendedId(Events.CONTENT_URI, eventId);
    }

    private void openCalendarEditor() {
        try {
            startActivity(new Intent(Intent.ACTION_EDIT, eventUri())
                    .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, start)
                    .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, end));
            finish();
        } catch (ActivityNotFoundException | SecurityException error) {
            showError(R.string.schedule_editor_no_calendar_app);
        }
    }

    private static String text(String value) {
        return value == null ? "" : value;
    }

    private List<CalendarChoice> readCalendars() {
        List<CalendarChoice> choices = new ArrayList<>();
        String[] columns = {CalendarContract.Calendars._ID, CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
                CalendarContract.Calendars.ACCOUNT_NAME};
        try (Cursor cursor = getContentResolver().query(CalendarContract.Calendars.CONTENT_URI, columns,
                WRITABLE_VISIBLE, new String[]{String.valueOf(CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR)},
                CalendarContract.Calendars.CALENDAR_DISPLAY_NAME + " ASC")) {
            if (cursor == null) return choices;
            while (cursor.moveToNext()) {
                String name = cursor.getString(1);
                if (name == null || name.trim().isEmpty()) name = getString(R.string.schedule_editor_calendar);
                String source = cursor.getString(2);
                boolean local = source == null || source.isEmpty() || source.equals(name);
                choices.add(new CalendarChoice(cursor.getLong(0), local ? name : name + " · " + source));
            }
        }
        return choices;
    }

    private void pickDateTime(boolean starts) {
        boolean allDay = existing != null && existing.allDay;
        Calendar value = Calendar.getInstance(allDay ? UTC : TimeZone.getDefault());
        value.setTimeInMillis(starts ? start : allDay ? end - 1 : end);
        new DatePickerDialog(this, (picker, year, month, day) -> {
            if (allDay) {
                value.set(year, month, day, 0, 0, 0);
                value.set(Calendar.MILLISECOND, 0);
                if (!starts) value.add(Calendar.DATE, 1);
                changeTime(starts, value.getTimeInMillis());
            } else {
                new TimePickerDialog(this, (clock, hour, minute) -> {
                    value.set(year, month, day, hour, minute, 0);
                    value.set(Calendar.MILLISECOND, 0);
                    changeTime(starts, value.getTimeInMillis());
                }, value.get(Calendar.HOUR_OF_DAY), value.get(Calendar.MINUTE), DateFormat.is24HourFormat(this)).show();
            }
        }, value.get(Calendar.YEAR), value.get(Calendar.MONTH), value.get(Calendar.DAY_OF_MONTH)).show();
    }

    private void changeTime(boolean starts, long time) {
        if (starts) {
            long defaultDuration = existing != null && existing.allDay ? 24 * DEFAULT_DURATION : DEFAULT_DURATION;
            long duration = end > start ? end - start : defaultDuration;
            start = time;
            end = start + duration;
        } else {
            end = time;
        }
        updateTimes();
    }

    private void updateTimes() {
        boolean allDay = existing != null && existing.allDay;
        startButton.setText(getString(R.string.schedule_editor_start, timeLabel(start, allDay)));
        endButton.setText(getString(R.string.schedule_editor_end, timeLabel(allDay ? end - 1 : end, allDay)));
        if (end <= start) showError(R.string.schedule_editor_invalid_time);
        else if (Integer.valueOf(R.string.schedule_editor_invalid_time).equals(feedback.getTag())) {
            feedback.setVisibility(View.GONE);
        }
    }

    private String timeLabel(long time, boolean allDay) {
        Date date = new Date(time);
        java.text.DateFormat dateFormat = DateFormat.getMediumDateFormat(this);
        if (allDay) {
            dateFormat.setTimeZone(UTC);
            return dateFormat.format(date);
        }
        return dateFormat.format(date) + " " + DateFormat.getTimeFormat(this).format(date);
    }

    private void saveEvent() {
        if (!readyToSave() || work.change != null || requestingWrite) return;
        String name = title.getText().toString().trim();
        if (name.isEmpty()) {
            title.setError(getString(R.string.schedule_editor_invalid_title));
            title.requestFocus();
            return;
        }
        if (end <= start) {
            showError(R.string.schedule_editor_invalid_time);
            return;
        }
        if (!hasWritePermission(WriteAction.SAVE)) return;

        String place = location.getText().toString();
        String person = companion.getText().toString();
        String memo = notes.getText().toString();
        String companionLine = person.trim().isEmpty() ? "" : getString(R.string.schedule_editor_companion_note, person.trim());
        String description = companionLine.isEmpty() ? memo.trim()
                : memo.trim().isEmpty() ? companionLine : companionLine + "\n\n" + memo.trim();
        ExistingEvent original = existing;
        ContentValues values = new ContentValues();
        if (original == null) {
            CalendarChoice choice = (CalendarChoice) calendar.getSelectedItem();
            values.put(Events.CALENDAR_ID, choice.id);
            values.put(Events.EVENT_TIMEZONE, TimeZone.getDefault().getID());
        }
        if (original == null || !title.getText().toString().equals(original.title)) values.put(Events.TITLE, name);
        if (original == null || start != original.start || end != original.end) {
            values.put(Events.DTSTART, start);
            values.put(Events.DTEND, end);
        }
        if (original == null || !place.equals(original.location)) putOptional(values, Events.EVENT_LOCATION, place.trim());
        if (original == null || !person.equals(original.details.companion) || !memo.equals(original.details.notes)) {
            putOptional(values, Events.DESCRIPTION, description);
        }
        beginWrite(WriteAction.SAVE, () -> {
            if (original == null) return getContentResolver().insert(Events.CONTENT_URI, values) != null;
            if (!isStillEditable(original)) return false;
            return values.size() == 0 || getContentResolver().update(Events.CONTENT_URI, values,
                    existingEventSelection(), existingEventArgs(original)) == 1;
        });
    }

    private void deleteEvent() {
        ExistingEvent original = existing;
        if (original == null || !original.canEditHere() || work.change != null || requestingWrite
                || !hasWritePermission(WriteAction.DELETE)) return;
        beginWrite(WriteAction.DELETE, () -> isStillEditable(original)
                && getContentResolver().delete(Events.CONTENT_URI, existingEventSelection(),
                existingEventArgs(original)) == 1);
    }

    private boolean isStillEditable(ExistingEvent original) {
        ExistingEvent current = readExistingEvent();
        return current != null && current.canEditHere() && current.calendar.id == original.calendar.id
                && current.allDay == original.allDay;
    }

    private static String existingEventSelection() {
        return Events._ID + "=? AND " + Events.DELETED + "=0 AND " + Events.CALENDAR_ID + "=?";
    }

    private String[] existingEventArgs(ExistingEvent original) {
        return new String[]{String.valueOf(eventId), String.valueOf(original.calendar.id)};
    }

    private void beginWrite(WriteAction action, Supplier<Boolean> operation) {
        CompletableFuture<Boolean> result = CompletableFuture.supplyAsync(() ->
                account.equals(new TokenManager(this).getUserId())
                        && ClothingStorage.isCalendarConnected(this, account) && operation.get(), work.executor);
        work.change = new PendingChange(action, result);
        observeChange();
    }

    private static void putOptional(ContentValues values, String column, String text) {
        values.put(column, text.isEmpty() ? null : text);
    }

    private boolean hasWritePermission(WriteAction action) {
        if (checkSelfPermission(WRITE_PERMISSION) == PackageManager.PERMISSION_GRANTED) return true;
        pendingWrite = action;
        requestingWrite = true;
        updateControls();
        writePermission.launch(WRITE_PERMISSION);
        return false;
    }

    private void finishPermissionWriteIfReady() {
        if (requestingWrite || pendingWrite == null || !readyToSave()) return;
        WriteAction action = pendingWrite;
        pendingWrite = null;
        if (action == WriteAction.DELETE) deleteEvent();
        else saveEvent();
    }

    private void observeChange() {
        PendingChange change = work.change;
        feedback.setVisibility(View.GONE);
        settingsButton.setVisibility(View.GONE);
        updateControls();
        change.result.whenComplete((success, error) -> runOnUiThread(() -> {
            if (isFinishing() || isDestroyed()) return;
            work.change = null;
            if (Boolean.TRUE.equals(success)) {
                UiUtils.toast(this, getString(change.action.success));
                finish();
            } else {
                updateControls();
                showError(change.action.failure);
            }
        }));
    }

    private boolean readyToSave() {
        return eventId == NO_EVENT ? calendar.getSelectedItem() != null : existing != null && existing.canEditHere();
    }

    private void updateControls() {
        boolean updating = work.change != null;
        boolean editable = eventId == NO_EVENT || existing != null && existing.canEditHere();
        saveButton.setText(updating && work.change.action == WriteAction.SAVE
                ? R.string.schedule_editor_saving : R.string.schedule_editor_save);
        deleteButton.setText(updating && work.change.action == WriteAction.DELETE
                ? R.string.schedule_editor_deleting : R.string.schedule_editor_delete);
        saveButton.setEnabled(!updating && !requestingWrite && readyToSave());
        deleteButton.setEnabled(!updating && !requestingWrite && existing != null && existing.canEditHere());
        for (View view : new View[]{title, location, companion, notes, calendar, startButton, endButton}) {
            view.setEnabled(editable && !updating);
        }
        cancelButton.setEnabled(!updating);
    }

    private void showPermissionError() {
        showError(R.string.schedule_editor_write_permission);
        settingsButton.setVisibility(View.VISIBLE);
    }

    private void showError(int message) {
        showFeedback(message, R.color.fit_danger);
    }

    private void showFeedback(int message, int color) {
        feedback.setTextColor(getColor(color));
        feedback.setText(message);
        feedback.setTag(message);
        feedback.setVisibility(View.VISIBLE);
    }

    private static final class CalendarChoice {
        final long id;
        final String label;

        CalendarChoice(long id, String label) {
            this.id = id;
            this.label = label;
        }

        @Override public String toString() { return label; }
    }

    private record EditorData(List<CalendarChoice> calendars, ExistingEvent event) {}

    private enum WriteAction {
        SAVE(R.string.schedule_editor_saved, R.string.schedule_editor_save_failed),
        DELETE(R.string.schedule_editor_deleted, R.string.schedule_editor_delete_failed);

        final int success, failure;

        WriteAction(int success, int failure) {
            this.success = success;
            this.failure = failure;
        }
    }

    private record PendingChange(WriteAction action, CompletableFuture<Boolean> result) {}

    private record ExistingEvent(CalendarChoice calendar, String title, String location, EventDetails details,
                                 long start, long end, boolean allDay, boolean editable, boolean recurring) {
        boolean canEditHere() { return editable && !recurring; }
    }

    record EventDetails(String companion, String notes) {
        static EventDetails parse(String description) {
            int divider = description.indexOf("\n\n");
            String first = divider < 0 ? description : description.substring(0, divider);
            for (String prefix : new String[]{"함께할 사람: ", "With: "}) {
                if (first.startsWith(prefix) && !first.contains("\n")) {
                    return new EventDetails(first.substring(prefix.length()),
                            divider < 0 ? "" : description.substring(divider + 2));
                }
            }
            return new EventDetails("", description);
        }
    }

    public static final class EditorWork extends ViewModel {
        final ExecutorService executor = Executors.newSingleThreadExecutor();
        CompletableFuture<EditorData> data;
        PendingChange change;

        @Override protected void onCleared() {
            executor.shutdown();
        }
    }
}
