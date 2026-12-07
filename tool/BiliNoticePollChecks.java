package com.example.piliplus.notice;

import org.json.JSONArray;
import org.json.JSONObject;
import java.io.IOException;
import java.net.SocketTimeoutException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Offline contract checks. Compile with BiliNoticePoll.java and org.json (no phone/login). */
public final class BiliNoticePollChecks {
    private static final int P = 1, R = 2, D = 4, L = 8;
    private final JSONObject state = new JSONObject();
    private final JSONObject[] response = new JSONObject[9];
    private JSONObject page2;
    private int fail, pages;

    private static void yes(boolean condition) {
        if (!condition) throw new AssertionError("notice contract failed");
    }
    private void run(int mask, Integer... bits) {
        List<Integer> notices = new ArrayList<>();
        BiliNoticePoll.poll((type, page) -> {
            if (type == fail || (type == L && page > 1 && page2 == null)) throw new IOException();
            if (type == L) pages++;
            return type == L && page > 1 ? page2 : response[type];
        }, mask, state, notices::add);
        yes(notices.equals(Arrays.asList(bits)));
    }
    private static JSONObject counts(int follow, int unknown) throws Exception {
        return new JSONObject().put("follow_unread", follow).put("unfollow_unread", unknown);
    }
    private static JSONObject replies(int n) throws Exception { return new JSONObject().put("reply", n); }
    private static JSONObject item(String id, String type, Boolean following) throws Exception {
        JSONObject author = new JSONObject();
        if (following != null) author.put("following", following);
        return new JSONObject().put("id_str", id).put("type", "DYNAMIC_TYPE_" + type)
                .put("modules", new JSONObject().put("module_author", author))
                .put("title", "sensitive text");
    }
    private static JSONObject list(String key, JSONObject... rows) throws Exception {
        JSONArray list = new JSONArray();
        for (JSONObject row : rows) list.put(row);
        return new JSONObject().put(key, list);
    }
    private static JSONObject room(int n, int status, int since) throws Exception {
        return new JSONObject().put("roomid", n).put("live_status", status).put("live_time", since);
    }
    private static JSONObject rooms(int totalLive, JSONObject... rows) throws Exception {
        return list("list", rows).put("live_count", totalLive).put("totalPage", 1);
    }

    private void privateMessageCoverage() throws Exception {
        String[] extra = {
                "biz_msg_follow_unread", "biz_msg_unfollow_unread",
                "unfollow_push_msg", "custom_unread"
        };
        state.put("1", counts(3, 1)); // existing RC6 installation, with ordinary PMs
        response[P] = counts(3, 1);
        for (String field : extra) response[P].put(field, 4);
        run(P); // accepting a new counter must not notify about its old backlog
        for (String field : extra) {
            response[P].put(field, 5);
            run(P, P); run(P);
        }
        response[P] = counts(4, 0).put("custom_unread", 6);
        run(P, P); // multiple counter increases still make a single alert
        response[P].put("biz_msg_follow_unread", 5);
        run(P); // a partially missing response should not reset a known counter
        response[P].put("dustbin_unread", 13).put("dustbin_push_msg", 10);
        run(P); // do not promote filtered messages into notifications
        response[P] = new JSONObject().put("dustbin_unread", 14);
        String saved = state.toString();
        run(P); yes(state.toString().equals(saved)); // not a usable PM response

        state.put("1", counts(1, 0));
        response[P] = counts(2, 0).put("custom_unread", 123);
        run(P, P); run(P); // migration must still notice a new ordinary PM
        state.remove("1");
    }

