package com.example.piliplus.notice;

/** Host-only, with a fake clock/scheduler and no network, account or device. */
public final class NoticePacingChecks {
    private static void eq(long expected, long value) {
        if (expected != value) throw new AssertionError("expected " + expected + ", got " + value);
    }
    static final class Timer implements NoticePacing.Timer {
        Runnable pending;
        long delay;
        public void post(Runnable r, long ms) {
            if (pending != null) throw new AssertionError("duplicate foreground loop");
            pending = r; delay = ms;
        }
        public void remove(Runnable r) { if (pending == r) pending = null; }
        void fire() { Runnable r = pending; pending = null; r.run(); }
    }
    public static void main(String[] args) {
        final long t = 10_000_000;
        long[] attempts = {t,t,t,t};
        eq(0, NoticePacing.due(15, attempts, t + 59_999));
        eq(3, NoticePacing.due(15, attempts, t + 60_000));
        eq(15, NoticePacing.due(15, attempts, t + 300_000));
        eq(5, NoticePacing.due(5, attempts, t + 300_000));
        eq(15, NoticePacing.due(15, new long[4], t));
        eq(15, NoticePacing.due(15, attempts, t - 1)); // wall clock corrected
        long first = NoticePacing.nextBackoff(0);
        eq(900_000, first); eq(1_800_000, NoticePacing.nextBackoff(first));
        eq(3_600_000, NoticePacing.nextBackoff(3_600_000));
        eq(t + first, NoticePacing.blockedUntil(t, first, t + first - 1));
        eq(0, NoticePacing.blockedUntil(t, first, t + first));
        eq(0, NoticePacing.blockedUntil(t, first, t - 1));
        int[] actions = {0, 0};
        Timer timer = new Timer();
        NoticePacing.Foreground loop = new NoticePacing.Foreground(timer, () -> actions[0]++, () -> actions[1]++);
        loop.visible(true); eq(0, actions[0]); // no persisted grant confirmed
        loop.enabled(true); eq(0, timer.delay); timer.fire(); eq(1, actions[0]);
        eq(60_000, timer.delay);
        loop.visible(true); loop.enabled(true); timer.fire(); eq(2, actions[0]);
        loop.visible(false); eq(1, actions[1]); if (timer.pending != null) throw new AssertionError();
        loop.visible(true); eq(0, timer.delay); timer.fire(); eq(3, actions[0]);
        loop.enabled(false); eq(2, actions[1]); if (timer.pending != null) throw new AssertionError();
        System.out.println("Notice pacing and foreground lifecycle checks passed");
    }
}
