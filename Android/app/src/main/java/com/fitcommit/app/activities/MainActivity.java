package com.fitcommit.app.activities;

import android.Manifest;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.content.pm.PackageManager;
import android.graphics.drawable.Drawable;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.LayoutInflater;
import android.view.Menu;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ImageView;
import android.widget.PopupMenu;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

import androidx.recyclerview.widget.ConcatAdapter;
import androidx.recyclerview.widget.GridLayoutManager;
import androidx.recyclerview.widget.RecyclerView;
import androidx.core.content.ContextCompat;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

import com.fitcommit.app.BuildConfig;
import com.fitcommit.app.R;
import com.fitcommit.app.services.ProfileStorage;
import com.fitcommit.app.utils.ProfileSettings;
import com.fitcommit.app.adapters.ClosetCardAdapter;
import com.fitcommit.app.models.ClosetItem;
import com.fitcommit.app.models.Wardrobe;
import com.fitcommit.app.services.ClothesBackendService;
import com.fitcommit.app.services.ClothingStorage;
import com.fitcommit.app.services.TokenManager;
import com.fitcommit.app.utils.ColorSearchUtils;
import com.fitcommit.app.utils.LanguageManager;
import com.fitcommit.app.utils.UiUtils;
import com.fitcommit.app.views.HomeSchedulePanel;
import com.fitcommit.app.views.HomeWardrobeBanner;
import com.fitcommit.app.views.HomeWeatherPanel;

import java.io.File;
import java.text.Collator;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.function.Consumer;

/**
 * iOS MainTabView에 대응하는 메인 화면입니다.
 * 고정형 하단 탭을 유지하고, 선택된 탭의 XML 화면을 contentFrame에 교체합니다.
 */
public class MainActivity extends ThemedActivity {
    private static final int TAB_ANIMATION_DURATION_MS = 180;
    private static final String[] CLOSET_CATEGORIES = {
            "all", "top", "bottom", "outer", "shoes", "hat", "bag", "dress", "accessory"
    };
    private final int[] tabLabelResIds = {
            R.string.ui_075,
            R.string.ui_076,
            R.string.ui_077,
            R.string.ui_078
    };
    private final int[] tabIconResIds = {
            R.drawable.ic_tab_home,
            R.drawable.ic_tab_closet,
            R.drawable.ic_tab_sparkles,
            R.drawable.ic_tab_user
    };
    private FrameLayout contentFrame;
    private TextView tabHome;
    private TextView tabCloset;
    private TextView tabAi;
    private TextView tabProfile;
    private String currentScreen = "";
    private boolean firstResume = true;
    private boolean refreshHomeOnResume;
    private String selectedWardrobeId = "";
    private String selectedWardrobeName = "";
    private String closetCategory = "all", closetSeason = "all", closetQuery = "", closetSort = "recent";
    private int closetScrollPosition, closetScrollOffset;
    private ClosetScreen closetScreen;
    private com.fitcommit.app.views.PatriOutfits outfitScreen;

