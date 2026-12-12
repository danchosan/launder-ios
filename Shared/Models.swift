import Foundation

/// 天気を表示する場所
struct Place: Codable, Hashable, Sendable {
    var name: String
    var latitude: Double
    var longitude: Double

    static let tokyo = Place(name: "東京", latitude: 35.6895, longitude: 139.6917)
}

/// 1時間ごとの予報
struct HourForecast: Codable, Identifiable, Hashable, Sendable {
    var id: String { time }
    let time: String            // 現地時刻 "yyyy-MM-ddTHH:mm"
    let temperature: Double
    let precipitationProbability: Int
    let weatherCode: Int
    let isDay: Bool

    var hour: Int { Int(time.dropFirst(11).prefix(2)) ?? 0 }
}

/// 1日ごとの予報（天気・降水確率は日中 9〜15時 の値）
struct DayForecast: Codable, Identifiable, Hashable, Sendable {
    var id: String { date }
    let date: String            // "yyyy-MM-dd"
    let index: Int              // 0 = 今日
    let weatherCode: Int
    let high: Double
    let low: Double
    let precipitationProbability: Int
    let precipitationProbabilityAllDay: Int
    let uvIndex: Double?
    let laundry: LaundryResult?
}

/// アプリとウィジェットで共有する天気データ一式
struct WeatherSnapshot: Codable, Hashable, Sendable {
    let place: Place
    let fetchedAt: Date
    let localTime: String       // 現地の現在時刻 "yyyy-MM-ddTHH:mm"
    let temperature: Double
    let apparentTemperature: Double
    let humidity: Double
    let windSpeed: Double
    let weatherCode: Int
    let isDay: Bool
    let hours: [HourForecast]   // 今から24時間
    let days: [DayForecast]     // 7日間

    var localHour: Int { Int(localTime.dropFirst(11).prefix(2)) ?? 0 }
    var today: DayForecast? { days.first }

    /// 明日以降で一番洗濯指数が高い日（60以上のみ）
    var bestDay: DayForecast? {
        days.dropFirst()
            .filter { ($0.laundry?.score ?? 0) >= 60 }
            .max { ($0.laundry?.score ?? 0) < ($1.laundry?.score ?? 0) }
    }

    /// 次に外干しできる日（今日がまだ間に合えば今日も含む）
    var nextChance: DayForecast? {
        days.dropFirst(localHour >= 13 ? 1 : 0).first { ($0.laundry?.score ?? 0) >= 60 }
    }
}

// MARK: - Open-Meteo のレスポンス
// ※ JSONDecoder の convertFromSnakeCase は "temperature_2m" を "temperature2M" に変換してしまい
//   読み取りに失敗するため、キー名は CodingKeys で明示する。

struct ForecastResponse: Decodable {
    let current: Current
    let hourly: Hourly
    let daily: Daily

    struct Current: Decodable {
        let time: String
        let temperature2m: Double
        let relativeHumidity2m: Double
        let apparentTemperature: Double
        let weatherCode: Int
        let windSpeed10m: Double
        let isDay: Int

        enum CodingKeys: String, CodingKey {
            case time
            case temperature2m = "temperature_2m"
            case relativeHumidity2m = "relative_humidity_2m"
            case apparentTemperature = "apparent_temperature"
            case weatherCode = "weather_code"
            case windSpeed10m = "wind_speed_10m"
            case isDay = "is_day"
        }
    }
    struct Hourly: Decodable {
        let time: [String]
        let temperature2m: [Double?]
        let relativeHumidity2m: [Double?]
        let precipitationProbability: [Double?]
        let precipitation: [Double?]
        let weatherCode: [Int?]
        let windSpeed10m: [Double?]
        let sunshineDuration: [Double?]
        let isDay: [Int?]

        enum CodingKeys: String, CodingKey {
            case time
            case temperature2m = "temperature_2m"
            case relativeHumidity2m = "relative_humidity_2m"
            case precipitationProbability = "precipitation_probability"
            case precipitation
            case weatherCode = "weather_code"
            case windSpeed10m = "wind_speed_10m"
            case sunshineDuration = "sunshine_duration"
            case isDay = "is_day"
        }
    }
    struct Daily: Decodable {
        let time: [String]
        let weatherCode: [Int?]
        let temperature2mMax: [Double?]
        let temperature2mMin: [Double?]
        let precipitationProbabilityMax: [Double?]
        let uvIndexMax: [Double?]

