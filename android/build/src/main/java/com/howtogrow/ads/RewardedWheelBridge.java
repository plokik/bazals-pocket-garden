package com.howtogrow.ads;

import android.app.Activity;
import com.godot.game.BuildConfig;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import androidx.annotation.NonNull;
import com.google.android.gms.ads.AdError;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.FullScreenContentCallback;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.rewarded.RewardedAd;
import com.google.android.gms.ads.rewarded.RewardedAdLoadCallback;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;
import java.lang.ref.WeakReference;
import org.json.JSONObject;

/** Narrow JavaClassWrapper bridge. SDK callbacks never mutate game inventory.
 * An earned receipt survives process death until Godot confirms a durable save.
 * Build configuration selects the unit; no mediators, banners or automatic ad displays.
 */
public final class RewardedWheelBridge {
    private static WeakReference<Activity> activity = new WeakReference<>(null);
    private static SharedPreferences prefs;
    private static final Handler UI = new Handler(Looper.getMainLooper());
    private static String token = "";
    private static String status = "idle";
    private static boolean earned;
    private static boolean receiptPersisted;
    private static volatile boolean initialized;
    private static boolean initializing;
    private static boolean acknowledged;
    // SDK calls stay on the UI thread; Godot reads only these synchronized snapshots.
    private static ConsentInformation consent;
    private static boolean privacyRequired;
    private static boolean privacyError;
    private static String privacyStatus = "idle";
    private static int privacyGeneration;
    private RewardedWheelBridge() {}

    public static synchronized void initialize(Activity owner) {
        if (activity.get() != owner) invalidateActivity();
        activity = new WeakReference<>(owner);
        prefs = owner.getSharedPreferences("fortune_wheel_test_ads", 0);
        String receipt = prefs.getString("earned", "");
        if (!receipt.isEmpty() && token.isEmpty()) {
            token = receipt;
            earned = true;
            receiptPersisted = true;
            status = "closed";
        }
        // Refresh privacy entry requirements on every launch, including for people
        // who do not request another ad. No consent form or ad is shown at startup.
        privacyStatus = "checking";
        privacyError = false;
        int generation = ++privacyGeneration;
        UI.post(() -> refreshOnLaunch(owner, generation));
        UI.postDelayed(() -> finishLaunchRefresh(owner, generation, true), 60000);
    }

    private static void refreshOnLaunch(Activity owner, int generation) {
        synchronized (RewardedWheelBridge.class) {
            if (!ownerValid(owner) || generation != privacyGeneration) return;
        }
        consent = UserMessagingPlatform.getConsentInformation(owner.getApplicationContext());
        consent.requestConsentInfoUpdate(owner, new ConsentRequestParameters.Builder().build(),
            () -> finishLaunchRefresh(owner, generation, false),
            error -> finishLaunchRefresh(owner, generation, true));
        // The SDK can expose a previously required entry while the refresh is pending.
        snapshotPrivacy(privacyError);
    }

    private static synchronized void finishLaunchRefresh(Activity owner, int generation, boolean error) {
        if (!ownerValid(owner) || generation != privacyGeneration) return;
        privacyGeneration++;
        snapshotPrivacy(error);
        privacyStatus = error ? "failed" : "ready";
    }

    public static synchronized void detach(Activity owner) {
        if (activity.get() != owner) return;
        invalidateActivity();
        activity.clear();
    }

    private static void invalidateActivity() {
        privacyGeneration++;
        privacyStatus = "idle";
        if (!token.isEmpty()) status = earned ? "closed" : "failed";
    }

    private static boolean ownerValid(Activity owner) {
        return owner != null && activity.get() == owner && !owner.isFinishing() && !owner.isDestroyed();
    }

    private static boolean privacyBusy() {
        return privacyStatus.equals("checking") || privacyStatus.equals("loading_form")
            || privacyStatus.equals("form") || privacyStatus.equals("options");
    }

