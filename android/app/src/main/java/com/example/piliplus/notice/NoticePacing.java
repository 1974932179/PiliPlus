package com.example.piliplus.notice;

/** Shared by foreground checks and Android's periodic jobs. */
final class NoticePacing {
    private NoticePacing() {}
    private static final long MINUTE = 60_000L;
    static int due(int enabled, long[] attempts, long now) {
        int due = 0;
        for (int i = 0; i < 4; i++) {
            long last = attempts[i], period = i < 2 ? MINUTE : 5 * MINUTE;
            if (last <= 0 || now < last || now - last >= period) due |= enabled & (1 << i);
        }
        return due;
    }
    static long nextBackoff(long previous) {
        if (previous <= 0) return 15 * MINUTE;
        return Math.min(60 * MINUTE, 2 * Math.min(60 * MINUTE, previous));
    }
    static long blockedUntil(long start, long duration, long now) {
        if (start <= 0 || now < start || duration <= 0 || duration > 60 * MINUTE || now - start >= duration) return 0;
        return start + duration;
    }
    interface Timer { void post(Runnable r, long ms); void remove(Runnable r); }
    /** All lifecycle callbacks and ticks run on the activity's main thread. */
    static final class Foreground implements Runnable {
        private final Timer timer;
        private final Runnable poll, cancel;
        private boolean visible, enabled, ticking;
        Foreground(Timer timer, Runnable poll, Runnable cancel) {
            this.timer = timer; this.poll = poll; this.cancel = cancel;
        }
        void visible(boolean value) { visible = value; update(); }
        void enabled(boolean value) { enabled = value; update(); }
        private void update() {
            boolean active = visible && enabled;
            if (ticking == active) return;
            ticking = active;
            if (active) timer.post(this, 0);
            else { timer.remove(this); cancel.run(); }
        }
        @Override public void run() {
            if (ticking) { poll.run(); timer.post(this, MINUTE); }
        }
    }
}
