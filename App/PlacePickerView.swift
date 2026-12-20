import SwiftUI
import CoreLocation

/// 場所を選ぶ画面（現在地 or 地名検索）
struct PlacePickerView: View {
    @Environment(\.dismiss) private var dismiss
    let onSelect: (Place) -> Void

    @State private var query = ""
    @State private var results: [GeoResult] = []
    @State private var message: String?
    @State private var searching = false
    @State private var locator = LocationFetcher()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        Task { await useCurrentLocation() }
                    } label: {
                        Label("現在地を使う", systemImage: "location.fill")
                    }
                }
                if let message {
                    Section { Text(message).foregroundStyle(.secondary) }
                }
                if !results.isEmpty {
                    Section("検索結果") {
                        ForEach(results) { r in
                            Button {
                                onSelect(r.place)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name).foregroundStyle(.primary)
                                    Text(r.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "市区町村名（例: 札幌、横浜）")
            .onSubmit(of: .search) { Task { await search() } }
            .overlay { if searching { ProgressView() } }
            .navigationTitle("場所を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    private func search() async {
        searching = true
        message = nil
        results = await WeatherService.search(query)
        searching = false
        if results.isEmpty { message = "見つかりませんでした。別の書き方（ひらがな・ローマ字など）で試してください" }
    }

    private func useCurrentLocation() async {
        message = "現在地を取得中…"
        do {
            let p = try await locator.currentPlace()
            onSelect(p)
            dismiss()
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "現在地を取得できませんでした"
        }
    }
}

/// 現在地を1回だけ取得する
final class LocationFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func currentPlace() async throws -> Place {
        let loc = try await requestLocation()
        var name = "現在地"
        if let pm = try? await CLGeocoder().reverseGeocodeLocation(loc).first {
            name = pm.locality ?? pm.subAdministrativeArea ?? pm.administrativeArea ?? name
        }
        return Place(name: name, latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude)
    }

    private func requestLocation() async throws -> CLLocation {
        try await withCheckedThrowingContinuation { cont in
            // 位置情報の操作と結果の受け取りはメインスレッドで行う
            DispatchQueue.main.async {
                self.continuation = cont
                switch self.manager.authorizationStatus {
                case .notDetermined: self.manager.requestWhenInUseAuthorization()
                case .denied, .restricted: self.finish(.failure(LocationError.denied))
                default: self.manager.requestLocation()
                }
            }
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        guard continuation != nil else { return }
        switch m.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: m.requestLocation()
        case .denied, .restricted: finish(.failure(LocationError.denied))
        default: break
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let l = locations.last { finish(.success(l)) }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        finish(.failure(error))
    }
}

enum LocationError: LocalizedError {
    case denied
    var errorDescription: String? { "位置情報が許可されていません。設定アプリ →「launder」→ 位置情報 で許可してください" }
}
