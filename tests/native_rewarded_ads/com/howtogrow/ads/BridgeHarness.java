package com.howtogrow.ads;

import android.app.Activity;
import android.content.Context;
import android.os.Handler;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.rewarded.RewardItem;
import com.google.android.gms.ads.rewarded.RewardedAd;
import com.google.android.ump.ConsentForm;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.FormError;
import com.google.android.ump.UserMessagingPlatform;

/** Public bridge API tests. Each named scenario receives a clean JVM. */
public final class BridgeHarness {
    // Passed independently by the runner for the isolated production-config fixture.
    private static final String EXPECTED_UNIT = System.getProperty("bazal.test.expectedUnit",
        "ca-app-pub-3940256099942544/5224354917");
    private static final String ID = "0123456789abcdef0123456789abcdef";
    private static final String NEXT_ID = "abcdef0123456789abcdef0123456789";
    private static final ConsentInformation UMP = UserMessagingPlatform.information;
    private static Activity owner;
    private static int checks;

    private static void check(boolean condition, String detail) {
        checks++;
        if (!condition) throw new AssertionError(detail + " | bridge=" + RewardedWheelBridge.getState());
    }
    private static boolean field(String key, String value) {
        return RewardedWheelBridge.getState().contains("\"" + key + "\":\"" + value + "\"");
    }
    private static boolean flag(String key) {
        return RewardedWheelBridge.getState().contains("\"" + key + "\":true");
    }
    private static void start() {
        owner = new Activity();
        RewardedWheelBridge.initialize(owner);
        Handler.runReady();
    }
    private static void request(String id) {
        check(RewardedWheelBridge.request(id), "Valid request accepted");
        Handler.runReady();
        check(field("id", id) && field("status", "consent"), "Request is pending consent");
    }
    private static void noAds(String detail) {
        check(MobileAds.initializations.isEmpty() && RewardedAd.loads.isEmpty(), detail);
    }
    private static void allowed() {
        UMP.status = ConsentInformation.ConsentStatus.NOT_REQUIRED;
        UMP.allowed = true;
        UMP.updates.get(UMP.updates.size() - 1).success().onConsentInfoUpdateSuccess();
        Handler.runReady();
    }
    private static void completeInitialization() throws Exception {
        long deadline = System.nanoTime() + 3_000_000_000L;
        while (MobileAds.initializations.isEmpty() && System.nanoTime() < deadline) {
            Thread.sleep(1);
            Handler.runReady();
        }
        check(MobileAds.initializations.size() == 1, "SDK initializes once after UMP permission");
        MobileAds.initializations.get(0).accept(new Object());
        Handler.runReady();
    }
    private static void readyToLoad() throws Exception {
        request(ID);
        allowed();
        completeInitialization();
        check(RewardedAd.loads.size() == 1 && field("status", "loading"), "One ad request starts");
        check(RewardedAd.loads.get(0).unit().equals(EXPECTED_UNIT),
            "The exact expected configured rewarded unit is used");
        check(!flag("earned") && Context.preferences.commits == 0, "Loading does not grant or persist a reward");
    }
    private static RewardedAd showAd() throws Exception {
        readyToLoad();
        RewardedAd ad = new RewardedAd();
        RewardedAd.loads.get(0).callback().onAdLoaded(ad);
        check(ad.shows == 1 && field("status", "showing") && flag("ad_visible"), "Loaded ad is shown once and exposed as visible");
        return ad;
    }
    private static void requiredFormLoading() {
        request(ID);
        UMP.status = ConsentInformation.ConsentStatus.REQUIRED;
        UMP.options = ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
        UMP.updates.get(0).success().onConsentInfoUpdateSuccess();
        check(UserMessagingPlatform.forms.size() == 1 && field("privacy_status", "loading_form"),
            "Required consent form loads before any ad");
        noAds("Loading a consent form does not initialize advertising");
    }
    private static void establishOptions() {
        request(ID);
        UMP.options = ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
        UMP.status = ConsentInformation.ConsentStatus.UNKNOWN;
        UMP.updates.get(0).failure().onConsentInfoUpdateFailure(new FormError());
        check(field("status", "failed") && flag("privacy_required"), "SDK privacy entry requirement is exposed");
        RewardedWheelBridge.acknowledge(ID);
        check(field("status", "idle"), "Failed unearned request can be acknowledged");
    }

