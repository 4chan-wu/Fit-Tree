package com.fitcommit.app.views;

import android.Manifest;
import android.app.Activity;
import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.ContentObserver;
import android.database.Cursor;
import android.net.Uri;
import android.os.CancellationSignal;
import android.os.Handler;
import android.os.Looper;
import android.provider.CalendarContract;
import android.provider.Settings;
import android.text.format.DateFormat;
import android.util.AttributeSet;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import com.fitcommit.app.R;
import com.fitcommit.app.services.PatriHints;
import com.fitcommit.app.activities.ScheduleEditorActivity;
import com.fitcommit.app.services.ClothingStorage;
import com.fitcommit.app.services.TokenManager;
import com.fitcommit.app.utils.UiUtils;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Comparator;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.TimeZone;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class HomeSchedulePanel extends LinearLayout {
    public static final int CALENDAR_REQUEST = 4202;
    private static final int MAX_EVENTS = 3;
    private static final TimeZone UTC = TimeZone.getTimeZone("UTC");
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable refreshTask = this::refresh;
    private final ContentObserver observer = new ContentObserver(main) {
        @Override public void onChange(boolean selfChange) {
            main.removeCallbacks(refreshTask);
            main.postDelayed(refreshTask, 160);
        }
    };
    private final TextView date, status, action, add;
    private final LinearLayout items;
    private final TokenManager tokens;
    private ExecutorService worker;
    private CancellationSignal pending;
    private boolean observing, requesting, suspended;
    private List<ScheduleEvent> events = Collections.emptyList();

    public HomeSchedulePanel(Context context, AttributeSet attrs) {
        super(context, attrs);
        setOrientation(VERTICAL);
        setBackgroundResource(R.drawable.bg_home_outfit_banner);
        setClipToOutline(true);
        LayoutInflater.from(context).inflate(R.layout.home_schedule_panel, this, true);
        if (getResources().getConfiguration().fontScale >= 1.5f) {
            View artwork = findViewById(R.id.scheduleArtwork);
            ViewGroup.LayoutParams size = artwork.getLayoutParams();
            size.width = size.height = UiUtils.dp(context, 54);
            artwork.setLayoutParams(size);
        }
        date = findViewById(R.id.scheduleDate);
        status = findViewById(R.id.scheduleStatus);
        items = findViewById(R.id.scheduleItems);
        action = findViewById(R.id.scheduleAction);
        add = findViewById(R.id.scheduleAdd);
        add.setOnClickListener(v -> context.startActivity(ScheduleEditorActivity.createIntent(context)));
        tokens = new TokenManager(context);
    }

    @Override protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        worker = Executors.newSingleThreadExecutor();
        resume();
    }

    @Override protected void onDetachedFromWindow() {
        pause();
        worker.shutdownNow();
        worker = null;
        events = Collections.emptyList();
        items.removeAllViews();
        super.onDetachedFromWindow();
    }

    public void onCalendarPermissionResult() {
        requesting = false;
        refresh();
    }

    public void resume() {
        suspended = false;
        refresh();
    }

    public void pause() {
        suspended = true;
        main.removeCallbacks(refreshTask);
        stopObserving();
        cancelQuery();
    }

    private void refresh() {
        if (worker == null || suspended) return;
        main.removeCallbacks(refreshTask);
        cancelQuery();
        long now = System.currentTimeMillis();
        TimeZone zone = TimeZone.getDefault();
        DayBounds day = DayBounds.of(now, zone);
        main.postDelayed(refreshTask, Math.max(1_000, day.localEnd - now + 1));
        Locale locale = getResources().getConfiguration().getLocales().get(0);
        SimpleDateFormat formatter = new SimpleDateFormat(DateFormat.getBestDateTimePattern(locale, "MMMdEEE"), locale);
        date.setText(formatter.format(new Date(now)));
        String account = tokens.getUserId();
        boolean connected = ClothingStorage.isCalendarConnected(getContext(), account);
        boolean permission = hasPermission();
        PatriHints.clearSchedule();
        boolean canRead = connected && permission;
        add.setVisibility(canRead ? VISIBLE : GONE);
        if (!canRead) {
            stopObserving();
            events = Collections.emptyList();
            items.removeAllViews();
            items.setVisibility(GONE);
            showStatus(requesting ? R.string.home_schedule_loading
                    : connected ? R.string.home_schedule_permission : R.string.home_schedule_connect_description);
            if (!requesting) {
                if (connected) showAction(R.string.home_schedule_settings, this::openSettings);
                else showAction(R.string.home_schedule_connect, this::connect);
            }
            return;
        }

        startObserving();
        // Clear rows while checking again so revoked permission never leaves old events on-screen.
        events = Collections.emptyList();
        items.removeAllViews();
        items.setVisibility(GONE);
        showStatus(R.string.home_schedule_loading);
        CancellationSignal request = new CancellationSignal();
        pending = request;
        worker.execute(() -> {
            List<ScheduleEvent> result;
            try { result = queryEvents(day, zone, request); }
            catch (RuntimeException error) { result = null; }
            List<ScheduleEvent> fetched = result;
            main.post(() -> {
                if (request != pending || !Objects.equals(account, tokens.getUserId())) return;
                pending = null;
                if (!hasPermission()) { refresh(); return; }
                if (fetched == null) {
                    showStatus(R.string.home_schedule_failed);
                    showAction(R.string.home_schedule_retry, this::refresh);
                } else {
                    events = fetched;
                    for (ScheduleEvent event : events) PatriHints.considerEvent(account, event.title);
                    showEvents();
                }
            });
        });
    }

    private boolean hasPermission() {
        return getContext().checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED;
    }

    private void connect() {
        String account = tokens.getUserId();
        if (account == null) return;
        ClothingStorage.setCalendarConnected(getContext(), account, true);
        if (!hasPermission() && getContext() instanceof Activity) {
            requesting = true;
            ((Activity) getContext()).requestPermissions(new String[]{Manifest.permission.READ_CALENDAR}, CALENDAR_REQUEST);
        }
        refresh();
    }

    private void openSettings() {
        getContext().startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:" + getContext().getPackageName())));
    }

    private void showStatus(int message) {
        status.setText(message);
        status.setVisibility(VISIBLE);
        action.setVisibility(GONE);
    }

    private void showAction(int label, Runnable run) {
        action.setText(label);
        action.setOnClickListener(v -> run.run());
        action.setVisibility(VISIBLE);
    }

    private void showEvents() {
        items.removeAllViews();
        items.setVisibility(events.isEmpty() ? GONE : VISIBLE);
        action.setVisibility(GONE);
        if (events.isEmpty()) {
            showStatus(R.string.home_schedule_empty);
            return;
        }
        status.setVisibility(GONE);
        Context context = getContext();
        LayoutInflater inflater = LayoutInflater.from(context);
        for (int index = 0; index < events.size(); index++) {
            ScheduleEvent event = events.get(index);
            View row = inflater.inflate(R.layout.home_schedule_event, items, false);
            LayoutParams layout = (LayoutParams) row.getLayoutParams();
            if (index > 0) layout.topMargin = UiUtils.dp(context, 8);
            items.addView(row, layout);
            TextView time = row.findViewById(R.id.scheduleEventTime);
            time.setText(timeRange(event));
            TextView title = row.findViewById(R.id.scheduleEventTitle);
            title.setText(event.title.isEmpty() ? context.getString(R.string.home_schedule_untitled) : event.title);
            row.setOnClickListener(view -> context.startActivity(
                    ScheduleEditorActivity.editIntent(context, event.id, event.begin, event.end)));
        }
    }

    private String timeRange(ScheduleEvent event) {
        Context context = getContext();
        Locale locale = getResources().getConfiguration().getLocales().get(0);
        java.text.DateFormat dateFormat = new SimpleDateFormat(DateFormat.getBestDateTimePattern(locale, "MMMd"), locale);
        if (event.allDay) {
            dateFormat.setTimeZone(UTC);
            String startDay = dateFormat.format(new Date(event.begin));
            // The provider stores an all-day event's end at the start of the following day.
            String lastDay = dateFormat.format(new Date(Math.max(event.begin, event.end - 1)));
            return startDay.equals(lastDay) ? context.getString(R.string.home_schedule_all_day)
                    : context.getString(R.string.home_schedule_all_day_range, startDay, lastDay);
        }

        Date begin = new Date(event.begin);
        Date end = new Date(event.end);
        java.text.DateFormat clock = DateFormat.getTimeFormat(context);
        String startTime = clock.format(begin);
        String endTime = clock.format(end);
        if (event.end >= DayBounds.of(event.begin, TimeZone.getDefault()).localEnd) {
            startTime = context.getString(R.string.home_schedule_date_time, dateFormat.format(begin), startTime);
            endTime = context.getString(R.string.home_schedule_date_time, dateFormat.format(end), endTime);
        }
        return context.getString(R.string.home_schedule_time_range, startTime, endTime);
    }

    private void startObserving() {
        if (observing) return;
        try {
            getContext().getContentResolver().registerContentObserver(CalendarContract.CONTENT_URI, true, observer);
            observing = true;
        } catch (SecurityException ignored) {
            // A permission change will be picked up by the next refresh.
        }
    }

    private void stopObserving() {
        if (!observing) return;
        getContext().getContentResolver().unregisterContentObserver(observer);
        observing = false;
    }

    private void cancelQuery() {
        if (pending == null) return;
        pending.cancel();
        pending = null;
    }

    private List<ScheduleEvent> queryEvents(DayBounds day, TimeZone zone, CancellationSignal request) {
        ContentResolver resolver = getContext().getContentResolver();
        Uri.Builder uri = CalendarContract.Instances.CONTENT_URI.buildUpon();
        ContentUris.appendId(uri, Math.min(day.localStart, day.utcStart));
        ContentUris.appendId(uri, Math.max(day.localEnd, day.utcEnd));
        String[] columns = {
                CalendarContract.Instances.BEGIN, CalendarContract.Instances.END, CalendarContract.Instances.TITLE,
                CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.VISIBLE,
                CalendarContract.Instances.STATUS, CalendarContract.Instances.SELF_ATTENDEE_STATUS,
                CalendarContract.Instances.EVENT_ID
        };
        List<ScheduleEvent> entries = new ArrayList<>();
        try (Cursor cursor = resolver.query(uri.build(), columns, null, null, null, request)) {
            if (cursor == null) throw new IllegalStateException("Calendar provider unavailable");
            while (cursor.moveToNext()) {
                long begin = cursor.getLong(0);
                long end = cursor.getLong(1);
                boolean allDay = cursor.getInt(3) != 0;
                if (cursor.getInt(4) != 1 || cursor.getInt(5) == CalendarContract.Events.STATUS_CANCELED
                        || cursor.getInt(6) == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED
                        || !day.contains(begin, end, allDay)) continue;
                String title = cursor.getString(2);
                entries.add(new ScheduleEvent(cursor.getLong(7), begin, end, title == null ? "" : title.trim(), allDay));
            }
        }
        entries.sort(Comparator.comparingLong((ScheduleEvent event) -> event.localTime(event.begin, zone))
                .thenComparingLong(event -> event.localTime(event.end, zone)).reversed()
                .thenComparingLong(event -> event.id));
        return new ArrayList<>(entries.subList(0, Math.min(MAX_EVENTS, entries.size())));
    }

    private static final class ScheduleEvent {
        final long id, begin, end;
        final String title;
        final boolean allDay;

        ScheduleEvent(long id, long begin, long end, String title, boolean allDay) {
            this.id = id;
            this.begin = begin;
            this.end = end;
            this.title = title;
            this.allDay = allDay;
        }

        long localTime(long time, TimeZone zone) {
            if (!allDay) return time;
            Calendar storedDate = Calendar.getInstance(UTC);
            storedDate.setTimeInMillis(time);
            Calendar local = Calendar.getInstance(zone);
            local.clear();
            local.set(storedDate.get(Calendar.YEAR), storedDate.get(Calendar.MONTH), storedDate.get(Calendar.DAY_OF_MONTH));
            return local.getTimeInMillis();
        }
    }

    static final class DayBounds {
        final long localStart, localEnd, utcStart, utcEnd;

        private DayBounds(long localStart, long localEnd, long utcStart, long utcEnd) {
            this.localStart = localStart;
            this.localEnd = localEnd;
            this.utcStart = utcStart;
            this.utcEnd = utcEnd;
        }

        static DayBounds of(long now, TimeZone zone) {
            Calendar local = Calendar.getInstance(zone);
            local.setTimeInMillis(now);
            Calendar utc = Calendar.getInstance(UTC);
            utc.clear();
            utc.set(local.get(Calendar.YEAR), local.get(Calendar.MONTH), local.get(Calendar.DAY_OF_MONTH));
            local.set(Calendar.HOUR_OF_DAY, 0);
            local.set(Calendar.MINUTE, 0);
            local.set(Calendar.SECOND, 0);
            local.set(Calendar.MILLISECOND, 0);
            long localStart = local.getTimeInMillis();
            long utcStart = utc.getTimeInMillis();
            local.add(Calendar.DATE, 1);
            utc.add(Calendar.DATE, 1);
            return new DayBounds(localStart, local.getTimeInMillis(), utcStart, utc.getTimeInMillis());
        }

        boolean contains(long begin, long end, boolean allDay) {
            long start = allDay ? utcStart : localStart;
            long finish = allDay ? utcEnd : localEnd;
            return begin < finish && (end > start || begin >= start);
        }
    }
}
