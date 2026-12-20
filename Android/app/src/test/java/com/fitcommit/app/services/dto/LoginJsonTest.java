package com.fitcommit.app.services.dto;

import static org.junit.Assert.assertEquals;

import com.google.gson.Gson;
import com.google.gson.JsonObject;
import org.junit.Test;

public class LoginJsonTest {
    @Test public void loginUsesTheSupabaseFieldNames() {
        Gson gson = new Gson();
        JsonObject request = gson.toJsonTree(new LoginRequest("user@example.invalid", "fixture")).getAsJsonObject();
        assertEquals("user@example.invalid", request.get("email").getAsString());
        assertEquals("fixture", request.get("password").getAsString());
        LoginResponse result = gson.fromJson(
                "{\"access_token\":\"a\",\"refresh_token\":\"b\",\"user\":{\"id\":\"123\"}}", LoginResponse.class);
        assertEquals("a", result.getAccessToken());
        assertEquals("b", result.getRefreshToken());
        assertEquals("123", result.getUser().getId());
    }
}
