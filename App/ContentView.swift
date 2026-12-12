import SwiftUI

struct ContentView: View {
    @StateObject private var vm = WeatherViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showPicker = false
    @State private var openDay: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if let s = vm.snapshot {
                    sectionTitle("これからの天気（黄色＝干し時 9〜15時）")
                    hourly(s)
                    sectionTitle("週間予報と洗濯指数（天気・☂は日中）")
                    daily(s)
                    legend
                    footer(s)
                }
            }
            .padding(16)
        }
        .background(SkyBackground().ignoresSafeArea())
        .refreshable { await vm.load() }
        .task { if vm.isStale { await vm.load() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && vm.isStale { Task { await vm.load() } }
        }
        .sheet(isPresented: $showPicker) {
            PlacePickerView { p in Task { await vm.select(p) } }
        }
    }

    // MARK: 上部：場所・現在の天気・今日の判定

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button { showPicker = true } label: {
                    Label(vm.place.name, systemImage: "location.fill")
                        .font(.headline)
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.2), in: Capsule())
                }
                Spacer()
                if vm.isLoading { ProgressView().tint(.white) }
            }

            if let s = vm.snapshot {
                HStack(spacing: 16) {
                    Image(systemName: WeatherCode.symbol(s.weatherCode, isDay: s.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 64))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.deg(s.temperature))
                            .font(.system(size: 60, weight: .bold, design: .rounded))
                        Text("\(WeatherCode.name(s.weatherCode))・体感 \(Fmt.deg(s.apparentTemperature))")
                        Text(verbatim: "湿度 \(Int(s.humidity))%・風 \(String(format: "%.1f", s.windSpeed))m/s")
                            .font(.subheadline)
                    }
                }
                VerdictCard(verdict: s.verdict)
            } else if vm.isLoading {
                Text("天気を取得しています…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
            }

            if let e = vm.errorMessage {
                Text(e).font(.footnote)
            }
        }
        .foregroundStyle(.white)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t)
            .font(.subheadline.bold())
            .foregroundStyle(Color.white.opacity(0.9))
            .padding(.top, 8)
    }

    // MARK: 1時間ごと

    private func hourly(_ s: WeatherSnapshot) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(s.hours) { h in
                    let inWindow = (9..<15).contains(h.hour)
                    VStack(spacing: 4) {
                        Text(h.id == s.hours.first?.id ? "今" : "\(h.hour)時")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: WeatherCode.symbol(h.weatherCode, isDay: h.isDay))
                            .symbolRenderingMode(.multicolor)
                            .font(.title3)
                            .frame(height: 28)
                        Text(Fmt.deg(h.temperature)).font(.subheadline.bold())
                        Text(verbatim: h.precipitationProbability >= 10 ? "\(h.precipitationProbability)%" : " ")
                            .font(.caption2)
                            .foregroundStyle(.blue)
                    }
                    .frame(width: 50)
                    .padding(.vertical, 8)
                    .background(inWindow ? Color.yellow.opacity(0.25) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(8)
        }
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: 週間

    private func daily(_ s: WeatherSnapshot) -> some View {
        let best = s.bestDay
        return VStack(spacing: 0) {
            ForEach(s.days) { d in
                DayRow(day: d, isBest: d.id == best?.id, isOpen: openDay == d.id)
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            openDay = openDay == d.id ? nil : d.id
                        }
                    }
                if d.id != s.days.last?.id {
                    Divider().padding(.leading, 14)
                }
            }
        }
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(LaundryLevel.allCases, id: \.self) { l in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(l.color).frame(width: 12, height: 12)
                    Text("\(l.range) \(l.short)")
                }
                .font(.caption)
                .foregroundStyle(.white)
            }
        }
        .padding(.top, 4)
    }

    private func footer(_ s: WeatherSnapshot) -> some View {
        VStack(spacing: 4) {
            Text("更新 \(s.fetchedAt.formatted(date: .abbreviated, time: .shortened))")
            Link("天気データ: Open-Meteo.com (CC BY 4.0)", destination: URL(string: "https://open-meteo.com/")!)
            Text("洗濯指数は予報からの独自計算による目安です")
        }
        .font(.caption)
        .foregroundStyle(Color.white.opacity(0.85))
        .tint(.white)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }
}

// MARK: - 今日の判定カード

struct VerdictCard: View {
    let verdict: Verdict
    var body: some View {
        HStack(spacing: 16) {
            ScoreRing(score: verdict.score).frame(width: 84, height: 84)
            VStack(alignment: .leading, spacing: 4) {
                Text(verdict.title).font(.title3.bold())
                Text(verdict.subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.primary)
        .padding(16)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
    }
}

// MARK: - 週間の1行（タップで詳細）

struct DayRow: View {
    let day: DayForecast
    let isBest: Bool
    let isOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Fmt.dayName(day)).font(.headline)
                    Text(Fmt.monthDay(day.date)).font(.caption).foregroundStyle(.secondary)
                    if isBest {
                        Text("ベスト").font(.caption2.bold()).foregroundStyle(.orange)
                    }
                }
                .frame(width: 50, alignment: .leading)

                Image(systemName: WeatherCode.symbol(day.weatherCode))
                    .symbolRenderingMode(.multicolor)
                    .font(.title2)
                    .frame(width: 34)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(Fmt.deg(day.high)).foregroundStyle(.red).bold()
                        Text(Fmt.deg(day.low)).foregroundStyle(.blue)
                        Label(String("\(day.precipitationProbability)%"), systemImage: "umbrella.fill")
                            .font(.caption)
                            .foregroundStyle(.blue)
                    }
                    .font(.subheadline)
                    ScoreBar(score: day.laundry?.score ?? 0)
                }

                ScoreBadge(score: day.laundry?.score ?? 0)
            }

            if isOpen, let l = day.laundry {
                VStack(alignment: .leading, spacing: 8) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        stat("湿度", "\(Int(l.humidity.rounded()))%")
                        stat("日照", String(format: "%.1f時間", l.sunshineHours))
                        stat("風", String(format: "%.1fm/s", l.windSpeed))
                        stat("気温", Fmt.deg(l.temperature))
                        stat("降水(終日)", "\(day.precipitationProbabilityAllDay)%")
                        stat("紫外線", day.uvIndex.map { "\(Int($0.rounded()))" } ?? "-")
                    }
                    Text("9〜15時の平均・合計").font(.caption2).foregroundStyle(.secondary)
                    ForEach(l.tips, id: \.self) { t in
                        Label(t, systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(isBest ? Color.orange.opacity(0.12) : Color.clear)
        .contentShape(Rectangle())
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }
}

#Preview {
    ContentView()
}
