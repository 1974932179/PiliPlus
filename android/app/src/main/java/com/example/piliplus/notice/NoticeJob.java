package com.example.piliplus.notice;

import android.app.job.JobParameters;
import android.app.job.JobService;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** The system holds the wake lock only for the duration of the job. */
public final class NoticeJob extends JobService {
    // The activity, initial baseline and periodic system jobs share the same queue.
    // Only one of them may load, advance and commit an account cursor at a time.
    private static final ExecutorService QUEUE = Executors.newSingleThreadExecutor();
    private static final AtomicReference<Thread> POLLING = new AtomicReference<>();
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<Integer, Run> jobs = new HashMap<>();

    static final class Run {
        final AtomicBoolean active = new AtomicBoolean(true);
        Future<?> future;
        void stop() { active.set(false); if (future != null) future.cancel(true); }
        boolean done() { return future != null && future.isDone(); }
    }
    static void interruptPoll() {
        Thread active = POLLING.get();
        if (active != null) active.interrupt();
    }

    static void submit(Context c, Run run, Runnable finished) {
        run.future = QUEUE.submit(() -> {
            POLLING.set(Thread.currentThread());
            try {
                if (!run.active.get()) return;
                NoticeStore.Snapshot s = NoticeStore.snapshot(c);
                if (s == null) return;
                int due = NoticeStore.startAttempt(c, s, run.active);
                if (due == 0) return;
                final int[] changed = {0};
                int outcome = BiliNoticePoll.poll(s.cookie, due, s.states, bit -> changed[0] |= bit);
                NoticeStore.commit(c, s, changed[0], outcome, run.active);
            } catch (Exception ignored) {
                // No logging of credentials, URLs or payloads. Retry at the next eligible check.
            } finally {
                POLLING.set(null);
                if (finished != null) finished.run();
            }
        });
    }
    @Override public boolean onStartJob(JobParameters p) {
        Run previous = jobs.remove(p.getJobId());
        if (previous != null) previous.stop();
        Run run = new Run();
        jobs.put(p.getJobId(), run);
        submit(getApplicationContext(), run, () -> main.post(() -> {
            if (jobs.get(p.getJobId()) == run) {
                jobs.remove(p.getJobId());
                jobFinished(p, false);
            }
        }));
        return true;
    }
    @Override public boolean onStopJob(JobParameters p) {
        Run run = jobs.remove(p.getJobId());
        if (run != null) run.stop();
        return false;
    }
    @Override public void onDestroy() {
        for (Run run : jobs.values()) run.stop();
        jobs.clear(); super.onDestroy();
    }
}
