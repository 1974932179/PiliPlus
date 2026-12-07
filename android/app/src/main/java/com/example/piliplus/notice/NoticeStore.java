package com.example.piliplus.notice;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import com.example.piliplus.R;
import org.json.JSONObject;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Separate opt-in grant: never exports a token to Dart or to another process. */
public final class NoticeStore {
    private NoticeStore() {}
    private static final String PREF = "background_notices_v1";
    private static final String KEY = "piliplus.backgroundNotices.v1";
    private static final String CHANNEL = "piliplus.background_activity.v1";
    private static final int PERIODIC = 0x50494c1, BASELINE = 0x50494c2;
    private static final int[] TYPES = {1, 2, 4, 8};
    private static final long INTERVAL = 15L * 60 * 1000;
    // Guard in-flight work even if Android's preferences and KeyStore both fail.
    // Read/written only with the NoticeStore class monitor held.
    private static long revocations;
    private static boolean revokePending;
    private static SharedPreferences prefs(Context c) { return c.getSharedPreferences(PREF, Context.MODE_PRIVATE); }
    private static NotificationManager nm(Context c) { return c.getSystemService(NotificationManager.class); }
    private static JobScheduler jobs(Context c) { return c.getSystemService(JobScheduler.class); }

    public static boolean permission(Context c) {
        if (Build.VERSION.SDK_INT >= 33 && c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false;
        NotificationManager n = nm(c);
        if (n == null || !n.areNotificationsEnabled()) return false;
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel channel = n.getNotificationChannel(CHANNEL);
            if (channel != null && channel.getImportance() == NotificationManager.IMPORTANCE_NONE) return false;
        }
        return true;
    }

