package com.fitcommit.app.services;

import android.content.Context;
import com.fitcommit.app.R;
import com.fitcommit.app.models.ChatMessage;
import com.fitcommit.app.models.ClosetItem;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;
import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;

public final class ChatService {
    private final ClothesBackendService session;
    private final String owner;
    private final Context context;
    private final OkHttpClient client = ApiClient.getHttpClient().newBuilder()
            .readTimeout(40, TimeUnit.SECONDS).retryOnConnectionFailure(false).build();

    public ChatService(Context context) {
        this.context = context.getApplicationContext();
        session = new ClothesBackendService(this.context);
        owner = new TokenManager(context).getUserId();
    }

    public static final class Room {
        public final long id;
        public final String title;
        Room(long id, String title) { this.id = id; this.title = title; }
    }

    public List<ClosetItem> outfits(String occasion, String style) throws Exception {
        JSONObject choices = new JSONObject().put("occasion", occasion).put("style", style);
        JSONArray rows = new JSONArray(request(ApiClient.FUNCTIONS_URL + "/ai-chat/outfits", choices, false));
        List<ClosetItem> items = new ArrayList<>();
        for (int i = 0; i < rows.length(); i++) {
            items.add(session.readClothingRow(rows.getJSONObject(i), owner));
        }
        return items;
    }

    public List<Room> rooms() throws Exception {
        List<Room> rooms = new ArrayList<>();
        String url = ApiClient.BASE_URL + "/chat_rooms?select=id,title&order=updated_at.desc,id.desc";
        while (true) {
            JSONArray page = page(url, rooms.size());
            for (int i = 0; i < page.length(); i++) {
                JSONObject row = page.getJSONObject(i);
                rooms.add(new Room(row.getLong("id"), row.isNull("title") ? context.getString(R.string.patri_new) : row.getString("title")));
            }
            if (page.length() < 100) return rooms;
        }
    }

    public List<ChatMessage> messages(long room) throws Exception {
        List<ChatMessage> messages = new ArrayList<>();
        String url = ApiClient.BASE_URL + "/chat_messages?select=id,sender_type,content,patri,ai_message_feedback(rating),ai_message_reports(message_id)&order=id.asc&chat_room_id=eq." + room;
        while (true) {
            JSONArray page = page(url, messages.size());
            for (int i = 0; i < page.length(); i++) {
                JSONObject row = page.getJSONObject(i);
                messages.add(readMessage(row, false));
            }
            if (page.length() < 100) return messages;
        }
    }

    private JSONArray page(String url, int offset) throws Exception {
        return new JSONArray(request(url + "&limit=100&offset=" + offset, null, false));
    }

    public long createRoom() throws Exception {
        // save_patri_turn fills the title after safety checks.
        JSONObject body = new JSONObject().put("user_id", owner).put("title", "");
        return new JSONArray(request(ApiClient.BASE_URL + "/chat_rooms", body, true)).getJSONObject(0).getLong("id");
    }

    public ChatMessage send(long room, String content, byte[] image, long previous) throws Exception {
        JSONObject body = new JSONObject().put("room_id", room).put("content", content);
        body.put("guided", true).put("previous_id", previous);
        if (image != null) body.put("image", android.util.Base64.encodeToString(image, android.util.Base64.NO_WRAP));
        return readMessage(new JSONObject(request(ApiClient.FUNCTIONS_URL + "/ai-chat", body, false)), true);
    }

    private ChatMessage readMessage(JSONObject row, boolean live) throws Exception {
        List<ClosetItem> items = new ArrayList<>();
        List<String> choices = new ArrayList<>();
        JSONObject card = row.optJSONObject("patri");
        if (card != null) {
            JSONArray clothes = card.getJSONArray("items");
            for (int i = 0; i < clothes.length(); i++) {
                items.add(session.readClothingRow(clothes.getJSONObject(i), owner));
            }
            JSONArray buttons = card.getJSONArray("choices");
            for (int i = 0; i < buttons.length(); i++) choices.add(buttons.getString(i));
            if (live && card.optBoolean("saved") && !items.isEmpty()) {
                StringBuilder signature = new StringBuilder(card.getString("occasion")).append('|').append(card.getString("style"));
                for (ClosetItem item : items) signature.append('|').append(item.remoteId);
                ProfileStorage.saveOutfit(context, owner, signature.toString());
            }
        }
        ChatMessage message = new ChatMessage(row.getString(live ? "ai_message" : "content"),
                "user".equals(row.optString("sender_type")), null, row.getLong("id"), items, choices);
        message.canRate = live || "assistant".equals(row.optString("sender_type"));
        JSONArray feedback = row.optJSONArray("ai_message_feedback");
        if (feedback != null && feedback.length() > 0) message.rating = feedback.getJSONObject(0).getString("rating");
        JSONArray reports = row.optJSONArray("ai_message_reports");
        message.reported = reports != null && reports.length() > 0;
        return message;
    }

    public void review(long id, ChatMessage.Review action) throws Exception {
        JSONObject body = new JSONObject().put("p_message", id);
        if (action.reason() != null) body.put("p_reason", action.reason());
        if (action.report()) body.put("p_details", action.details());
        else body.put("p_rating", action.rating() == null ? JSONObject.NULL : action.rating());
        String rpc = action.report() ? "report_patri_reply" : "set_patri_feedback";
        JSONObject result = new JSONObject(request(ApiClient.BASE_URL + "/rpc/" + rpc, body, false));
        if (result.optBoolean("limited")) throw new ChatException(R.string.patri_report_limit);
        if (!result.optBoolean("ok")) throw new IOException();
    }

    private String request(String url, JSONObject body, boolean returnRoom) throws Exception {
        if (owner == null || !owner.equals(new TokenManager(context).getUserId())) {
            throw new ChatException(R.string.patri_signin);
        }
        String token;
        try { token = session.accessTokenForAccount(owner); }
        catch (Exception failure) {
            if (!owner.equals(new TokenManager(context).getUserId())) throw new ChatException(R.string.patri_signin);
            throw failure;
        }
        Request.Builder request = new Request.Builder().url(url)
                .header("Accept-Language", context.getResources().getConfiguration().getLocales().get(0).getLanguage())
                .header("Authorization", "Bearer " + token);
        if (body != null) request.post(RequestBody.create(MediaType.get("application/json"), body.toString()));
        if (returnRoom) request.header("Prefer", "return=representation");
        try (Response response = client.newCall(request.build()).execute()) {
            if (!response.isSuccessful() || response.body() == null) {
                int message = R.string.patri_error;
                if (response.code() == 401 || response.code() == 403) message = R.string.patri_signin;
                if (response.code() == 422) message = R.string.patri_blocked;
                if (response.code() == 503 && response.body() != null) {
                    try {
                        if ("unavailable".equals(new JSONObject(response.body().string()).optString("code"))) {
                            message = R.string.patri_unavailable;
                        }
                    } catch (org.json.JSONException ignored) { }
                }
                if (response.code() == 429) message = R.string.patri_quota;
                if (response.code() == 409) message = R.string.patri_stale;
                if (response.code() == 404) message = R.string.patri_disabled;
                throw new ChatException(message);
            }
            String data = response.body().string();
            if (!owner.equals(new TokenManager(context).getUserId())) throw new ChatException(R.string.patri_signin);
            return data;
        }
    }

    public static final class ChatException extends IOException {
        public final int messageResource;
        ChatException(int messageResource) { this.messageResource = messageResource; }
    }
}
