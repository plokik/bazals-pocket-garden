package com.google.android.ump;

import android.app.Activity;
import java.util.ArrayList;
import java.util.List;

public final class ConsentInformation {
    public interface OnConsentInfoUpdateSuccessListener { void onConsentInfoUpdateSuccess(); }
    public interface OnConsentInfoUpdateFailureListener { void onConsentInfoUpdateFailure(FormError error); }
    public static final class ConsentStatus {
        public static final int UNKNOWN = 0, NOT_REQUIRED = 1, REQUIRED = 2, OBTAINED = 3;
    }
    public enum PrivacyOptionsRequirementStatus { UNKNOWN, REQUIRED, NOT_REQUIRED }
    public record Update(Activity owner, OnConsentInfoUpdateSuccessListener success,
                         OnConsentInfoUpdateFailureListener failure) {}
    public final List<Update> updates = new ArrayList<>();
    public boolean allowed;
    public int status = ConsentStatus.UNKNOWN;
    public PrivacyOptionsRequirementStatus options = PrivacyOptionsRequirementStatus.UNKNOWN;
    public void requestConsentInfoUpdate(Activity owner, ConsentRequestParameters params,
            OnConsentInfoUpdateSuccessListener success, OnConsentInfoUpdateFailureListener failure) {
        updates.add(new Update(owner, success, failure));
    }
    public boolean canRequestAds() { return allowed; }
    public int getConsentStatus() { return status; }
    public PrivacyOptionsRequirementStatus getPrivacyOptionsRequirementStatus() { return options; }
    public boolean isConsentFormAvailable() { return status == ConsentStatus.REQUIRED; }
}
