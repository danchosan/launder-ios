import SwiftUI

/// 洗濯指数の計算に使う1時間分のデータ
struct LaundryHour {
    let temperature: Double
    let humidity: Double
    let precipitationProbability: Double
    let precipitation: Double
    let windSpeed: Double
    let sunshineSeconds: Double
    let weatherCode: Int
}

/// 1日分の洗濯指数（9〜15時の予報から計算）
struct LaundryResult: Codable, Hashable, Sendable {
    let score: Int
    let temperature: Double         // 平均気温
    let humidity: Double            // 平均湿度
    let windSpeed: Double           // 平均風速 m/s
    let precipitationProbability: Int  // 最大降水確率
    let precipitation: Double       // 合計降水量 mm
    let sunshineHours: Double       // 合計日照時間

    init?(hours: [LaundryHour]) {
        guard !hours.isEmpty else { return nil }
        let n = Double(hours.count)
        let temp = hours.map(\.temperature).reduce(0, +) / n
        let rh = hours.map(\.humidity).reduce(0, +) / n
        let wind = hours.map(\.windSpeed).reduce(0, +) / n
        let pop = hours.map(\.precipitationProbability).max() ?? 0
        let rain = hours.map(\.precipitation).reduce(0, +)
        let sun = hours.map(\.sunshineSeconds).reduce(0, +) / 3600

        // ★ 基準を変えたいときはここの数字を調整
        var s = 45.0
        s += sun / n * 30                       // 日差し（最大 +30）
        switch rh {                             // 湿度
        case ..<45: s += 15
        case ..<55: s += 10
        case ..<65: s += 4
        case ..<75: s -= 6
        case ..<85: s -= 15
        default: s -= 25
        }
        switch temp {                           // 気温
        case 25...: s += 10
        case 20...: s += 7
        case 15...: s += 3
        case 10...: s -= 2
        case 5...: s -= 7
        default: s -= 12
        }
        if wind >= 10 { s -= 8 }                // 風
        else if wind >= 2 && wind < 7 { s += 6 }
        else if wind < 1 { s -= 3 }
        else { s += 2 }
        s -= pop * 0.35                         // 降水確率
        if rain >= 1 || pop >= 70 { s = min(s, 10) }        // 雨
        else if rain >= 0.3 || pop >= 50 { s = min(s, 30) }

        score = Int(max(0, min(100, s)).rounded())
        temperature = temp
        humidity = rh
        windSpeed = wind
        precipitationProbability = Int(pop)
        precipitation = rain
        sunshineHours = sun
    }

    var level: LaundryLevel { LaundryLevel(score: score) }

    /// 干し方のアドバイス
    var tips: [String] {
        var t: [String] = []
        let s = score
        if precipitation >= 0.3 || precipitationProbability >= 50 { t.append("日中に雨の可能性。外干しは避けましょう") }
        else if precipitationProbability >= 30 { t.append("降水確率\(precipitationProbability)%。急な雨に備えて早めの取り込みを") }
        if humidity >= 75 && s >= 20 { t.append("湿度が高めで乾きにくい。間隔をあけて干すと◎") }
        if humidity < 50 && s >= 60 { t.append("空気が乾いていてよく乾きます。厚手のものもチャンス") }
        if windSpeed >= 8 { t.append("風が強め。洗濯ばさみでしっかり固定を") }
        else if windSpeed >= 2 && s >= 40 { t.append("ほどよい風で乾きが早まります") }
        if temperature < 8 && s >= 20 { t.append("気温が低く、乾くまで時間がかかります") }
        if sunshineHours < 1.5 && precipitation < 0.3 && precipitationProbability < 50 { t.append("日差しは少なめ。薄手のものだけ外干しが無難") }
        if s >= 60 { t.append("朝9時ごろに干して15時までに取り込むのがおすすめ") }
        if t.isEmpty { t.append("外干しできますが、乾き具合を見て取り込みを") }
        return t
    }
}

/// 洗濯指数の段階
enum LaundryLevel: CaseIterable {
    case great, good, fair, poor, bad

    init(score: Int) {
        switch score {
        case 80...: self = .great
        case 60..<80: self = .good
        case 40..<60: self = .fair
        case 20..<40: self = .poor
        default: self = .bad
        }
    }
    var title: String {
        switch self {
        case .great: "洗濯日和"
        case .good: "よく乾く日"
        case .fair: "まあまあ"
        case .poor: "乾きにくい日"
        case .bad: "外干しNG"
        }
    }
    var short: String {
        switch self {
        case .great: "大チャンス"
        case .good: "よく乾く"
        case .fair: "まあまあ"
        case .poor: "部屋干し推奨"
        case .bad: "部屋干し"
        }
    }
    var range: String {
        switch self {
        case .great: "80〜100"
        case .good: "60〜79"
        case .fair: "40〜59"
        case .poor: "20〜39"
        case .bad: "0〜19"
        }
    }
    var color: Color {
        switch self {
        case .great: Color(hex: 0xFF7A1A)
        case .good: Color(hex: 0xF2A516)
        case .fair: Color(hex: 0x3FA89A)
        case .poor: Color(hex: 0x7D93B2)
        case .bad: Color(hex: 0x8A97A8)
        }
    }
}

/// トップに出す「今日の判定」
struct Verdict {
    let score: Int
    let title: String
    let subtitle: String
}

extension WeatherSnapshot {
    var verdict: Verdict {
        guard let t = today?.laundry else { return Verdict(score: 0, title: "データなし", subtitle: "") }
        let next = nextChance
        let nextText: String
        if let next, let l = next.laundry {
            nextText = "次のチャンス：\(Fmt.full(next))（指数 \(l.score)・\(l.level.short)）"
        } else {
            nextText = "この1週間は外干し向きの日が少なめ。部屋干しで乗り切りましょう"
        }
        if localHour >= 15 {
            return Verdict(score: next?.laundry?.score ?? t.score, title: "今日の干し時は終わりました", subtitle: nextText)
        }
        if t.score >= 60 {
            return Verdict(score: t.score, title: "今日は\(t.level.title)！",
                           subtitle: localHour >= 12 ? "午後からでも薄手のものなら乾きます" : "朝のうちに干して15時までに取り込みを")
        }
        return Verdict(score: t.score, title: "今日は\(t.level.short)", subtitle: nextText)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
