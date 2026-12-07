package com.example.piliplus.notice;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InterruptedIOException;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.function.IntConsumer;
import javax.net.ssl.HttpsURLConnection;

/**
 * Read-only, best-effort polling on the user's device. State is a separate
 * snapshot per enabled account. No message bodies, handles or signed URLs
 * are retained or passed to notifications.
 */
public final class BiliNoticePoll {
    private BiliNoticePoll() {}
    public static final int PM = 1, REPLY = 2, DYNAMIC = 4, LIVE = 8;
    /** A credential/rate-limit response: back off across categories and subsequent runs. */
    public static final int BACK_OFF = 0x10;
    private static final int PAGE_SIZE = 50, MAX_PAGES = 4, MAX_BYTES = 4 * 1024 * 1024;
    // Match MainController._msgUnread (foreground PM badge); exclude both dustbin buckets.
    private static final String[] PM_KEYS = {"follow_unread", "unfollow_unread",
            "biz_msg_follow_unread", "biz_msg_unfollow_unread", "unfollow_push_msg", "custom_unread"};

    // These four literals mirror lib/http/{msg,dynamics,live}.dart. The only
    // variable URL component is a small, locally generated page integer.
    private static String address(int bit, int page) {
        switch (bit) {
            case PM: return "https://api.vc.bilibili.com/session_svr/v1/session_svr/single_unread?build=0&mobi_app=web&unread_type=0&web_location=333.1365";
            case REPLY: return "https://api.bilibili.com/x/msgfeed/unread?build=0&mobi_app=web&web_location=333.1365";
            case DYNAMIC: return "https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/all?type=all&features=itemOpusStyle";
            case LIVE:
                if (page >= 1 && page <= MAX_PAGES)
                    return "https://api.live.bilibili.com/xlive/web-ucenter/user/following?page=" + page + "&page_size=" + PAGE_SIZE + "&ignoreRecord=1&hit_ab=true";
                break;
            default: break;
        }
        throw new IllegalArgumentException("Unsupported notice request");
    }