    public static synchronized String getState() {
        try {
            // Keep a real earned reward pending after a temporary storage failure.
            // Never expose it as durable (or as an unearned closed ad) until committed.
            if (earned && !receiptPersisted) receiptPersisted = prefs.edit().putString("earned", token).commit();
            return new JSONObject().put("id", token).put("status", earned && !receiptPersisted ? "receipt" : status)
                .put("ads_mode", BuildConfig.BAZAL_ADS_MODE)
                .put("ad_visible", status.equals("showing"))
                .put("earned", earned && receiptPersisted).put("privacy_required", privacyRequired)
                .put("privacy_status", privacyStatus).put("privacy_error", privacyError).toString();
        } catch (Exception ignored) { return "{}"; }
    }

    public static synchronized boolean request(String id) {
        Activity owner = activity.get();
        if (!ownerValid(owner) || !token.isEmpty() || privacyBusy()
                || id == null || !id.matches("[0-9a-f]{32}")) return false;
        token = id;
        status = "consent";
        earned = false;
        receiptPersisted = false;
        acknowledged = false;
        privacyStatus = "checking";
        privacyError = false;
        int generation = ++privacyGeneration;
        UI.post(() -> updateConsent(owner, id, generation));
        UI.postDelayed(() -> consentTimeout(id, generation), 60000);
        return true;
    }

    private static synchronized boolean consentPending(Activity owner, String id, int generation) {
        return ownerValid(owner) && token.equals(id) && status.equals("consent")
            && generation == privacyGeneration;
    }

    private static synchronized void consentTimeout(String id, int generation) {
        // No deadline on a person's reading/choice. Only network/form loading is bounded.
        if (generation != privacyGeneration || !token.equals(id) || !status.equals("consent")
                || privacyStatus.equals("form")) return;
        privacyGeneration++;
        privacyStatus = "failed";
        privacyError = true;
        status = "failed";
    }

    private static void updateConsent(Activity owner, String id, int generation) {
        if (!consentPending(owner, id, generation)) return;
        consent = UserMessagingPlatform.getConsentInformation(owner.getApplicationContext());
        // Refresh on each voluntary ad request, including the first request of every
        // app launch. No cached game flag, forced geography or test bypass is accepted.
        consent.requestConsentInfoUpdate(owner, new ConsentRequestParameters.Builder().build(),
            () -> {
                if (!consentPending(owner, id, generation)) return;
                snapshotPrivacy(false);
                if (consent.getConsentStatus() != ConsentInformation.ConsentStatus.REQUIRED) {
                    finishConsent(owner, id, generation, false);
                    return;
                }
                synchronized (RewardedWheelBridge.class) { privacyStatus = "loading_form"; }
                // Split load and show so a timed-out or destroyed request cannot open
                // a late form above another screen or Activity.
                UserMessagingPlatform.loadConsentForm(owner, form -> {
                    if (!consentPending(owner, id, generation)) return;
                    synchronized (RewardedWheelBridge.class) { privacyStatus = "form"; }
                    form.show(owner, error -> finishConsent(owner, id, generation, error != null));
                }, error -> finishConsent(owner, id, generation, true));
            }, error -> finishConsent(owner, id, generation, true));
    }

    private static synchronized void snapshotPrivacy(boolean error) {
        privacyRequired = consent != null && consent.getPrivacyOptionsRequirementStatus()
            == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
        privacyError = error;
    }

    private static void finishConsent(Activity owner, String id, int generation, boolean error) {
        synchronized (RewardedWheelBridge.class) {
            if (!consentPending(owner, id, generation)) return;
            snapshotPrivacy(error);
            // The SDK may permit ads using a previous valid decision after a network
            // error. The SDK's current answer is the only authority in both paths.
            boolean allowed = consent != null && consent.canRequestAds();
            privacyStatus = allowed ? "ready" : "failed";
            privacyError = error || !allowed;
            status = allowed ? "loading" : "failed";
            if (!allowed) return;
        }
        UI.postDelayed(() -> failIfLoading(id), 60000);
        if (initialized) load(owner, id);
        else if (!initializing) {
            initializing = true;
            new Thread(() -> MobileAds.initialize(owner.getApplicationContext(), result -> {
                UI.post(() -> {
                    initialized = true;
                    initializing = false;
                    Activity current;
                    String currentId;
                    synchronized (RewardedWheelBridge.class) {
                        current = activity.get();
                        currentId = token;
                    }
                    load(current, currentId);
                });
            }), "WheelAdsInit").start();
        }
    }

