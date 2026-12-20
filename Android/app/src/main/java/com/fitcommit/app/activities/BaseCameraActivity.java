package com.fitcommit.app.activities;

import android.Manifest;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.view.View;
import android.widget.TextView;

import androidx.camera.core.CameraSelector;
import androidx.camera.core.Preview;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.camera.view.PreviewView;
import androidx.core.content.ContextCompat;

import com.fitcommit.app.R;
import com.google.common.util.concurrent.ListenableFuture;

public abstract class BaseCameraActivity extends ThemedComponentActivity {
    private static final int CAMERA_PERMISSION_REQUEST = 4101;

    private PreviewView previewView;
    private TextView statusText;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_camera_preview);

        previewView = findViewById(R.id.cameraPreview);
        statusText = findViewById(R.id.cameraStatusText);

        TextView backText = findViewById(R.id.cameraBackText);
        backText.setOnClickListener(v -> finish());

        ((TextView) findViewById(R.id.cameraTitleText)).setText(getScreenTitle());
        ((TextView) findViewById(R.id.cameraGuideText)).setText(getGuideText());
        ((TextView) findViewById(R.id.analysisTitleText)).setText(getAnalysisTitle());
        ((TextView) findViewById(R.id.analysisBodyText)).setText(getAnalysisBody());

        if (hasCameraPermission()) {
            startCamera();
        } else {
            statusText.setText(R.string.camera_permission_required);
            requestPermissions(new String[]{Manifest.permission.CAMERA}, CAMERA_PERMISSION_REQUEST);
        }
    }

    private boolean hasCameraPermission() {
        return checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED;
    }

    private void startCamera() {
        statusText.setText(R.string.camera_preparing);

        ListenableFuture<ProcessCameraProvider> cameraProviderFuture = ProcessCameraProvider.getInstance(this);
        cameraProviderFuture.addListener(() -> {
            if (isFinishing() || isDestroyed()) return;
            try {
                ProcessCameraProvider cameraProvider = cameraProviderFuture.get();
                Preview preview = new Preview.Builder().build();
                preview.setSurfaceProvider(previewView.getSurfaceProvider());

                CameraSelector cameraSelector = CameraSelector.DEFAULT_BACK_CAMERA;
                cameraProvider.unbindAll();
                cameraProvider.bindToLifecycle(this, cameraSelector, preview);
                statusText.setVisibility(View.GONE);
                onCameraReady();
            } catch (Exception e) {
                statusText.setVisibility(View.VISIBLE);
                statusText.setText(getString(R.string.body_camera_failed, e.getMessage()));
            }
        }, ContextCompat.getMainExecutor(this));
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode != CAMERA_PERMISSION_REQUEST) {
            return;
        }

        if (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            startCamera();
        } else {
            statusText.setText(R.string.camera_permission_denied);
        }
    }

    protected void onCameraReady() {
    }

    protected abstract String getScreenTitle();

    protected abstract String getGuideText();

    protected abstract String getAnalysisTitle();

    protected abstract String getAnalysisBody();
}