    public static boolean validSession(String value) {
        if (value == null || value.isEmpty() || value.length() > 4096) return false;
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            if (c < 0x21 || c > 0x7e || c == '"' || c == ';' || c == ',' || c == '\\') return false;
        }
        return true;
    }

    interface Source { JSONObject data(int bit, int page) throws IOException, JSONException; }
    static final class BackOff extends IOException {}
    static final class PollStopped extends InterruptedIOException {}

    /** Returns successfully sampled category bits, optionally combined with BACK_OFF. */
    public static int poll(String sessdata, int mask, JSONObject state, IntConsumer emit) {
        if (mask == 0) return 0;
        if (!validSession(sessdata)) return BACK_OFF;
        long deadline = System.nanoTime() + 55_000_000_000L;
        return poll((bit, page) -> fetch(bit, page, sessdata, deadline), mask, state, emit);
    }

    private static void checkDeadline(long deadline) throws PollStopped {
        if (Thread.currentThread().isInterrupted() || System.nanoTime() - deadline >= 0)
            throw new PollStopped();
    }

    private static JSONObject fetch(int bit, int page, String session, long deadline)
            throws IOException, JSONException {
        checkDeadline(deadline);
        HttpsURLConnection c = (HttpsURLConnection) new URL(address(bit, page)).openConnection();
        try {
            c.setInstanceFollowRedirects(false);
            c.setUseCaches(false);
            c.setConnectTimeout(6000);
            c.setReadTimeout(6500);
            c.setRequestProperty("Accept", "application/json");
            c.setRequestProperty("Referer", "https://www.bilibili.com/");
            c.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android) PiliPlus");
            c.setRequestProperty("Cookie", "SESSDATA=" + session);
            int status = c.getResponseCode();
            if (status == 401 || status == 403 || status == 412 || status == 429) throw new BackOff();
            if (status != 200 || c.getContentLength() > MAX_BYTES) throw new IOException();
            try (InputStream in = c.getInputStream(); ByteArrayOutputStream body = new ByteArrayOutputStream()) {
                byte[] buffer = new byte[8192];
                int n;
                while ((n = in.read(buffer)) != -1) {
                    checkDeadline(deadline);
                    if (body.size() + n > MAX_BYTES) throw new IOException();
                    body.write(buffer, 0, n);
                }
                JSONObject root = new JSONObject(body.toString(StandardCharsets.UTF_8.name()));
                int code = root.getInt("code");
                if (code == -101 || code == -352 || code == -403 || code == -412 || code == -509)
                    throw new BackOff();
                if (code != 0) throw new IOException();
                return root.getJSONObject("data");
            }
        } finally {
            c.disconnect();
        }
    }

    // Production and tests run through the same per-category state transition.
    static int poll(Source source, int mask, JSONObject state, IntConsumer emit) {
        int sampled = 0;
        for (int bit = PM; bit <= LIVE && !Thread.currentThread().isInterrupted(); bit <<= 1) {
            if ((mask & bit) == 0) continue;
            String key = Integer.toString(bit);
            JSONObject old = state.optJSONObject(key);
            JSONObject next = new JSONObject();
            boolean changed;
            try {
                JSONObject data = source.data(bit, 1);
                if (data == null) throw new IOException();
                switch (bit) {
                    case PM: changed = privateMessages(data, old, next); break;
                    case REPLY:
                        long replies = count(data, "reply");
                        changed = old != null && old.has("n") && replies > old.getLong("n");
                        next.put("n", replies);
                        break;
                    case DYNAMIC: changed = dynamics(data, old, next); break;
                    case LIVE: changed = live(source, data, old, next); break;
                    default: throw new AssertionError();
                }
                state.put(key, next);
            } catch (BackOff stop) {
                return sampled | BACK_OFF;
            } catch (PollStopped stop) {
                return sampled;
            } catch (JSONException | IOException ignored) {
                // Neither a missing field nor a network failure means zero unread/offline.
                continue;
            }
            sampled |= bit;
            if (changed) emit.accept(bit);
        }
        return sampled;
    }

    private static long count(JSONObject obj, String field) throws IOException, JSONException {
        Object raw = obj.get(field);
        if (raw instanceof Integer || raw instanceof Long || raw instanceof String) {
            try {
                long n = Long.parseLong(raw.toString());
                if (n >= 0) return n;
            } catch (NumberFormatException ignored) {}
        }
        throw new IOException();
    }

    private static boolean privateMessages(JSONObject data, JSONObject old, JSONObject next)
            throws JSONException, IOException {
        boolean increased = false;
        boolean observed = false;
        for (String field : PM_KEYS) {
            if (data.has(field)) {
                long n = count(data, field);
                observed = true;
                // Existing RC6 snapshots only contain two counters. Seed newly
                // introduced buckets quietly without suppressing familiar ones.
                if (old != null && old.has(field) && n > old.getLong(field)) increased = true;
                next.put(field, n);
            } else if (old != null && old.has(field)) {
                next.put(field, old.getLong(field));
            } else if (old == null) {
                next.put(field, 0); // absent on the initial response, as on the foreground badge
            }
        }
        if (!observed) throw new IOException();
        return increased;
    }

    private static String numericId(JSONObject o, String key) {
        String value = o.optString(key, "");
        return value.matches("[1-9][0-9]{0,23}") ? value : null;
    }
    private static boolean newer(String a, String b) {
        return a.length() != b.length() ? a.length() > b.length() : a.compareTo(b) > 0;
    }
    private static boolean isPost(String type) {
        switch (type) {
            case "DYNAMIC_TYPE_AV": case "DYNAMIC_TYPE_WORD": case "DYNAMIC_TYPE_DRAW":
            case "DYNAMIC_TYPE_FORWARD": case "DYNAMIC_TYPE_ARTICLE": case "DYNAMIC_TYPE_MUSIC":
            case "DYNAMIC_TYPE_COMMON_SQUARE": case "DYNAMIC_TYPE_UGC_SEASON": return true;
            default: return false; // including LIVE_RCMD, PGC, advertising and unknown cards
        }
    }
    private static boolean dynamics(JSONObject data, JSONObject old, JSONObject next)
            throws JSONException {
        JSONArray items = data.getJSONArray("items");
        String previous = old == null ? "0" : old.getString("id");
        String high = previous;
        for (int i = 0; i < items.length(); i++) {
            JSONObject item = items.getJSONObject(i);
            if (!isPost(item.optString("type")) || !item.optBoolean("visible", true)) continue;
            JSONObject modules = item.optJSONObject("modules");
            JSONObject author = modules == null ? null : modules.optJSONObject("module_author");
            // Require a positive following signal for the post's own author,
            // never the quoted author in item.orig or a recommended stranger.
            if (author == null || !author.optBoolean("following", false)) continue;
            String id = numericId(item, "id_str");
            if (id != null && newer(id, high)) high = id;
        }
        next.put("id", high);
        return old != null && newer(high, previous);
    }

    private static boolean live(Source source, JSONObject first, JSONObject old, JSONObject next)
            throws IOException, JSONException {
        JSONObject rooms = new JSONObject();
        int expected = first.optInt("live_count", -1);
        boolean complete = false;
        for (int page = 1; page <= MAX_PAGES; page++) {
            JSONObject data = page == 1 ? first : source.data(LIVE, page);
            if (data == null) throw new IOException();
            JSONArray list = data.getJSONArray("list");
            for (int i = 0; i < list.length(); i++) {
                JSONObject row = list.getJSONObject(i);
                if (row.getInt("live_status") != 1) continue;
                String room = numericId(row, "roomid");
                if (room == null) throw new IOException();
                // Some API revisions omit live_time. Membership detects the
                // next start once an intervening offline state was observed.
                rooms.put(room, row.optString("live_time", "").matches("[0-9]{1,13}")
                        ? row.optString("live_time") : "");
            }
            if (expected >= 0 && rooms.length() >= expected) { complete = true; break; }
            int last = data.optInt("totalPage", -1);
            boolean end = last >= 0 ? page >= last : list.length() < data.optInt("pageSize", PAGE_SIZE);
            if (end && expected < 0) { complete = true; break; }
            if (end || list.length() == 0) break;
        }
        // Incomplete pages do not prove that a previously listed room ended.
        if (!complete) throw new IOException();
        next.put("rooms", rooms);
        if (old == null) return false;
        JSONObject previous = old.getJSONObject("rooms");
        JSONArray keys = rooms.names();
        for (int i = 0; keys != null && i < keys.length(); i++) {
            String room = keys.getString(i);
            if (!previous.has(room)) return true;
            String priorStart = previous.optString(room), currentStart = rooms.optString(room);
            if (!priorStart.isEmpty() && !currentStart.isEmpty() && !priorStart.equals(currentStart)) return true;
        }
        return false;
    }
}
