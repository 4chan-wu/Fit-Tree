import SwiftUI
import SwiftData

struct HomeView: View {
    var accountID: String?
    let onStyleOutfit: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage private var weatherConnected: Bool
    @StateObject private var location = HomeWeatherLocation()
    @State private var weather: HomeWeather?
    @State private var loadedPlace: WeatherPlace?
    @State private var loadFailed = false
    @State private var attempt = 0
    @State private var scheduleRefresh = 0
    @State private var scheduleNotice: ScheduleNotice?
    @ScaledMetric(relativeTo: .caption2) private var sourceSize = 10.0
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize = 57.0

    private let weatherTint = Color(red: 220 / 255, green: 230 / 255, blue: 1)
    private var currentWeather: HomeWeather? { weatherConnected && loadedPlace == location.place ? weather : nil }

    init(accountID: String? = nil, onStyleOutfit: @escaping () -> Void = {}) {
        self.accountID = accountID
        self.onStyleOutfit = onStyleOutfit
        _weatherConnected = AppStorage(wrappedValue: true, AccountStorage.weatherConnectionKey(userID: accountID ?? "preview"))
    }

    private struct RequestID: Equatable {
        let place: WeatherPlace?
        let attempt: Int
    }

    private struct ScheduleNotice: Identifiable {
        let id = UUID()
        let change: ScheduleEditorChange
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("오늘의 날씨")
                            .font(.title3.bold())
                            .accessibilityAddTraits(.isHeader)
                        if weatherConnected {
                            weatherCard
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("날씨 연동이 꺼져 있어요.").font(.headline)
                                Text("마이페이지의 서비스 연동에서 다시 연결할 수 있어요.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .fitSurfaceCard(cornerRadius: 16)
                        }
                        if let weather = currentWeather {
                            weatherTip(weather.summary)
                        }
                    }

