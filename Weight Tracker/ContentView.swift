//
//  ContentView.swift
//  Weight Tracker
//
//  Created by Shivansh Goel on 19/1/26.
//

import SwiftUI
import Charts

// MARK: - Chart point model
struct ChartPoint: Identifiable {
    let id = UUID()
    let date: Date
    let weight: Double
    let avg7: Double
}

// MARK: - Weekly average model
struct WeekAvg: Identifiable {
    let id = UUID()
    let weekStart: String   // "YYYY-MM-DD" (Monday)
    let avg: Double
    let count: Int
}

// MARK: - Root
struct ContentView: View {
    @StateObject private var api = API()

    var body: some View {
        Group {
            if api.token == nil {
                AuthView().environmentObject(api)
            } else {
                DashboardView().environmentObject(api)
            }
        }
    }
}

// MARK: - Auth
struct AuthView: View {
    @EnvironmentObject var api: API
    @State private var email = ""
    @State private var password = ""
    @State private var msg: String?

    var body: some View {
        VStack(spacing: 12) {
            Text("Weight Tracker")
                .font(.largeTitle)
                .bold()

            TextField("Email", text: $email)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            SecureField("Password (keep < 72 chars)", text: $password)
                .textFieldStyle(.roundedBorder)

            if let msg { Text(msg).foregroundStyle(.secondary) }

            HStack {
                Button("Register") {
                    Task {
                        do {
                            try await api.register(email: email, password: password)
                            msg = "Registered. Now login."
                        } catch {
                            msg = "Register failed."
                        }
                    }
                }
                .buttonStyle(.bordered)

                Button("Login") {
                    Task {
                        do {
                            try await api.login(email: email, password: password)
                            msg = nil
                        } catch {
                            msg = "Login failed."
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }
}

// MARK: - Dashboard
struct DashboardView: View {
    @EnvironmentObject var api: API

    @State private var weights: [WeightRow] = []
    @State private var weightInput: String = ""
    @State private var selectedDate = Date()
    @State private var msg: String?
    @State private var isSaving = false
    @State private var tab: LogTab = .entries

    enum LogTab: String, CaseIterable, Identifiable {
        case entries = "Entries"
        case weekly = "Weekly"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {

                    // Status / error banner (only when needed)
                    if let msg {
                        Text(msg)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.red.opacity(0.9))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    // Input Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Log weight")
                                .font(.headline)
                            Spacer()
                            Text(iso(selectedDate))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        DatePicker("Date", selection: $selectedDate, displayedComponents: .date)
                            .datePickerStyle(.compact)

                        HStack(spacing: 10) {
                            TextField("Weight (lbs)", text: $weightInput)
                                .keyboardType(.decimalPad)
                                .textFieldStyle(.roundedBorder)

                            Button {
                                Task { await save() }
                            } label: {
                                if isSaving {
                                    ProgressView()
                                        .frame(width: 48)
                                } else {
                                    Text("Save")
                                        .frame(width: 48)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!canSave || isSaving)
                        }

                        Text("Tip: pick any date (yesterday etc). Same date updates.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                    // Chart Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Trend")
                                .font(.headline)
                            Spacer()

                            if let latest = computePoints(weights).last {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("7-day avg")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text("\(latest.avg7, specifier: "%.2f")")
                                        .font(.headline)
                                        .monospacedDigit()
                                }
                            }
                        }

                        let points = computePoints(weights)
                        Chart(points) { p in
                            LineMark(
                                x: .value("Date", p.date),
                                y: .value("Weight", p.weight)
                            )

                            LineMark(
                                x: .value("Date", p.date),
                                y: .value("7-day avg", p.avg7)
                            )
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                            .opacity(0.85)
                        }
                        .frame(height: 250)
                        .chartYScale(domain: yAxisDomain(points))
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 4))
                        }
                        .chartYAxis {
                            AxisMarks(values: .automatic(desiredCount: 5))
                        }

                        if weights.isEmpty {
                            Text("No data yet — log a weight to see your trend.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                        }
                    }
                    .padding(14)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                    // Logs Card (segmented control)
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("", selection: $tab) {
                            ForEach(LogTab.allCases) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)

                        if tab == .entries {
                            entriesList
                        } else {
                            weeklyList
                        }
                    }
                    .padding(14)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                .padding()
            }
            .navigationTitle("Weight")
            .toolbar {
                Button("Logout") { api.logout() }
            }
            .task { await safeReload() }
            .refreshable { await safeReload() }
            .onChange(of: selectedDate) { _, newDate in
                // auto-fill weight if entry exists for that date
                let key = iso(newDate)
                if let existing = weights.first(where: { $0.entry_date == key }) {
                    weightInput = String(existing.weight)
                } else {
                    weightInput = ""
                }
            }
        }
    }

