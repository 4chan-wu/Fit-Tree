package com.fitcommit.app.activities;

import android.app.AlertDialog;
import android.graphics.Bitmap;
import android.os.Bundle;
import android.view.View;
import android.widget.ArrayAdapter;
import android.content.Intent;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.Spinner;
import android.widget.TextView;

import com.fitcommit.app.R;
import com.fitcommit.app.models.AnalysisResult;
import com.fitcommit.app.services.ApiClient;
import com.fitcommit.app.services.BackgroundRemover;
import com.fitcommit.app.models.ClosetItem;
import com.fitcommit.app.models.Wardrobe;
import com.fitcommit.app.services.ClothesBackendService;
import com.fitcommit.app.services.ClothingStorage;
import com.fitcommit.app.services.TokenManager;
import com.fitcommit.app.services.FashionAiService;
import com.fitcommit.app.utils.UiUtils;
import com.fitcommit.app.utils.GarmentColors;
import com.fitcommit.app.views.ClothingChoices;
import com.fitcommit.app.services.PreviewImages;

import java.io.File;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;

/**
 * CLIP/FashionCLIP 분석 결과를 확정 전 확인하고 수정하는 화면입니다.
 */
public class AnalysisResultActivity extends ThemedComponentActivity {
    public static final String EXTRA_IMAGE_PATH = "imagePath";
    public static final String EXTRA_ORIGINAL_IMAGE_PATH = "originalImagePath";
    public static final String EXTRA_CREATED_AT = "createdAt";
    public static final String EXTRA_ORIGINAL_STORAGE_PATH = "originalStoragePath";
    public static final String EXTRA_CUTOUT_STORAGE_PATH = "cutoutStoragePath";
    public static final String EXTRA_BACKGROUND_REMOVED = "backgroundRemoved";
    public static final String EXTRA_CATEGORY_HINT = "categoryHint";
    public static final String EXTRA_EDIT_MODE = "editMode";
    public static final String EXTRA_LOCAL_ID = "localId";
    public static final String EXTRA_REMOTE_ID = "remoteId";
    public static final String EXTRA_NAME = "name";
    public static final String EXTRA_COLOR = "color";
    public static final String EXTRA_SEASON = "season";
    public static final String EXTRA_NOTE = "note";
    public static final String EXTRA_WARDROBE_ID = "wardrobeId";

    private static final String[] CATEGORIES = {"top", "bottom", "outer", "shoes", "hat", "bag", "dress", "accessory"};
    private ClothingChoices choices;
    private ActivityResultLauncher<Intent> photoLauncher;
    private Bundle restored;
    private String wardrobeMessage = "";
    private boolean changingPhoto;
    private final FashionAiService fashionAiService = new FashionAiService();
    private ClothesBackendService clothesBackendService;

