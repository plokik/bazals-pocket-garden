package com.google.android.gms.ads.rewarded;

import android.app.Activity;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.FullScreenContentCallback;
import com.google.android.ump.UserMessagingPlatform;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

public class RewardedAd {
    public record Load(Activity owner, String unit, RewardedAdLoadCallback callback) {}
    public static final List<Load> loads = new ArrayList<>();
    public FullScreenContentCallback fullScreen;
    public Consumer<RewardItem> reward;
    public int shows;
    public static void load(Activity owner, String unit, AdRequest request, RewardedAdLoadCallback callback) {
        if (!UserMessagingPlatform.information.canRequestAds()) {
            throw new AssertionError("Ad requested before UMP permits ads");
        }
        if (owner.isDestroyed() || owner.isFinishing()) throw new AssertionError("Load used dead Activity");
        loads.add(new Load(owner, unit, callback));
    }
    public void setFullScreenContentCallback(FullScreenContentCallback callback) { fullScreen = callback; }
    public void show(Activity owner, Consumer<RewardItem> callback) {
        if (!UserMessagingPlatform.information.canRequestAds()) {
            throw new AssertionError("Ad displayed after privacy permission was withdrawn");
        }
        if (owner.isDestroyed() || owner.isFinishing()) throw new AssertionError("Show used dead Activity");
        shows++;
        reward = callback;
    }
}
