package com.example.piliplus.notice;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Flutter entry point. Only an explicit user action invokes the runtime prompt. */
public final class NoticeBridge {
    private static final int REQUEST = 0x4c06;
    private static final ExecutorService SETTINGS = Executors.newSingleThreadExecutor();
    private final MethodChannel channel;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final NoticePacing.Foreground foreground;
    private NoticeJob.Run active;
    private boolean disposed;
    private MethodChannel.Result pending;

    public NoticeBridge(Activity activity, BinaryMessenger messenger) {
        Context c = activity.getApplicationContext();
        foreground = new NoticePacing.Foreground(new NoticePacing.Timer() {
            public void post(Runnable r, long delay) { main.postDelayed(r, delay); }
            public void remove(Runnable r) { main.removeCallbacks(r); }
        }, () -> {
            if (active == null || active.done()) {
                active = new NoticeJob.Run();
                NoticeJob.submit(c, active, null);
            }
        }, () -> {
            if (active != null) { active.stop(); active = null; }
        });
        channel = new MethodChannel(messenger, "piliplus/background_notices");
        channel.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "permission": result.success(NoticeStore.permission(c)); break;
                case "requestPermission":
                    if (Build.VERSION.SDK_INT < 33 || activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                        result.success(NoticeStore.permission(c));
                    } else if (pending != null || activity.isFinishing()) {
                        result.success(false);
                    } else {
                        pending = result;
                        try { activity.requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, REQUEST); }
                        catch (RuntimeException ignored) { pending = null; result.success(false); }
                    }
                    break;
                case "mask":
                case "health":
                case "configure":
                    // Keep config updates in MethodChannel arrival order, but
                    // don't open AndroidKeyStore or write preferences on the UI.
                    boolean reading = call.method.equals("mask");
                    boolean health = call.method.equals("health");
                    Object mid = call.argument("mid");
                    Object mask = call.argument("mask");
                    Object session = call.argument("sessdata");
                    String account = mid instanceof String ? (String) mid : "";
                    SETTINGS.execute(() -> {
                        Object value;
                        try {
                            if (reading) value = NoticeStore.mask(c, account);
                            else if (health) value = NoticeStore.health(c, account);
                            else value = mask instanceof Integer && NoticeStore.configure(c, (int) mask, account,
                                    session instanceof String ? (String) session : "");
                        } catch (RuntimeException ignored) {
                            value = reading ? -1 : health ? java.util.Collections.emptyMap() : false;
                        }
                        Object delivered = value;
                        main.post(() -> {
                            // The Dart account coordinator has checked account identity, consent
                            // and session, including on a cold launch after a force-stop.
                            if (!disposed && !reading && !health) foreground.enabled(Boolean.TRUE.equals(delivered)
                                    && mask instanceof Integer && (int) mask != 0);
                            result.success(delivered);
                        });
                    });
                    break;
                default: result.notImplemented();
            }
        });
    }
    public void permissionResult(Activity a, int request) {
        if (request != REQUEST || pending == null) return;
        MethodChannel.Result result = pending; pending = null;
        result.success(NoticeStore.permission(a));
    }
    public void setResumed(boolean resumed) { if (!disposed) foreground.visible(resumed); }
    public void dispose() {
        disposed = true; foreground.visible(false);
        channel.setMethodCallHandler(null);
        if (pending != null) { pending.success(false); pending = null; }
    }
}
