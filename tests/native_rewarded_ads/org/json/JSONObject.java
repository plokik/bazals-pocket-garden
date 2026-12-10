package org.json;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.stream.Collectors;

/** Only the object construction API used by the production bridge. */
public final class JSONObject {
    private final Map<String, Object> fields = new LinkedHashMap<>();
    public JSONObject put(String key, Object value) { fields.put(key, value); return this; }
    private static String quote(String value) {
        return "\"" + value.replace("\\", "\\\\").replace("\"", "\\\"") + "\"";
    }
    @Override public String toString() {
        return "{" + fields.entrySet().stream().map(entry -> quote(entry.getKey()) + ":"
            + (entry.getValue() instanceof String ? quote((String) entry.getValue()) : entry.getValue()))
            .collect(Collectors.joining(",")) + "}";
    }
}