    @Override protected void onDestroy() {
        if (closetScreen != null) closetScreen.release();
        if (outfitScreen != null) outfitScreen.release();
        super.onDestroy();
    }
    private final List<Wardrobe> availableWardrobes = new ArrayList<>();
    private ClothesBackendService clothesBackendService;
    private int profileScrollY;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (!new TokenManager(this).hasRestorableSession()
                || !ProfileSettings.mayOpenRestoredActivity(this)) {
            startActivity(new Intent(this, LoginActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
            finish();
            return;
        }
        setContentView(R.layout.activity_main);
        clothesBackendService = new ClothesBackendService(this);

        contentFrame = findViewById(R.id.contentFrame);
        applySystemBarInsets();
        tabHome = findViewById(R.id.tabHome);
        tabCloset = findViewById(R.id.tabCloset);
        tabAi = findViewById(R.id.tabAi);
        tabProfile = findViewById(R.id.tabProfile);

        tabHome.setOnClickListener(v -> showHome());
        tabCloset.setOnClickListener(v -> showCloset());
        tabAi.setVisibility(BuildConfig.AI_CHAT_ENABLED ? View.VISIBLE : View.GONE);
        tabAi.setOnClickListener(v -> showAiLanding());
        tabProfile.setOnClickListener(v -> showProfile());

        if (savedInstanceState != null && "profile".equals(savedInstanceState.getString("screen"))) {
            profileScrollY = savedInstanceState.getInt("profileScrollY");
            showProfile();
        } else if (savedInstanceState != null && "closet".equals(savedInstanceState.getString("screen"))) {
            selectedWardrobeId = savedInstanceState.getString("closetWardrobe", "");
            selectedWardrobeName = savedInstanceState.getString("closetWardrobeName", "");
            closetCategory = savedInstanceState.getString("closetCategory", "all");
            closetSeason = savedInstanceState.getString("closetSeason", "all");
            closetQuery = savedInstanceState.getString("closetQuery", "");
            closetSort = savedInstanceState.getString("closetSort", "recent");
            closetScrollPosition = savedInstanceState.getInt("closetScrollPosition");
            closetScrollOffset = savedInstanceState.getInt("closetScrollOffset");
            showCloset();
        } else {
            showHome();
        }
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putString("screen", currentScreen);
        if (closetScreen != null) {
            int position = closetScreen.layoutManager.findFirstVisibleItemPosition();
            View row = closetScreen.layoutManager.findViewByPosition(position);
            state.putInt("closetScrollPosition", position);
            state.putInt("closetScrollOffset", row == null ? 0 : row.getTop());
        }
        state.putString("closetWardrobe", selectedWardrobeId);
        state.putString("closetWardrobeName", selectedWardrobeName);
        state.putString("closetCategory", closetCategory);
        state.putString("closetSeason", closetSeason);
        state.putString("closetQuery", closetQuery);
        state.putString("closetSort", closetSort);
        ScrollView profile = contentFrame == null ? null : contentFrame.findViewById(R.id.profileScroll);
        if (profile != null) state.putInt("profileScrollY", profile.getScrollY());
    }

    private void applySystemBarInsets() {
        View root = findViewById(R.id.mainRoot);
        View bottomWrapper = findViewById(R.id.bottomTabWrapper);
        int horizontalPadding = dpToPx(12);
        int minimumBottomPadding = dpToPx(8);
        int tabBarHeight = dpToPx(64);
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        ViewCompat.setOnApplyWindowInsetsListener(root, (view, windowInsets) -> {
            Insets systemBars = windowInsets.getInsets(WindowInsetsCompat.Type.systemBars());
            int bottomPadding = Math.max(minimumBottomPadding, systemBars.bottom);
            view.setPadding(0, systemBars.top, 0, 0);
            bottomWrapper.setPadding(horizontalPadding, 0, horizontalPadding, bottomPadding);
            FrameLayout.LayoutParams params = (FrameLayout.LayoutParams) bottomWrapper.getLayoutParams();
            int availableWidth = view.getWidth() > 0
                    ? view.getWidth()
                    : getResources().getDisplayMetrics().widthPixels;
            params.width = Math.min(
                    availableWidth,
                    getResources().getDimensionPixelSize(R.dimen.fit_navigation_max_width)
            );
            params.height = tabBarHeight + bottomPadding;
            params.gravity = Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL;
            bottomWrapper.setLayoutParams(params);
            contentFrame.setPadding(0, 0, 0, tabBarHeight + bottomPadding);
            return windowInsets;
        });
        ViewCompat.requestApplyInsets(root);
    }

    @Override
    protected void onResume() {
        super.onResume();
        // onCreate already rendered and requested the initial tab. Later resumes can follow edits.
        if (firstResume) { firstResume = false; return; }
        if ("home".equals(currentScreen) && refreshHomeOnResume) {
            HomeSchedulePanel panel = contentFrame.findViewById(R.id.homeSchedulePanel);
            if (panel != null) panel.resume();
        } else if ("closet".equals(currentScreen)) {
            showCloset();
        } else if ("profile".equals(currentScreen)) {
            View profile = contentFrame.findViewById(R.id.profileScroll);
            if (profile != null) renderProfileHeader(profile);
        }
        refreshHomeOnResume = false;
    }

    @Override
    protected void onPause() {
        refreshHomeOnResume = "home".equals(currentScreen);
        if (refreshHomeOnResume) {
            HomeSchedulePanel panel = contentFrame.findViewById(R.id.homeSchedulePanel);
            if (panel != null) panel.pause();
        }
        super.onPause();
    }

    private void setSelectedTab(TextView selected) {
        List<TextView> tabs = Arrays.asList(tabHome, tabCloset, tabAi, tabProfile);
        for (int i = 0; i < tabs.size(); i++) {
            TextView tab = tabs.get(i);
            boolean isSelected = tab == selected;
            int tabColor = getColor(isSelected ? R.color.fit_primary : R.color.fit_text_secondary);
            tab.setBackgroundResource(isSelected ? R.drawable.bg_tab_selected : 0);
            tab.setTextColor(tabColor);
            tab.setText(tabLabelResIds[i]);
            Drawable icon = ContextCompat.getDrawable(this, tabIconResIds[i]);
            if (icon != null) {
                icon = icon.mutate();
                icon.setTint(tabColor);
                int iconSize = dpToPx(21);
                icon.setBounds(0, 0, iconSize, iconSize);
            }
            tab.setCompoundDrawables(null, icon, null, null);
            tab.setContentDescription(getString(tabLabelResIds[i]));
            tab.setGravity(Gravity.CENTER);
            tab.setIncludeFontPadding(false);
            tab.setTextSize(11);
            tab.setAlpha(isSelected ? 1f : 0.78f);
            tab.animate()
                    .scaleX(isSelected ? 1f : 0.97f)
                    .scaleY(isSelected ? 1f : 0.97f)
                    .setDuration(TAB_ANIMATION_DURATION_MS)
                    .start();
        }
    }

    private int dpToPx(int dp) {
        return Math.round(dp * getResources().getDisplayMetrics().density);
    }

    private View inflate(int layoutId) {
        if (layoutId != R.layout.screen_closet && closetScreen != null) {
            closetScreen.release();
            closetScreen = null;
        }
        if (outfitScreen != null) {
            outfitScreen.release();
            outfitScreen = null;
        }
        contentFrame.removeAllViews();
        View view = LayoutInflater.from(this).inflate(layoutId, contentFrame, false);
        contentFrame.addView(view);
        return view;
    }

    private void showHome() {
        currentScreen = "home";
        setSelectedTab(tabHome);
        View view = inflate(R.layout.screen_home);
        HomeWardrobeBanner wardrobe = view.findViewById(R.id.homeWardrobeBanner);
        wardrobe.setOnOpenCloset(this::showCloset);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == HomeWeatherPanel.LOCATION_REQUEST && contentFrame != null) {
            HomeWeatherPanel panel = contentFrame.findViewById(R.id.homeWeatherPanel);
            if (panel != null) panel.onLocationPermissionResult(
                    checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED);
        }
        if (requestCode == HomeSchedulePanel.CALENDAR_REQUEST && contentFrame != null) {
            HomeSchedulePanel panel = contentFrame.findViewById(R.id.homeSchedulePanel);
            if (panel != null) panel.onCalendarPermissionResult();
        }
    }

    private void showCloset() {
        currentScreen = "closet";
        setSelectedTab(tabCloset);
        if (closetScreen == null) closetScreen = new ClosetScreen(inflate(R.layout.screen_closet));
        closetScreen.load();
    }

    private final class ClosetScreen {
        private final View root, header, emptyState, loading, status;
        private final TextView count, selector, sort, statusText, emptyTitle, emptyDescription, emptyAction;
        private final EditText search;
        private final ImageView clearSearch, seasonFilter, emptyArtwork;
        private final LinearLayout categories;
        private final RecyclerView grid;
        private final ClosetCardAdapter cards;
        private final GridLayoutManager layoutManager;
        private final String owner = new TokenManager(MainActivity.this).getUserId();
        private final Map<ClosetItem, String> searchIndex = new IdentityHashMap<>();
        private final Runnable applySearch = this::render;
        private List<ClosetItem> items = Collections.emptyList();
        private int generation;
        private boolean waiting;
        private boolean hasSnapshot;

