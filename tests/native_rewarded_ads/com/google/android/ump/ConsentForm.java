package com.google.android.ump;

import android.app.Activity;
public final class ConsentForm {
    public interface OnConsentFormDismissedListener { void onConsentFormDismissed(FormError error); }
    public int shows;
    public OnConsentFormDismissedListener dismissed;
    public void show(Activity owner, OnConsentFormDismissedListener callback) {
        if (owner.isDestroyed() || owner.isFinishing()) throw new AssertionError("Form used dead Activity");
        shows++;
        dismissed = callback;
    }
}
