package com.fitcommit.app.views;

import com.fitcommit.app.R;
import org.junit.Test;

import static org.junit.Assert.assertEquals;

public class ClothingChoicesTest {
    @Test public void registrationNeedsCategoryTypeColorAndSeason() {
        assertEquals(R.string.entry_missing_category, ClothingChoices.missingField("", "셔츠", "white", "spring"));
        assertEquals(R.string.entry_missing_type, ClothingChoices.missingField("top", "  ", "white", "spring"));
        assertEquals(R.string.entry_missing_color, ClothingChoices.missingField("top", "셔츠", "", "spring"));
        assertEquals(R.string.entry_missing_season, ClothingChoices.missingField("top", "셔츠", "white", ""));
        assertEquals(0, ClothingChoices.missingField("top", "셔츠", "white", "spring/fall"));
        assertEquals(0, ClothingChoices.missingField("accessory", "Scarf", "#445566", "winter"));
    }
}