    private static void createChannel(Context c) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationChannel ch = new NotificationChannel(CHANNEL, "消息与关注提醒", NotificationManager.IMPORTANCE_DEFAULT);
        ch.setDescription("私信、回复、关注动态和开播提醒");
        ch.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
        nm(c).createNotificationChannel(ch);
    }

    private static KeyStore store() throws Exception {
        KeyStore k = KeyStore.getInstance("AndroidKeyStore"); k.load(null); return k;
    }
    private static SecretKey key(boolean create) throws Exception {
        KeyStore k = store();
        if (k.containsAlias(KEY)) return (SecretKey) k.getKey(KEY, null);
        if (!create) throw new IllegalStateException("missing notice key");
        KeyGenerator g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        g.init(new KeyGenParameterSpec.Builder(KEY, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        return g.generateKey();
    }
    private static String seal(String field, String value) throws Exception {
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding"); c.init(Cipher.ENCRYPT_MODE, key(true));
        c.updateAAD((PREF + "/" + field).getBytes(StandardCharsets.UTF_8));
        return Base64.encodeToString(c.getIV(), Base64.NO_WRAP) + "." +
            Base64.encodeToString(c.doFinal(value.getBytes(StandardCharsets.UTF_8)), Base64.NO_WRAP);
    }
    private static String open(String field, String encoded) throws Exception {
        String[] pair = encoded.split("\\.", 2);
        if (pair.length != 2) throw new IllegalStateException("invalid local envelope");
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE, key(false), new GCMParameterSpec(128, Base64.decode(pair[0], Base64.NO_WRAP)));
        c.updateAAD((PREF + "/" + field).getBytes(StandardCharsets.UTF_8));
        return new String(c.doFinal(Base64.decode(pair[1], Base64.NO_WRAP)), StandardCharsets.UTF_8);
    }
    private static boolean valid(String mid, String cookie) {
        return mid != null && mid.matches("[1-9][0-9]{0,19}") && BiliNoticePoll.validSession(cookie);
    }
    private static JSONObject grant(SharedPreferences p) throws Exception {
        return new JSONObject(open("grant", p.getString("grant", "")));
    }
    public static synchronized int mask(Context c, String mid) {
        if (revokePending) return -1;
        SharedPreferences p = prefs(c);
        int bits = p.getInt("mask", 0);
        if (bits == 0) return 0;
        try { return grant(p).getString("mid").equals(mid) ? bits : -1; }
        catch (Exception unavailable) { return -1; }
    }
    static synchronized Map<String,Object> health(Context c, String mid) {
        Map<String,Object> out = new HashMap<>();
        Map<String,Long> success = new HashMap<>();
        out.put("success", success); out.put("scheduled", false);
        out.put("lastAttempt", 0L); out.put("backoffUntil", 0L);
        int bits = mask(c, mid);
        if (bits <= 0 || !permission(c)) return out;
        SharedPreferences p = prefs(c);
        long latest = 0;
        for (int bit : TYPES) if ((bits & bit) != 0) {
            latest = Math.max(latest, p.getLong("attempt" + bit, 0));
            long ok = p.getLong("success" + bit, 0);
            if (ok > 0) success.put(String.valueOf(bit), ok);
        }
        out.put("scheduled", jobs(c).getPendingJob(PERIODIC) != null);
        out.put("lastAttempt", latest);
        out.put("backoffUntil", blockedUntil(p, System.currentTimeMillis()));
        return out;
    }
    private static JSONObject cursors(SharedPreferences p) throws Exception {
        String value = p.getString("cursors", null);
        return value == null ? new JSONObject() : new JSONObject(open("cursors", value));
    }
    private static boolean eraseGrant(Context c) {
        try {
            SharedPreferences p = prefs(c);
            if (!revokePending && !p.contains("grant") && !p.contains("cursors") && p.getInt("mask", 0) == 0)
                return true; // Ordinary sign-out with no background grant needs no KeyStore.
            // commit() may update the memory map but fail to write the file.
            // A fresh tombstone ensures a retry can't be elided as a no-op.
            if (p.edit().clear().putString("generation", UUID.randomUUID().toString()).commit()) return true;
        } catch (RuntimeException ignored) { /* try cryptographic erasure below */ }
        try {
            KeyStore k = store();
            if (k.containsAlias(KEY)) k.deleteEntry(KEY);
            return !k.containsAlias(KEY);
        } catch (Exception unavailable) { return false; }
    }
    private static void bestEffort(Runnable cleanup) {
        try { cleanup.run(); } catch (RuntimeException unavailable) { /* not part of grant revocation */ }
    }
    private static boolean wipe(Context c) {
        revocations++;
        NoticeJob.interruptPoll();
        revokePending = !eraseGrant(c);
        bestEffort(() -> jobs(c).cancel(PERIODIC)); bestEffort(() -> jobs(c).cancel(BASELINE));
        for (int type : TYPES) bestEffort(() -> nm(c).cancel(CHANNEL, type));
        return !revokePending;
    }
    private static boolean schedule(Context c, boolean prime) {
        JobScheduler j = jobs(c);
        ComponentName service = new ComponentName(c, NoticeJob.class);
        if (j.getPendingJob(PERIODIC) == null && j.schedule(new JobInfo.Builder(PERIODIC, service)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true).setPeriodic(INTERVAL).build())
            != JobScheduler.RESULT_SUCCESS) return false;
        if (prime) j.schedule(new JobInfo.Builder(BASELINE, service)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).build());
        return true;
    }
    public static synchronized boolean configure(Context c, int bits, String mid, String cookie) {
        try {
            if (bits == 0) return wipe(c);
            if (revokePending && !wipe(c)) return false;
            if ((bits & ~15) != 0 || !valid(mid, cookie) || !permission(c)) { wipe(c); return false; }
            createChannel(c);
            if (!permission(c)) { wipe(c); return false; }
            SharedPreferences p = prefs(c);
            int old = p.getInt("mask", 0);
            JSONObject previous = old == 0 ? null : grant(p);
            boolean ownerChanged = previous == null || !mid.equals(previous.getString("mid"));
            if (!ownerChanged && old == bits && cookie.equals(previous.getString("session"))) {
                // System may discard jobs on force-stop; restore this account's
                // existing schedule on launch without replacing any cursors.
                bestEffort(() -> schedule(c, false));
                // The grant remains usable for foreground checks; health()
                // reports a missing periodic job until a later resume restores it.
                return true;
            }
            NoticeJob.interruptPoll();
            JSONObject state = ownerChanged ? new JSONObject() : cursors(p);
            SharedPreferences.Editor edit = p.edit();
            if (ownerChanged) edit.remove("backoffAt").remove("backoffMs");
            for (int type : TYPES) {
                if (ownerChanged || (bits & old & type) == 0) {
                    state.remove(String.valueOf(type)); bestEffort(() -> nm(c).cancel(CHANNEL, type));
                    edit.remove("attempt" + type).remove("success" + type);
                }
            }
            JSONObject next = new JSONObject().put("mid", mid).put("session", cookie);
            boolean saved = edit.putInt("mask", bits).putString("generation", UUID.randomUUID().toString())
                .putString("grant", seal("grant", next.toString())).putString("cursors", seal("cursors", state.toString())).commit();
            if (saved && schedule(c, ownerChanged || (bits & ~old) != 0)) return true;
        } catch (Exception ignored) { /* never log credentials or request data */ }
        wipe(c); return false;
    }
    static final class Snapshot {
        final long revocationAtStart = revocations;
        final String generation, cookie; final int bits; final JSONObject states;
        Snapshot(String generation, String cookie, int bits, JSONObject states) {
            this.generation = generation; this.cookie = cookie; this.bits = bits; this.states = states;
        }
    }
    static synchronized Snapshot snapshot(Context c) throws Exception {
        if (revokePending) return null;
        SharedPreferences p = prefs(c); int bits = p.getInt("mask", 0);
        if (bits == 0) return null;
        if (!permission(c)) { wipe(c); return null; }
        return new Snapshot(p.getString("generation", ""), grant(p).getString("session"), bits, cursors(p));
    }
    static synchronized boolean current(Context c, Snapshot s, AtomicBoolean running) {
        return running.get() && !revokePending && s.revocationAtStart == revocations &&
                s.generation.equals(prefs(c).getString("generation", null)) && permission(c);
    }
    private static long blockedUntil(SharedPreferences p, long now) {
        return NoticePacing.blockedUntil(p.getLong("backoffAt", 0), p.getLong("backoffMs", 0), now);
    }
    static synchronized int startAttempt(Context c, Snapshot s, AtomicBoolean running) {
        if (!current(c, s, running)) return 0;
        SharedPreferences p = prefs(c);
        long now = System.currentTimeMillis();
        if (blockedUntil(p, now) != 0) return 0;
        long[] attempts = new long[4];
        for (int i = 0; i < 4; i++) attempts[i] = p.getLong("attempt" + TYPES[i], 0);
        int due = NoticePacing.due(s.bits, attempts, now);
        if (due == 0) return 0;
        SharedPreferences.Editor edit = p.edit();
        for (int bit : TYPES) if ((due & bit) != 0) edit.putLong("attempt" + bit, now);
        return edit.commit() ? due : 0;
    }
    static synchronized void commit(Context c, Snapshot s, int changed, int outcome, AtomicBoolean running) throws Exception {
        if (!current(c, s, running)) return;
        SharedPreferences p = prefs(c);
        SharedPreferences.Editor edit = p.edit();
        long now = System.currentTimeMillis();
        if ((outcome & BiliNoticePoll.BACK_OFF) != 0) {
            edit.putLong("backoffAt", now).putLong("backoffMs", NoticePacing.nextBackoff(p.getLong("backoffMs", 0)));
        } else if ((outcome & s.bits) != 0) {
            edit.remove("backoffAt").remove("backoffMs");
        }
        for (int bit : TYPES) if ((outcome & s.bits & bit) != 0) edit.putLong("success" + bit, now);
        if ((outcome & s.bits) != 0) edit.putString("cursors", seal("cursors", s.states.toString()));
        if (!edit.commit()) return;
        for (int type : TYPES) if ((s.bits & changed & type) != 0) post(c, type);
    }
    @SuppressWarnings("deprecation")
    private static void post(Context c, int type) {
        Intent launch = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if (launch == null) return;
        PendingIntent content = PendingIntent.getActivity(c, type, launch, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        String title = type == 1 ? "有新私信" : type == 2 ? "有新回复" : type == 4 ? "关注的 UP 主发动态了" : "关注的 UP 主开播了";
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(c, CHANNEL) : new Notification.Builder(c);
        // Even if the system shows all lock-screen content, there is no sender, title or message body here.
        b.setSmallIcon(R.drawable.ic_notification_icon).setContentTitle(title).setContentText("点按打开 PiliPlus 留赞")
            .setContentIntent(content).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PRIVATE);
        if (Build.VERSION.SDK_INT < 26) b.setDefaults(Notification.DEFAULT_ALL);
        nm(c).notify(CHANNEL, type, b.build());
    }
}
