import Foundation

/// 地名検索の結果
struct GeoResult: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
    let admin1: String?
    let countryCode: String?
    let population: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, admin1, population
        case countryCode = "country_code"
    }

    var place: Place { Place(name: name, latitude: latitude, longitude: longitude) }
    var subtitle: String { [admin1, countryCode == "JP" ? "日本" : countryCode].compactMap { $0 }.joined(separator: "・") }
}

/// Open-Meteo（無料・APIキー不要）から天気を取得する
enum WeatherService {
    // キー名は各型の CodingKeys で指定している（convertFromSnakeCase は使わない）
    private static var decoder: JSONDecoder { JSONDecoder() }

    static func fetch(place: Place) async throws -> WeatherSnapshot {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "wind_speed_unit", value: "ms"),
            URLQueryItem(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,wind_speed_10m,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,relative_humidity_2m,precipitation_probability,precipitation,weather_code,wind_speed_10m,sunshine_duration,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,uv_index_max"),
        ]
        let (data, response) = try await URLSession.shared.data(from: c.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let r = try decoder.decode(ForecastResponse.self, from: data)
        return WeatherSnapshot(place: place, response: r)
    }

    /// 地名検索。漢字の地名は完全一致でしか見つからないので「市・区・町・村」を付けた形でも探す
    static func search(_ query: String) async -> [GeoResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var base = q
        if base.count > 2, let last = base.last, "市区町村".contains(last) { base.removeLast() }
        var names: [String] = []
        for n in [q, base, base + "市", base + "区", base + "町", base + "村"] where n.count >= 2 && !names.contains(n) {
            names.append(n)
        }
        let lists = await withTaskGroup(of: [GeoResult].self) { group in
            for n in names { group.addTask { await WeatherService.geocode(n) } }
            var all: [[GeoResult]] = []
            for await r in group { all.append(r) }
            return all
        }
        var seen = Set<Int>()
        let merged = lists.flatMap { $0 }.filter { seen.insert($0.id).inserted }
        let sorted = merged.sorted { a, b in
            let aj = a.countryCode == "JP", bj = b.countryCode == "JP"
            if aj != bj { return aj }
            return (a.population ?? 0) > (b.population ?? 0)
        }
        return Array(sorted.prefix(10))
    }

    private struct GeoResponse: Decodable { let results: [GeoResult]? }

    private static func geocode(_ name: String) async -> [GeoResult] {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "count", value: "8"),
            URLQueryItem(name: "language", value: "ja"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = c.url, let result = try? await URLSession.shared.data(from: url) else { return [] }
        return (try? decoder.decode(GeoResponse.self, from: result.0))?.results ?? []
    }
}

/// アプリとウィジェットで共有する保存領域（App Group）
enum SharedStore {
    static var defaults: UserDefaults {
        let id = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String ?? ""
        if !id.isEmpty, let d = UserDefaults(suiteName: id) { return d }
        return .standard
    }

    static var place: Place {
        get { load("place", as: Place.self) ?? .tokyo }
        set { save(newValue, "place") }
    }

    static var snapshot: WeatherSnapshot? {
        get { load("snapshot", as: WeatherSnapshot.self) }
        set { if let newValue { save(newValue, "snapshot") } }
    }

    private static func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    private static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
