package com.fitcommit.app.views;

import android.Manifest;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import com.fitcommit.app.services.PreviewImages;
import android.location.Address;
import android.location.Geocoder;
import android.location.Location;
import android.location.LocationManager;
import android.os.Build;
import android.provider.Settings;
import android.net.Uri;
import android.os.CancellationSignal;
import android.util.AttributeSet;
import android.view.LayoutInflater;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.core.content.ContextCompat;
import androidx.core.location.LocationManagerCompat;

import com.fitcommit.app.R;
import com.fitcommit.app.services.PatriHints;
import com.fitcommit.app.services.ApiClient;
import com.fitcommit.app.services.ClothingStorage;
import com.fitcommit.app.services.TokenManager;

import org.json.JSONObject;

import java.io.IOException;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import java.util.concurrent.TimeUnit;

import okhttp3.Call;
import okhttp3.Callback;
import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;

public final class HomeWeatherPanel extends LinearLayout {
    public static final int LOCATION_REQUEST = 4201;
    private static final String ASKED_PERMISSION = "asked_location_permission";
    private static final OkHttpClient HTTP = new OkHttpClient.Builder()
            .callTimeout(12, TimeUnit.SECONDS).followRedirects(false).build();
    private static final MediaType JSON = MediaType.get("application/json");

    private final SharedPreferences settings;
    private final TokenManager tokens;
    private final View weatherContent, weatherDisconnected;
    private final TextView title, temperature, conditionText, details, rainValue, status, summaryText;
    private final View summary;
    private final View hero, metrics, rainMetric, statusGroup, progress, retry, attribution, attributionText;
    private final WeatherArtworkView symbol, statusArtwork;
    private final View airMetric;
    private final TextView airValue;
    private final ImageView logo;
    private Place place;
    private Uri sources;
    private Call weatherCall, logoCall;
    private CancellationSignal locationSignal;
    private boolean waitingForLocation, permissionRequested, waitingForSettings, loadingArtwork;

