package android.app;

import android.content.Context;

public class Activity extends Context {
    public boolean finishing;
    public boolean destroyed;
    public boolean isFinishing() { return finishing; }
    public boolean isDestroyed() { return destroyed; }
    public void runOnUiThread(Runnable runnable) { new android.os.Handler(null).post(runnable); }
}