        ClosetScreen(View root) {
            this.root = root;
            grid = root.findViewById(R.id.closetGrid);
            layoutManager = new GridLayoutManager(MainActivity.this, getResources().getInteger(R.integer.closet_grid_span_count));
            grid.setLayoutManager(layoutManager);
            header = LayoutInflater.from(MainActivity.this).inflate(R.layout.closet_grid_header, grid, false);
            emptyState = header.findViewById(R.id.closetEmptyState);
            loading = header.findViewById(R.id.closetLoading);
            status = header.findViewById(R.id.backendStatusContainer);
            statusText = header.findViewById(R.id.backendSyncStatusText);
            count = root.findViewById(R.id.closetCountText);
            selector = header.findViewById(R.id.wardrobeSelectButton);
            sort = header.findViewById(R.id.closetSortButton);
            search = header.findViewById(R.id.closetSearchInput);
            seasonFilter = header.findViewById(R.id.filterClosetButton);
            clearSearch = header.findViewById(R.id.closetClearSearchButton);
            categories = header.findViewById(R.id.categoryFilterRow);
            emptyArtwork = header.findViewById(R.id.closetEmptyArtwork);
            emptyTitle = header.findViewById(R.id.closetEmptyTitle);
            emptyDescription = header.findViewById(R.id.closetEmptyDescription);
            emptyAction = header.findViewById(R.id.firstClothingButton);

            cards = new ClosetCardAdapter(MainActivity.this, new ClosetCardAdapter.OnItemActionListener() {
                @Override public void onOpen(ClosetItem item) { openClothingEditor(item); }
                @Override public void onManage(ClosetItem item) { showClothingActions(item); }
            });
            layoutManager.setSpanSizeLookup(new GridLayoutManager.SpanSizeLookup() {
                @Override public int getSpanSize(int position) {
                    return position == 0 ? layoutManager.getSpanCount() : 1;
                }
            });
            grid.setHasFixedSize(true);
            grid.setAdapter(new ConcatAdapter(new ClosetHeaderAdapter(header), cards));
            grid.addOnLayoutChangeListener((v, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom) -> {
                int width = right - left - grid.getPaddingStart() - grid.getPaddingEnd();
                boolean largeText = getResources().getConfiguration().fontScale >= 1.4f;
                int columns = Math.max(largeText ? 1 : 2, Math.min(4, width / dpToPx(largeText ? 232 : 164)));
                if (columns != layoutManager.getSpanCount()) layoutManager.setSpanCount(columns);
            });

            search.setText(closetQuery);
            search.addTextChangedListener(new TextWatcher() {
                @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
                @Override public void onTextChanged(CharSequence s, int start, int before, int count) {
                    closetQuery = s.toString();
                    clearSearch.setVisibility(s.length() == 0 ? View.GONE : View.VISIBLE);
                    header.removeCallbacks(applySearch);
                    header.postDelayed(applySearch, 120);
                }
                @Override public void afterTextChanged(Editable s) {}
            });
            search.setOnEditorActionListener((v, action, event) -> {
                if (action != EditorInfo.IME_ACTION_SEARCH) return false;
                hideKeyboard();
                render();
                return true;
            });
            clearSearch.setOnClickListener(v -> search.setText(""));
            selector.setOnClickListener(this::showWardrobes);
            sort.setOnClickListener(v -> {
                hideKeyboard();
                showClosetSortDialog(closetSort, mode -> {
                    closetSort = mode;
                    render();
                });
            });
            seasonFilter.setOnClickListener(v -> {
                hideKeyboard();
                showSeasonFilterDialog(closetSeason, season -> {
                    closetSeason = season;
                    render();
                });
            });
            header.findViewById(R.id.backendRefreshButton).setOnClickListener(v -> load());
            root.findViewById(R.id.addClothingButton).setOnClickListener(this::addItem);
            bindCategories();
            header.requestFocus();
        }

        void release() {
            generation++;
            header.removeCallbacks(applySearch);
            grid.setAdapter(null);
        }

        void load() {
            int request = ++generation;
            waiting = true;
            status.setVisibility(View.GONE);
            render();
            new Thread(() -> {
                List<ClosetItem> local = loadLocalClosetItems();
                boolean configured = clothesBackendService.isConfigured();
                runOnUiThread(() -> {
                    if (!isCurrent(request)) return;
                    if (!configured) {
                        waiting = false;
                        showStatus(R.string.local_fallback, false);
                        updateItems(local);
                    } else if (!hasSnapshot) {
                        updateItems(local);
                    }
                });
                if (!configured) return;

                try {
                    List<ClosetItem> remote = clothesBackendService.fetchClothes();
                    runOnUiThread(() -> {
                        if (!isCurrent(request)) return;
                        waiting = false;
                        ClothingStorage.reconcileActiveWithBackend(MainActivity.this, remote);
                        updateItems(mergeBackendAndLocalItems(remote));
                    });
                } catch (Exception error) {
                    runOnUiThread(() -> {
                        if (!isCurrent(request)) return;
                        waiting = false;
                        showStatus(R.string.local_fallback_unstable, true);
                        updateItems(local);
                    });
                    return;
                }

                try {
                    List<Wardrobe> wardrobes = clothesBackendService.fetchWardrobeModels();
                    runOnUiThread(() -> {
                        if (!isCurrent(request)) return;
                        availableWardrobes.clear();
                        availableWardrobes.addAll(wardrobes);
                        if (!selectedWardrobeId.isEmpty() && availableWardrobes.stream()
                                .noneMatch(wardrobe -> selectedWardrobeId.equals(wardrobe.id))) {
                            selectedWardrobeId = "";
                            selectedWardrobeName = "";
                        }
                        render();
                    });
                } catch (Exception error) {
                    runOnUiThread(() -> {
                        if (isCurrent(request)) showStatus(R.string.wardrobe_fetch_failed, true);
                    });
                }
            }).start();
        }

        private boolean isCurrent(int request) {
            return request == generation && root.getParent() == contentFrame
                    && !isFinishing() && !isDestroyed()
                    && Objects.equals(owner, new TokenManager(MainActivity.this).getUserId());
        }

        private void updateItems(List<ClosetItem> records) {
            items = records;
            searchIndex.clear();
            hasSnapshot = hasSnapshot || !waiting;
            render();
        }

        private void showStatus(int label, boolean retry) {
            statusText.setText(label);
            header.findViewById(R.id.backendRefreshButton).setVisibility(retry ? View.VISIBLE : View.GONE);
            status.setVisibility(View.VISIBLE);
        }

        private void addItem(View trigger) {
            hideKeyboard();
            trigger.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);
            openAddClothing();
        }

        private void hideKeyboard() {
            search.clearFocus();
            var insets = WindowCompat.getInsetsController(getWindow(), search);
            insets.hide(WindowInsetsCompat.Type.ime());
        }

        private void showWardrobes(View anchor) {
            hideKeyboard();
            PopupMenu menu = new PopupMenu(MainActivity.this, anchor);
            List<Wardrobe> options = new ArrayList<>(availableWardrobes);
            menu.getMenu().add(0, 1, 0, R.string.closet_all_wardrobes).setCheckable(true)
                    .setChecked(selectedWardrobeId.isEmpty()).setOnMenuItemClickListener(item -> selectWardrobe("", ""));
            for (int i = 0; i < options.size(); i++) {
                Wardrobe wardrobe = options.get(i);
                menu.getMenu().add(0, i + 2, i + 1, wardrobe.name).setCheckable(true)
                        .setChecked(wardrobe.id.equals(selectedWardrobeId))
                        .setOnMenuItemClickListener(item -> selectWardrobe(wardrobe.id, wardrobe.name));
            }
            menu.getMenu().add(1, Menu.NONE, options.size() + 1, R.string.create_wardrobe_action)
                    .setOnMenuItemClickListener(item -> { showCreateWardrobeDialog(); return true; });
            if (!options.isEmpty()) {
                menu.getMenu().add(1, Menu.NONE, options.size() + 2, R.string.closet_manage_wardrobes)
                        .setOnMenuItemClickListener(item -> { showWardrobeManagerDialog(); return true; });
            }
            menu.show();
        }

        private boolean selectWardrobe(String id, String name) {
            selectedWardrobeId = id;
            selectedWardrobeName = name;
            render();
            return true;
        }

