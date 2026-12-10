package com.google.android.gms.ads;

import android.content.Context;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.function.Consumer;
import com.google.android.ump.UserMessagingPlatform;

public final class MobileAds {
    public static final CopyOnWriteArrayList<Consumer<Object>> initializations = new CopyOnWriteArrayList<>();
    public static void initialize(Context owner, Consumer<Object> callback) {
        if (!UserMessagingPlatform.information.canRequestAds()) {
            throw new AssertionError("Ads SDK initialized before UMP permits ads");
        }
        initializations.add(callback);
    }
}
