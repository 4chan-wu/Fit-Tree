package com.fitcommit.app.adapters;

import android.app.AlertDialog;
import android.app.Dialog;
import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.text.InputFilter;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.widget.*;

import com.fitcommit.app.R;
import com.fitcommit.app.models.ChatMessage;
import com.fitcommit.app.utils.UiUtils;
import java.util.function.BiConsumer;

/** All choices are scoped to the immutable message object, never a RecyclerView position. */
@android.annotation.SuppressLint("ViewConstructor") // Created only by the RecyclerView adapter with a specific reply.
final class ReplyActions extends LinearLayout {
    final ChatMessage bound;
    private final BiConsumer<ChatMessage, ChatMessage.Review> submit;
    private final int brand, muted;
    private final ImageButton up, down, more;
    private final TextView notice, reported;
    private final Button retry;

    ReplyActions(Context context, ChatMessage message, BiConsumer<ChatMessage,ChatMessage.Review> submit) {
        super(context);
        this.bound = message;
        this.submit = submit;
        brand = context.getColor(R.color.fit_primary_dark);
        muted = context.getColor(R.color.fit_text_secondary);
        setOrientation(VERTICAL);
        setPaddingRelative(dp(44),0,0,0);
        LinearLayout bar = new LinearLayout(context);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        addView(bar);
        up = icon(bar, R.drawable.ic_patri_thumb, R.string.patri_up);
        down = icon(bar, R.drawable.ic_patri_thumb, R.string.patri_down);
        down.setRotation(180);
        more = icon(bar, R.drawable.ic_patri_more, R.string.patri_more);
        reported = label(R.string.patri_reported, 13);
        bar.addView(reported);
        notice = label(R.string.patri_review_error, 13);
        notice.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
        addView(notice);
        retry = button(R.string.patri_retry, false);
        addView(retry);
        up.setOnClickListener(v -> rate("up".equals(bound.rating) ? null : "up", null));
        down.setOnClickListener(v -> {
            if ("down".equals(bound.rating)) rate(null, null);
            else sheet(false);
        });
        more.setOnClickListener(v -> {
            PopupMenu menu = new PopupMenu(context, v);
            menu.getMenu().add(bound.reported ? R.string.patri_reported : R.string.patri_report)
                    .setEnabled(!bound.reported);
            menu.setOnMenuItemClickListener(item -> { sheet(true); return true; });
            menu.show();
        });
        retry.setOnClickListener(v -> {
            if (bound.retry != null) submit.accept(bound, bound.retry);
        });
        render();
    }

    private int dp(int n) { return UiUtils.dp(getContext(), n); }
    private TextView label(int title, int size) {
        TextView label = new TextView(getContext());
        label.setText(title);
        label.setTextSize(size);
        label.setTextColor(muted);
        return label;
    }
    private Button button(int title, boolean primary) {
        Button button = new Button(getContext(), null, 0,
                primary ? R.style.FitButton_Primary : R.style.FitButton_Tertiary);
        button.setMinHeight(dp(48));
        button.setText(title);
        button.setAllCaps(false);
        button.setTextColor(primary ? getContext().getColor(R.color.fit_on_dark) : brand);
        return button;
    }

    private ImageButton icon(LinearLayout row, int image, int name) {
        ImageButton button = new ImageButton(getContext(),null,android.R.attr.borderlessButtonStyle);
        button.setImageResource(image);
        button.setContentDescription(getContext().getString(name));
        button.setPadding(dp(13),dp(13),dp(13),dp(13));
        row.addView(button,dp(48),dp(48));
        return button;
    }

    void render() {
        up.setSelected("up".equals(bound.rating));
        down.setSelected("down".equals(bound.rating));
        for (ImageButton icon : new ImageButton[]{up,down,more}) {
            icon.setImageTintList(ColorStateList.valueOf(icon.isSelected() ? brand : muted));
            icon.setEnabled(!bound.savingReview);
            icon.setAlpha(bound.savingReview ? .5f : 1f);
        }
        reported.setVisibility(bound.reported ? VISIBLE : GONE);
        notice.setVisibility(bound.reviewNotice == 0 ? GONE : VISIBLE);
        if (bound.reviewNotice != 0) notice.setText(bound.reviewNotice);
        retry.setVisibility(bound.retry == null ? GONE : VISIBLE);
    }

