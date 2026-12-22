import Charts
import SwiftUI

enum ChartTimeRange: String, CaseIterable, Identifiable {
    case d7 = "7D"
    case d30 = "30D"
    case d90 = "90D"
    case y1 = "1Y"
    case all = "All"

    var id: String { rawValue }

    var daysLimit: Int? {
        switch self {
        case .d7: return 7
        case .d30: return 30
        case .d90: return 90
        case .y1: return 365
        case .all: return nil
        }
    }
}

struct ChartPoint: Identifiable {
    let id: String
    let date: Date
    let value: Double
}

/// Pure date-window math for the timeframe buttons (unit tested).
enum ChartWindow {
    static let day: TimeInterval = 86_400

    /// The x-axis window for a timeframe, always ending at now.
    /// All starts at the earliest point, but never spans less than 7 days so the
    /// axis can't collapse onto a single day with repeated date labels.
    static func domain(for range: ChartTimeRange, points: [ChartPoint], now: Date = Date()) -> ClosedRange<Date> {
        let end = now
        let start: Date
        if let days = range.daysLimit {
            start = end.addingTimeInterval(-Double(days) * day)
        } else {
            let earliest = points.map(\.date).min() ?? end
            let minStart = end.addingTimeInterval(-7 * day)
            start = min(earliest, minStart)
        }
        return start...end
    }

    /// Evenly spaced tick dates across the window (inclusive of both ends).
    static func ticks(for range: ChartTimeRange, domain: ClosedRange<Date>, calendar: Calendar = .current) -> [Date] {
        let start = domain.lowerBound
        let end = domain.upperBound
        let span = end.timeIntervalSince(start)
        guard span > 0 else { return [end] }

        if range == .y1 || (range == .all && span > 180 * day) {
            let months = max(1, Int((span / (30.44 * day)).rounded()))
            let step = max(1, Int((Double(months) / 4.0).rounded()))
            var result: [Date] = []
            var cursor = calendar.date(from: calendar.dateComponents([.year, .month], from: end)) ?? end
            while cursor >= start {
                result.append(cursor)
                guard let prev = calendar.date(byAdding: .month, value: -step, to: cursor) else { break }
                cursor = prev
            }
            return result.reversed()
        }

        let count = 4
        return (0..<count).map { i in
            start.addingTimeInterval(span * Double(i) / Double(count - 1))
        }
    }

    static func tickLabel(_ date: Date, range: ChartTimeRange, domain: ClosedRange<Date>, calendar: Calendar = .current) -> String {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        if range == .y1 || (range == .all && span > 180 * day) {
            let startMonth = calendar.component(.month, from: domain.lowerBound)
            let m = calendar.component(.month, from: date)
            f.dateFormat = (m == startMonth || m == 1) ? "MMM ''yy" : "MMM"
        } else {
            f.dateFormat = "MMM d"
        }
        return f.string(from: date)
    }

    /// One point per calendar day (the latest snapshot that day), restricted to the window.
    /// This removes misleading intra-day swings, e.g. a $0.00 snapshot taken before prices loaded.
    static func plotPoints(_ points: [ChartPoint], domain: ClosedRange<Date>, calendar: Calendar = .current) -> [ChartPoint] {
        var latestByDay: [Date: ChartPoint] = [:]
        for pt in points.sorted(by: { $0.date < $1.date }) {
            latestByDay[calendar.startOfDay(for: pt.date)] = pt
        }
        return latestByDay.values
            .filter { $0.date >= domain.lowerBound && $0.date <= domain.upperBound.addingTimeInterval(day) }
            .sorted { $0.date < $1.date }
    }
}

struct PriceHistoryChartView: View {
    let title: String
    let points: [ChartPoint]
    let emptyMessage: String

    @State private var selectedRange: ChartTimeRange = .d30
    @State private var selectedDate: Date? = nil

    private var domain: ClosedRange<Date> {
        ChartWindow.domain(for: selectedRange, points: points)
    }

    private var plottedPoints: [ChartPoint] {
        ChartWindow.plotPoints(points, domain: domain)
    }

    private var tickDates: [Date] {
        ChartWindow.ticks(for: selectedRange, domain: domain)
    }

    private var selectedPoint: ChartPoint? {
        guard let selectedDate else { return nil }
        return plottedPoints.min(by: {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        })
    }

    private var trendColor: Color {
        guard let first = plottedPoints.first?.value,
              let last = plottedPoints.last?.value else {
            return CollectorTheme.emerald
        }
        return last >= first ? CollectorTheme.emerald : CollectorTheme.crimson
    }