    public static void main(String[] args) throws Exception {
        String scenario = args[0];
        start();
        check(field("ads_mode", System.getProperty("bazal.test.expectedMode", "test")),
            "Bridge exposes the exact configured ads mode");
        if (!scenario.equals("cold_start") && !scenario.startsWith("startup_")) {
            UMP.updates.get(0).success().onConsentInfoUpdateSuccess();
            Handler.runReady();
            // Keep later callback indices focused on the voluntary request.
            UMP.updates.clear();
        }
        switch (scenario) {
            case "cold_start" -> {
                check(field("status", "idle") && !flag("earned"), "Cold start has no receipt");
                check(UMP.updates.size() == 1 && field("privacy_status", "checking"), "Cold start refreshes SDK privacy information");
                check(!RewardedWheelBridge.request(ID), "An ad request cannot race the startup refresh");
                check(!RewardedWheelBridge.showPrivacyOptions(), "Unrequired privacy form is unavailable");
                UMP.status = ConsentInformation.ConsentStatus.REQUIRED;
                UMP.updates.get(0).success().onConsentInfoUpdateSuccess();
                check(field("privacy_status", "ready") && UserMessagingPlatform.forms.isEmpty(), "Startup refresh does not interrupt game with a form");
                noAds("Opening game does not initialize or load ads");
            }
            case "startup_privacy" -> {
                UMP.options = ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
                UMP.updates.get(0).success().onConsentInfoUpdateSuccess();
                check(flag("privacy_required") && field("privacy_status", "ready"), "Previously required privacy entry is restored without another ad request");
                check(RewardedWheelBridge.showPrivacyOptions(), "Previously required privacy entry is interactive after startup");
                Handler.runReady();
                check(UserMessagingPlatform.privacyForms.size() == 1, "Restored entry opens SDK options");
                noAds("Restored privacy entry does not load advertising");
            }
            case "startup_timeout" -> {
                Handler.advance(60_000);
                check(field("privacy_status", "failed") && field("status", "idle"), "Startup network timeout leaves game idle and retryable");
                request(ID);
                UMP.updates.get(0).success().onConsentInfoUpdateSuccess();
                check(field("privacy_status", "checking") && field("status", "consent"), "Late startup callback cannot complete a newer request");
                noAds("Startup timeout does not enable advertising");
            }
            case "startup_replacement" -> {
                Activity old = owner;
                owner = new Activity();
                RewardedWheelBridge.initialize(owner);
                Handler.runReady();
                check(UMP.updates.size() == 2, "Activity replacement obtains current privacy information");
                UMP.options = ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
                UMP.updates.get(0).success().onConsentInfoUpdateSuccess();
                check(field("privacy_status", "checking"), "Obsolete startup callback cannot complete replacement refresh");
                RewardedWheelBridge.detach(old);
                UMP.updates.get(1).success().onConsentInfoUpdateSuccess();
                check(field("privacy_status", "ready") && flag("privacy_required"), "Replacement refresh wins");
                noAds("Activity replacement never starts ads");
            }
            case "invalid_requests" -> {
                for (String bad : new String[]{null, "", "short", "0123456789ABCDEF0123456789ABCDEF"})
                    check(!RewardedWheelBridge.request(bad), "Malformed receipt ID rejected");
                owner.finishing = true;
                check(!RewardedWheelBridge.request(ID), "Finishing Activity rejected");
                owner.finishing = false;
                owner.destroyed = true;
                check(!RewardedWheelBridge.request(ID), "Destroyed Activity rejected");
                check(field("status", "idle") && UMP.updates.isEmpty(), "Invalid requests leave state unchanged");
            }
            case "required_consent" -> {
                requiredFormLoading();
                ConsentForm form = new ConsentForm();
                UserMessagingPlatform.forms.get(0).success().onConsentFormLoadSuccess(form);
                check(form.shows == 1 && field("privacy_status", "form"), "Required form is shown");
                check(!RewardedWheelBridge.request(NEXT_ID), "Second request cannot bypass active consent");
                RewardedWheelBridge.acknowledge(ID);
                Handler.advance(120_000);
                check(field("status", "consent") && field("id", ID), "Reading form has no deadline or game-side cancellation");
                noAds("Neither waiting nor consent form gives SDK permission by itself");
                check(!flag("earned") && Context.preferences.commits == 0, "Consent form is not a reward");
                UMP.allowed = true;
                UMP.status = ConsentInformation.ConsentStatus.OBTAINED;
                form.dismissed.onConsentFormDismissed(null);
                completeInitialization();
                check(RewardedAd.loads.size() == 1 && !flag("earned"), "Allowed choice leads only to ad loading");
            }
            case "denied_consent" -> {
                requiredFormLoading();
                ConsentForm form = new ConsentForm();
                UserMessagingPlatform.forms.get(0).success().onConsentFormLoadSuccess(form);
                form.dismissed.onConsentFormDismissed(null);
                check(field("status", "failed") && flag("privacy_error") && !flag("earned"), "Non-permitting choice fails without reward");
                noAds("Non-permitting choice never initializes ads");
                RewardedWheelBridge.acknowledge(ID);
                request(NEXT_ID);
                check(UMP.updates.size() == 2, "Retry refreshes UMP instead of trusting a game cache");
            }
            case "update_error" -> {
                request(ID);
                UMP.updates.get(0).failure().onConsentInfoUpdateFailure(new FormError());
                check(field("status", "failed") && flag("privacy_error") && !flag("earned"), "Network failure without SDK permission fails closed");
                noAds("Network error does not bypass consent");
                RewardedWheelBridge.acknowledge(ID);
                check(field("status", "idle"), "Error receipt is removable");
            }
            case "cached_permission" -> {
                request(ID);
                UMP.allowed = true;
                UMP.updates.get(0).failure().onConsentInfoUpdateFailure(new FormError());
                completeInitialization();
                check(RewardedAd.loads.size() == 1 && !flag("earned"), "SDK permission remains authoritative after update error");
                check(flag("privacy_error"), "Update error remains visible in snapshot");
            }
            case "form_error" -> {
                requiredFormLoading();
                UserMessagingPlatform.forms.get(0).failure().onConsentFormLoadFailure(new FormError());
                check(field("status", "failed") && !flag("earned"), "Form loading error fails without reward");
                noAds("Form loading error without SDK permission cannot load ads");
            }
            case "consent_timeout" -> {
                request(ID);
                Handler.advance(60_000);
                check(field("status", "failed") && flag("privacy_error"), "Consent network wait is bounded");
                UMP.status = ConsentInformation.ConsentStatus.REQUIRED;
                UMP.allowed = true;
                UMP.updates.get(0).success().onConsentInfoUpdateSuccess();
                check(UserMessagingPlatform.forms.isEmpty(), "Late update cannot open a form after timeout");
                noAds("Late update cannot initialize ads after timeout");
                RewardedWheelBridge.acknowledge(ID);
                request(NEXT_ID);
                UMP.updates.get(0).failure().onConsentInfoUpdateFailure(new FormError());
                check(field("id", NEXT_ID) && field("status", "consent"), "Old update cannot fail the next request");
            }
            case "form_timeout" -> {
                requiredFormLoading();
                Handler.advance(60_000);
                ConsentForm late = new ConsentForm();
                UserMessagingPlatform.forms.get(0).success().onConsentFormLoadSuccess(late);
                check(field("status", "failed") && late.shows == 0, "Late form cannot appear after form-load timeout");
                noAds("Timed-out form cannot initialize ads");
            }
            case "ad_timeout" -> {
                readyToLoad();
                Handler.advance(60_000);
                check(field("status", "failed") && !flag("earned"), "Ad load timeout cannot reward");
                RewardedAd late = new RewardedAd();
                RewardedAd.loads.get(0).callback().onAdLoaded(late);
                check(late.shows == 0, "Ad cannot appear after timeout");
                RewardedWheelBridge.acknowledge(ID);
                check(field("status", "idle"), "Timed-out request is removable");
            }
            case "initialization_timeout" -> {
                request(ID);
                allowed();
                Handler.advance(60_000);
                check(field("status", "failed"), "SDK initialization wait is bounded");
                RewardedWheelBridge.acknowledge(ID);
                completeInitialization();
                check(RewardedAd.loads.isEmpty(), "Late SDK initialization does not resurrect canceled request");
                request(NEXT_ID);
                allowed();
                check(MobileAds.initializations.size() == 1 && RewardedAd.loads.size() == 1,
                    "Next request reuses completed initialization and loads only its own ad");
            }
            case "cancel_loading" -> {
                readyToLoad();
                RewardedWheelBridge.acknowledge(ID);
                check(field("status", "idle"), "Loading can be canceled");
                RewardedAd late = new RewardedAd();
                RewardedAd.loads.get(0).callback().onAdLoaded(late);
                check(late.shows == 0 && !flag("earned"), "Canceled ad cannot show or earn");
                request(NEXT_ID);
                allowed();
                RewardedAd.loads.get(0).callback().onAdFailedToLoad(new LoadAdError());
                check(field("id", NEXT_ID) && field("status", "loading"), "Old ad error cannot fail new request");
                check(MobileAds.initializations.size() == 1 && RewardedAd.loads.size() == 2, "SDK initialization is reused");
            }
            case "cancel_loading_storage_error" -> {
                readyToLoad();
                Context.preferences.commitSucceeds = false;
                RewardedWheelBridge.acknowledge(ID);
                check(field("status", "idle") && field("id", ""),
                    "Unavailable storage cannot prevent cancellation of an unearned loading ad");
                RewardedAd late = new RewardedAd();
                RewardedAd.loads.get(0).callback().onAdLoaded(late);
                check(late.shows == 0 && !flag("earned"), "Late ad cannot appear after cancellation even if storage is unavailable");
                check(Context.preferences.commits == 0, "Unearned cancellation needs no receipt deletion");
                request(NEXT_ID);
                check(field("id", NEXT_ID), "Unearned canceled token does not block a later request");
            }
            case "unearned_error_storage_error" -> {
                request(ID);
                UMP.updates.get(0).failure().onConsentInfoUpdateFailure(new FormError());
                Context.preferences.commitSucceeds = false;
                RewardedWheelBridge.acknowledge(ID);
                check(field("status", "idle") && field("id", ""), "Failed consent request can be cleared with unavailable storage");
                request(NEXT_ID);
                allowed();
                completeInitialization();
                RewardedAd.loads.get(0).callback().onAdFailedToLoad(new LoadAdError());
                RewardedWheelBridge.acknowledge(NEXT_ID);
                check(field("status", "idle") && field("id", "") && !flag("earned"),
                    "Unearned ad network failure can be cleared with unavailable storage");
                check(Context.preferences.commits == 0, "No nonexistent earned receipt is deleted on error cleanup");
            }
            case "permission_before_load" -> {
                request(ID);
                allowed();
                // Let the background initialization call happen while permission is
                // true; only its completion must observe the revoked state.
                long deadline = System.nanoTime() + 3_000_000_000L;
                while (MobileAds.initializations.isEmpty() && System.nanoTime() < deadline) Thread.sleep(1);
                check(MobileAds.initializations.size() == 1, "SDK initialization was requested");
                UMP.allowed = false;
                MobileAds.initializations.get(0).accept(new Object());
                Handler.runReady();
                check(RewardedAd.loads.isEmpty() && field("status", "failed"), "Permission is rechecked before load");
            }
            case "permission_before_show" -> {
                readyToLoad();
                UMP.allowed = false;
                RewardedAd ad = new RewardedAd();
                RewardedAd.loads.get(0).callback().onAdLoaded(ad);
                check(ad.shows == 0 && field("status", "failed"), "Permission is rechecked before show");
            }
            case "load_failure" -> {
                readyToLoad();
                RewardedAd.loads.get(0).callback().onAdFailedToLoad(new LoadAdError());
                check(field("status", "failed") && !flag("earned") && Context.preferences.commits == 0,
                    "Ad network failure does not persist an earned receipt");
            }
            case "dismiss_unearned" -> {
                RewardedAd ad = showAd();
                ad.fullScreen.onAdDismissedFullScreenContent();
                check(field("status", "closed") && !flag("earned"), "Dismissal alone is not a reward");
                ad.reward.accept(new RewardItem());
                check(!flag("earned") && Context.preferences.commits == 0, "Reward callback after closed flow is ignored");
            }
            case "earned_once" -> {
                RewardedAd ad = showAd();
                ad.reward.accept(new RewardItem());
                check(flag("earned") && ID.equals(Context.preferences.values.get("earned")), "Earned receipt persists before game acknowledgment");
                ad.reward.accept(new RewardItem());
                check(Context.preferences.commits == 1, "Duplicate SDK reward callback is idempotent");
                RewardedWheelBridge.acknowledge(NEXT_ID);
                check(ID.equals(Context.preferences.values.get("earned")), "Wrong acknowledgment cannot erase receipt");
                RewardedWheelBridge.acknowledge(ID);
                check(!Context.preferences.values.containsKey("earned") && field("status", "showing"),
                    "Durably saved game receipt is acknowledged without detaching visible ad");
                check(!RewardedWheelBridge.request(NEXT_ID), "A second ad cannot start while current ad is visible");
                ad.fullScreen.onAdDismissedFullScreenContent();
                check(field("status", "idle") && !flag("earned"), "Dismissal completes acknowledged flow");
            }
            case "receipt_write_retry" -> {
                RewardedAd ad = showAd();
                Context.preferences.commitSucceeds = false;
                ad.reward.accept(new RewardItem());
                int failedWriteCount = Context.preferences.commits;
                ad.reward.accept(new RewardItem());
                check(Context.preferences.commits == failedWriteCount && !Context.preferences.values.containsKey("earned"),
                    "Duplicate reward callback does not create another receipt while its first write is pending");
                check(field("status", "receipt") && !flag("earned") && flag("ad_visible"),
                    "Failed receipt write is not durable, and its still-visible ad remains distinguishable");
                check(!RewardedWheelBridge.request(NEXT_ID), "Pending receipt cannot be replaced by another request");
                Context.preferences.commitSucceeds = true;
                int beforeRetry = Context.preferences.commits;
                check(flag("earned") && field("status", "showing") && ID.equals(Context.preferences.values.get("earned")),
                    "Polling retries the same receipt and exposes reward only after a successful write");
                check(Context.preferences.commits == beforeRetry + 1, "A successful receipt retry writes once");
                RewardedWheelBridge.getState();
                RewardedWheelBridge.getState();
                check(Context.preferences.commits == beforeRetry + 1, "Durable receipt polling does not keep rewriting storage");
            }
            case "receipt_dismiss_retry" -> {
                RewardedAd ad = showAd();
                Context.preferences.commitSucceeds = false;
                ad.reward.accept(new RewardItem());
                ad.fullScreen.onAdDismissedFullScreenContent();
                check(field("status", "receipt") && !flag("earned") && field("id", ID) && !flag("ad_visible"),
                    "Dismissal does not turn an unpersisted earned reward into an unearned canceled ad");
                RewardedWheelBridge.acknowledge(ID);
                check(field("id", ID) && field("status", "receipt"), "Failed cleanup cannot clear pending in-memory receipt");
                Context.preferences.commitSucceeds = true;
                check(flag("earned") && field("status", "closed") && ID.equals(Context.preferences.values.get("earned")),
                    "Receipt can become durable after the ad has closed");
                RewardedWheelBridge.acknowledge(ID);
                check(field("status", "idle") && !Context.preferences.values.containsKey("earned"),
                    "Closed receipt finishes after successful persistence and game acknowledgment");
            }
            case "receipt_detach_retry" -> {
                RewardedAd ad = showAd();
                Context.preferences.commitSucceeds = false;
                ad.reward.accept(new RewardItem());
                RewardedWheelBridge.detach(owner);
                owner = new Activity();
                RewardedWheelBridge.initialize(owner);
                check(field("status", "receipt") && field("id", ID) && !flag("earned") && !flag("ad_visible"),
                    "Activity replacement within the process preserves the pending in-memory receipt");
                Context.preferences.commitSucceeds = true;
                check(flag("earned") && field("status", "closed") && ID.equals(Context.preferences.values.get("earned")),
                    "Receipt retries successfully on the replacement Activity");
                check(RewardedAd.loads.size() == 1, "Receipt retry does not request another ad");
            }
            case "receipt_ack_retry" -> {
                RewardedAd ad = showAd();
                ad.reward.accept(new RewardItem());
                Context.preferences.commitSucceeds = false;
                RewardedWheelBridge.acknowledge(ID);
                check(field("id", ID) && flag("earned") && ID.equals(Context.preferences.values.get("earned")),
                    "Failed receipt removal preserves the receipt and does not acknowledge early");
                ad.fullScreen.onAdDismissedFullScreenContent();
                check(field("status", "closed") && flag("earned") && field("id", ID),
                    "Dismissal cannot clear a receipt whose removal failed");
                check(!RewardedWheelBridge.request(NEXT_ID), "Unremoved receipt still prevents replacement");
                Context.preferences.commitSucceeds = true;
                RewardedWheelBridge.acknowledge(ID);
                check(field("status", "idle") && !flag("earned") && !Context.preferences.values.containsKey("earned"),
                    "Retrying successful removal clears exactly the settled receipt");
                int committed = Context.preferences.commits;
                RewardedWheelBridge.acknowledge(ID);
                check(Context.preferences.commits == committed, "Duplicate acknowledgment after completion is inert");
            }
            case "persisted_receipt" -> {
                Context.preferences.values.put("earned", ID);
                RewardedWheelBridge.initialize(owner);
                check(field("id", ID) && field("status", "closed") && flag("earned"), "Startup restores pending earned receipt");
                check(!RewardedWheelBridge.request(NEXT_ID), "Unacknowledged receipt blocks replacement");
                noAds("Restoring a receipt does not request another ad");
                RewardedWheelBridge.acknowledge(ID);
                check(field("status", "idle") && !Context.preferences.values.containsKey("earned"), "Saved receipt can finish after restart");
            }
            case "detach_update" -> {
                request(ID);
                RewardedWheelBridge.detach(owner);
                UMP.status = ConsentInformation.ConsentStatus.REQUIRED;
                UMP.updates.get(0).success().onConsentInfoUpdateSuccess();
                check(field("status", "failed") && UserMessagingPlatform.forms.isEmpty(), "Detached Activity cannot open a late form");
                noAds("Detached Activity cannot initialize ads");
                check(!RewardedWheelBridge.request(NEXT_ID), "Detached bridge rejects new requests");
                Activity old = owner;
                owner = new Activity();
                RewardedWheelBridge.initialize(owner);
                Handler.runReady();
                RewardedWheelBridge.detach(old);
                UMP.updates.get(1).success().onConsentInfoUpdateSuccess();
                RewardedWheelBridge.acknowledge(ID);
                request(NEXT_ID);
                check(UMP.updates.size() == 3, "Late detach from old Activity does not detach its replacement");
            }
            case "detach_form" -> {
                requiredFormLoading();
                RewardedWheelBridge.detach(owner);
                ConsentForm form = new ConsentForm();
                UserMessagingPlatform.forms.get(0).success().onConsentFormLoadSuccess(form);
                check(form.shows == 0 && field("status", "failed"), "Form cannot show on detached Activity");
            }
            case "detach_showing" -> {
                RewardedAd ad = showAd();
                RewardedWheelBridge.detach(owner);
                ad.reward.accept(new RewardItem());
                check(field("status", "failed") && !flag("earned") && Context.preferences.commits == 0,
                    "Obsolete ad callback after Activity detaches cannot earn");
            }
            case "detach_earned" -> {
                RewardedAd ad = showAd();
                ad.reward.accept(new RewardItem());
                RewardedWheelBridge.detach(owner);
                RewardedWheelBridge.initialize(new Activity());
                check(field("status", "closed") && flag("earned") && ID.equals(Context.preferences.values.get("earned")),
                    "Activity replacement preserves an earned receipt for durable game settlement");
            }
            case "privacy_options" -> {
                establishOptions();
                check(RewardedWheelBridge.showPrivacyOptions(), "Required privacy options are available");
                Handler.runReady();
                check(field("privacy_status", "options") && UserMessagingPlatform.privacyForms.size() == 1,
                    "Options form is opened once");
                check(!RewardedWheelBridge.showPrivacyOptions() && !RewardedWheelBridge.request(NEXT_ID),
                    "Options cannot overlap another form or ad request");
                UserMessagingPlatform.privacyForms.get(0).onConsentFormDismissed(null);
                check(field("privacy_status", "ready") && field("status", "idle") && !flag("earned"),
                    "Changing privacy choices never starts or rewards a spin");
                noAds("Privacy options never initialize advertising");
                UMP.options = ConsentInformation.PrivacyOptionsRequirementStatus.NOT_REQUIRED;
                check(RewardedWheelBridge.showPrivacyOptions(), "Existing required entry can refresh its current SDK requirement");
                Handler.runReady();
                UserMessagingPlatform.privacyForms.get(1).onConsentFormDismissed(null);
                check(!flag("privacy_required") && !RewardedWheelBridge.showPrivacyOptions(), "Unrequired entry becomes unavailable");
            }
            case "privacy_error" -> {
                establishOptions();
                check(RewardedWheelBridge.showPrivacyOptions(), "Options request accepted");
                Handler.runReady();
                UserMessagingPlatform.privacyForms.get(0).onConsentFormDismissed(new FormError());
                check(flag("privacy_error") && field("privacy_status", "failed") && field("status", "idle"),
                    "Options failure is exposed without creating a spin");
                check(RewardedWheelBridge.showPrivacyOptions(), "Options failure can be retried");
                Handler.runReady();
                RewardedWheelBridge.detach(owner);
                UMP.options = ConsentInformation.PrivacyOptionsRequirementStatus.NOT_REQUIRED;
                UserMessagingPlatform.privacyForms.get(1).onConsentFormDismissed(null);
                check(field("privacy_status", "idle") && flag("privacy_required"), "Detached options callback cannot mutate new snapshot");
                noAds("Failed or stale privacy options cannot start advertising");
            }
            default -> throw new IllegalArgumentException("Unknown scenario: " + scenario);
        }
        System.out.println("PASS " + scenario + " checks=" + checks);
    }
}
