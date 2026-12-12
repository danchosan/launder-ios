import SwiftUI

/// 天気コード（WMO）→ アイコン・名前
enum WeatherCode {
    static func symbol(_ c: Int, isDay: Bool = true) -> String {
        switch c {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 66, 67: return "cloud.sleet.fill"
        case 61...64, 80, 81: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func name(_ c: Int) -> String {
        switch c {
        case 0: return "快晴"
        case 1: return "晴れ"
        case 2: return "晴れ時々くもり"
        case 3: return "くもり"
        case 4...48: return "霧"
        case 49...55: return "霧雨"
        case 56, 57: return "着氷性の霧雨"
        case 58...65: return "雨"
        case 66, 67: return "みぞれ"
        case 68...77: return "雪"
        case 78...82: return "にわか雨"
        case 83...86: return "にわか雪"
        default: return "雷雨"
        }
    }
}

/// 日付・温度の表示
enum Fmt {
    private static let weekdays = ["日", "月", "火", "水", "木", "金", "土"]

    private static func parts(_ date: String) -> (y: Int, m: Int, d: Int)? {
        let p = date.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? (p[0], p[1], p[2]) : nil
    }

    static func weekday(_ date: String) -> String {
        guard let p = parts(date) else { return "" }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        guard let dt = cal.date(from: DateComponents(year: p.y, month: p.m, day: p.d)) else { return "" }
        return weekdays[cal.component(.weekday, from: dt) - 1]
    }

    static func monthDay(_ date: String) -> String {
        guard let p = parts(date) else { return date }
        return "\(p.m)/\(p.d)"
    }

    /// 今日 / 明日 / 火曜
    static func dayName(_ day: DayForecast) -> String {
        switch day.index {
        case 0: return "今日"
        case 1: return "明日"
        default: return weekday(day.date) + "曜"
        }
    }

    /// 今日12/12(土) / 12/15(火)
    static func full(_ day: DayForecast) -> String {
        let prefix = day.index == 0 ? "今日" : day.index == 1 ? "明日" : ""
        return "\(prefix)\(monthDay(day.date))(\(weekday(day.date)))"
    }

    static func deg(_ v: Double) -> String { "\(Int(v.rounded()))°" }
}

// MARK: - 共通パーツ

/// 円グラフ型の洗濯指数
struct ScoreRing: View {
    let score: Int
    var lineWidth: CGFloat = 9
    var showCaption = true

    var body: some View {
        let color = LaundryLevel(score: score).color
        ZStack {
            Circle().stroke(Color.gray.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(score) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(score)").font(.system(size: showCaption ? 26 : 15, weight: .heavy, design: .rounded))
                if showCaption {
                    Text("洗濯指数").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(lineWidth / 2)
    }
}

/// 「69 よく乾く」のバッジ
struct ScoreBadge: View {
    let score: Int
    var body: some View {
        let l = LaundryLevel(score: score)
        Text("\(score) \(l.short)")
            .font(.caption.bold())
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(l.color, in: Capsule())
    }
}

/// 横棒の洗濯指数
struct ScoreBar: View {
    let score: Int
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule().fill(LaundryLevel(score: score).color)
                    .frame(width: g.size.width * CGFloat(score) / 100)
            }
        }
        .frame(height: 6)
    }
}

/// 空のグラデーション（アプリとウィジェットの背景）
struct SkyBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x0B1F3A), Color(hex: 0x14304F)]
                : [Color(hex: 0x2F86D6), Color(hex: 0x8CC8F5)],
            startPoint: .top, endPoint: .bottom)
    }
}
