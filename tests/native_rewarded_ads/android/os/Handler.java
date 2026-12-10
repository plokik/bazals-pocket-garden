package android.os;

import java.util.PriorityQueue;

/** Deterministic UI queue; advancing time never sleeps. */
public final class Handler {
    private record Task(long at, long sequence, Runnable callback) implements Comparable<Task> {
        @Override public int compareTo(Task other) {
            int time = Long.compare(at, other.at);
            return time != 0 ? time : Long.compare(sequence, other.sequence);
        }
    }
    private static final PriorityQueue<Task> tasks = new PriorityQueue<>();
    private static long now;
    private static long sequence;
    public Handler(Looper ignored) {}
    public boolean post(Runnable runnable) { return postDelayed(runnable, 0); }
    public boolean postDelayed(Runnable runnable, long delay) {
        synchronized (tasks) { tasks.add(new Task(now + delay, sequence++, runnable)); }
        return true;
    }
    public void removeCallbacks(Runnable runnable) {
        synchronized (tasks) { tasks.removeIf(task -> task.callback == runnable); }
    }
    public static void runReady() {
        for (int guard = 0; guard < 10000; guard++) {
            Task next;
            synchronized (tasks) {
                if (tasks.isEmpty() || tasks.peek().at > now) return;
                next = tasks.remove();
            }
            next.callback.run();
        }
        throw new AssertionError("UI queue did not settle");
    }
    public static void advance(long milliseconds) {
        synchronized (tasks) { now += milliseconds; }
        runReady();
    }
}
