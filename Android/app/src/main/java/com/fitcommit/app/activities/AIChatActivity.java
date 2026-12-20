package com.fitcommit.app.activities;

import android.app.AlertDialog;
import android.content.Intent;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Bundle;
import android.widget.ImageView;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import com.fitcommit.app.services.BackgroundRemover;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import androidx.recyclerview.widget.RecyclerView;
import androidx.recyclerview.widget.LinearLayoutManager;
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
import com.fitcommit.app.services.PatriHints;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class AIChatActivity extends ThemedActivity {
    static final String EXTRA_HISTORY = "history";
    private static final String ROOM = "room";
    private static final int CAMERA = 501;
    private static final int GALLERY = 502;
    private Work work;
    private boolean history;
    private LinearLayout container;
    private LinearLayout quickReplies;
    private EditText draft;
    private TextView status;
    private RecyclerView scroll;
    private ChatMessageAdapter adapter;

    // Retain the in-flight request across activity recreation. All UI state updates run on main.
    private static final class Work {
        final ChatService service;
        final ExecutorService executor = Executors.newSingleThreadExecutor();
        final Handler main = new Handler(Looper.getMainLooper());
        List<ChatMessage> messages = new ArrayList<>();
        List<ChatService.Room> rooms = new ArrayList<>();
        Runnable observer;
        java.util.function.Consumer<ChatMessage> reviewObserver;
        final java.util.Set<ChatMessage> changedWhileStopped = new java.util.HashSet<>();

        void review(ChatMessage message, ChatMessage.Review action) {
            if (!message.beginReview(action)) return;
            if (reviewObserver != null) reviewObserver.accept(message);
            executor.execute(() -> {
                try {
                    service.review(message.serverId, action);
                    main.post(() -> {
                        message.reviewSaved(action);
                        if (action.report()) message.reviewNotice = R.string.patri_report_done;
                        finishReview(message);
                    });
                } catch (Exception failure) {
                    main.post(() -> {
                        message.reviewFailed(action);
                        message.reviewNotice = failure instanceof ChatService.ChatException e
                                ? e.messageResource : R.string.patri_review_error;
                        finishReview(message);
                    });
                }
            });
        }

        private void finishReview(ChatMessage message) {
            if (reviewObserver != null) reviewObserver.accept(message);
            else changedWhileStopped.add(message);
        }
        volatile long room;
        String pending;
        byte[] photo;
        Bitmap thumbnail;
        boolean loadingPhoto;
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
            byte[] attachment = photo;
            long previous = messages.isEmpty() ? 0 : messages.get(messages.size() - 1).serverId;
            notifyView();
            executor.execute(() -> {
                try {
                    if (room == 0) room = service.createRoom();
                    ChatMessage answer = service.send(room, text, attachment, previous);
                    main.post(() -> {
                        messages.add(new ChatMessage(text, true, attachment));
                        photo = null;
                        thumbnail = null;
                        messages.add(answer);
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
        history = getIntent().getBooleanExtra(EXTRA_HISTORY, false);
        setContentView(history ? R.layout.activity_chat_history : R.layout.activity_ai_chat);
        ViewCompat.setOnApplyWindowInsetsListener(findViewById(R.id.chatRoot), (view, insets) -> {
            var safe = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.ime()
                    | WindowInsetsCompat.Type.displayCutout());
            view.setPadding(safe.left, safe.top, safe.right, safe.bottom);
            return insets;
        });
        container = findViewById(R.id.messageContainer);
        status = findViewById(R.id.chatStatus);
        findViewById(R.id.chatRetry).setOnClickListener(v -> work.load(history));
        if (history) {
            ((TextView) findViewById(R.id.historyTitle)).setText(R.string.patri_history);
            findViewById(R.id.historyBackButton).setOnClickListener(v -> finish());
        } else {
            bindChat(saved);
        }
        work = (Work) getLastNonConfigurationInstance();
        if (work == null) {
            long room = saved == null ? getIntent().getLongExtra(ROOM, 0) : saved.getLong(ROOM);
            work = new Work(new ChatService(this), room);
            work.ready = !history && room == 0;
            if (saved != null) work.restoredDraft = saved.getString("pendingDraft");
        }
    }

    private void bindChat(Bundle saved) {
        adapter = new ChatMessageAdapter(this, (message, action) -> work.review(message, action));
        findViewById(R.id.backText).setOnClickListener(v -> finish());
        scroll = findViewById(R.id.chatScroll);
        scroll.setLayoutManager(new LinearLayoutManager(this));
        scroll.setItemAnimator(null);
        scroll.setAdapter(adapter);
        draft = findViewById(R.id.messageEditText);
        if (saved == null && getIntent().hasExtra(Intent.EXTRA_TEXT)) {
            draft.setText(getIntent().getStringExtra(Intent.EXTRA_TEXT));
            draft.setSelection(draft.length());
        }
        findViewById(R.id.sendButton).setOnClickListener(v -> prepareSend());
        findViewById(R.id.chatPhotoAdd).setOnClickListener(v -> choosePhoto());
        findViewById(R.id.chatPhotoRemove).setOnClickListener(v -> {
            work.photo = null;
            work.thumbnail = null;
            render();
        });
        draft.addTextChangedListener(new android.text.TextWatcher() {
            public void beforeTextChanged(CharSequence text, int start, int count, int after) {}
            public void onTextChanged(CharSequence text, int start, int before, int count) {}
            public void afterTextChanged(android.text.Editable text) {
                if (quickReplies != null) quickReplies.setVisibility(text.length() == 0 ? View.VISIBLE : View.GONE);
            }
        });
        draft.setOnEditorActionListener((v, id, event) -> {
            if (id != EditorInfo.IME_ACTION_SEND) return false;
            prepareSend();
            return true;
        });
    }

    @Override protected void onStart() {
        super.onStart();
        if (work == null) return;
        work.observer = this::render;
        if (!history) work.reviewObserver = adapter::refreshReview;
        render();
        if (!history) {
            for (ChatMessage message : work.changedWhileStopped) adapter.refreshReview(message);
            work.changedWhileStopped.clear();
        }
        if (!work.busy && (history || !work.ready)) work.load(history);
    }

    @Override protected void onStop() {
        if (work != null) { work.observer = null; work.reviewObserver = null; }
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
        if (scroll != null) scroll.setAdapter(null);
        super.onDestroy();
    }

    private void choosePhoto() {
        String[] options = {getString(R.string.chat_photo_camera), getString(R.string.chat_photo_gallery)};
        new AlertDialog.Builder(this).setItems(options, (dialog, index) -> {
            if (index == 0) {
                startActivityForResult(new Intent(this, ClothingCameraActivity.class)
                        .putExtra("chatPhoto", true), CAMERA);
            } else {
                Intent pick = new Intent(Intent.ACTION_GET_CONTENT).setType("image/*")
                        .addCategory(Intent.CATEGORY_OPENABLE);
                try {
                    startActivityForResult(pick, GALLERY);
                } catch (android.content.ActivityNotFoundException e) {
                    UiUtils.toast(this, getString(R.string.chat_photo_error));
                }
            }
        }).show();
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (result != RESULT_OK || data == null || (request != CAMERA && request != GALLERY)) return;
        String path = request == CAMERA ? data.getStringExtra(ClothingCameraActivity.EXTRA_CAPTURED_IMAGE_PATH) : null;
        Uri uri = request == GALLERY ? data.getData() : null;
        Work state = work;
        state.loadingPhoto = true;
        state.error = 0;
        state.notifyView();
        android.content.Context app = getApplicationContext();
        state.executor.execute(() -> {
            File file = null;
            try {
                if (path != null) {
                    file = new File(path);
                } else {
                    file = File.createTempFile("patri-", ".jpg", app.getCacheDir());
                    try (InputStream input = app.getContentResolver().openInputStream(uri);
                         FileOutputStream output = new FileOutputStream(file)) {
                        byte[] buffer = new byte[16384];
                        int count;
                        while ((count = input.read(buffer)) != -1) {
                            if (output.getChannel().position() + count > 40L * 1024 * 1024) throw new java.io.IOException();
                            output.write(buffer, 0, count);
                        }
                    }
                }
                Bitmap image = BackgroundRemover.loadOrientedBitmap(file.getPath(), 768);
                ByteArrayOutputStream output = new ByteArrayOutputStream();
                if (!image.compress(Bitmap.CompressFormat.JPEG, 78, output) || output.size() > 525000) {
                    image.recycle();
                    throw new java.io.IOException();
                }
                byte[] bytes = output.toByteArray();
                float scale = Math.min(1f, 360f / Math.max(image.getWidth(), image.getHeight()));
                Bitmap thumb = Bitmap.createScaledBitmap(image, Math.max(1, Math.round(image.getWidth() * scale)),
                        Math.max(1, Math.round(image.getHeight() * scale)), true);
                if (thumb != image) image.recycle();
                state.main.post(() -> {
                    state.photo = bytes;
                    state.thumbnail = thumb;
                    state.loadingPhoto = false;
                    state.notifyView();
                });
            } catch (Exception e) {
                state.main.post(() -> {
                    state.loadingPhoto = false;
                    state.error = R.string.chat_photo_error;
                    state.notifyView();
                });
            } finally {
                if (file != null) file.delete();
            }
        });
    }

    private void prepareSend() {
        String input = draft.getText().toString().trim();
        String text = input.isEmpty() && work.photo != null ? getString(R.string.chat_photo_prompt) : input;
        if (work.loadingPhoto) return;
        if (work.busy || !work.ready || text.isEmpty()) return;
        if (text.length() > 1000) {
            draft.setError(getString(R.string.patri_limit));
            return;
        }
        if (work.consented && work.photo == null) { send(text); return; }
        new AlertDialog.Builder(this).setTitle(R.string.ui_002).setMessage(work.photo == null ? R.string.patri_consent : R.string.chat_photo_consent)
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
                View row = getLayoutInflater().inflate(R.layout.item_history_entry, container, false);
                ((ImageView) row.findViewById(R.id.historyItemIcon)).setImageResource(R.drawable.ic_history_message);
                TextView title = row.findViewById(R.id.historyItemTitle);
                title.setText(room.title);
                title.setMaxLines(2);
                title.setEllipsize(android.text.TextUtils.TruncateAt.END);
                row.findViewById(R.id.historyItemSubtitle).setVisibility(View.GONE);
                row.setOnClickListener(v -> startActivity(new Intent(this, AIChatActivity.class).putExtra(ROOM, room.id)));
                container.addView(row);
            }
            return;
        }
        boolean canCompose = work.ready && !work.busy && !work.loadingPhoto;
        findViewById(R.id.chatPhotoAdd).setEnabled(canCompose);
        findViewById(R.id.chatPhotoPreview).setVisibility(work.photo != null && canCompose ? View.VISIBLE : View.GONE);
        ((ImageView) findViewById(R.id.chatPhotoImage)).setImageBitmap(work.thumbnail);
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
        if (work.pending != null) visible.add(new ChatMessage(work.pending, true, work.photo));
        quickReplies = null;
        if (canCompose && work.photo == null && work.error == 0) {
            boolean welcome = work.messages.isEmpty();
            List<String> options = welcome ? PatriHints.suggestions(this)
                    : work.messages.get(work.messages.size() - 1).choices;
            if (!options.isEmpty()) showChoices(options, welcome);
        }
        adapter.submit(visible, quickReplies);
        scroll.scrollToPosition(visible.size() - 1);
    }

    private void showChoices(List<String> options, boolean welcome) {
        quickReplies = new LinearLayout(this);
        quickReplies.setOrientation(LinearLayout.VERTICAL);
        quickReplies.setVisibility(draft.length() == 0 ? View.VISIBLE : View.GONE);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.setMarginStart(UiUtils.dp(this, welcome ? 60 : 50));
        quickReplies.setLayoutParams(params);
        int columns = welcome || getResources().getConfiguration().fontScale > 1.25f ? 1 : 2;
        for (int i = 0; i < options.size(); i += columns) {
            LinearLayout row = new LinearLayout(this);
            quickReplies.addView(row);
            for (int j = i; j < Math.min(options.size(), i + columns); j++) {
                String title = options.get(j);
                Button button = new Button(this, null, 0, R.style.FitButton_Secondary);
                button.setTextColor(getColor(R.color.fit_primary_dark));
                button.setMinHeight(UiUtils.dp(this, 50));
                button.setAllCaps(false);
                button.setText(title);
                button.setOnClickListener(v -> {
                    if (draft.length() != 0 || work.busy || work.photo != null) return;
                    draft.setText(title);
                    prepareSend();
                });
                LinearLayout.LayoutParams cell = new LinearLayout.LayoutParams(0,
                        LinearLayout.LayoutParams.WRAP_CONTENT, 1);
                if (j > i) cell.setMarginStart(UiUtils.dp(this, 8));
                cell.bottomMargin = UiUtils.dp(this, 8);
                row.addView(button, cell);
            }
        }
    }
}
