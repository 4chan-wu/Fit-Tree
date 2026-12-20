package com.fitcommit.app.activities;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageView;

import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

import com.fitcommit.app.R;
import com.fitcommit.app.services.ProfileStorage;
import com.fitcommit.app.services.TokenManager;
import com.fitcommit.app.utils.UiUtils;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class ProfileEditActivity extends ThemedComponentActivity {
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private String accountID;
    private byte[] photo;
    private ImageView avatar;
    private Button choosePhoto, save;
    private boolean saving;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        accountID = new TokenManager(this).getUserId();
        if (accountID == null) { finish(); return; }
        var photoPicker = registerForActivityResult(new ActivityResultContracts.GetContent(), this::loadPhoto);
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        setContentView(R.layout.screen_profile_edit);
        View root = findViewById(R.id.profileEditRoot);
        ViewCompat.setOnApplyWindowInsetsListener(root, (view, insets) -> {
            var padding = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.ime());
            view.setPadding(padding.left, padding.top, padding.right, padding.bottom);
            return insets;
        });
        ViewCompat.requestApplyInsets(root);
        avatar = findViewById(R.id.profileEditAvatar);
        choosePhoto = findViewById(R.id.profileChoosePhoto);
        save = findViewById(R.id.profileSaveButton);
        findViewById(R.id.profileBackButton).setOnClickListener(v -> finish());
        choosePhoto.setOnClickListener(v -> photoPicker.launch("image/*"));
        save.setOnClickListener(v -> saveProfile());

        ProfileStorage.Profile profile = ProfileStorage.read(this, accountID);
        photo = state == null ? profile.photo() : state.getByteArray("photo");
        field(R.id.profileName).setText(profile.name());
        field(R.id.profileNickname).setText(profile.nickname());
        field(R.id.profileHeight).setText(profile.height());
        field(R.id.profileWeight).setText(profile.weight());
        field(R.id.profileStyle).setText(profile.style());
        renderPhoto();
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putByteArray("photo", photo);
    }

    @Override protected void onDestroy() {
        worker.shutdownNow();
        super.onDestroy();
    }

    private EditText field(int id) { return findViewById(id); }
    private String value(int id) { return field(id).getText().toString().trim(); }

    private void loadPhoto(Uri uri) {
        if (uri == null) return;
        choosePhoto.setEnabled(false);
        save.setEnabled(false);
        worker.execute(() -> {
            byte[] thumbnail = null;
            try { thumbnail = thumbnail(uri); }
            catch (IOException | RuntimeException ignored) { }
            byte[] selected = thumbnail;
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                choosePhoto.setEnabled(true);
                save.setEnabled(true);
                if (selected == null) {
                    UiUtils.toast(this, getString(R.string.profile_photo_failed));
                    return;
                }
                photo = selected;
                renderPhoto();
            });
        });
    }

    private byte[] thumbnail(Uri uri) throws IOException {
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        try (InputStream input = getContentResolver().openInputStream(uri)) {
            BitmapFactory.decodeStream(input, null, options);
        }
        int size = Math.max(options.outHeight, options.outWidth);
        if (size < 1) return null;
        options.inSampleSize = 1;
        while (size / options.inSampleSize > 512) options.inSampleSize *= 2;
        options.inJustDecodeBounds = false;
        try (InputStream input = getContentResolver().openInputStream(uri);
             ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            Bitmap bitmap = BitmapFactory.decodeStream(input, null, options);
            if (bitmap == null) return null;
            Bitmap rotated = com.fitcommit.app.services.BackgroundRemover.orientBitmap(
                    bitmap, exifOrientation(uri));
            rotated.compress(Bitmap.CompressFormat.JPEG, 85, output);
            return output.toByteArray();
        }
    }

    private int exifOrientation(Uri uri) {
        try (InputStream input = getContentResolver().openInputStream(uri)) {
            return input == null ? 1 : new androidx.exifinterface.media.ExifInterface(input)
                    .getAttributeInt(androidx.exifinterface.media.ExifInterface.TAG_ORIENTATION, 1);
        } catch (IOException error) { return 1; }
    }

    private void renderPhoto() {
        if (photo == null) return;
        Bitmap bitmap = BitmapFactory.decodeByteArray(photo, 0, photo.length);
        if (bitmap != null) {
            avatar.setPadding(0, 0, 0, 0);
            avatar.setImageTintList(null);
            avatar.setImageBitmap(bitmap);
        }
    }

    private void saveProfile() {
        if (saving || !accountID.equals(new TokenManager(this).getUserId())) return;
        String height = value(R.id.profileHeight), weight = value(R.id.profileWeight);
        if (!validNumber(height)) { field(R.id.profileHeight).setError(getString(R.string.profile_positive_number)); return; }
        if (!validNumber(weight)) { field(R.id.profileWeight).setError(getString(R.string.profile_positive_number)); return; }
        ProfileStorage.Profile profile = new ProfileStorage.Profile(value(R.id.profileName),
                value(R.id.profileNickname), height.replace(',', '.'), weight.replace(',', '.'),
                value(R.id.profileStyle), photo);
        saving = true;
        save.setEnabled(false);
        choosePhoto.setEnabled(false);
        worker.execute(() -> {
            boolean saved = accountID.equals(new TokenManager(this).getUserId())
                    && ProfileStorage.save(this, accountID, profile);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                if (saved) {
                    finish();
                    return;
                }
                saving = false;
                save.setEnabled(true);
                choosePhoto.setEnabled(true);
                UiUtils.toast(this, getString(R.string.profile_save_failed));
            });
        });
    }

    private static boolean validNumber(String value) {
        if (value.isEmpty()) return true;
        try {
            double number = Double.parseDouble(value.replace(',', '.'));
            return Double.isFinite(number) && number > 0;
        } catch (NumberFormatException ignored) { return false; }
    }
}