    // MARK: - Subviews

    private var entriesList: some View {
        VStack(spacing: 0) {
            let sorted = weights.sorted { $0.entry_date > $1.entry_date }

            if sorted.isEmpty {
                Text("No entries yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(sorted) { r in
                    Button {
                        // tap row -> load into editor
                        if let d = parseISO(r.entry_date) {
                            selectedDate = d
                            weightInput = String(r.weight)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.entry_date)
                                    .font(.subheadline)
                                Text("Tap to edit")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(String(format: "%.2f", r.weight))
                                .font(.headline)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)

                    Divider()
                }
            }
        }
    }

    private var weeklyList: some View {
        VStack(spacing: 0) {
            let weeks = weeklyAverages(weights)
            if weeks.isEmpty {
                Text("No weekly averages yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(weeks) { w in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Week of \(w.weekStart)")
                                .font(.subheadline)
                            Text("\(w.count) entries")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(String(format: "%.2f", w.avg))
                            .font(.headline)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 10)

                    Divider()
                }
            }
        }
    }

    // MARK: - Actions

    private var canSave: Bool {
        guard let w = Double(weightInput), w > 0 else { return false }
        return true
    }

    private func save() async {
        do {
            guard let w = Double(weightInput), w > 0 else {
                msg = "Enter a valid weight."
                return
            }
            isSaving = true
            defer { isSaving = false }

            _ = try await api.upsertWeight(date: iso(selectedDate), weight: w)
            try await reload()
            msg = nil
        } catch {
            msg = "Save failed. (Is backend running?)"
        }
    }

    private func safeReload() async {
        do {
            try await reload()
            msg = nil
        } catch {
            msg = "Fetch failed. (Is backend running?)"
        }
    }

    private func reload() async throws {
        weights = try await api.fetchWeights()
    }

    // MARK: - Helpers

    private func iso(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .iso8601)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    private func parseISO(_ s: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .iso8601)
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    private func computePoints(_ rows: [WeightRow]) -> [ChartPoint] {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .iso8601)
        f.dateFormat = "yyyy-MM-dd"

        let sorted = rows.sorted { $0.entry_date < $1.entry_date }
        var points: [ChartPoint] = []
        var weightsSoFar: [(Date, Double)] = []

        for r in sorted {
            guard let d = f.date(from: r.entry_date) else { continue }
            weightsSoFar.append((d, r.weight))
            let last7 = weightsSoFar.suffix(7).map { $0.1 }
            let avg7 = last7.reduce(0, +) / Double(last7.count)
            points.append(ChartPoint(date: d, weight: r.weight, avg7: avg7))
        }
        return points
    }

    private func yAxisDomain(_ points: [ChartPoint]) -> ClosedRange<Double> {
        guard !points.isEmpty else { return 0...1 }

        let ys = points.map { $0.weight } + points.map { $0.avg7 }
        let minY = ys.min() ?? 0
        let maxY = ys.max() ?? 1

        let range = max(0.1, maxY - minY)
        let pad = max(5.0, range * 0.10)

        let lower = floor((minY - pad) * 1.0) / 1.0
        let upper = ceil((maxY + pad) * 1.0) / 1.0

        if lower == upper { return (lower - 5)...(upper + 5) }
        return lower...upper
    }

    private func weeklyAverages(_ rows: [WeightRow]) -> [WeekAvg] {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .iso8601)
        f.dateFormat = "yyyy-MM-dd"

        let cal = Calendar(identifier: .iso8601)
        var buckets: [String: [Double]] = [:]

        for r in rows {
            guard let d = f.date(from: r.entry_date) else { continue }
            let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: d)
            guard let weekStartDate = cal.date(from: comps) else { continue }
            let key = f.string(from: weekStartDate)
            buckets[key, default: []].append(r.weight)
        }

        return buckets
            .map { (weekStart, ws) in
                WeekAvg(
                    weekStart: weekStart,
                    avg: ws.reduce(0, +) / Double(ws.count),
                    count: ws.count
                )
            }
            .sorted { $0.weekStart > $1.weekStart }
    }
}