    private void rate(String rating,String reason) {
        submit.accept(bound,new ChatMessage.Review(false,rating,reason,null));
    }

    private void sheet(boolean report) {
        Context context = getContext();
        Dialog dialog = new Dialog(context);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        ScrollView scroll = new ScrollView(context);
        LinearLayout form = new LinearLayout(context);
        form.setOrientation(VERTICAL);
        form.setBackgroundResource(R.drawable.bg_card);
        form.setPadding(dp(20),dp(22),dp(20),dp(20));
        scroll.addView(form);
        TextView title = label(report ? R.string.patri_report : R.string.patri_down_title, 19);
        title.setTextColor(context.getColor(R.color.fit_text));
        title.setPadding(0,0,0,dp(10));
        form.addView(title);
        RadioGroup options = new RadioGroup(context);
        form.addView(options);
        String[] keys = report ? new String[]{"offensive","hate","sexual","danger","privacy","incorrect","other"}
                : new String[]{"taste","closet","occasion","detail","incorrect","other"};
        String[] labels = getResources().getStringArray(report ? R.array.patri_reports : R.array.patri_feedback);
        for (int i=0; i<keys.length; i++) {
            RadioButton choice = new RadioButton(context);
            choice.setId(View.generateViewId());
            choice.setTag(keys[i]);
            choice.setMinHeight(dp(48));
            choice.setText(labels[i]);
            choice.setTextColor(context.getColor(R.color.fit_text));
            choice.setButtonTintList(new ColorStateList(
                    new int[][]{new int[]{android.R.attr.state_checked},new int[]{}},
                    new int[]{brand,muted}));
            options.addView(choice,LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT);
        }
        EditText details = new EditText(context);
        if (report) {
            details.setHint(R.string.patri_details);
            details.setMinHeight(dp(64));
            details.setMaxLines(4);
            details.setTextColor(context.getColor(R.color.fit_text));
            details.setHintTextColor(muted);
            details.setFilters(new InputFilter[]{new InputFilter.LengthFilter(500)});
            form.addView(details);
            form.addView(label(R.string.patri_no_pii,13));
        }
        Button send = button(report ? R.string.patri_submit : R.string.patri_rate, true);
        send.setEnabled(!report);
        send.setAlpha(report ? .5f : 1);
        options.setOnCheckedChangeListener((group,id) -> {
            send.setEnabled(true);
            send.setAlpha(1);
        });
        send.setOnClickListener(v -> {
            View selected = options.findViewById(options.getCheckedRadioButtonId());
            String reason = selected == null ? null : (String) selected.getTag();
            if (!report) { dialog.dismiss(); rate("down", reason); return; }
            if (reason == null) return;
            String detail = details.getText().toString().trim();
            new AlertDialog.Builder(context).setTitle(R.string.patri_confirm)
                    .setMessage(R.string.patri_review_info)
                    .setNegativeButton(R.string.action_cancel,null)
                    .setPositiveButton(R.string.patri_submit,(d,which) -> {
                        dialog.dismiss();
                        submit.accept(bound,new ChatMessage.Review(true,null,reason,detail));
                    }).show();
        });
        LayoutParams primary = new LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT);
        primary.topMargin = dp(16);
        form.addView(send, primary);
        Button cancel = button(R.string.action_cancel,false);
        cancel.setOnClickListener(v -> dialog.dismiss());
        LayoutParams secondary = new LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT);
        secondary.topMargin = dp(8);
        form.addView(cancel, secondary);
        dialog.setContentView(scroll);
        Window window = dialog.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        window.setGravity(Gravity.BOTTOM);
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        dialog.show();
        window.setLayout(Math.min(dp(560),getResources().getDisplayMetrics().widthPixels),
                WindowManager.LayoutParams.WRAP_CONTENT);
    }
}