        private void bindCategories() {
            String[] labels = getResources().getStringArray(R.array.closet_category_filter_labels);
            for (int i = 0; i < CLOSET_CATEGORIES.length; i++) {
                String value = CLOSET_CATEGORIES[i];
                TextView chip = createClosetChip(labels[i], value.equals(closetCategory));
                chip.setOnClickListener(v -> {
                    closetCategory = value;
                    render();
                });
                categories.addView(chip);
            }
        }

        private void restoreScrollIfPossible() {
            if (closetScrollPosition <= 0 || cards.getItemCount() == 0) return;
            layoutManager.scrollToPositionWithOffset(
                    Math.min(closetScrollPosition, cards.getItemCount()), closetScrollOffset);
            closetScrollPosition = 0;
        }

        private void render() {
            header.removeCallbacks(applySearch);
            String selectedName = selectedWardrobeId.isEmpty() || selectedWardrobeName.isEmpty()
                    ? getString(R.string.closet_all_wardrobes) : selectedWardrobeName;
            for (Wardrobe wardrobe : availableWardrobes) {
                if (wardrobe.id.equals(selectedWardrobeId)) {
                    selectedName = wardrobe.name;
                    selectedWardrobeName = wardrobe.name;
                    break;
                }
            }
            selector.setText(getString(R.string.closet_wardrobe_button, selectedName));
            sort.setText(sortButtonLabel(closetSort));
            clearSearch.setVisibility(closetQuery.isEmpty() ? View.GONE : View.VISIBLE);
            boolean seasonSelected = !"all".equals(closetSeason);
            seasonFilter.setBackgroundResource(seasonSelected ? R.drawable.bg_soft_button : R.drawable.bg_closet_control);
            seasonFilter.setImageTintList(ColorStateList.valueOf(getColor(seasonSelected
                    ? R.color.fit_primary_dark : R.color.fit_text)));
            String[] seasonLabels = getResources().getStringArray(R.array.closet_season_filter_labels);
            int selectedSeasonIndex = Math.max(0, Arrays.asList("all", "spring", "summer", "fall", "winter").indexOf(closetSeason));
            seasonFilter.setContentDescription(getString(R.string.closet_season_selection, seasonLabels[selectedSeasonIndex]));
            for (int i = 0; i < categories.getChildCount(); i++) {
                TextView chip = (TextView) categories.getChildAt(i);
                boolean selected = CLOSET_CATEGORIES[i].equals(closetCategory);
                if (chip.isSelected() != selected) styleClosetChip(chip, selected);
            }

            String normalized = closetQuery.trim().toLowerCase(Locale.ROOT);
            String[] tokens = normalized.isEmpty() ? new String[0] : normalized.split("\\s+");
            List<ClosetItem> visibleItems = new ArrayList<>();
            int inWardrobe = 0;
            for (ClosetItem item : items) {
                if (!selectedWardrobeId.isEmpty() && !selectedWardrobeId.equals(item.wardrobeId)) continue;
                inWardrobe++;
                if (!matchesClosetCategory(item, closetCategory) || !matchesClosetSeason(item, closetSeason)) continue;
                if (tokens.length == 0 || matchesAllTokens(searchIndex.computeIfAbsent(item, MainActivity.this::searchableText), tokens)) {
                    visibleItems.add(item);
                }
            }
            sortClosetItems(visibleItems, closetSort);
            cards.submitList(visibleItems, this::restoreScrollIfPossible);
            count.setText(waiting && visibleItems.isEmpty() && !hasSnapshot
                    ? getString(R.string.closet_loading_items)
                    : getResources().getQuantityString(R.plurals.closet_count_total, visibleItems.size(), visibleItems.size()));
            loading.setVisibility(waiting && visibleItems.isEmpty() && !hasSnapshot ? View.VISIBLE : View.GONE);
            boolean showEmpty = visibleItems.isEmpty() && loading.getVisibility() != View.VISIBLE;
            emptyState.setVisibility(showEmpty ? View.VISIBLE : View.GONE);
            if (showEmpty) {
                boolean genuinelyEmpty = inWardrobe == 0;
                emptyArtwork.setImageResource(genuinelyEmpty ? R.drawable.ic_closet_empty : R.drawable.ic_search);
                emptyTitle.setText(genuinelyEmpty ? R.string.closet_empty_heading : R.string.closet_no_results_heading);
                emptyDescription.setText(genuinelyEmpty ? R.string.closet_empty_instruction : R.string.closet_no_results_instruction);
                emptyAction.setText(genuinelyEmpty ? R.string.closet_add_item : R.string.closet_clear_filters);
                emptyAction.setOnClickListener(genuinelyEmpty ? this::addItem : v -> {
                    closetCategory = "all";
                    closetSeason = "all";
                    closetQuery = "";
                    search.setText("");
                    render();
                });
            }
        }
    }

    private static final class ClosetHeaderAdapter extends RecyclerView.Adapter<RecyclerView.ViewHolder> {
        private final View header;
        ClosetHeaderAdapter(View header) {
            this.header = header;
            setStateRestorationPolicy(StateRestorationPolicy.PREVENT);
        }
        @Override public int getItemCount() { return 1; }
        @Override public RecyclerView.ViewHolder onCreateViewHolder(ViewGroup parent, int viewType) {
            return new RecyclerView.ViewHolder(header) { };
        }
        @Override public void onBindViewHolder(RecyclerView.ViewHolder holder, int position) { }
    }

    private List<ClosetItem> loadLocalClosetItems() {
        return new ArrayList<>(ClothingStorage.load(this));
    }

    private void openAddClothing() {
        Intent intent = new Intent(this, AddClothingActivity.class);
        intent.putExtra(AddClothingActivity.EXTRA_WARDROBE_ID, selectedWardrobeId);
        startActivity(intent);
    }

    /** 홈의 '새 옷 등록': 옷 종류·촬영 방식 선택 없이 바로 카메라를 열고, 촬영 후 종류를 고릅니다. */
    private void openAddClothingWithCamera() {
        Intent intent = new Intent(this, AddClothingActivity.class);
        intent.putExtra(AddClothingActivity.EXTRA_WARDROBE_ID, selectedWardrobeId);
        intent.putExtra(AddClothingActivity.EXTRA_START_WITH_CAMERA, true);
        startActivity(intent);
    }

    private void openClothingEditor(ClosetItem item) {
        Intent intent = new Intent(this, AnalysisResultActivity.class);
        intent.putExtra(AnalysisResultActivity.EXTRA_EDIT_MODE, true);
        intent.putExtra(AnalysisResultActivity.EXTRA_LOCAL_ID, item.localId);
        intent.putExtra(AnalysisResultActivity.EXTRA_REMOTE_ID, item.remoteId);
        intent.putExtra(AnalysisResultActivity.EXTRA_WARDROBE_ID, item.wardrobeId);
        intent.putExtra(AnalysisResultActivity.EXTRA_IMAGE_PATH, item.imagePath);
        intent.putExtra(AnalysisResultActivity.EXTRA_ORIGINAL_STORAGE_PATH, item.originalImageStoragePath);
        intent.putExtra(AnalysisResultActivity.EXTRA_CUTOUT_STORAGE_PATH, item.cutoutImageStoragePath);
        intent.putExtra(AnalysisResultActivity.EXTRA_CREATED_AT, item.createdAt);
        intent.putExtra(AnalysisResultActivity.EXTRA_CATEGORY_HINT, item.category);
        intent.putExtra(AnalysisResultActivity.EXTRA_NAME, item.name);
        intent.putExtra(AnalysisResultActivity.EXTRA_COLOR, item.color);
        intent.putExtra(AnalysisResultActivity.EXTRA_SEASON, item.season);
        intent.putExtra(AnalysisResultActivity.EXTRA_NOTE, item.note);
        startActivity(intent);
    }

    private void showClothingActions(ClosetItem item) {
        String[] actions = {getString(R.string.item_edit), getString(R.string.item_move), getString(R.string.item_delete)};
        new AlertDialog.Builder(this)
                .setTitle(safe(item.name).isEmpty() ? getString(R.string.item_manage_title) : item.name)
                .setItems(actions, (dialog, which) -> {
                    if (which == 0) {
                        openClothingEditor(item);
                    } else if (which == 1) {
                        showMoveClothingDialog(item);
                    } else {
                        confirmDeleteClothing(item);
                    }
                })
                .setNegativeButton(R.string.action_close, null)
                .show();
    }

    private void showMoveClothingDialog(ClosetItem item) {
        if (availableWardrobes.isEmpty()) {
            UiUtils.toast(this, getString(R.string.wardrobe_load_first));
            return;
        }
        String[] labels = new String[availableWardrobes.size()];
        int checked = 0;
        for (int i = 0; i < availableWardrobes.size(); i++) {
            Wardrobe wardrobe = availableWardrobes.get(i);
            labels[i] = wardrobe.isDefault ? getString(R.string.default_suffix, wardrobe.name) : wardrobe.name;
            if (wardrobe.id.equals(item.wardrobeId)) checked = i;
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.choose_destination)
                .setSingleChoiceItems(labels, checked, (dialog, which) -> {
                    dialog.dismiss();
                    moveClothing(item, availableWardrobes.get(which));
                })
                .setNegativeButton(R.string.action_cancel, null)
                .show();
    }

    private void moveClothing(ClosetItem item, Wardrobe wardrobe) {
        if (wardrobe.id.equals(item.wardrobeId)) {
            UiUtils.toast(this, getString(R.string.already_in_wardrobe));
            return;
        }
        boolean hasRemoteId = item.remoteId != null && !item.remoteId.trim().isEmpty();
        if (!hasRemoteId) {
            ClothingStorage.updateWardrobe(this, item, wardrobe.id);
            UiUtils.toast(this, getString(R.string.item_moved, wardrobe.name));
            showCloset();
            return;
        }
        if (!clothesBackendService.isConfigured()) {
            UiUtils.toast(this, getString(R.string.move_requires_server));
            return;
        }
        UiUtils.toast(this, getString(R.string.item_moving));
        new Thread(() -> {
            try {
                clothesBackendService.moveClothing(item.remoteId, wardrobe.id);
                ClothingStorage.updateWardrobe(this, item, wardrobe.id);
                runOnUiThread(() -> {
                    UiUtils.toast(this, getString(R.string.item_moved, wardrobe.name));
                    showCloset();
                });
            } catch (Exception error) {
                runOnUiThread(() -> UiUtils.toast(this, getString(R.string.item_move_failed, error.getMessage())));
            }
        }).start();
    }

    private void confirmDeleteClothing(ClosetItem item) {
        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle(R.string.delete_item_title)
                .setMessage(getString(R.string.delete_named_item_message, safe(item.name)))
                .setNegativeButton(R.string.action_cancel, null)
                .setPositiveButton(R.string.action_delete, (prompt, which) -> deleteClothing(item))
                .create();
        dialog.setOnShowListener(ignored -> dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setTextColor(getColor(R.color.fit_danger)));
        dialog.show();
    }

    private void deleteClothing(ClosetItem item) {
        boolean hasRemoteId = item.remoteId != null && !item.remoteId.trim().isEmpty();
        if (!hasRemoteId) {
            ClothingStorage.moveToTrash(this, item.localId, item.remoteId);
            UiUtils.toast(this, getString(R.string.item_deleted));
            showCloset();
            return;
        }
        if (!clothesBackendService.isConfigured()) {
            UiUtils.toast(this, getString(R.string.delete_requires_server));
            return;
        }

        UiUtils.toast(this, getString(R.string.item_deleting));
        new Thread(() -> {
            try {
                clothesBackendService.deleteClothing(item.remoteId);
                ClothingStorage.moveToTrash(this, item.localId, item.remoteId);
                runOnUiThread(() -> {
                    UiUtils.toast(this, getString(R.string.item_deleted));
                    showCloset();
                });
            } catch (Exception error) {
                runOnUiThread(() -> UiUtils.toast(this, getString(R.string.item_delete_failed, error.getMessage())));
            }
        }).start();
    }

    private void deleteLocalClothingImage(String imagePath) {
        if (imagePath == null || imagePath.trim().isEmpty()) return;
        try {
            File file = new File(imagePath);
            String appFilesPath = getFilesDir().getCanonicalPath() + File.separator;
            if (file.getCanonicalPath().startsWith(appFilesPath) && file.exists() && !file.delete()) {
                System.out.println("[MainActivity] Local clothing image cleanup failed: " + imagePath);
            }
        } catch (Exception error) {
            System.out.println("[MainActivity] Local clothing image cleanup failed: " + error.getMessage());
        }
    }

    private boolean matchesClosetCategory(ClosetItem item, String selected) {
        if ("all".equals(selected)) return true;
        String category = safe(item.category).toLowerCase(Locale.ROOT);
        if ("top".equals(selected)) {
            return category.contains("top") || category.contains("shirt") || category.contains("hoodie")
                    || category.contains("상의") || category.contains("티셔츠") || category.contains("셔츠");
        }
        if ("bottom".equals(selected)) {
            return category.contains("bottom") || category.contains("pants") || category.contains("skirt")
                    || category.contains("하의") || category.contains("바지") || category.contains("스커트");
        }
        if ("outer".equals(selected)) {
            return category.contains("outer") || category.contains("jacket") || category.contains("coat")
                    || category.contains("아우터") || category.contains("재킷") || category.contains("코트");
        }
        if ("shoes".equals(selected)) {
            return category.contains("shoe") || category.contains("sneaker") || category.contains("신발");
        }
        if ("hat".equals(selected)) {
            return category.contains("hat") || category.contains("cap") || category.contains("모자");
        }
        if ("bag".equals(selected)) {
            return category.contains("bag") || category.contains("가방");
        }
        if ("accessory".equals(selected)) {
            return category.contains("access") || category.contains("소품") || category.contains("액세서리");
        }
        return category.contains("dress") || category.contains("원피스");
    }

    /**
     * 검색 대상 문자열을 만듭니다. 저장된 값(영어 "black", "top" 등) 뒤에 한국어 표기를 함께 붙여서
     * "검정", "상의", "봄"처럼 한국어로 검색해도 찾을 수 있게 합니다.
     */
    private String searchableText(ClosetItem item) {
        StringBuilder text = new StringBuilder();
        text.append(safe(item.name)).append(' ')
                .append(safe(item.category)).append(' ')
                .append(safe(item.color)).append(' ')
                .append(safe(item.season)).append(' ')
                .append(ColorSearchUtils.keywordsFor(item.color));

        String[] categoryKeys = {"top", "bottom", "outer", "shoes", "hat", "bag", "accessory", "dress"};
        String[] categoryKeywords = {
                " 상의 top", " 하의 bottom", " 아우터 outer", " 신발 shoes",
                " 모자 hat cap", " 가방 bag", " 소품 액세서리 accessory", " 원피스 dress"
        };
        for (int i = 0; i < categoryKeys.length; i++) {
            if (matchesClosetCategory(item, categoryKeys[i])) text.append(categoryKeywords[i]);
        }

        String[] seasonKeys = {"spring", "summer", "fall", "winter"};
        String[] seasonKeywords = {" 봄 spring", " 여름 summer", " 가을 fall autumn", " 겨울 winter"};
        for (int i = 0; i < seasonKeys.length; i++) {
            if (matchesClosetSeason(item, seasonKeys[i])) text.append(seasonKeywords[i]);
        }
        if (safe(item.season).toLowerCase(Locale.ROOT).contains("all")) text.append(" 사계절 all");
        return text.toString().toLowerCase(Locale.ROOT);
    }

    private boolean matchesAllTokens(String searchable, String[] tokens) {
        for (String token : tokens) {
            if (!searchable.contains(token)) return false;
        }
        return true;
    }

    /** 정렬 모드: recent(최신순), oldest(오래된순), name_asc(이름 오름차순), name_desc(이름 내림차순). */
    private void sortClosetItems(List<ClosetItem> items, String sortMode) {
        Comparator<ClosetItem> newestFirst = (left, right) -> Long.compare(right.createdAt, left.createdAt);
        Collator collator = Collator.getInstance(Locale.getDefault());
        boolean descending = "name_desc".equals(sortMode);
        Comparator<ClosetItem> byName = (left, right) -> {
            String leftName = safe(left.name).trim();
            String rightName = safe(right.name).trim();
            // 이름이 없는 옷은 정렬 방향과 관계없이 항상 맨 뒤로 보냅니다.
            if (leftName.isEmpty() || rightName.isEmpty()) {
                if (leftName.isEmpty() && rightName.isEmpty()) return 0;
                return leftName.isEmpty() ? 1 : -1;
            }
            int result = collator.compare(leftName, rightName);
            return descending ? -result : result;
        };

        if ("oldest".equals(sortMode)) {
            items.sort((left, right) -> Long.compare(left.createdAt, right.createdAt));
        } else if ("name_asc".equals(sortMode) || "name_desc".equals(sortMode)) {
            items.sort(byName.thenComparing(newestFirst));
        } else {
            items.sort(newestFirst);
        }
    }

    private int sortButtonLabel(String mode) {
        if ("oldest".equals(mode)) return R.string.sort_oldest_short;
        if ("name_asc".equals(mode)) return R.string.sort_name_short;
        if ("name_desc".equals(mode)) return R.string.sort_name_desc_short;
        return R.string.ui_107;
    }

    private boolean matchesClosetSeason(ClosetItem item, String selected) {
        if ("all".equals(selected)) return true;
        String season = safe(item.season).toLowerCase(Locale.ROOT);
        if ("spring".equals(selected)) return season.contains("spring") || season.contains("봄") || season.contains("all");
        if ("summer".equals(selected)) return season.contains("summer") || season.contains("여름") || season.contains("all");
        if ("fall".equals(selected)) return season.contains("fall") || season.contains("autumn") || season.contains("가을") || season.contains("all");
        return season.contains("winter") || season.contains("겨울") || season.contains("all");
    }

    private String safe(String value) {
        return value == null ? "" : value;
    }

    private TextView createClosetChip(String label, boolean selected) {
        TextView chip = new TextView(this);
        chip.setText(label);
        chip.setGravity(Gravity.CENTER);
        chip.setTextSize(13);
        chip.setFocusable(true);
        chip.setMinHeight(dpToPx(44));
        chip.setPadding(dpToPx(14), dpToPx(6), dpToPx(14), dpToPx(6));
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
        );
        params.setMarginEnd(dpToPx(6));
        chip.setLayoutParams(params);
        styleClosetChip(chip, selected);
        return chip;
    }

    private void styleClosetChip(TextView chip, boolean selected) {
        chip.setTextColor(getColor(selected ? R.color.fit_primary_dark : R.color.fit_text));
        chip.setBackgroundResource(selected ? R.drawable.bg_soft_button : R.drawable.bg_closet_control);
        chip.setSelected(selected);
    }

    private void showSeasonFilterDialog(String currentSeason, Consumer<String> onApply) {
        String[] labels = getResources().getStringArray(R.array.closet_season_filter_labels);
        String[] values = {"all", "spring", "summer", "fall", "winter"};
        int checked = Math.max(0, Arrays.asList(values).indexOf(currentSeason));
        new AlertDialog.Builder(this)
                .setTitle(R.string.season_filter_title)
                .setSingleChoiceItems(labels, checked, (dialog, which) -> {
                    onApply.accept(values[which]);
                    dialog.dismiss();
                })
                .setNegativeButton(R.string.action_cancel, null)
                .show();
    }

    private void showClosetSortDialog(String currentMode, Consumer<String> onApply) {
        String[] labels = getResources().getStringArray(R.array.closet_sort_labels);
        String[] modes = {"recent", "oldest", "name_asc", "name_desc"};
        int checked = Math.max(0, Arrays.asList(modes).indexOf(currentMode));
        new AlertDialog.Builder(this)
                .setTitle(R.string.sort_title)
                .setSingleChoiceItems(labels, checked, (dialog, which) -> {
                    onApply.accept(modes[which]);
                    dialog.dismiss();
                })
                .setNegativeButton(R.string.action_cancel, null)
                .show();
    }

    private List<ClosetItem> mergeBackendAndLocalItems(List<ClosetItem> backendItems) {
        Map<String, ClosetItem> serverItems = new LinkedHashMap<>();
        for (ClosetItem item : backendItems) serverItems.put(item.remoteId, item);
        List<ClosetItem> localOnly = new ArrayList<>();
        for (ClosetItem local : ClothingStorage.load(this)) {
            if (local.remoteId.isEmpty()) {
                localOnly.add(local);
            } else if ("sync_failed".equals(local.syncStatus)) {
                serverItems.put(local.remoteId, local);
            }
        }
        List<ClosetItem> merged = new ArrayList<>(serverItems.values());
        merged.addAll(localOnly);
        return merged;
    }

    private void showCreateWardrobeDialog() {
        LinearLayout container = new LinearLayout(this);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setPadding(dpToPx(20), 0, dpToPx(20), 0);
        EditText nameInput = new EditText(this);
        nameInput.setHint(R.string.wardrobe_name_hint);
        EditText descriptionInput = new EditText(this);
        descriptionInput.setHint(R.string.description_hint);
        container.addView(nameInput);
        container.addView(descriptionInput);

        new AlertDialog.Builder(this)
                .setTitle(R.string.create_wardrobe_title)
                .setView(container)
                .setPositiveButton(R.string.action_create, (dialog, which) -> new Thread(() -> {
                    try {
                        clothesBackendService.createWardrobe(
                                nameInput.getText().toString().trim(),
                                descriptionInput.getText().toString().trim()
                        );
                        runOnUiThread(() -> {
                            UiUtils.toast(this, getString(R.string.wardrobe_created));
                            showCloset();
                        });
                    } catch (Exception error) {
                        runOnUiThread(() -> UiUtils.toast(this, getString(R.string.wardrobe_create_failed, error.getMessage())));
                    }
                }).start())
                .setNegativeButton(R.string.action_cancel, null)
                .show();
    }

    private void showWardrobeActionDialog(Wardrobe wardrobe) {
        String[] actions = wardrobe.isDefault
                ? new String[]{getString(R.string.wardrobe_edit)}
                : new String[]{getString(R.string.wardrobe_edit), getString(R.string.action_delete)};
        new AlertDialog.Builder(this)
                .setTitle(wardrobe.name)
                .setItems(actions, (dialog, which) -> {
                    if (getString(R.string.action_delete).equals(actions[which])) {
                        deleteWardrobe(wardrobe);
                    } else {
                        showEditWardrobeDialog(wardrobe);
                    }
                })
                .show();
    }

    private void showWardrobeManagerDialog() {
        if (availableWardrobes.isEmpty()) {
            UiUtils.toast(this, getString(R.string.no_wardrobes_to_manage));
            return;
        }
        String[] labels = new String[availableWardrobes.size()];
        for (int i = 0; i < availableWardrobes.size(); i++) {
            Wardrobe wardrobe = availableWardrobes.get(i);
            labels[i] = wardrobe.isDefault ? getString(R.string.default_suffix, wardrobe.name) : wardrobe.name;
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.choose_wardrobe_to_manage)
                .setItems(labels, (dialog, which) -> showWardrobeActionDialog(availableWardrobes.get(which)))
                .setNegativeButton(R.string.action_close, null)
                .show();
    }

    private void showEditWardrobeDialog(Wardrobe wardrobe) {
        LinearLayout container = new LinearLayout(this);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setPadding(dpToPx(20), 0, dpToPx(20), 0);
        EditText nameInput = new EditText(this);
        nameInput.setHint(R.string.wardrobe_name_hint);
        nameInput.setText(wardrobe.name);
        EditText descriptionInput = new EditText(this);
        descriptionInput.setHint(R.string.description_hint);
        descriptionInput.setText(wardrobe.description);
        container.addView(nameInput);
        container.addView(descriptionInput);

        new AlertDialog.Builder(this)
                .setTitle(R.string.edit_wardrobe_title)
                .setView(container)
                .setPositiveButton(R.string.action_save, (dialog, which) -> new Thread(() -> {
                    try {
                        clothesBackendService.updateWardrobe(
                                wardrobe.id,
                                nameInput.getText().toString().trim(),
                                descriptionInput.getText().toString().trim()
                        );
                        runOnUiThread(() -> {
                            UiUtils.toast(this, getString(R.string.wardrobe_updated));
                            showCloset();
                        });
                    } catch (Exception error) {
                        runOnUiThread(() -> UiUtils.toast(this, getString(R.string.wardrobe_update_failed, error.getMessage())));
                    }
                }).start())
                .setNegativeButton(R.string.action_cancel, null)
                .show();
    }

    private void deleteWardrobe(Wardrobe wardrobe) {
        if (wardrobe.isDefault) {
            UiUtils.toast(this, getString(R.string.default_wardrobe_cannot_delete));
            return;
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.delete_wardrobe_title)
                .setMessage(R.string.delete_wardrobe_message)
                .setPositiveButton(R.string.action_delete, (dialog, which) -> new Thread(() -> {
                    try {
                        clothesBackendService.deleteWardrobe(wardrobe.id);
                        runOnUiThread(() -> {
                            if (wardrobe.id.equals(selectedWardrobeId)) {
                                selectedWardrobeId = "";
                                selectedWardrobeName = "";
                            }
                            UiUtils.toast(this, getString(R.string.wardrobe_deleted));
                            showCloset();
                        });
                    } catch (Exception error) {
                        runOnUiThread(() -> UiUtils.toast(this, getString(R.string.wardrobe_delete_failed, error.getMessage())));
                    }
                }).start())
                .setNegativeButton(R.string.action_cancel, null)
                .show();
    }

    private void showAiLanding() {
        currentScreen = "ai";
        setSelectedTab(tabAi);
        View view = inflate(R.layout.screen_ai_landing);
        outfitScreen = new com.fitcommit.app.views.PatriOutfits(this, view, this::showCloset, this::openChatHistory);
        outfitScreen.show();
    }

    private void openChatHistory() {
        startActivity(new Intent(this, AIChatActivity.class).putExtra(AIChatActivity.EXTRA_HISTORY, true));
    }

    private void showProfile() {
        currentScreen = "profile";
        setSelectedTab(tabProfile);
        View view = inflate(R.layout.screen_profile);
        renderProfileHeader(view);
        ScrollView scroll = (ScrollView) view;
        scroll.post(() -> scroll.scrollTo(0, profileScrollY));
        scroll.setOnScrollChangeListener((v, x, y, oldX, oldY) -> profileScrollY = y);

        view.findViewById(R.id.profileEditButton).setOnClickListener(v ->
                startActivity(new Intent(this, ProfileEditActivity.class)));
        view.findViewById(R.id.profileIdentity).setOnClickListener(v ->
                startActivity(new Intent(this, ProfileEditActivity.class)));
        view.findViewById(R.id.startBodyMeasurementButton).setOnClickListener(v ->
                startActivity(new Intent(this, BodyMeasureActivity.class)));
        View chatHistory = view.findViewById(R.id.profileChatHistory);
        chatHistory.setVisibility(BuildConfig.AI_CHAT_ENABLED ? View.VISIBLE : View.GONE);
        chatHistory.setOnClickListener(v -> openChatHistory());
        view.findViewById(R.id.bodyMeasurementHistoryButton).setOnClickListener(v ->
                startActivity(new Intent(this, BodyMeasurementHistoryActivity.class)));

        String appearance = getString(appearanceLabel(ProfileSettings.appearance(this)));
        ((TextView) view.findViewById(R.id.profileThemeButtonValue)).setText(appearance);
        View theme = view.findViewById(R.id.profileThemeButton);
        theme.setContentDescription(getString(R.string.profile_theme_value, appearance));
        theme.setOnClickListener(v -> showAppearanceDialog());
        Switch biometric = view.findViewById(R.id.profileBiometricSwitch);
        biometric.setChecked(ProfileSettings.protectsHistory(this));
        biometric.setOnClickListener(v -> {
            if (biometric.isChecked() && !HistoryBiometrics.isAvailable(this)) {
                biometric.setChecked(false);
                UiUtils.toast(this, getString(R.string.profile_biometric_unavailable));
            }
            ProfileSettings.setProtectsHistory(this, biometric.isChecked());
        });
        Switch autoLogin = view.findViewById(R.id.profileAutoLoginSwitch);
        autoLogin.setChecked(ProfileSettings.autoLogin(this));
        autoLogin.setOnCheckedChangeListener((v, enabled) -> ProfileSettings.setAutoLogin(this, enabled));
        ((TextView) view.findViewById(R.id.profileVersionValue)).setText(BuildConfig.VERSION_NAME);

        View languageButton = view.findViewById(R.id.languageSettingsButton);
        String language = languageLabel(LanguageManager.currentLanguage(this));
        ((TextView) view.findViewById(R.id.languageSettingsButtonValue)).setText(language);
        languageButton.setContentDescription(getString(R.string.language_button, language));
        languageButton.setOnClickListener(v -> showLanguageDialog());
        view.findViewById(R.id.serviceConnectionsButton).setOnClickListener(v ->
                startActivity(new Intent(this, ServiceConnectionsActivity.class)));
        view.findViewById(R.id.privacyPolicyButton).setOnClickListener(v ->
                startActivity(new Intent(this, LegalActivity.class)));
        view.findViewById(R.id.logoutButton).setOnClickListener(v -> {
            new TokenManager(this).clear();
            startActivity(new Intent(this, LoginActivity.class));
            finish();
        });
        view.findViewById(R.id.deleteAccountButton).setOnClickListener(v -> confirmAccountDeletion());
    }

    private void renderProfileHeader(View view) {
        String accountID = new TokenManager(this).getUserId();
        if (accountID == null) return;
        com.fitcommit.app.services.PreviewImages.execute(() -> {
            ProfileStorage.Profile profile = ProfileStorage.read(getApplicationContext(), accountID);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed() || !view.isAttachedToWindow()
                        || !accountID.equals(new TokenManager(this).getUserId())) return;
                boolean missing = profile.nickname().isEmpty();
                TextView nickname = view.findViewById(R.id.profileDisplayName);
                nickname.setText(missing ? getString(R.string.profile_missing_nickname) : profile.nickname());
                nickname.setTextColor(getColor(missing ? R.color.fit_primary_dark : R.color.fit_text));
                ((TextView) view.findViewById(R.id.profileEditButton)).setText(missing
                        ? R.string.profile_set_up : R.string.profile_edit);
                ImageView image = view.findViewById(R.id.profileAvatar);
                if (profile.photo() != null) {
                    com.fitcommit.app.services.PreviewImages.show(image, profile.photo(), null);
                } else {
                    image.setTag(null);
                    int padding = dpToPx(17);
                    image.setPadding(padding, padding, padding, padding);
                    image.setImageResource(R.drawable.ic_tab_user);
                    image.setImageTintList(android.content.res.ColorStateList.valueOf(getColor(R.color.fit_primary_dark)));
                }
            });
        });
    }

    private int appearanceLabel(ProfileSettings.Appearance appearance) {
        return switch (appearance) {
            case SYSTEM -> R.string.profile_theme_system;
            case LIGHT -> R.string.profile_theme_light;
            case DARK -> R.string.profile_theme_dark;
        };
    }

    private void showAppearanceDialog() {
        ProfileSettings.Appearance[] modes = ProfileSettings.Appearance.values();
        String[] labels = new String[modes.length];
        for (int index = 0; index < modes.length; index++) labels[index] = getString(appearanceLabel(modes[index]));
        new AlertDialog.Builder(this)
                .setTitle(R.string.profile_theme)
                .setSingleChoiceItems(labels, ProfileSettings.appearance(this).ordinal(), (dialog, selected) -> {
                    dialog.dismiss();
                    if (ProfileSettings.appearance(this) != modes[selected]) {
                        ProfileSettings.setAppearance(this, modes[selected]);
                        recreate();
                    }
                })
                .setNegativeButton(R.string.action_cancel, null)
                .show();
    }

    private String languageLabel(String languageTag) {
        if (LanguageManager.KOREAN.equals(languageTag)) return getString(R.string.language_korean);
        if (LanguageManager.ENGLISH.equals(languageTag)) return getString(R.string.language_english);
        return getString(R.string.language_system);
    }

    private void showLanguageDialog() {
        String[] languageTags = {
                LanguageManager.SYSTEM,
                LanguageManager.KOREAN,
                LanguageManager.ENGLISH
        };
        String[] labels = {
                getString(R.string.language_system),
                getString(R.string.language_korean),
                getString(R.string.language_english)
        };
        String currentLanguage = LanguageManager.currentLanguage(this);
        int[] selectedIndex = {0};
        for (int index = 0; index < languageTags.length; index++) {
            if (languageTags[index].equals(currentLanguage)) {
                selectedIndex[0] = index;
                break;
            }
        }

        new AlertDialog.Builder(this)
                .setTitle(R.string.language_title)
                .setSingleChoiceItems(labels, selectedIndex[0], (dialog, which) -> selectedIndex[0] = which)
                .setNegativeButton(R.string.action_cancel, null)
                .setPositiveButton(R.string.language_apply, (dialog, which) ->
                        LanguageManager.setLanguage(this, languageTags[selectedIndex[0]]))
                .show();
    }

    private void confirmAccountDeletion() {
        new AlertDialog.Builder(this)
                .setTitle(R.string.delete_account_title)
                .setMessage(R.string.delete_account_message)
                .setNegativeButton(R.string.action_cancel, null)
                .setPositiveButton(R.string.delete_account_action, (dialog, which) -> new com.fitcommit.app.services.AuthService(this)
                        .deleteAccount(new com.fitcommit.app.services.AuthService.AuthCallback<Void>() {
                            @Override
                            public void onSuccess(Void result) {
                                runOnUiThread(() -> {
                                    UiUtils.toast(MainActivity.this, getString(R.string.account_deleted));
                                    startActivity(new Intent(MainActivity.this, LoginActivity.class));
                                    finish();
                                });
                            }

                            @Override
                            public void onError(String message) {
                                runOnUiThread(() -> UiUtils.toast(MainActivity.this, getString(R.string.account_delete_failed, message)));
                            }
                        }))
                .show();
    }

}
