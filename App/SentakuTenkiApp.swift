import SwiftUI
import WidgetKit

@main
struct SentakuTenkiApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

/// 画面の状態（場所・天気データ）を管理する
@MainActor
final class WeatherViewModel: ObservableObject {
    @Published var place: Place
    @Published var snapshot: WeatherSnapshot?
    @Published var isLoading = false
    @Published var errorMessage: String?

    init() {
        let p = SharedStore.place
        place = p
        if let s = SharedStore.snapshot, s.place == p { snapshot = s }
    }

    /// 30分以上前のデータなら取り直す
    var isStale: Bool {
        guard let s = snapshot else { return true }
        return Date().timeIntervalSince(s.fetchedAt) > 30 * 60
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let s = try await WeatherService.fetch(place: place)
            snapshot = s
            errorMessage = nil
            SharedStore.snapshot = s
            WidgetCenter.shared.reloadAllTimelines()   // ウィジェットも更新
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            let base = snapshot == nil
                ? "天気を取得できませんでした。電波の良い所で画面を下に引っ張って更新してください。"
                : "更新できませんでした（前回のデータを表示中）"
            errorMessage = base + "\n詳細: " + String(String(describing: error).prefix(160))
        }
    }

    func select(_ p: Place) async {
        place = p
        SharedStore.place = p
        if snapshot?.place != p { snapshot = nil }
        await load()
    }
}
