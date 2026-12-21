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

struct PriceHistoryChartView: View {
    let title: String
    let points: [ChartPoint]
    let emptyMessage: String

    @State private var selectedRange: ChartTimeRange = .d30
    @State private var selectedDate: Date? = nil

    private var filteredPoints: [ChartPoint] {
        let sorted = points.sorted { $0.date < $1.date }
        guard let days = selectedRange.daysLimit,
              let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) else {
            return sorted
        }
        let within = sorted.filter { $0.date >= cutoff }
        return within.count >= 2 ? within : sorted
    }

    private var selectedPoint: ChartPoint? {
        guard let selectedDate else { return nil }
        return filteredPoints.min(by: {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        })
    }

    private var spansSingleDay: Bool {
        guard let first = filteredPoints.first?.date, let last = filteredPoints.last?.date else { return false }
        return Calendar.current.isDate(first, inSameDayAs: last)
    }

    private var singleDayMidpoint: Date {
        guard let first = filteredPoints.first?.date, let last = filteredPoints.last?.date else { return Date() }
        return first.addingTimeInterval(last.timeIntervalSince(first) / 2)
    }

    private var trendColor: Color {
        guard let first = filteredPoints.first?.value,
              let last = filteredPoints.last?.value else {
            return CollectorTheme.emerald
        }
        return last >= first ? CollectorTheme.emerald : CollectorTheme.crimson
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

            if filteredPoints.count < 2 {
                VStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.title3)
                        .foregroundStyle(CollectorTheme.textSecondary)
                    Text(emptyMessage)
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
                Chart(filteredPoints) { pt in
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
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Date", pt.date),
                        y: .value("Value", pt.value)
                    )
                    .foregroundStyle(trendColor)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.catmullRom)

                    if let active = selectedPoint, active.id == pt.id {
                        RuleMark(x: .value("Selected", active.date))
                            .foregroundStyle(CollectorTheme.textSecondary.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        PointMark(
                            x: .value("Date", active.date),
                            y: .value("Value", active.value)
                        )
                        .foregroundStyle(trendColor)
                        .symbolSize(60)
                    }
                }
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
                    if spansSingleDay {
                        // All points fall on one calendar day: show that date once, centered,
                        // instead of repeating "Dec 21" at every automatic tick.
                        AxisMarks(values: [singleDayMidpoint]) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true)
                                .font(.caption2)
                                .foregroundStyle(CollectorTheme.textSecondary)
                        }
                    } else {
                        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                                .font(.caption2)
                                .foregroundStyle(CollectorTheme.textSecondary)
                        }
                    }
                }
                .frame(height: 160)
            }
        }
        .padding(14)
        .collectorCard()
    }
}