        enum CodingKeys: String, CodingKey {
            case time
            case weatherCode = "weather_code"
            case temperature2mMax = "temperature_2m_max"
            case temperature2mMin = "temperature_2m_min"
            case precipitationProbabilityMax = "precipitation_probability_max"
            case uvIndexMax = "uv_index_max"
        }
    }
}

extension WeatherSnapshot {
    /// API のレスポンスから表示用データを組み立てる
    init(place: Place, response r: ForecastResponse, fetchedAt: Date = Date()) {
        let h = r.hourly, d = r.daily, c = r.current

        // 今から24時間
        let nowHour = String(c.time.prefix(13))
        let start = h.time.firstIndex(where: { $0 >= nowHour }) ?? 0
        var hours: [HourForecast] = []
        for j in start..<min(start + 24, h.time.count) {
            hours.append(HourForecast(
                time: h.time[j],
                temperature: h.temperature2m[j] ?? 0,
                precipitationProbability: Int(h.precipitationProbability[j] ?? 0),
                weatherCode: h.weatherCode[j] ?? 0,
                isDay: (h.isDay[j] ?? 1) == 1))
        }

        // 日ごと：9〜15時の時間データから洗濯指数を計算
        var days: [DayForecast] = []
        for (i, date) in d.time.enumerated() {
            var window: [LaundryHour] = []
            for (j, t) in h.time.enumerated() where t.hasPrefix(date) {
                let hr = Int(t.dropFirst(11).prefix(2)) ?? 0
                guard hr >= 9 && hr < 15 else { continue }
                window.append(LaundryHour(
                    temperature: h.temperature2m[j] ?? 0,
                    humidity: h.relativeHumidity2m[j] ?? 0,
                    precipitationProbability: h.precipitationProbability[j] ?? 0,
                    precipitation: h.precipitation[j] ?? 0,
                    windSpeed: h.windSpeed10m[j] ?? 0,
                    sunshineSeconds: h.sunshineDuration[j] ?? 0,
                    weatherCode: h.weatherCode[j] ?? 0))
            }
            let laundry = LaundryResult(hours: window)
            let allDayPop = Int(d.precipitationProbabilityMax[i] ?? 0)
            let code: Int = window.map(\.weatherCode).max() ?? d.weatherCode[i] ?? 0
            days.append(DayForecast(
                date: date,
                index: i,
                weatherCode: code,
                high: d.temperature2mMax[i] ?? 0,
                low: d.temperature2mMin[i] ?? 0,
                precipitationProbability: laundry?.precipitationProbability ?? allDayPop,
                precipitationProbabilityAllDay: allDayPop,
                uvIndex: d.uvIndexMax[i],
                laundry: laundry))
        }

        self.init(place: place, fetchedAt: fetchedAt, localTime: c.time,
                  temperature: c.temperature2m, apparentTemperature: c.apparentTemperature,
                  humidity: c.relativeHumidity2m, windSpeed: c.windSpeed10m,
                  weatherCode: c.weatherCode, isDay: c.isDay == 1,
                  hours: hours, days: days)
    }

    /// プレビュー・ウィジェットの仮表示用のサンプル
    static let sample: WeatherSnapshot = {
        func laundry(rain: Bool) -> LaundryResult? {
            LaundryResult(hours: Array(repeating: LaundryHour(
                temperature: 13, humidity: rain ? 90 : 50, precipitationProbability: rain ? 80 : 10,
                precipitation: rain ? 2 : 0, windSpeed: 3, sunshineSeconds: rain ? 0 : 3000,
                weatherCode: rain ? 61 : 1), count: 6))
        }
        let codes = [1, 2, 61, 0, 3, 61, 0]
        let days = (0..<7).map { i in
            DayForecast(date: String(format: "2026-12-%02d", 12 + i), index: i, weatherCode: codes[i],
                        high: 14, low: 6, precipitationProbability: codes[i] == 61 ? 80 : 10,
                        precipitationProbabilityAllDay: 20, uvIndex: 2, laundry: laundry(rain: codes[i] == 61))
        }
        let hours = (0..<24).map { k in
            HourForecast(time: String(format: "2026-12-12T%02d:00", (9 + k) % 24), temperature: 11,
                         precipitationProbability: 0, weatherCode: 1, isDay: true)
        }
        return WeatherSnapshot(place: .tokyo, fetchedAt: Date(), localTime: "2026-12-12T09:00",
                               temperature: 11, apparentTemperature: 9, humidity: 55, windSpeed: 2.5,
                               weatherCode: 1, isDay: true, hours: hours, days: days)
    }()
}
