package com.fitcommit.app.views;

import static org.junit.Assert.assertEquals;

import com.fitcommit.app.R;

import org.junit.Test;

public class HomeWeatherPanelTest {
    @Test
    public void airQualityUsesOpenWeatherScale() {
        assertEquals(0, HomeWeatherPanel.airLabel(0));
        assertEquals(R.string.air_good, HomeWeatherPanel.airLabel(1));
        assertEquals(R.string.air_very_poor, HomeWeatherPanel.airLabel(5));
        assertEquals(0, HomeWeatherPanel.airLabel(6));
    }

    @Test
    public void precipitationTakesPriorityOverTheTemperatureRange() {
        assertEquals(R.string.weather_summary_umbrella,
                HomeWeatherPanel.summaryLabel(R.string.weather_cloudy, 16, 14, 50, 12));
        assertEquals(R.string.weather_summary_snow,
                HomeWeatherPanel.summaryLabel(R.string.weather_snow, 0, -3, null, 12));
        assertEquals(R.string.weather_summary_mixed,
                HomeWeatherPanel.summaryLabel(R.string.weather_cloudy, 0, -3, 60, 12));
    }

    @Test
    public void missingDailyForecastFallsBackToTheCurrentConditions() {
        assertEquals(R.string.weather_summary_range,
                HomeWeatherPanel.summaryLabel(R.string.weather_clear, 16, 14, 10, 10));
        assertEquals(R.string.weather_summary_mild,
                HomeWeatherPanel.summaryLabel(R.string.weather_clear, 22, 21, 10, -1));
        assertEquals(R.string.weather_summary_cool,
                HomeWeatherPanel.summaryLabel(R.string.weather_clear, 16, 14, 10, -1));
        assertEquals(R.string.weather_summary_cold,
                HomeWeatherPanel.summaryLabel(R.string.weather_clear, 5, 3, null, -1));
    }
}
