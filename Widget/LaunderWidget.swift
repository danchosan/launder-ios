import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 設定（ウィジェットを長押し →「ウィジェットを編集」で場所を変えられる）

struct PlaceIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "場所"
    static var description = IntentDescription("ウィジェットに表示する場所を選びます。空欄ならアプリで選んだ場所になります。")

    @Parameter(title: "市区町村名（空欄＝アプリと同じ）")
    var city: String?

    init() {}
}

// MARK: - データ

struct WeatherEntry: TimelineEntry {
    let date: Date
    let snapshot: WeatherSnapshot?

    static let sample = WeatherEntry(date: .now, snapshot: .sample)
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { .sample }

    func snapshot(for configuration: PlaceIntent, in context: Context) async -> WeatherEntry {
        if context.isPreview { return .sample }
        return await entry(for: configuration)
    }

    func timeline(for configuration: PlaceIntent, in context: Context) async -> Timeline<WeatherEntry> {
        let e = await entry(for: configuration)
        // 30分ごとに更新（取得に失敗したときは15分後に再挑戦）
        let minutes = e.snapshot == nil ? 15 : 30
        let next = Date().addingTimeInterval(Double(minutes) * 60)
        return Timeline(entries: [e], policy: .after(next))
    }

    private func entry(for configuration: PlaceIntent) async -> WeatherEntry {
        var place = SharedStore.place
        let city = configuration.city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !city.isEmpty, let hit = await WeatherService.search(city).first {
            place = hit.place
        }
        if let s = try? await WeatherService.fetch(place: place) {
            return WeatherEntry(date: .now, snapshot: s)
        }
        // 通信できないときはアプリが最後に取ったデータを使う
        if let cached = SharedStore.snapshot, cached.place == place {
            return WeatherEntry(date: .now, snapshot: cached)
        }
        return WeatherEntry(date: .now, snapshot: nil)
    }
}

// MARK: - ウィジェット本体

@main
struct LaunderWidgetBundle: WidgetBundle {
    var body: some Widget {
        LaunderWidget()
    }
}

struct LaunderWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LaunderWidget", intent: PlaceIntent.self, provider: Provider()) { entry in
            WidgetView(entry: entry)
        }
        .configurationDisplayName("launder")
        .description("今日の天気・今の気温・洗濯指数を表示します。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct WidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeatherEntry

    var body: some View {
        Group {
            if let s = entry.snapshot {
                switch family {
                case .systemMedium: MediumView(s: s)
                case .accessoryRectangular: RectangularView(s: s)
                case .accessoryCircular: CircularView(s: s)
                case .accessoryInline: InlineView(s: s)
                default: SmallView(s: s)
                }
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "wifi.slash")
                    Text("天気を取得できません").font(.caption2)
                }
                .foregroundStyle(.white)
            }
        }
        .containerBackground(for: .widget) { SkyBackground() }
    }
}

// MARK: - ホーム画面（小）：場所・今の気温・今日の天気・洗濯指数

struct SmallView: View {
    let s: WeatherSnapshot
    var showLaundry = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: "location.fill").font(.system(size: 9))
                Text(s.place.name).font(.caption2.bold()).lineLimit(1)
            }
            HStack(spacing: 6) {
                Image(systemName: WeatherCode.symbol(s.weatherCode, isDay: s.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 26))
                Text(Fmt.deg(s.temperature))
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.7)
            }
            if let t = s.today {
                Text("\(WeatherCode.name(t.weatherCode)) \(Fmt.deg(t.high))/\(Fmt.deg(t.low))")
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if showLaundry, let l = s.today?.laundry {
                HStack(spacing: 4) {
                    Image(systemName: "tshirt.fill").font(.system(size: 10))
                    Text("\(l.score)").font(.caption.bold())
                    Text(l.level.short).font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(l.level.color, in: Capsule())
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - ホーム画面（中）：左に今日、右に洗濯指数と数日分

struct MediumView: View {
    let s: WeatherSnapshot

    var body: some View {
        let v = s.verdict
        HStack(spacing: 14) {
            SmallView(s: s)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ScoreRing(score: v.score, lineWidth: 6, showCaption: false)
                        .frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("洗濯指数").font(.system(size: 10)).opacity(0.85)
                        Text(v.title).font(.caption.bold()).lineLimit(2).minimumScaleFactor(0.8)
                    }
                }
                HStack(spacing: 0) {
                    ForEach(Array(s.days.prefix(4))) { d in
                        let score = d.laundry?.score ?? 0
                        VStack(spacing: 2) {
                            Text(Fmt.dayName(d)).font(.system(size: 10))
                            Image(systemName: WeatherCode.symbol(d.weatherCode))
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 14))
                                .frame(height: 16)
                            Text("\(score)")
                                .font(.system(size: 11, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(LaundryLevel(score: score).color, in: Capsule())
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .foregroundStyle(.white)
        }
    }
}

// MARK: - ロック画面

struct RectangularView: View {
    let s: WeatherSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: WeatherCode.symbol(s.weatherCode, isDay: s.isDay))
                Text("\(Fmt.deg(s.temperature)) \(s.place.name)").lineLimit(1)
            }
            .font(.headline)
            if let t = s.today {
                Text("\(WeatherCode.name(t.weatherCode)) \(Fmt.deg(t.high))/\(Fmt.deg(t.low))")
                    .font(.caption)
                    .lineLimit(1)
                if let l = t.laundry {
                    Text("洗濯 \(l.score) \(l.level.short)").font(.caption.bold()).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CircularView: View {
    let s: WeatherSnapshot
    var body: some View {
        let score = s.today?.laundry?.score ?? 0
        Gauge(value: Double(score), in: 0...100) {
            Image(systemName: "tshirt.fill")
        } currentValueLabel: {
            Text("\(score)")
        }
        .gaugeStyle(.accessoryCircular)
    }
}

struct InlineView: View {
    let s: WeatherSnapshot
    var body: some View {
        let score = s.today?.laundry?.score ?? 0
        Text("\(Fmt.deg(s.temperature)) 洗濯\(score) \(LaundryLevel(score: score).short)")
    }
}

#Preview(as: .systemSmall) {
    LaunderWidget()
} timeline: {
    WeatherEntry.sample
}

#Preview(as: .systemMedium) {
    LaunderWidget()
} timeline: {
    WeatherEntry.sample
}
