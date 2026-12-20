import SwiftUI

struct MeasurementDetailView: View {
    let profile: BodyProfile
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Label(profile.measurementShapeTitle, systemImage: "figure.stand")
                        .font(.title2.bold())
                        .foregroundStyle(FitcommitDesign.cardTitle)
                    Text(profile.date.formatted(.dateTime.year().month().day().hour().minute().locale(locale)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .fitSurfaceCard(cornerRadius: 18)

                Text("신체 비율")
                    .font(.headline)
                    .foregroundStyle(FitcommitDesign.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                MeasurementValuesView(profile: profile, metrics: MeasurementMetric.allCases)

                DataPreview(data: profile.imageData, edge: 320) { image in
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .accessibilityLabel("이 기기에 저장된 측정 사진")
                    }
                }

                if !profile.recommendedFit.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("스타일 제안")
                            .font(.headline)
                            .foregroundStyle(FitcommitDesign.cardTitle)
                        Text(profile.recommendedFit)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .fitSurfaceCard(cornerRadius: 18)
                }
            }
            .padding(.horizontal, FitcommitDesign.horizontalPadding)
            .padding(.vertical, 16)
            .fitResponsiveContent()
        }
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .fitLocalizedNavigationTitle("상세 리포트")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum MeasurementMetric: CaseIterable {
    case height, shoulders, hips, arms, legs

    var title: LocalizedStringKey {
        switch self {
        case .height: "키"
        case .shoulders: "어깨 너비"
        case .hips: "골반 너비"
        case .arms: "팔 길이"
        case .legs: "다리 길이"
        }
    }

    func centimeters(in profile: BodyProfile) -> Double {
        let meters = switch self {
        case .height: profile.height
        case .shoulders: profile.shoulderWidth
        case .hips: profile.hipWidth
        case .arms: profile.armLength
        case .legs: profile.legLength
        }
        return Double(meters) * 100
    }
}

struct MeasurementValuesView: View {
    let profile: BodyProfile
    let metrics: [MeasurementMetric]
    var onDarkBackground = false

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
            ForEach(metrics, id: \.self) { metric in
                VStack(alignment: .leading, spacing: 4) {
                    Text(metric.title)
                        .font(.caption)
                        .foregroundStyle(onDarkBackground ? .white.opacity(0.85) : .secondary)
                    Text("\(metric.centimeters(in: profile), format: .number.precision(.fractionLength(1))) cm")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(onDarkBackground ? .white.opacity(0.13) : FitcommitDesign.cardTitle.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension BodyProfile {
    var measurementShapeTitle: LocalizedStringKey {
        switch BodyMeasurementRecord.shapeCode(for: bodyShape) {
        case "inverted_triangle": "역삼각형"
        case "triangle": "삼각형"
        case "rectangle": "직사각형"
        default: "신체 비율 측정"
        }
    }
}