    /// Carry the last known value before the window forward to the window start,
    /// so the line spans the selected timeframe instead of floating at the right edge.
    private var linePoints: [ChartPoint] {
        var pts = plottedPoints
        guard let first = pts.first else {
            // Every snapshot is older than the selected window: carry the latest known
            // value across the whole window instead of showing an empty chart.
            if let prior = points.filter({ $0.date < domain.lowerBound }).max(by: { $0.date < $1.date }) {
                return [
                    ChartPoint(id: "carry-" + prior.id, date: domain.lowerBound, value: prior.value),
                    ChartPoint(id: "now-" + prior.id, date: domain.upperBound, value: prior.value),
                ]
            }
            return pts
        }
        if first.date > domain.lowerBound,
           let prior = points.filter({ $0.date < first.date }).max(by: { $0.date < $1.date }) {
            pts.insert(ChartPoint(id: "carry-" + prior.id, date: domain.lowerBound, value: prior.value), at: 0)
        }
        if let last = pts.last, last.date < domain.upperBound {
            pts.append(ChartPoint(id: "now-" + last.id, date: domain.upperBound, value: last.value))
        }
        return pts
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.uppercased())
                    .font(CollectorTheme.display(16, weight: .bold))
                    .tracking(0.6)
                        .foregroundStyle(CollectorTheme.textSecondary)
                    if let pt = selectedPoint {
                        HStack(spacing: 8) {
                            Text(PriceFormatter.usd(pt.value))
                                .font(.headline.bold())
                                .foregroundStyle(CollectorTheme.textPrimary)
                            Text(pt.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.textSecondary)
                        }
                    }
                }
                Spacer()
                HStack(spacing: 4) {
                    ForEach(ChartTimeRange.allCases) { range in
                        Button {
                            selectedRange = range
                            selectedDate = nil
                        } label: {
                            Text(range.rawValue)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(
                                        selectedRange == range
                                            ? CollectorTheme.emerald.opacity(0.22)
                                            : CollectorTheme.surfaceElevated
                                    )
                                )
                                .foregroundStyle(
                                    selectedRange == range ? CollectorTheme.emerald : CollectorTheme.textSecondary
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if linePoints.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.title3)
                        .foregroundStyle(CollectorTheme.textSecondary)
                    Text(points.isEmpty ? emptyMessage : "No data points in this timeframe.")
                        .font(.caption)
                        .foregroundStyle(CollectorTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 130)
                .background(
                    RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                        .fill(CollectorTheme.background.opacity(0.5))
                )
            } else {
                Chart {
                    ForEach(linePoints) { pt in
                        AreaMark(
                            x: .value("Date", pt.date),
                            y: .value("Value", pt.value)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [trendColor.opacity(0.32), trendColor.opacity(0.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.linear)

                        LineMark(
                            x: .value("Date", pt.date),
                            y: .value("Value", pt.value)
                        )
                        .foregroundStyle(trendColor)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .interpolationMethod(.linear)
                    }

                    ForEach(plottedPoints) { pt in
                        PointMark(
                            x: .value("Date", pt.date),
                            y: .value("Value", pt.value)
                        )
                        .foregroundStyle(trendColor)
                        .symbolSize(plottedPoints.count == 1 ? 50 : 24)
                    }

                    if let active = selectedPoint {
                        RuleMark(x: .value("Selected", active.date))
                            .foregroundStyle(CollectorTheme.textSecondary.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    }
                }
                .chartXScale(domain: domain)
                .chartXSelection(value: $selectedDate)
                .chartYAxis {
                    AxisMarks(position: .leading) { val in
                        AxisGridLine().foregroundStyle(CollectorTheme.border)
                        AxisValueLabel {
                            if let dbl = val.as(Double.self) {
                                Text(PriceFormatter.usd(dbl))
                                    .font(.caption2)
                                    .foregroundStyle(CollectorTheme.textSecondary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: tickDates) { val in
                        AxisGridLine().foregroundStyle(CollectorTheme.border.opacity(0.5))
                        AxisValueLabel(anchor: tickAnchor(for: val.as(Date.self))) {
                            if let d = val.as(Date.self) {
                                Text(ChartWindow.tickLabel(d, range: selectedRange, domain: domain))
                                    .font(.caption2)
                                    .foregroundStyle(CollectorTheme.textSecondary)
                                    .fixedSize()
                            }
                        }
                    }
                }
                .frame(height: 170)
                .animation(.easeInOut(duration: 0.2), value: selectedRange)
            }
        }
        .padding(14)
        .collectorCard()
    }

    private func tickAnchor(for date: Date?) -> UnitPoint? {
        guard let date else { return nil }
        if date == tickDates.first { return .topLeading }
        if date == tickDates.last { return .topTrailing }
        return nil
    }
}
