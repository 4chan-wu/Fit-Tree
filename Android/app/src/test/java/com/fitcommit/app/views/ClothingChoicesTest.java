package com.fitcommit.app.views;

import com.fitcommit.app.R;
import org.junit.Test;

import static org.junit.Assert.assertEquals;

public class ClothingChoicesTest {
    @Test public void registrationNeedsCategoryTypeColorAndSeason() {
        assertEquals(R.string.entry_missing_category, ClothingChoices.missingField("", "셔츠", "white", "spring", "My item"));
        assertEquals(R.string.entry_missing_type, ClothingChoices.missingField("top", "  ", "white", "spring", "My item"));
        assertEquals(R.string.entry_missing_color, ClothingChoices.missingField("top", "셔츠", "", "spring", "My item"));
        assertEquals(R.string.entry_missing_season, ClothingChoices.missingField("top", "셔츠", "white", "", "My item"));
        assertEquals(R.string.entry_missing_name, ClothingChoices.missingField("top", "셔츠", "white", "spring", "  "));
        assertEquals(0, ClothingChoices.missingField("top", "셔츠", "white", "spring/fall", "My item"));
        assertEquals(0, ClothingChoices.missingField("accessory", "Scarf", "#445566", "winter", "My item"));
    }
}
