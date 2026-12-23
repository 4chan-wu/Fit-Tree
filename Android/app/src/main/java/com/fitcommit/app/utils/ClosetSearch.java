package com.fitcommit.app.utils;

import com.fitcommit.app.models.ClosetItem;
import java.util.Locale;

public final class ClosetSearch {
    private ClosetSearch() {}

    private static String safe(String value) {
        return value == null ? "" : value;
    }

    private static boolean isAllSeason(String value) {
        switch (safe(value).trim().toLowerCase(Locale.ROOT)) {
            case "all": case "all-season": case "all-seasons":
            case "all season": case "all seasons": case "사계절":
                return true;
            default:
                return false;
        }
    }

    public static boolean matchesSeason(String value, String selected) {
        if ("all".equals(selected) || isAllSeason(value)) return true;
        String season = safe(value).toLowerCase(Locale.ROOT);
        switch (selected) {
            case "spring": return season.contains("spring") || season.contains("봄");
            case "summer": return season.contains("summer") || season.contains("여름");
            case "fall": return season.contains("fall") || season.contains("autumn") || season.contains("가을");
            case "winter": return season.contains("winter") || season.contains("겨울");
            default: return false;
        }
    }

    public static boolean matchesClosetCategory(ClosetItem item, String selected) {
        if ("all".equals(selected)) return true;
        String category = safe(item.category).toLowerCase(Locale.ROOT);
        if ("top".equals(selected)) {
            return category.contains("top") || category.contains("shirt") || category.contains("hoodie")
                    || category.contains("상의") || category.contains("티셔츠") || category.contains("셔츠");
        }
        if ("bottom".equals(selected)) {
            return category.contains("bottom") || category.contains("pants") || category.contains("skirt")
                    || category.contains("하의") || category.contains("바지") || category.contains("스커트");
        }
        if ("outer".equals(selected)) {
            return category.contains("outer") || category.contains("jacket") || category.contains("coat")
                    || category.contains("아우터") || category.contains("재킷") || category.contains("코트");
        }
        if ("shoes".equals(selected)) {
            return category.contains("shoe") || category.contains("sneaker") || category.contains("신발");
        }
        if ("hat".equals(selected)) {
            return category.contains("hat") || category.contains("cap") || category.contains("모자");
        }
        if ("bag".equals(selected)) {
            return category.contains("bag") || category.contains("가방");
        }
        if ("accessory".equals(selected)) {
            return category.contains("access") || category.contains("소품") || category.contains("액세서리");
        }
        return category.contains("dress") || category.contains("원피스");
    }

    /**
     * 검색 대상 문자열을 만듭니다. 저장된 값(영어 "black", "top" 등) 뒤에 한국어 표기를 함께 붙여서
     * "검정", "상의", "봄"처럼 한국어로 검색해도 찾을 수 있게 합니다.
     */
    public static String searchableText(ClosetItem item) {
        StringBuilder text = new StringBuilder();
        text.append(safe(item.name)).append(' ')
                .append(safe(item.category)).append(' ')
                .append(safe(item.color)).append(' ')
                .append(safe(item.season)).append(' ')
                .append(ColorSearchUtils.keywordsFor(item.color));

        // Index only user-facing values, not backend status or other note metadata.
        for (String field : safe(item.note).split(";")) {
            String part = field.trim();
            if (part.startsWith("subcategory=") || part.startsWith("style_tags=")) {
                text.append(' ').append(part.substring(part.indexOf('=') + 1));
            }
        }

        String[] categoryKeys = {"top", "bottom", "outer", "shoes", "hat", "bag", "accessory", "dress"};
        String[] categoryKeywords = {
                " 상의 top", " 하의 bottom", " 아우터 outer", " 신발 shoes",
                " 모자 hat cap", " 가방 bag", " 소품 액세서리 accessory", " 원피스 dress"
        };
        for (int i = 0; i < categoryKeys.length; i++) {
            if (matchesClosetCategory(item, categoryKeys[i])) text.append(categoryKeywords[i]);
        }

        String[] seasonKeys = {"spring", "summer", "fall", "winter"};
        String[] seasonKeywords = {" 봄 spring", " 여름 summer", " 가을 fall autumn", " 겨울 winter"};
        for (int i = 0; i < seasonKeys.length; i++) {
            if (matchesSeason(item.season, seasonKeys[i])) text.append(seasonKeywords[i]);
        }
        if (isAllSeason(item.season)) text.append(" 사계절 all");
        return text.toString().toLowerCase(Locale.ROOT);
    }
}