    private void resultCoverage() throws Exception {
        BiliNoticePoll.Source source = (bit, page) -> {
            if (bit == P) return countsForSource(1);
            if (bit == R) throw new SocketTimeoutException();
            if (bit == D) throw new BiliNoticePoll.BackOff();
            throw new AssertionError("Must stop after a rate limit");
        };
        java.util.function.IntConsumer quiet = bit -> { throw new AssertionError("old backlog"); };
        yes(BiliNoticePoll.poll(source, 15, state, quiet) == (P | BiliNoticePoll.BACK_OFF));
        yes(BiliNoticePoll.poll((bit, page) -> {
            if (bit == P) throw new SocketTimeoutException();
            return new JSONObject().put("reply", 0);
        }, P | R, state, quiet) == R); // one host timing out should not block the next category
        yes(BiliNoticePoll.poll((bit, page) -> {
            if (bit == P) return countsForSource(1);
            throw new BiliNoticePoll.PollStopped();
        }, P | R, state, quiet) == P); // a local deadline is not a server throttle
        String saved = state.toString();
        yes(BiliNoticePoll.poll((bit, page) -> new JSONObject().put("reply", 1.5),
                R, state, quiet) == 0 && saved.equals(state.toString()));
        yes(BiliNoticePoll.poll((bit, page) -> new JSONObject().put("custom_unread", "broken"),
                P, state, quiet) == 0 && saved.equals(state.toString()));
        yes(BiliNoticePoll.poll("", P, state, quiet) == BiliNoticePoll.BACK_OFF);
        state.remove("1"); state.remove("2");
    }
    private static JSONObject countsForSource(int n) throws org.json.JSONException {
        return new JSONObject().put("follow_unread", n);
    }

    private void suite() throws Exception {
        resultCoverage();
        privateMessageCoverage();
        response[P] = counts(8, 2);
        response[R] = replies(7);
        response[D] = list("items", item("100", "AV", true));
        response[L] = rooms(1, room(12, 1, 100));
        run(15); run(15); // initial observations remain quiet, even on restart
        response[P] = counts(7, 3); // same total, different incoming bucket
        response[R] = replies(8);
        response[D] = list("items", item("100", "WORD", true), item("320", "AV", false),
                item("322", "LIVE_RCMD", true), item("321", "DRAW", null),
                item("323", "AV", true).put("visible", false));
        run(15, P, R);
        response[D] = list("items", item("110", "FORWARD", true));
        response[L] = rooms(2, room(12, 1, 100), room(44, 1, 12));
        run(15, D, L); run(15); yes(!state.toString().contains("sensitive text"));
        response[D] = list("items", item("99", "AV", true), item("108", "AV", true));
        run(D); // older/pinned cards returning in a different order

        String snapshot = state.toString();
        response[R] = new JSONObject().put("at", 99);
        response[P] = new JSONObject();
        run(P | R); yes(snapshot.equals(state.toString()));
        fail = D; response[R] = replies(9); run(D | R, R);
        response[D] = list("items", item("111", "DRAW", true)); fail = 0; run(D, D);
        response[R] = replies(0); run(R); response[R] = replies(1); run(R, R);

        response[L] = rooms(1, room(12, 1, 100), room(44, 0, 12)); run(L);
        response[L] = rooms(2, room(12, 1, 100), room(44, 1, 14)); run(L, L);
        response[L] = rooms(2, room(44, 1, 15), room(12, 1, 100)); run(L, L);
        snapshot = state.toString();
        response[L] = rooms(2, room(44, 1, 15)).put("totalPage", 2);
        page2 = null; run(L); yes(snapshot.equals(state.toString()));
        page2 = rooms(2, room(12, 1, 100)); pages = 0; run(L); yes(pages == 2);
        response[L] = rooms(500, room(44, 1, 15)).put("totalPage", 200);
        page2 = response[L]; pages = 0; run(L); yes(pages == 4); yes(snapshot.equals(state.toString()));
        state.remove("8"); run(0); response[L] = rooms(1,room(12,1,200)); run(L); // re-enable seeds silently

        yes(BiliNoticePoll.validSession("example%2Ctest_1"));
        for (String bad : new String[]{null, "", "a;b", "a\r\nb", "a, b", "a b", "x\"y", "x\\y"})
            yes(!BiliNoticePoll.validSession(bad));
        System.out.println("Background notification poll contract checks passed");
    }
    public static void main(String[] args) throws Exception { new BiliNoticePollChecks().suite(); }
}