    public static synchronized boolean showPrivacyOptions() {
        Activity owner = activity.get();
        if (!ownerValid(owner) || !privacyRequired || privacyBusy() || !token.isEmpty()) return false;
        privacyStatus = "options";
        privacyError = false;
        int generation = ++privacyGeneration;
        UI.post(() -> {
            synchronized (RewardedWheelBridge.class) {
                if (!ownerValid(owner) || generation != privacyGeneration) return;
            }
            UserMessagingPlatform.showPrivacyOptionsForm(owner, error -> {
                synchronized (RewardedWheelBridge.class) {
                    if (!ownerValid(owner) || generation != privacyGeneration) return;
                    snapshotPrivacy(error != null);
                    privacyStatus = error == null ? "ready" : "failed";
                }
                // Changing privacy choices never starts an ad or awards anything.
            });
        });
        return true;
    }

    private static synchronized boolean isLoading(String id) {
        return token.equals(id) && status.equals("loading");
    }

    private static synchronized void failIfLoading(String id) {
        if (isLoading(id)) status = "failed";
    }

    private static void load(Activity owner, String id) {
        if (!isLoading(id) || !ownerValid(owner) || consent == null || !consent.canRequestAds()) {
            failIfLoading(id); return;
        }
        RewardedAd.load(owner, BuildConfig.BAZAL_REWARDED_AD_UNIT_ID, new AdRequest.Builder().build(), new RewardedAdLoadCallback() {
            @Override public void onAdFailedToLoad(@NonNull LoadAdError error) {
                Log.w("WheelAds", "Load failed: " + error.getDomain() + "/" + error.getCode()
                    + " " + error.getMessage());
                failIfLoading(id);
            }
            @Override public void onAdLoaded(@NonNull RewardedAd ad) {
                synchronized (RewardedWheelBridge.class) {
                    if (!isLoading(id)) return;
                    if (!ownerValid(owner) || !consent.canRequestAds()) { failIfLoading(id); return; }
                    status = "showing";
                }
                ad.setFullScreenContentCallback(new FullScreenContentCallback() {
                    @Override public void onAdDismissedFullScreenContent() { closed(id, "closed"); }
                    @Override public void onAdFailedToShowFullScreenContent(@NonNull AdError error) { closed(id, "failed"); }
                });
                if (!ownerValid(owner)) { closed(id,"failed"); return; }
                ad.show(owner, reward -> {
                    synchronized (RewardedWheelBridge.class) {
                        if (!token.equals(id) || !status.equals("showing") || earned) return;
                        earned = true;
                        // Commit before the game can acknowledge and before the ad closes.
                        receiptPersisted = prefs.edit().putString("earned", id).commit();
                    }
                });
            }
        });
    }

    private static synchronized void closed(String id, String state) {
        if (!token.equals(id)) return;
        status = state;
        if (acknowledged) clear();
    }

    public static synchronized void acknowledge(String id) {
        if (!token.equals(id)) return;
        // A consent form is owned by UMP; game polling must not detach it mid-choice.
        if (status.equals("consent")) return;
        // Canceling an unearned load must invalidate it even when storage is full.
        // There is no receipt to remove until the SDK actually earned a reward.
        if (earned && !prefs.edit().remove("earned").commit()) return;
        acknowledged = true;
        if (!status.equals("showing")) clear();
    }

    private static void clear() {
        token = ""; status = "idle"; earned = false; receiptPersisted = false; acknowledged = false;
    }
}
