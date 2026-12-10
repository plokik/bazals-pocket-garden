package com.google.android.ump;

import android.app.Activity;
import android.content.Context;
import java.util.ArrayList;
import java.util.List;

public final class UserMessagingPlatform {
    public interface OnConsentFormLoadSuccessListener { void onConsentFormLoadSuccess(ConsentForm form); }
    public interface OnConsentFormLoadFailureListener { void onConsentFormLoadFailure(FormError error); }
    public record Load(OnConsentFormLoadSuccessListener success, OnConsentFormLoadFailureListener failure) {}
    public static final ConsentInformation information = new ConsentInformation();
    public static final List<Load> forms = new ArrayList<>();
    public static final List<ConsentForm.OnConsentFormDismissedListener> privacyForms = new ArrayList<>();
    public static ConsentInformation getConsentInformation(Context context) { return information; }
    public static void loadConsentForm(Context context, OnConsentFormLoadSuccessListener success,
            OnConsentFormLoadFailureListener failure) { forms.add(new Load(success, failure)); }
    public static void showPrivacyOptionsForm(Activity owner, ConsentForm.OnConsentFormDismissedListener listener) {
        if (owner.isDestroyed() || owner.isFinishing()) throw new AssertionError("Privacy form used dead Activity");
        privacyForms.add(listener);
    }
}