    public HomeWeatherPanel(Context context, AttributeSet attrs) {
        super(context, attrs);
        setOrientation(VERTICAL);
        LayoutInflater.from(context).inflate(R.layout.home_weather_panel, this, true);
        settings = context.getSharedPreferences("fitcommit_home_weather", Context.MODE_PRIVATE);
        tokens = new TokenManager(context);
        weatherContent = findViewById(R.id.homeWeatherContent);
        weatherDisconnected = findViewById(R.id.homeWeatherDisconnected);
        title = findViewById(R.id.weatherPlace);
        temperature = findViewById(R.id.weatherTemperature);
        conditionText = findViewById(R.id.weatherCondition);
        hero = findViewById(R.id.weatherHero);
        symbol = findViewById(R.id.weatherSymbol);
        statusArtwork = findViewById(R.id.weatherStatusArtwork);
        details = findViewById(R.id.weatherDetails);
        airMetric = findViewById(R.id.weatherAirMetric);
        airValue = findViewById(R.id.weatherAirValue);
        findViewById(R.id.weatherAirSource).setOnClickListener(v -> openSource(Uri.parse("https://openweathermap.org/api/air-pollution")));
        rainMetric = findViewById(R.id.weatherRainMetric);
        rainValue = findViewById(R.id.weatherRainValue);
        metrics = findViewById(R.id.weatherMetrics);
        statusGroup = findViewById(R.id.weatherStatusGroup);
        status = findViewById(R.id.weatherStatus);
        summary = findViewById(R.id.weatherSummary);
        summaryText = findViewById(R.id.weatherSummaryText);
        progress = findViewById(R.id.weatherProgress);
        retry = findViewById(R.id.weatherRetry);
        attribution = findViewById(R.id.weatherAttribution);
        attributionText = findViewById(R.id.weatherAttributionText);
        logo = findViewById(R.id.weatherLogo);
        retry.setOnClickListener(v -> {
            if (waitingForSettings) {
                getContext().startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + getContext().getPackageName())));
            } else if (place != null) {
                loadWeather();
            } else {
                requestLocation();
            }
        });
        attribution.setOnClickListener(v -> openSource(sources));
    }

    @Override protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        post(() -> { if (isAttachedToWindow()) requestLocation(); });
    }

    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (!hasFocus) return;
        boolean wasDisconnected = weatherDisconnected.getVisibility() == VISIBLE;
        if (!showConnectionState()) return;
        if (wasDisconnected) {
            requestLocation();
        } else if (waitingForSettings && hasLocationPermission()) {
            waitingForSettings = false;
            locate();
        }
    }

    @Override protected void onDetachedFromWindow() {
        cancelLocation();
        cancelWeather();
        loadingArtwork = false;
        super.onDetachedFromWindow();
    }

    private boolean hasLocationPermission() {
        return getContext().checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    private void requestLocation() {
        if (!showConnectionState()) return;
        if (waitingForLocation || permissionRequested) return;
        if (hasLocationPermission()) {
            locate();
        } else if (!settings.getBoolean(ASKED_PERMISSION, false) && getContext() instanceof Activity) {
            settings.edit().putBoolean(ASKED_PERMISSION, true).apply();
            permissionRequested = true;
            ((Activity) getContext()).requestPermissions(new String[]{
                    Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION
            }, LOCATION_REQUEST);
        } else {
            showLocationFailure(true);
        }
    }

    public void onLocationPermissionResult(boolean granted) {
        if (!permissionRequested) return;
        permissionRequested = false;
        if (granted) locate(); else showLocationFailure(true);
    }

    private void showLocationFailure(boolean permissionDenied) {
        waitingForSettings = permissionDenied;
        showStatus(permissionDenied ? R.string.weather_permission_hint : R.string.weather_location_failed, false);
        ((TextView) retry).setText(permissionDenied ? R.string.weather_open_settings : R.string.weather_retry);
        retry.setVisibility(VISIBLE);
    }

    private void locate() {
        if (!showConnectionState()) return;
        if (getContext().checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
                != PackageManager.PERMISSION_GRANTED) {
            showLocationFailure(true);
            return;
        }
        LocationManager manager = getContext().getSystemService(LocationManager.class);
        if (manager == null) { showLocationFailure(false); return; }
        cancelLocation();
        cancelWeather();
        waitingForLocation = true;
        showStatus(R.string.weather_locating, true);
        final CancellationSignal signal = new CancellationSignal();
        locationSignal = signal;
        try {
            String provider = manager.isProviderEnabled("fused") ? "fused"
                    : manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
                    ? LocationManager.NETWORK_PROVIDER : LocationManager.GPS_PROVIDER;
            if (!manager.isProviderEnabled(provider)) {
                cancelLocation();
                showLocationFailure(false);
                return;
            }
            LocationManagerCompat.getCurrentLocation(manager, provider, signal,
                    ContextCompat.getMainExecutor(getContext()), location -> {
                        if (locationSignal != signal || !waitingForLocation) return;
                        cancelLocation();
                        if (location == null) showLocationFailure(false);
                        else {
                            place = new Place(location.getLatitude(), location.getLongitude());
                            title.setText(R.string.weather_nearby);
                            loadWeather();
                            resolveArea(place, location.hasAccuracy() && location.getAccuracy() <= 1000);
                        }
                    });
            postDelayed(() -> {
                if (locationSignal == signal) {
                    cancelLocation();
                    showLocationFailure(false);
                }
            }, 10000);
        } catch (SecurityException error) {
            cancelLocation();
            showLocationFailure(!hasLocationPermission());
        } catch (RuntimeException error) {
            cancelLocation();
            showLocationFailure(false);
        }
    }

    private void cancelLocation() {
        CancellationSignal active = locationSignal;
        locationSignal = null;
        waitingForLocation = false;
        permissionRequested = false;
        if (active != null) active.cancel();
    }

    private void cancelWeather() {
        if (weatherCall != null) weatherCall.cancel();
        if (logoCall != null) logoCall.cancel();
        weatherCall = null;
        logoCall = null;
    }

    private void showStatus(int message, boolean loading) {
        symbol.stopTap();
        hero.setVisibility(GONE);
        metrics.setVisibility(GONE);
        airMetric.setVisibility(GONE);
        summary.setVisibility(GONE);
        attribution.setVisibility(GONE);
        retry.setVisibility(GONE);
        progress.setVisibility(loading ? VISIBLE : GONE);
        status.setText(message);
        statusGroup.setVisibility(VISIBLE);
        if (loading && !loadingArtwork) statusArtwork.playTap();
        if (!loading) statusArtwork.stopTap();
        loadingArtwork = loading;
    }

    private void loadWeather() {
        if (!showConnectionState()) return;
        cancelWeather();
        if (place == null) return;
        showStatus(R.string.weather_loading, true);
        String account = tokens.getUserId();
        String token = tokens.getAccessToken();
        try {
            if (token == null || !ApiClient.isConfigured()) throw new IllegalStateException();
            JSONObject requestBody = new JSONObject()
                    .put("latitude", Math.round(place.lat * 100) / 100.0)
                    .put("longitude", Math.round(place.lon * 100) / 100.0)
                    .put("timeZone", TimeZone.getDefault().getID());
            Request request = new Request.Builder().url(ApiClient.FUNCTIONS_URL + "/home-weather")
                    .header("Authorization", "Bearer " + token)
                    .header("apikey", ApiClient.SUPABASE_ANON_KEY)
                    .post(RequestBody.create(JSON, requestBody.toString())).build();
            weatherCall = HTTP.newCall(request);
            weatherCall.enqueue(new Callback() {
                @Override public void onFailure(Call call, IOException error) {
                    post(() -> { if (weatherCall == call) showFailure(); });
                }
                @Override public void onResponse(Call call, Response response) {
                    try (Response closed = response) {
                        if (!closed.isSuccessful() || closed.body() == null) throw new IOException();
                        JSONObject value = new JSONObject(closed.body().string());
                        int degrees = value.getInt("temperature");
                        int feels = value.getInt("feelsLike");
                        Integer rain = value.isNull("rainChance") ? null : value.getInt("rainChance");
                        int air = airLabel(value.optInt("airQualityIndex", 0));
                        int dayRange = value.optInt("dayRange", -1);
                        String condition = value.optString("condition");
                        Uri link = appleUrl(value.optString("attributionUrl"));
                        Uri mark = appleUrl(value.optString("logoUrl"));
                        post(() -> {
                            if (weatherCall == call && java.util.Objects.equals(account, tokens.getUserId())) {
                                PatriHints.updateWeather(account, feels, rain);
                                showWeather(degrees, feels, rain, air, dayRange, condition, link, mark);
                            }
                        });
                    } catch (Exception error) {
                        post(() -> { if (weatherCall == call) showFailure(); });
                    }
                }
            });
        } catch (Exception error) {
            showFailure();
        }
    }

    private boolean showConnectionState() {
        boolean connected = ClothingStorage.isWeatherConnected(getContext(), tokens.getUserId());
        weatherContent.setVisibility(connected ? VISIBLE : GONE);
        weatherDisconnected.setVisibility(connected ? GONE : VISIBLE);
        if (!connected) {
            cancelLocation();
            cancelWeather();
            loadingArtwork = false;
            summary.setVisibility(GONE);
        }
        return connected;
    }

    private void showFailure() {
        showStatus(R.string.weather_failed, false);
        ((TextView) retry).setText(R.string.weather_retry);
        retry.setVisibility(VISIBLE);
    }

    private void showWeather(int degrees, int feels, Integer rain, int air, int dayRange, String condition,
                             Uri link, Uri mark) {
        statusArtwork.stopTap();
        loadingArtwork = false;
        statusGroup.setVisibility(GONE);
        temperature.setText(getContext().getString(R.string.weather_degrees, degrees));
        int label = conditionLabel(condition);
        conditionText.setText(label);
        symbol.setBadge(weatherIcon(label));
        hero.setVisibility(VISIBLE);
        symbol.playTap();
        details.setText(getContext().getString(R.string.weather_degrees, feels));
        airMetric.setVisibility(air == 0 ? GONE : VISIBLE);
        if (air != 0) airValue.setText(air);
        metrics.setVisibility(VISIBLE);
        rainMetric.setVisibility(rain == null ? GONE : VISIBLE);
        if (rain != null) rainValue.setText(getContext().getString(R.string.weather_percent, rain));
        int message = summaryLabel(label, degrees, feels, rain, dayRange);
        if (message == R.string.weather_summary_range) {
            summaryText.setText(getContext().getString(message, dayRange));
        } else {
            summaryText.setText(message);
        }
        summary.setVisibility(VISIBLE);
        sources = link;
        attribution.setVisibility(link == null ? GONE : VISIBLE);
        attributionText.setVisibility(VISIBLE);
        logo.setVisibility(GONE);
        if (mark == null) return;
        int logoEdge = Math.max(1, logo.getLayoutParams().width);
        logoCall = HTTP.newCall(new Request.Builder().url(mark.toString()).build());
        logoCall.enqueue(new Callback() {
            @Override public void onFailure(Call call, IOException error) {}
            @Override public void onResponse(Call call, Response response) {
                try (Response closed = response) {
                    if (!closed.isSuccessful() || closed.body() == null) return;
                    // Bound the encoded attribution logo as well as the decoded bitmap.
                    if (closed.body().source().request(1024 * 1024 + 1)) return;
                    android.graphics.Bitmap bitmap = PreviewImages.decode(closed.body().bytes(), logoEdge);
                    if (bitmap != null) post(() -> {
                        if (logoCall == call) {
                            logo.setImageBitmap(bitmap);
                            logo.setVisibility(VISIBLE);
                            attributionText.setVisibility(GONE);
                        }
                    });
                } catch (IOException ignored) { /* Text attribution stays visible. */ }
            }
        });
    }

    static int airLabel(int index) {
        switch (index) {
            case 1: return R.string.air_good;
            case 2: return R.string.air_fair;
            case 3: return R.string.air_moderate;
            case 4: return R.string.air_poor;
            case 5: return R.string.air_very_poor;
            default: return 0;
        }
    }

    static int summaryLabel(int condition, int degrees, int feels, Integer rain, int dayRange) {
        if (condition == R.string.weather_snow) return R.string.weather_summary_snow;
        if (condition == R.string.weather_rain || condition == R.string.weather_thunder) return R.string.weather_summary_rain;
        if (rain != null && rain >= 50) {
            return degrees <= 1 ? R.string.weather_summary_mixed : R.string.weather_summary_umbrella;
        }
        if (dayRange >= 10) return R.string.weather_summary_range;
        if (feels <= 5) return R.string.weather_summary_cold;
        if (feels <= 17) return R.string.weather_summary_cool;
        if (feels >= 27) return R.string.weather_summary_hot;
        return R.string.weather_summary_mild;
    }

    private void openSource(Uri sources) {
        if (sources == null) return;
        try { getContext().startActivity(new Intent(Intent.ACTION_VIEW, sources)); }
        catch (ActivityNotFoundException ignored) {}
    }

    private static Uri appleUrl(String value) {
        Uri url = Uri.parse(value);
        return "https".equals(url.getScheme()) && "weatherkit.apple.com".equals(url.getHost()) ? url : null;
    }

    private static int conditionLabel(String condition) {
        switch (condition) {
            case "Clear": case "MostlyClear": return R.string.weather_clear;
            case "PartlyCloudy": return R.string.weather_partly_cloudy;
            case "MostlyCloudy": case "Cloudy": return R.string.weather_cloudy;
            case "Foggy": case "Haze": return R.string.weather_fog;
            case "Breezy": case "Windy": return R.string.weather_wind;
            case "Drizzle": case "Rain": case "HeavyRain": case "SunShowers": return R.string.weather_rain;
            case "Thunderstorms": case "ScatteredThunderstorms": case "IsolatedThunderstorms":
            case "StrongStorms": return R.string.weather_thunder;
            case "Flurries": case "Snow": case "HeavySnow": case "Blizzard": case "Sleet": case "WintryMix": return R.string.weather_snow;
            default: return R.string.weather_current;
        }
    }

    private void resolveArea(Place fix, boolean neighborhoodAccurate) {
        if (!Geocoder.isPresent()) return;
        Geocoder geocoder = new Geocoder(getContext(), Locale.KOREA);
        if (Build.VERSION.SDK_INT >= 33) {
            try {
                geocoder.getFromLocation(fix.lat, fix.lon, 1, addresses -> showArea(fix, neighborhoodAccurate, addresses));
            } catch (RuntimeException ignored) {}
        } else {
            new Thread(() -> {
                try { showArea(fix, neighborhoodAccurate, geocoder.getFromLocation(fix.lat, fix.lon, 1)); }
                catch (IOException | RuntimeException ignored) {}
            }, "fitcommit-place-name").start();
        }
    }

    private void showArea(Place fix, boolean neighborhoodAccurate, List<Address> addresses) {
        if (addresses == null || addresses.isEmpty()) return;
        Address address = addresses.get(0);
        String neighborhood = null;
        if (neighborhoodAccurate) {
            for (String field : new String[]{address.getSubLocality(), address.getLocality(), address.getAddressLine(0)}) {
                if (field == null) continue;
                for (String part : field.trim().split("\\s+")) {
                    if (part.length() > 1 && !Character.isDigit(part.charAt(0)) && isNeighborhood(part)) {
                        neighborhood = part;
                        break;
                    }
                }
                if (neighborhood != null) break;
            }
        }
        if (neighborhood == null) {
            for (String part : new String[]{address.getSubAdminArea(), address.getLocality(), address.getAdminArea()}) {
                if (part != null && !part.isEmpty() && !isNeighborhood(part)) {
                    neighborhood = part;
                    break;
                }
            }
        }
        String area = neighborhood;
        if (area != null) post(() -> {
            if (isAttachedToWindow() && place == fix) title.setText(area);
        });
    }

    private static boolean isNeighborhood(String value) {
        return value.endsWith("읍") || value.endsWith("면") || value.endsWith("동");
    }

    private static int weatherIcon(int label) {
        if (label == R.string.weather_clear) return R.drawable.weather_badge_clear;
        if (label == R.string.weather_partly_cloudy) return R.drawable.weather_badge_partly_cloudy;
        if (label == R.string.weather_rain) return R.drawable.weather_badge_rain;
        if (label == R.string.weather_thunder) return R.drawable.weather_badge_thunder;
        if (label == R.string.weather_snow) return R.drawable.weather_badge_snow;
        if (label == R.string.weather_fog) return R.drawable.weather_badge_fog;
        if (label == R.string.weather_wind) return R.drawable.weather_badge_wind;
        return R.drawable.weather_badge_cloudy;
    }

    private static final class Place {
        final double lat, lon;
        Place(double lat, double lon) {
            this.lat = lat;
            this.lon = lon;
        }
    }
}
