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
        String url = ApiClient.BASE_URL + "/chat_messages?select=id,sender_type,content,patri&order=id.asc&chat_room_id=eq." + room;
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

    public long createRoom(String content) throws Exception {
        int end = content.offsetByCodePoints(0, Math.min(30, content.codePointCount(0, content.length())));
        JSONObject body = new JSONObject().put("user_id", owner).put("title", content.substring(0, end));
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
        return new ChatMessage(row.getString(live ? "ai_message" : "content"),
                "user".equals(row.optString("sender_type")), null, row.getLong("id"), items, choices);
    }

    private String request(String url, JSONObject body, boolean returnRoom) throws Exception {
        Request.Builder request = new Request.Builder().url(url)
                .header("Authorization", "Bearer " + session.accessTokenForAccount(owner));
        if (body != null) request.post(RequestBody.create(MediaType.get("application/json"), body.toString()));
        if (returnRoom) request.header("Prefer", "return=representation");
        try (Response response = client.newCall(request.build()).execute()) {
            if (!response.isSuccessful() || response.body() == null) {
                int message = R.string.patri_error;
                if (response.code() == 429) message = R.string.patri_quota;
                if (response.code() == 409) message = R.string.patri_stale;
                if (response.code() == 404) message = R.string.patri_disabled;
                throw new ChatException(message);
            }
            return response.body().string();
        }
    }

    public static final class ChatException extends IOException {
        public final int messageResource;
        ChatException(int messageResource) { this.messageResource = messageResource; }
    }
}
