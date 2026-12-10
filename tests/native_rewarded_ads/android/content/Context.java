package android.content;

import java.util.HashMap;
import java.util.Map;

public class Context {
    public static final MemoryPreferences preferences = new MemoryPreferences();
    public Context getApplicationContext() { return this; }
    public SharedPreferences getSharedPreferences(String name, int mode) { return preferences; }

    public static final class MemoryPreferences implements SharedPreferences {
        public final Map<String, String> values = new HashMap<>();
        public int commits;
        public boolean commitSucceeds = true;
        @Override public String getString(String key, String fallback) {
            return values.getOrDefault(key, fallback);
        }
        @Override public Editor edit() {
            return new Editor() {
                private final Map<String, String> changes = new HashMap<>();
                @Override public Editor putString(String key, String value) {
                    changes.put(key, value); return this;
                }
                @Override public Editor remove(String key) { changes.put(key, null); return this; }
                @Override public boolean commit() {
                    commits++;
                    if (!commitSucceeds) return false;
                    for (Map.Entry<String, String> change : changes.entrySet()) {
                        if (change.getValue() == null) values.remove(change.getKey());
                        else values.put(change.getKey(), change.getValue());
                    }
                    return true;
                }
            };
        }
    }
}
