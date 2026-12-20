package com.fitcommit.app.services;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.Arrays;

import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.fail;

public class TokenManagerEncryptionTest {
    @Test
    public void sessionEncryptionUsesFreshIvAndRejectsTampering() throws Exception {
        SecretKey key = KeyGenerator.getInstance("AES").generateKey();
        byte[] session = "fake-session-for-unit-test".getBytes(StandardCharsets.UTF_8);
        byte[] first = TokenManager.encrypt(session, key);
        byte[] second = TokenManager.encrypt(session, key);

        assertFalse(Arrays.equals(first, second));
        assertArrayEquals(session, TokenManager.decrypt(first, key));
        assertArrayEquals(session, TokenManager.decrypt(second, key));

        first[first.length - 1] ^= 1;
        try {
            TokenManager.decrypt(first, key);
            fail("Modified session data must not be accepted");
        } catch (GeneralSecurityException expected) {
            // AES-GCM authenticates the complete encrypted session.
        }
    }
}