    private String imagePath;
    private String originalImagePath;
    private boolean backgroundRemoved;
    private String categoryHint;
    private String localItemId;
    private String serverClothingId;
    private String selectedWardrobeId = "";
    private final List<Wardrobe> wardrobes = new ArrayList<>();
    private AnalysisResult result;
    private boolean detailsVisible;
    private boolean wardrobesReady;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_analysis_result);
        clothesBackendService = new ClothesBackendService(this);
        choices = new ClothingChoices(this, () -> {
            ((EditText) findViewById(R.id.subcategoryEditText)).setText("");
            updateTypeFields();
        });
        restored = savedInstanceState;
        photoLauncher = registerForActivityResult(new ActivityResultContracts.StartActivityForResult(), response -> {
            if (response.getResultCode() == RESULT_OK && response.getData() != null) {
                replacePhoto(response.getData());
            }
        });

        imagePath = getIntent().getStringExtra(EXTRA_IMAGE_PATH);
        originalImagePath = valueOrDefault(
                getIntent().getStringExtra(EXTRA_ORIGINAL_IMAGE_PATH),
                imagePath
        );
        backgroundRemoved = getIntent().hasExtra(EXTRA_BACKGROUND_REMOVED)
                ? getIntent().getBooleanExtra(EXTRA_BACKGROUND_REMOVED, false)
                : imagePath != null && originalImagePath != null && !imagePath.equals(originalImagePath);
        categoryHint = valueOrDefault(getIntent().getStringExtra(EXTRA_CATEGORY_HINT), "top");
        localItemId = getIntent().getStringExtra(EXTRA_LOCAL_ID);
        serverClothingId = getIntent().getStringExtra(EXTRA_REMOTE_ID);
        selectedWardrobeId = valueOrDefault(getIntent().getStringExtra(EXTRA_WARDROBE_ID), "");
        if (localItemId == null || localItemId.trim().isEmpty()) {
            localItemId = java.util.UUID.randomUUID().toString();
        }

        if (restored != null) {
            imagePath = restored.getString(EXTRA_IMAGE_PATH, imagePath);
            originalImagePath = restored.getString(EXTRA_ORIGINAL_IMAGE_PATH, originalImagePath);
            backgroundRemoved = restored.getBoolean(EXTRA_BACKGROUND_REMOVED, backgroundRemoved);
            selectedWardrobeId = restored.getString(EXTRA_WARDROBE_ID, selectedWardrobeId);
            localItemId = restored.getString(EXTRA_LOCAL_ID, localItemId);
        }
        findViewById(R.id.resultBackText).setOnClickListener(v -> finish());
        ImageView preview = findViewById(R.id.resultPreviewImage);
        boolean editing = getIntent().getBooleanExtra(EXTRA_EDIT_MODE, false);
        findViewById(R.id.entryHelp).setVisibility(editing ? View.GONE : View.VISIBLE);
        View change = findViewById(R.id.changePhotoButton);
        if (editing || ApiClient.ENABLE_AI_ANALYSIS) change.setVisibility(View.GONE);
        change.setOnClickListener(v -> photoLauncher.launch(new Intent(this, AddClothingActivity.class)
                .putExtra(AddClothingActivity.EXTRA_RETURN_PHOTO, true)));
        setupStaticForm();
        loadWardrobes();
        String accountId = new TokenManager(this).getUserId();
        String local = imagePath;
        String cutout = getIntent().getStringExtra(EXTRA_CUTOUT_STORAGE_PATH);
        String original = getIntent().getStringExtra(EXTRA_ORIGINAL_STORAGE_PATH);
        String savedColor = getIntent().getStringExtra(EXTRA_COLOR);
        // Existing metadata is immediately editable, even if the remote photo is offline.
        boolean needsSample = !editing || savedColor == null || savedColor.trim().isEmpty();
        if (needsSample) setLoading(true, "");
        else setupEditMode();
        com.fitcommit.app.services.PreviewImages.execute(() -> {
            if (isFinishing() || isDestroyed()) return;
            String path = editing ? clothesBackendService.resolvePhoto(local, cutout, original) : local;
            GarmentColors sample = needsSample ? sampleColors(path, backgroundRemoved) : null;
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()
                        || !java.util.Objects.equals(accountId, new TokenManager(this).getUserId())) return;
                if (changingPhoto || !java.util.Objects.equals(imagePath, local)) return;
                sampledColor = sample == null ? savedColor : sample.main;
                if (!editing && sample != null) choices.setAccent(sample.accent);
                if (path != null && !path.isEmpty()) {
                    imagePath = path;
                    com.fitcommit.app.services.PreviewImages.show(preview, null, path);
                }
                if (editing) {
                    if (needsSample) setupEditMode();
                } else {
                    if (ApiClient.ENABLE_AI_ANALYSIS) saveLocalPendingItem();
                    registerClothing();
                }
            });
        });
    }

    private String sampledColor = "gray";

    private void updateTypeFields() {
        findViewById(R.id.typeFields).setVisibility(choices.category().isEmpty() ? View.GONE : View.VISIBLE);
        findViewById(R.id.pickSubtype).setVisibility(choices.typeOptions() == 0 ? View.GONE : View.VISIBLE);
    }

    private void setupStaticForm() {
        findViewById(R.id.typeFields).setVisibility(View.GONE);
        findViewById(R.id.pickSubtype).setOnClickListener(v -> {
            String[] options = getResources().getStringArray(choices.typeOptions());
            new AlertDialog.Builder(this).setTitle(R.string.entry_subtype)
                    .setItems(options, (dialog, index) ->
                            ((EditText) findViewById(R.id.subcategoryEditText)).setText(options[index]))
                    .show();
        });
        findViewById(R.id.clothingNameEditText).setEnabled(false);
        findViewById(R.id.editResultButton).setOnClickListener(v -> {
            setDetailsVisible(!detailsVisible);
            if (detailsVisible) {
                android.widget.ScrollView scroll = findViewById(R.id.entryScroll);
                View details = findViewById(R.id.detailsContainer);
                details.addOnLayoutChangeListener(new View.OnLayoutChangeListener() {
                    @Override public void onLayoutChange(View view, int l, int t, int r, int b,
                                                         int oldL, int oldT, int oldR, int oldB) {
                        view.removeOnLayoutChangeListener(this);
                        scroll.post(() -> scroll.smoothScrollTo(0, scroll.getChildAt(0).getHeight()));
                    }
                });
            }
        });
        findViewById(R.id.saveResultButton).setOnClickListener(v -> saveConfirmedResult());
        findViewById(R.id.deleteResultButton).setOnClickListener(v -> confirmDeleteClothing());
        Spinner wardrobeSpinner = findViewById(R.id.wardrobeSpinner);
        ArrayAdapter<String> wardrobeAdapter = new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, new String[]{getString(R.string.wardrobe_loading)});
        wardrobeSpinner.setAdapter(wardrobeAdapter);
        wardrobeSpinner.setEnabled(false);
        wardrobeSpinner.setOnItemSelectedListener(new android.widget.AdapterView.OnItemSelectedListener() {
            @Override
            public void onItemSelected(android.widget.AdapterView<?> parent, View view, int position, long id) {
                if (wardrobes.isEmpty() || position < 0 || position >= wardrobes.size()) {
                    return;
                }
                selectedWardrobeId = wardrobes.get(position).id;
            }

            @Override
            public void onNothingSelected(android.widget.AdapterView<?> parent) {
            }
        });
    }

    private void loadWardrobes() {
        if (!clothesBackendService.isConfigured()) {
            wardrobesReady = true;
            Spinner spinner = findViewById(R.id.wardrobeSpinner);
            spinner.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, new String[]{getString(R.string.save_on_device)}));
            spinner.setEnabled(false);
            return;
        }
        new Thread(() -> {
            try {
                List<Wardrobe> fetched = clothesBackendService.fetchWardrobeModels();
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    wardrobes.clear();
                    wardrobes.addAll(fetched);
                    List<String> labels = new ArrayList<>();
                    int selectedIndex = 0;
                    for (int i = 0; i < wardrobes.size(); i++) {
                        Wardrobe wardrobe = wardrobes.get(i);
                        labels.add(wardrobe.isDefault ? getString(R.string.default_suffix, wardrobe.name) : wardrobe.name);
                        if (!selectedWardrobeId.trim().isEmpty() && selectedWardrobeId.equals(wardrobe.id)) {
                            selectedIndex = i;
                        } else if (selectedWardrobeId.trim().isEmpty() && wardrobe.isDefault) {
                            selectedIndex = i;
                            selectedWardrobeId = wardrobe.id;
                        }
                    }
                    Spinner spinner = findViewById(R.id.wardrobeSpinner);
                    if (labels.isEmpty()) {
                        spinner.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, new String[]{getString(R.string.no_available_wardrobe)}));
                        spinner.setEnabled(false);
                        wardrobesReady = false;
                        wardrobeMessage = getString(R.string.create_wardrobe_first);
                        setLoading(false, "");
                    } else {
                        spinner.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, labels));
                        spinner.setSelection(selectedIndex);
                        spinner.setEnabled(true);
                        wardrobesReady = true;
                        setLoading(false, "");
                    }
                });
            } catch (Exception error) {
                System.out.println("[AnalysisResultActivity] Backend wardrobes fetch failed: " + error.getMessage());
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    wardrobesReady = false;
                    wardrobeMessage = getString(R.string.wardrobe_load_failed_retry);
                    setLoading(false, "");
                });
            }
        }).start();
    }

    private void setupEditMode() {
        ((TextView) findViewById(R.id.resultHeading)).setText(R.string.edit_clothing_title);
        String savedColor = getIntent().getStringExtra(EXTRA_COLOR);
        result = new AnalysisResult(
                categoryHint,
                "",
                savedColor == null || savedColor.trim().isEmpty() ? sampledColor : savedColor,
                valueOrDefault(getIntent().getStringExtra(EXTRA_SEASON), ""),
                new String[0],
                0,
                "manual",
                ""
        );
        bindResult(result);
        ((EditText) findViewById(R.id.clothingNameEditText)).setText(
                displayNameOrDefault(getIntent().getStringExtra(EXTRA_NAME), categoryHint)
        );
        String note = getIntent().getStringExtra(EXTRA_NOTE);
        if (note != null) {
            if (note.contains("subcategory=")) {
                ((EditText) findViewById(R.id.subcategoryEditText)).setText(extractNoteValue(note, "subcategory"));
            }
            if (note.contains("style_tags=")) {
                ((EditText) findViewById(R.id.styleTagsEditText)).setText(extractNoteValue(note, "style_tags"));
            }
        }
        setDetailsVisible(true);
        restoreDraft();
        findViewById(R.id.deleteResultButton).setVisibility(View.VISIBLE);
        setLoading(false, "");
    }

    private void confirmDeleteClothing() {
        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle(R.string.delete_item_title)
                .setMessage(R.string.delete_item_message)
                .setNegativeButton(R.string.action_cancel, null)
                .setPositiveButton(R.string.action_delete, (prompt, which) -> deleteClothing())
                .create();
        dialog.setOnShowListener(ignored -> dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setTextColor(getColor(R.color.fit_danger)));
        dialog.show();
    }

    private void deleteClothing() {
        boolean hasRemoteId = serverClothingId != null && !serverClothingId.trim().isEmpty();
        if (!hasRemoteId) {
            ClothingStorage.moveToTrash(this, localItemId, serverClothingId);
            UiUtils.toast(this, getString(R.string.item_deleted));
            finish();
            return;
        }
        if (!clothesBackendService.isConfigured()) {
            UiUtils.toast(this, getString(R.string.delete_requires_server));
            return;
        }
        setLoading(true, getString(R.string.item_deleting));
        new Thread(() -> {
            try {
                clothesBackendService.deleteClothing(serverClothingId);
                ClothingStorage.moveToTrash(this, localItemId, serverClothingId);
                runOnUiThread(() -> {
                    UiUtils.toast(this, getString(R.string.item_deleted));
                    finish();
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    setLoading(false, getString(R.string.delete_retry));
                    UiUtils.toast(this, getString(R.string.item_delete_failed, error.getMessage()));
                });
            }
        }).start();
    }

    private void deleteLocalImage(String path) {
        if (path == null || path.trim().isEmpty()) return;
        try {
            File file = new File(path);
            String appFilesPath = getFilesDir().getCanonicalPath() + File.separator;
            if (file.getCanonicalPath().startsWith(appFilesPath) && file.exists() && !file.delete()) {
                System.out.println("[AnalysisResultActivity] Local image cleanup failed: " + path);
            }
        } catch (Exception error) {
            System.out.println("[AnalysisResultActivity] Local image cleanup failed: " + error.getMessage());
        }
    }

    private void registerClothing() {
        if (!ApiClient.ENABLE_AI_ANALYSIS) {
            result = AnalysisResult.fallback(categoryHint);
            bindResult(result);
            restoreDraft();
            setLoading(false, "");
            return;
        }
        setLoading(true, getString(R.string.backend_saving_first));

        new Thread(() -> {
            try {
                if (imagePath == null || imagePath.trim().isEmpty()) {
                    throw new IllegalStateException(getString(R.string.image_missing));
                }
                ensurePendingClothingRow();

                System.out.println("[AnalysisResultActivity] AI analysis attempt started");
                AnalysisResult analyzed = fashionAiService.analyze(new File(imagePath), categoryHint);
                System.out.println("[AnalysisResultActivity] AI analysis succeeded");
                updateAnalysisCompleted(analyzed);
                runOnUiThread(() -> {
                    result = analyzed;
                    bindResult(analyzed);
                    setLoading(false, "");
                });
            } catch (Exception error) {
                System.out.println("[AnalysisResultActivity] AI analysis failed: " + error.getMessage());
                updateAnalysisFailed(error.getMessage());
                runOnUiThread(() -> {
                    result = AnalysisResult.fallback(categoryHint);
                    bindResult(result);
                    setLoading(false, getString(R.string.analysis_failed_saved));
                });
            }
        }).start();
    }

    private void bindResult(AnalysisResult result) {
        String color = "fallback".equals(result.method) ? sampledColor : valueOrDefault(result.mainColor, sampledColor);
        boolean newManualEntry = !ApiClient.ENABLE_AI_ANALYSIS && !getIntent().getBooleanExtra(EXTRA_EDIT_MODE, false);
        choices.bind(newManualEntry ? "" : result.mainCategory, color, false, newManualEntry ? "" : result.season);
        updateTypeFields();
        ((EditText) findViewById(R.id.subcategoryEditText)).setText(result.subcategory);
        ((EditText) findViewById(R.id.styleTagsEditText)).setText(joinTags(result.styleTags));
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putString(EXTRA_WARDROBE_ID, selectedWardrobeId);
        state.putString(EXTRA_IMAGE_PATH, imagePath);
        state.putString(EXTRA_ORIGINAL_IMAGE_PATH, originalImagePath);
        state.putBoolean(EXTRA_BACKGROUND_REMOVED, backgroundRemoved);
        state.putString(EXTRA_LOCAL_ID, localItemId);
        if (result == null) return;
        state.putBoolean("details", detailsVisible);
        state.putString(EXTRA_CATEGORY_HINT, choices.category());
        state.putString(EXTRA_COLOR, choices.color());
        state.putBoolean("manualColor", choices.manualColor());
        state.putString(EXTRA_SEASON, choices.season());
        state.putString(EXTRA_NAME, textOf(R.id.clothingNameEditText));
        state.putString("subtype", textOf(R.id.subcategoryEditText));
        state.putString("tags", textOf(R.id.styleTagsEditText));
    }

    private String textOf(int id) {
        return ((EditText) findViewById(id)).getText().toString();
    }

    private void restoreDraft() {
        if (restored == null || !restored.containsKey(EXTRA_COLOR)) return;
        choices.bind(restored.getString(EXTRA_CATEGORY_HINT), restored.getString(EXTRA_COLOR),
                restored.getBoolean("manualColor"), restored.getString(EXTRA_SEASON));
        updateTypeFields();
        ((EditText) findViewById(R.id.clothingNameEditText)).setText(restored.getString(EXTRA_NAME));
        ((EditText) findViewById(R.id.subcategoryEditText)).setText(restored.getString("subtype"));
        ((EditText) findViewById(R.id.styleTagsEditText)).setText(restored.getString("tags"));
        setDetailsVisible(restored.getBoolean("details"));
        restored = null;
    }

    private void replacePhoto(Intent photo) {
        String path = photo.getStringExtra(EXTRA_IMAGE_PATH);
        if (path == null || path.isEmpty()) return;
        changingPhoto = true;
        setLoading(true, getString(R.string.source_preparing));
        String account = new TokenManager(this).getUserId();
        PreviewImages.execute(() -> {
            boolean cutout = photo.getBooleanExtra(EXTRA_BACKGROUND_REMOVED, false);
            GarmentColors sample = sampleColors(path, cutout);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                if (!java.util.Objects.equals(account, new TokenManager(this).getUserId())) {
                    finish();
                    return;
                }
                imagePath = path;
                originalImagePath = valueOrDefault(photo.getStringExtra(EXTRA_ORIGINAL_IMAGE_PATH), path);
                backgroundRemoved = cutout;
                PreviewImages.show(findViewById(R.id.resultPreviewImage), null, path);
                sampledColor = sample.main;
                choices.setAccent(sample.accent);
                if (result == null) {
                    result = AnalysisResult.fallback(categoryHint);
                    bindResult(result);
                    restoreDraft();
                }
                choices.updateSample(sample.main);
                changingPhoto = false;
                setLoading(false, "");
            });
        });
    }

    private void setDetailsVisible(boolean visible) {
        detailsVisible = visible;
        findViewById(R.id.detailsContainer).setVisibility(visible ? View.VISIBLE : View.GONE);
        ((android.widget.Button) findViewById(R.id.editResultButton)).setText(
                visible ? getString(R.string.analysis_hide_details) : getString(R.string.entry_details)
        );
    }

    private void saveConfirmedResult() {
        if (clothesBackendService.isConfigured() && selectedWardrobeId.trim().isEmpty()) {
            UiUtils.toast(this, getString(R.string.select_wardrobe));
            return;
        }
        String category = choices.category();
        String enteredName = textOf(R.id.clothingNameEditText).trim();
        String subcategory = textOf(R.id.subcategoryEditText).trim();
        boolean editing = getIntent().getBooleanExtra(EXTRA_EDIT_MODE, false);
        int missing = choices.missingField(subcategory);
        if (!editing && missing != 0) {
            UiUtils.toast(this, getString(missing));
            View field = findViewById(missing == R.string.entry_missing_category ? R.id.categoryGrid
                    : missing == R.string.entry_missing_name ? R.id.clothingNameEditText
                    : missing == R.string.entry_missing_type ? R.id.subcategoryEditText
                    : missing == R.string.entry_missing_season ? R.id.seasonGroup : R.id.colorGrid);
            if (field instanceof EditText) field.requestFocus();
            field.requestRectangleOnScreen(new android.graphics.Rect(0, 0, field.getWidth(), field.getHeight()));
            return;
        }
        String name = enteredName.isEmpty() || (editing && isGeneratedDefaultName(enteredName))
                ? valueOrDefault(subcategory, defaultNameFor(category)) : enteredName;
        String color = choices.color();
        String styleTags = textOf(R.id.styleTagsEditText).trim().replace('，', ',').replace('#', ',');
        String season = choices.season();

        saveLocally(name, category, subcategory, color, season, styleTags, false);

        if (clothesBackendService.isConfigured()) {
            setLoading(true, backgroundRemoved
                    ? getString(R.string.saving_original_and_cutout)
                    : getString(R.string.saving_original));
            new Thread(() -> {
                try {
                    if (serverClothingId == null || serverClothingId.trim().isEmpty()) {
                        org.json.JSONObject row = clothesBackendService.createCompleted(
                                name,
                                category,
                                subcategory,
                                color,
                                season,
                                styleTags,
                                originalImagePath,
                                backgroundRemoved ? imagePath : null,
                                result,
                                selectedWardrobeId
                        );
                        Object id = row.opt("id");
                        serverClothingId = id == null ? null : String.valueOf(id);
                    } else {
                        clothesBackendService.updateCompleted(serverClothingId, name, category, subcategory, color, season, styleTags, imagePath, result, selectedWardrobeId);
                    }
                    ClothingStorage.updateSync(this, localItemId, serverClothingId, "synced", "");
                    runOnUiThread(() -> {
                        UiUtils.toast(this, getString(R.string.server_item_saved));
                        finish();
                    });
                } catch (Exception error) {
                    runOnUiThread(() -> {
                        System.out.println("[AnalysisResultActivity] Backend save failed, local item retained: " + error.getMessage());
                        ClothingStorage.updateSync(this, localItemId, serverClothingId, "sync_failed", error.getMessage());
                        UiUtils.toast(this, getString(R.string.server_save_local_fallback));
                        finish();
                    });
                }
            }).start();
            return;
        }

        UiUtils.toast(this, getString(R.string.saved_on_device));
        finish();
    }

    private String extractNoteValue(String note, String key) {
        for (String part : note.split(";")) {
            String trimmed = part.trim();
            if (trimmed.startsWith(key + "=")) {
                return trimmed.substring((key + "=").length()).trim();
            }
        }
        return "";
    }

    private void saveLocally(
            String name,
            String category,
            String subcategory,
            String color,
            String season,
            String styleTags,
            boolean finishAfterSave
    ) {
        String note = "subcategory=" + subcategory + "; style_tags=" + styleTags;
        ClosetItem current = ClothingStorage.findByLocalId(this, localItemId);
        String syncStatus = current == null ? "local_only" : current.syncStatus;
        String syncError = current == null ? "" : current.syncError;
        if (serverClothingId != null && !serverClothingId.trim().isEmpty()) {
            syncStatus = "synced";
            syncError = "";
        }
        boolean manualEntry = !ApiClient.ENABLE_AI_ANALYSIS;
        ClothingStorage.saveOrReplace(this, new ClosetItem(
                localItemId,
                serverClothingId,
                selectedWardrobeId,
                name,
                category,
                color,
                season,
                note,
                imagePath,
                manualEntry ? "completed" : result == null ? "pending" : result.confidence > 0 ? "completed" : "failed",
                result == null ? "" : "",
                !manualEntry && (result == null || result.confidence <= 0),
                syncStatus,
                syncError,
                current == null ? getIntent().getLongExtra(EXTRA_CREATED_AT, System.currentTimeMillis()) : current.createdAt,
                getIntent().getStringExtra(EXTRA_ORIGINAL_STORAGE_PATH),
                getIntent().getStringExtra(EXTRA_CUTOUT_STORAGE_PATH)
        ));
        if (finishAfterSave) {
            UiUtils.toast(this, getString(R.string.confirmed_info_saved));
            finish();
        }
    }

    private void saveLocalPendingItem() {
        ClosetItem item = new ClosetItem(
                java.util.UUID.randomUUID().toString(),
                "",
                selectedWardrobeId,
                defaultNameFor(categoryHint),
                categoryHint,
                sampledColor,
                getString(R.string.analysis_pending),
                "created_before_ai_analysis",
                imagePath,
                "pending",
                "",
                true,
                "pending_sync",
                "",
                System.currentTimeMillis()
        );
        localItemId = item.localId;
        ClothingStorage.saveOrReplace(this, item);
        System.out.println("[AnalysisResultActivity] Local pending item saved id=" + localItemId);
    }

    private void ensurePendingClothingRow() {
        if (serverClothingId != null && !serverClothingId.trim().isEmpty()) {
            return;
        }
        if (!clothesBackendService.isConfigured()) {
            System.out.println("[AnalysisResultActivity] Backend save skipped: Backend config missing");
            ClothingStorage.updateSync(this, localItemId, "", "local_only", "");
            return;
        }
        try {
            System.out.println("[AnalysisResultActivity] Backend /clothes request started");
            org.json.JSONObject row = clothesBackendService.createPending(
                    categoryHint,
                    originalImagePath,
                    backgroundRemoved ? imagePath : null,
                    selectedWardrobeId
            );
            Object id = row.opt("id");
            serverClothingId = id == null ? null : String.valueOf(id);
            selectedWardrobeId = row.optString("wardrobe_id", selectedWardrobeId);
            ClothingStorage.updateSync(this, localItemId, serverClothingId, "synced", "");
            System.out.println("[AnalysisResultActivity] Backend save succeeded id=" + serverClothingId);
        } catch (Exception error) {
            ClothingStorage.updateSync(this, localItemId, "", "sync_failed", error.getMessage());
            System.out.println("[AnalysisResultActivity] Backend save failed, local item retained: " + error.getMessage());
        }
    }

    private void updateLocalAnalysisCompleted(AnalysisResult analyzed) {
        ClosetItem current = ClothingStorage.findByLocalId(this, localItemId);
        String syncStatus = current == null ? "local_only" : current.syncStatus;
        String syncError = current == null ? "" : current.syncError;
        if (serverClothingId != null && !serverClothingId.trim().isEmpty()) {
            syncStatus = "synced";
            syncError = "";
        }
        ClothingStorage.updateAnalysis(this, localItemId, new ClosetItem(
                localItemId,
                serverClothingId,
                selectedWardrobeId,
                analyzed.subcategory == null || analyzed.subcategory.isEmpty() ? analyzed.mainCategory : analyzed.subcategory,
                analyzed.mainCategory,
                analyzed.mainColor,
                analyzed.season,
                "analysis_method=" + analyzed.method,
                imagePath,
                "completed",
                "",
                false,
                syncStatus,
                syncError,
                System.currentTimeMillis()
        ));
    }

    private void updateLocalAnalysisFailed(String message) {
        ClosetItem current = ClothingStorage.findByLocalId(this, localItemId);
        String syncStatus = current == null ? "local_only" : current.syncStatus;
        String syncError = current == null ? "" : current.syncError;
        ClothingStorage.updateAnalysis(this, localItemId, new ClosetItem(
                localItemId,
                serverClothingId,
                selectedWardrobeId,
                defaultNameFor(categoryHint),
                categoryHint,
                "#CCCCCC",
                getString(R.string.analysis_failed),
                "retry_available=true",
                imagePath,
                "failed",
                message == null ? "AI analysis failed" : message,
                true,
                syncStatus,
                syncError,
                System.currentTimeMillis()
        ));
    }

    private static GarmentColors sampleColors(String path, boolean cutout) {
        try {
            Bitmap bitmap = BackgroundRemover.loadOrientedBitmap(path, 128);
            try {
                int width = bitmap.getWidth(), height = bitmap.getHeight();
                int[] pixels = new int[width * height];
                bitmap.getPixels(pixels, 0, width, 0, 0, width, height);
                return GarmentColors.sample(pixels, width, height, cutout);
            } finally {
                bitmap.recycle();
            }
        } catch (Exception ignored) {
            return GarmentColors.DEFAULT;
        }
    }

    private void updateAnalysisCompleted(AnalysisResult analyzed) {
        updateLocalAnalysisCompleted(analyzed);
        if (serverClothingId == null || serverClothingId.trim().isEmpty()) {
            return;
        }
        try {
            clothesBackendService.updateCompleted(
                    serverClothingId,
                    null,
                    analyzed.mainCategory,
                    analyzed.subcategory,
                    analyzed.mainColor,
                    analyzed.season,
                    joinTags(analyzed.styleTags),
                    imagePath,
                    analyzed,
                    selectedWardrobeId
            );
        } catch (Exception error) {
            System.out.println("[AnalysisResultActivity] Failed to mark completed: " + error.getMessage());
        }
    }

    private void updateAnalysisFailed(String message) {
        updateLocalAnalysisFailed(message);
        if (serverClothingId == null || serverClothingId.trim().isEmpty()) {
            return;
        }
        try {
            clothesBackendService.updateFailed(serverClothingId, imagePath, message);
        } catch (Exception updateError) {
            System.out.println("[AnalysisResultActivity] Failed to mark failed: " + updateError.getMessage());
        }
    }

    private void setLoading(boolean loading, String message) {
        loading = loading || result == null || changingPhoto;
        if (!loading && message.isEmpty()) message = wardrobeMessage;
        TextView statusText = findViewById(R.id.analysisStatusText);
        statusText.setText(message);
        statusText.setVisibility(message.isEmpty() ? View.GONE : View.VISIBLE);
        findViewById(R.id.saveResultButton).setEnabled(!loading && wardrobesReady);
        findViewById(R.id.editResultButton).setEnabled(!loading);
        choices.setEnabled(!loading);
        findViewById(R.id.pickSubtype).setEnabled(!loading);
        findViewById(R.id.subcategoryEditText).setEnabled(!loading);
        findViewById(R.id.styleTagsEditText).setEnabled(!loading);
        findViewById(R.id.clothingNameEditText).setEnabled(!loading);
        findViewById(R.id.changePhotoButton).setEnabled(!loading);
        findViewById(R.id.deleteResultButton).setEnabled(!loading);
    }

    private String defaultNameFor(String category) {
        switch (category) {
            case "top":
                return getString(R.string.new_top);
            case "bottom":
                return getString(R.string.new_bottom);
            case "outer":
                return getString(R.string.new_outer);
            case "shoes":
                return getString(R.string.new_shoes);
            case "hat":
                return getString(R.string.new_hat);
            case "bag":
                return getString(R.string.new_bag);
            case "accessory":
                return getString(R.string.entry_other);
            case "dress":
                return getString(R.string.new_dress);
            default:
                return getString(R.string.new_clothing);
        }
    }

    private boolean isGeneratedDefaultName(String name) {
        for (String category : CATEGORIES) {
            if (defaultNameFor(category).equals(name)) {
                return true;
            }
        }
        return false;
    }

    private String displayNameOrDefault(String name, String category) {
        String trimmed = name == null ? "" : name.trim();
        if (trimmed.isEmpty() || Arrays.asList(CATEGORIES).contains(trimmed)) {
            return defaultNameFor(category);
        }
        return trimmed;
    }

    private String valueOrDefault(String value, String fallback) {
        String trimmed = value == null ? "" : value.trim();
        return trimmed.isEmpty() ? fallback : trimmed;
    }

    private String joinTags(String[] tags) {
        if (tags == null || tags.length == 0) {
            return "";
        }
        StringBuilder builder = new StringBuilder();
        for (String tag : tags) {
            if (tag == null || tag.trim().isEmpty()) {
                continue;
            }
            if (builder.length() > 0) {
                builder.append(", ");
            }
            builder.append(tag.trim());
        }
        return builder.toString();
    }
}
