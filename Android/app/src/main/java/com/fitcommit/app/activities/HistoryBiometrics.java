package com.fitcommit.app.activities;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.hardware.biometrics.BiometricManager;
import android.hardware.biometrics.BiometricPrompt;
import android.hardware.fingerprint.FingerprintManager;
import android.os.Build;
import android.os.CancellationSignal;
import android.os.Handler;
import android.os.Looper;

import com.fitcommit.app.R;

final class HistoryBiometrics {
    private HistoryBiometrics() {}

    @SuppressWarnings("deprecation")
    static boolean isAvailable(Context context) {
        if (Build.VERSION.SDK_INT >= 29) {
            BiometricManager manager = context.getSystemService(BiometricManager.class);
            if (manager == null) return false;
            return (Build.VERSION.SDK_INT >= 30
                    ? manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                    : manager.canAuthenticate()) == BiometricManager.BIOMETRIC_SUCCESS;
        }
        FingerprintManager manager = context.getSystemService(FingerprintManager.class);
        return manager != null && manager.isHardwareDetected() && manager.hasEnrolledFingerprints();
    }

    static CancellationSignal request(Activity activity, Runnable approved, Runnable rejected) {
        CancellationSignal cancellation = new CancellationSignal();
        if (!isAvailable(activity)) {
            rejected.run();
            return cancellation;
        }
        if (Build.VERSION.SDK_INT < 28) {
            requestFingerprint(activity, cancellation, approved, rejected);
            return cancellation;
        }
        java.util.concurrent.Executor executor = activity::runOnUiThread;
        BiometricPrompt.Builder prompt = new BiometricPrompt.Builder(activity)
                .setTitle(activity.getString(R.string.profile_biometric_title))
                .setNegativeButton(activity.getString(R.string.action_cancel), executor,
                        (dialog, which) -> rejected.run());
        if (Build.VERSION.SDK_INT >= 30) {
            prompt.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG);
        }
        prompt.build().authenticate(cancellation, executor, new BiometricPrompt.AuthenticationCallback() {
            @Override public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result) {
                if (!activity.isFinishing() && !activity.isDestroyed()) approved.run();
            }

            @Override public void onAuthenticationError(int code, CharSequence message) {
                if (!activity.isFinishing() && !activity.isDestroyed()) rejected.run();
            }
        });
        return cancellation;
    }

    @SuppressWarnings("deprecation")
    private static void requestFingerprint(Activity activity, CancellationSignal cancellation,
                                           Runnable approved, Runnable rejected) {
        AlertDialog dialog = new AlertDialog.Builder(activity)
                .setTitle(R.string.profile_biometric_title)
                .setMessage(R.string.profile_touch_fingerprint)
                .setNegativeButton(R.string.action_cancel, (view, which) -> {
                    cancellation.cancel();
                    rejected.run();
                })
                .setOnCancelListener(view -> {
                    cancellation.cancel();
                    rejected.run();
                })
                .show();
        activity.getSystemService(FingerprintManager.class).authenticate(null, cancellation, 0,
                new FingerprintManager.AuthenticationCallback() {
                    @Override public void onAuthenticationSucceeded(FingerprintManager.AuthenticationResult result) {
                        dialog.dismiss();
                        if (!activity.isFinishing() && !activity.isDestroyed()) approved.run();
                    }

                    @Override public void onAuthenticationError(int code, CharSequence message) {
                        dialog.dismiss();
                        if (!activity.isFinishing() && !activity.isDestroyed()) rejected.run();
                    }

                    @Override public void onAuthenticationFailed() {
                        dialog.setMessage(activity.getString(R.string.profile_touch_fingerprint));
                    }
                }, new Handler(Looper.getMainLooper()));
    }
}
