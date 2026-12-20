package com.fitcommit.app.activities;

import android.app.AlertDialog;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

import com.fitcommit.app.BuildConfig;
import com.fitcommit.app.utils.UiUtils;
import com.fitcommit.app.R;
import com.fitcommit.app.adapters.ChatMessageAdapter;
import com.fitcommit.app.models.ChatMessage;
import com.fitcommit.app.services.ChatService;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class AIChatActivity extends ThemedActivity {
    static final String EXTRA_HISTORY = "history";
    private static final String ROOM = "room";
    private Work work;
    private boolean history;
    private LinearLayout container;
    private EditText draft;
    private TextView status;
    private ScrollView scroll;
    private ChatMessageAdapter adapter;

    // Retain the in-flight request across activity recreation. All UI state updates run on main.
    private static final class Work {
        final ChatService service;
        final ExecutorService executor = Executors.newSingleThreadExecutor();
        final Handler main = new Handler(Looper.getMainLooper());
        List<ChatMessage> messages = new ArrayList<>();
        List<ChatService.Room> rooms = new ArrayList<>();
        Runnable observer;
        volatile long room;
        String pending;
        String restoredDraft;
        boolean busy, ready, consented;
        int error;

        Work(ChatService service, long room) {
            this.service = service;
            this.room = room;
        }

        void notifyView() {
            if (observer != null) observer.run();
        }

        void load(boolean history) {
            if (busy) return;
            busy = true;
            error = 0;
            notifyView();
            executor.execute(() -> {
                try {
                    if (history) {
                        List<ChatService.Room> loaded = service.rooms();
                        main.post(() -> { rooms = loaded; finishLoad(); });
                    } else {
                        List<ChatMessage> loaded = service.messages(room);
                        main.post(() -> { messages = loaded; finishLoad(); });
                    }
                } catch (Exception e) {
                    main.post(() -> failed(e));
                }
            });
        }

        void finishLoad() {
            ready = true;
            busy = false;
            notifyView();
        }

        void send(String text) {
            busy = true;
            error = 0;
            pending = text;
            notifyView();
            executor.execute(() -> {
                try {
                    if (room == 0) room = service.createRoom(text);
                    String answer = service.send(room, text);
                    main.post(() -> {
                        messages.add(new ChatMessage(text, true));
                        messages.add(new ChatMessage(answer, false));
                        pending = null;
                        busy = false;
                        notifyView();
                    });
                } catch (Exception e) {
                    main.post(() -> {
                        restoredDraft = text;
                        pending = null;
                        failed(e);
                    });
                }
            });
        }

        void failed(Exception e) {
            busy = false;
            error = e instanceof ChatService.ChatException
                    ? ((ChatService.ChatException) e).messageResource : R.string.patri_error;
            notifyView();
        }
    }

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        if (!BuildConfig.AI_CHAT_ENABLED) { finish(); return; }
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        setContentView(R.layout.activity_ai_chat);
        ViewCompat.setOnApplyWindowInsetsListener(findViewById(R.id.chatRoot), (view, insets) -> {
            var safe = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.ime()
                    | WindowInsetsCompat.Type.displayCutout());
            view.setPadding(safe.left, safe.top, safe.right, safe.bottom);
            return insets;
        });
        history = getIntent().getBooleanExtra(EXTRA_HISTORY, false);
        adapter = new ChatMessageAdapter(this);
        container = findViewById(R.id.messageContainer);
        scroll = findViewById(R.id.chatScroll);
        draft = findViewById(R.id.messageEditText);
        if (saved == null && getIntent().hasExtra(Intent.EXTRA_TEXT)) {
            draft.setText(getIntent().getStringExtra(Intent.EXTRA_TEXT));
            draft.setSelection(draft.length());
        }
        status = findViewById(R.id.chatStatus);
        ((TextView) findViewById(R.id.chatTitle)).setText(history ? R.string.patri_history : R.string.ui_002);
        findViewById(R.id.chatInputContainer).setVisibility(history ? View.GONE : View.VISIBLE);
        findViewById(R.id.backText).setOnClickListener(v -> finish());
        findViewById(R.id.chatRetry).setOnClickListener(v -> work.load(history));
        findViewById(R.id.sendButton).setOnClickListener(v -> prepareSend());
        draft.setOnEditorActionListener((v, id, event) -> {
            if (id != EditorInfo.IME_ACTION_SEND) return false;
            prepareSend();
            return true;
        });
        work = (Work) getLastNonConfigurationInstance();
        if (work == null) {
            long room = saved == null ? getIntent().getLongExtra(ROOM, 0) : saved.getLong(ROOM);
            work = new Work(new ChatService(this), room);
            work.ready = !history && room == 0;
            if (saved != null) work.restoredDraft = saved.getString("pendingDraft");
        }
    }

    @Override protected void onStart() {
        super.onStart();
        if (work == null) return;
        work.observer = this::render;
        render();
        if (!work.busy && (history || !work.ready)) work.load(history);
    }

    @Override protected void onStop() {
        if (work != null) work.observer = null;
        super.onStop();
    }

    @Override public Object onRetainNonConfigurationInstance() { return work; }

    @Override protected void onSaveInstanceState(Bundle out) {
        super.onSaveInstanceState(out);
        if (work != null) {
            out.putLong(ROOM, work.room);
            out.putString("pendingDraft", work.pending);
        }
    }

    @Override protected void onDestroy() {
        if (work != null && !isChangingConfigurations()) work.executor.shutdown();
        super.onDestroy();
    }

    private void prepareSend() {
        String text = draft.getText().toString().trim();
        if (work.busy || !work.ready || text.isEmpty()) return;
        if (text.length() > 1000) {
            draft.setError(getString(R.string.patri_limit));
            return;
        }
        if (work.consented) { send(text); return; }
        new AlertDialog.Builder(this).setTitle(R.string.ui_002).setMessage(R.string.patri_consent)
                .setNegativeButton(R.string.action_cancel, null)
                .setPositiveButton(R.string.patri_agree, (dialog, which) -> {
                    work.consented = true;
                    send(text);
                }).show();
    }

    private void send(String text) {
        draft.setText("");
        work.send(text);
    }

    private void render() {
        int label = work.error;
        if (work.busy) label = work.pending == null ? R.string.patri_loading : R.string.patri_sending;
        else if (label == 0 && history && work.ready && work.rooms.isEmpty()) label = R.string.patri_empty;
        status.setVisibility(label == 0 ? View.GONE : View.VISIBLE);
        if (label != 0) status.setText(label);
        findViewById(R.id.chatRetry).setVisibility(work.error != 0 && (history || !work.ready) ? View.VISIBLE : View.GONE);
        if (history) {
            container.removeAllViews();
            for (ChatService.Room room : work.rooms) {
                Button button = new Button(this);
                button.setText(room.title);
                button.setAllCaps(false);
                button.setOnClickListener(v -> startActivity(new Intent(this, AIChatActivity.class).putExtra(ROOM, room.id)));
                container.addView(button);
            }
            return;
        }
        boolean canCompose = work.ready && !work.busy;
        draft.setEnabled(canCompose);
        findViewById(R.id.sendButton).setEnabled(canCompose);
        if (work.restoredDraft != null) {
            draft.setText(work.restoredDraft);
            draft.setSelection(draft.length());
            work.restoredDraft = null;
        }
        List<ChatMessage> visible = new ArrayList<>();
        visible.add(new ChatMessage(getString(R.string.ai_greeting), false));
        visible.addAll(work.messages);
        if (work.pending != null) visible.add(new ChatMessage(work.pending, true));
        adapter.bind(container, visible);
        if (canCompose && work.messages.isEmpty() && work.error == 0) {
            addSuggestion(R.string.patri_occasion);
            addSuggestion(R.string.patri_quiz);
        }
        scroll.post(() -> scroll.fullScroll(View.FOCUS_DOWN));
    }

    private void addSuggestion(int title) {
        Button suggestion = new Button(this, null, 0, R.style.FitButton_Secondary);
        suggestion.setTextColor(getColor(R.color.fit_primary_dark));
        suggestion.setMinHeight(UiUtils.dp(this, 50));
        suggestion.setText(title);
        suggestion.setAllCaps(false);
        suggestion.setOnClickListener(v -> {
            draft.setText(title);
            prepareSend();
        });
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.setMarginStart(UiUtils.dp(this, 60));
        params.bottomMargin = UiUtils.dp(this, 8);
        container.addView(suggestion, params);
    }
}