                    HomeScheduleCard(accountID: accountID, refresh: scheduleRefresh) { change in
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            scheduleNotice = ScheduleNotice(change: change)
                        }
                    }
                    HomeWardrobeBanner(onStyleOutfit: onStyleOutfit)
                }
                .padding(.horizontal, FitcommitDesign.horizontalPadding)
                .padding(.top, 12)
                .padding(.bottom, 104)
                .fitResponsiveContent()
            }
            .background(FitcommitDesign.canvas.ignoresSafeArea())
            .overlay(alignment: .top) {
                if let notice = scheduleNotice {
                    Label(AppLanguage.text(notice.change.message, locale: locale), systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FitcommitDesign.cardTitle)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(.regularMaterial, in: Capsule())
                        .overlay { Capsule().strokeBorder(.primary.opacity(0.10)) }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .task(id: scheduleNotice?.id) {
                guard let notice = scheduleNotice else { return }
                AccessibilityNotification.Announcement(AppLanguage.text(notice.change.message, locale: locale)).post()
                try? await Task.sleep(for: .seconds(2.3))
                guard !Task.isCancelled, scheduleNotice?.id == notice.id else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    scheduleNotice = nil
                }
            }
            .onDisappear { scheduleNotice = nil }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(FitcommitDesign.canvas, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbarColorScheme(colorScheme, for: .navigationBar)
            .toolbar {
                if #available(iOS 26, *) {
                    ToolbarItem(placement: .principal) { wordmark }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .principal) { wordmark }
                }
            }
            .onAppear { if weatherConnected { location.locate() } }
            .onDisappear { location.cancel() }
            .onChange(of: scenePhase) { _, phase in
                if weatherConnected, phase == .active, location.failure == .denied { location.locate() }
            }
            .onChange(of: weatherConnected) { _, connected in
                if connected {
                    location.locate()
                } else {
                    location.cancel()
                    weather = nil
                    loadedPlace = nil
                    loadFailed = false
                }
            }
            .refreshable {
                scheduleRefresh += 1
                guard weatherConnected else { return }
                if location.place == nil { location.locate() }
                else { await loadWeather(for: location.place) }
            }
            .task(id: RequestID(place: weatherConnected ? location.place : nil, attempt: attempt)) {
                let place = weatherConnected ? location.place : nil
                await loadWeather(for: place)
            }
        }
    }

    private var wordmark: some View {
        Image("FittreeWordmark")
            .resizable()
            .scaledToFit()
            .frame(width: 112)
            .foregroundStyle(colorScheme == .dark ? FitcommitDesign.primarySoft : FitcommitDesign.primaryDark)
            .accessibilityLabel("Fittree")
            .accessibilityAddTraits(.isHeader)
    }

    private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if currentWeather != nil {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        locationLabel.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 10)
                        weatherAttribution
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        weatherAttribution
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        locationLabel
                    }
                }
            } else {
                locationLabel
            }

            if let weather = currentWeather {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center) {
                        temperature(weather)
                        Spacer(minLength: 8)
                        weatherIcon(weather)
                    }
                    VStack(spacing: 8) {
                        weatherIcon(weather)
                        temperature(weather)
                    }
                    .frame(maxWidth: .infinity)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { weatherMetrics(weather) }
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) { weatherMetrics(weather) }
                }
                if let air = weather.airQualityLabel {
                    let source = Link("대기질 · OpenWeather ↗", destination: URL(string: "https://openweathermap.org/api/air-pollution")!)
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .frame(minHeight: 44)
                    let reading = metricReading("대기질", value: air, icon: "wind")
                    ViewThatFits(in: .horizontal) {
                        HStack { reading; Spacer(minLength: 8); source }
                        VStack(alignment: .leading) { reading; source }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 15))
                }
            } else if let failure = location.failure {
                weatherStatus(failure == .denied
                              ? "위치를 허용하면 주변 날씨를 자동으로 보여드려요."
                              : "현재 위치를 확인할 수 없어요. 위치 서비스가 켜져 있는지 확인해 주세요.") {
                    Button(failure == .denied ? "위치 설정 열기" : "위치 다시 확인") {
                        if failure == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        } else {
                            location.locate()
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            } else if loadFailed && loadedPlace == location.place {
                weatherStatus("날씨를 불러올 수 없어요.") {
                    Button("다시 시도") { attempt += 1 }
                        .buttonStyle(.bordered)
                        .tint(.white)
                }
            } else {
                weatherStatus(location.place == nil ? "현재 위치 확인 중" : "날씨 불러오는 중", animates: true) {
                    ProgressView()
                        .tint(weatherTint)
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.top, currentWeather == nil ? 22 : 10)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 28)
            shape.fill(LinearGradient(
                colors: [Color(red: 48 / 255, green: 75 / 255, blue: 160 / 255),
                         Color(red: 27 / 255, green: 45 / 255, blue: 108 / 255),
                         Color(red: 17 / 255, green: 28 / 255, blue: 67 / 255)],
                startPoint: .topTrailing, endPoint: .bottomLeading
            ))
            .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 1) }
        }
    }

    private func weatherTip(_ message: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("오늘의 꿀팁")
                .font(.headline.bold())
                .foregroundStyle(FitcommitDesign.cardTitle)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .fitSurfaceCard(cornerRadius: 16)
    }

    private var locationLabel: some View {
        Label {
            if let area = location.areaName {
                Text(verbatim: area)
            } else {
                Text(location.place == nil ? "현재 위치" : "내 위치 주변")
            }
        } icon: {
            Image(systemName: "location.fill")
        }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(weatherTint)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(.white.opacity(0.12), in: Capsule())
    }

    private func weatherStatus<Accessory: View>(
        _ title: LocalizedStringKey, animates: Bool = false, @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        VStack(spacing: 10) {
            WeatherArtwork(image: "weather_badge_partly_cloudy", size: 86, animates: animates)
            Text(title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(weatherTint)
            accessory()
        }
        .frame(maxWidth: .infinity, minHeight: 140)
    }

    private func temperature(_ weather: HomeWeather) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(weather.temperature)°")
                .font(.system(size: temperatureSize, weight: .bold, design: .rounded))
                .accessibilityLabel("현재 기온 \(weather.temperature)도")
            Text(weather.conditionDisplay.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(weatherTint)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func weatherIcon(_ weather: HomeWeather) -> some View {
        WeatherArtwork(image: weather.conditionDisplay.image, size: 132, animates: true)
    }

    @ViewBuilder
    private func weatherMetrics(_ weather: HomeWeather) -> some View {
        weatherMetric("체감온도", value: "\(weather.feelsLike)°", icon: "thermometer.medium")
        if let chance = weather.rainChance {
            weatherMetric("강수확률 · 6시간", value: "\(chance)%", icon: "drop")
        }
    }

    private func metricReading(_ title: LocalizedStringKey, value: LocalizedStringKey, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(weatherTint)
            Text(value).font(.title3.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }

    private func weatherMetric(_ title: LocalizedStringKey, value: LocalizedStringKey, icon: String) -> some View {
        metricReading(title, value: value, icon: icon)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 15))
    }

    private var weatherAttribution: some View {
        // The card stays dark in both appearances. These are the original logoDark
        // marks from WeatherKit /attribution/{language}, also available offline.
        let mark = Image(HomeWeather.markName(for: locale))
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(height: locale.language.languageCode?.identifier == "ko" ? 25 : 19)
        let sources = Text("날씨 데이터 출처")
            .underline()
            .font(.system(size: sourceSize, weight: .medium))
            .foregroundStyle(.white)

        return Link(destination: HomeWeather.attributionURL) {
            VStack(alignment: .trailing, spacing: 4) {
                mark
                sources
            }
            .fixedSize(horizontal: true, vertical: true)
            .frame(minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Apple Weather 날씨 출처")
        .accessibilityIdentifier("weather.sources")
    }

    private func loadWeather(for place: WeatherPlace?) async {
        loadFailed = false
        guard weatherConnected, let place else { return }
        do {
            let result = try await HomeWeather.fetch(for: place)
            try Task.checkCancellation()
            guard weatherConnected, place == location.place else { return }
            PatriHints.updateWeather(result, owner: accountID)
            weather = result
            loadedPlace = place
        } catch {
            guard weatherConnected, !Task.isCancelled, place == location.place else { return }
            weather = nil
            loadedPlace = place
            loadFailed = true
        }
    }
}

private struct WeatherArtwork: View {
    let image: String
    let size: CGFloat
    let animates: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playTap = false

    private struct Motion {
        var mascotOffset = 0.0
        var mascotOpacity = 1.0
        var badgeScale = 1.0
        var sparkOpacity = 0.0
    }

    var body: some View {
        Group {
            if animates && !reduceMotion {
                Self.artwork(image: image, size: size, motion: Motion())
                    .keyframeAnimator(initialValue: Motion(), trigger: playTap) { _, motion in
                        Self.artwork(image: image, size: size, motion: motion)
                    } keyframes: { _ in
                        KeyframeTrack(\.mascotOffset) {
                            MoveKeyframe(0.12)
                            CubicKeyframe(0, duration: 0.24)
                            CubicKeyframe(-0.075, duration: 0.14)
                            SpringKeyframe(0, duration: 0.30)
                        }
                        KeyframeTrack(\.mascotOpacity) {
                            MoveKeyframe(0)
                            LinearKeyframe(1, duration: 0.2)
                        }
                        KeyframeTrack(\.badgeScale) {
                            LinearKeyframe(1, duration: 0.24)
                            CubicKeyframe(0.92, duration: 0.14)
                            SpringKeyframe(1, duration: 0.30)
                        }
                        KeyframeTrack(\.sparkOpacity) {
                            LinearKeyframe(0, duration: 0.34)
                            LinearKeyframe(1, duration: 0.04)
                            LinearKeyframe(0, duration: 0.23)
                        }
                    }
                    .task(id: image) { playTap.toggle() }
            } else {
                Self.artwork(image: image, size: size, motion: Motion())
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private nonisolated static func artwork(image: String, size: CGFloat, motion: Motion) -> some View {
        ZStack(alignment: .topLeading) {
            Image(image)
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.75, height: size * 0.75)
                .scaleEffect(motion.badgeScale)
                .position(x: size * 0.38, y: size * 0.41)

            Image("weather_fitcommit_mascot")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.54, height: size * 0.54)
                .position(x: size * (0.73 + motion.mascotOffset), y: size * 0.70)
                .opacity(motion.mascotOpacity)

            Image(systemName: "sparkle")
                .font(.system(size: size * 0.14, weight: .semibold))
                .foregroundStyle(Color(red: 1, green: 0.88, blue: 0.65))
                .position(x: size * 0.59, y: size * 0.59)
                .opacity(motion.sparkOpacity)
        }
        .clipped()
    }
}

#Preview {
    HomeView()
        .modelContainer(for: [UserProfile.self, BodyProfile.self, ClosetItem.self], inMemory: true)
}
