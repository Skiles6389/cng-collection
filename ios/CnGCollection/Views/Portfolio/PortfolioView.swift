import SwiftData
import SwiftUI

struct PortfolioView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \OwnedItem.addedAt, order: .reverse) private var items: [OwnedItem]
    @Query(sort: \PortfolioSnapshot.date, order: .forward) private var snapshots: [PortfolioSnapshot]

    @AppStorage("cng_default_sort") private var defaultSortRaw: String = PortfolioSortOption.valueDesc.rawValue
    @State private var selectedFilter: PortfolioFilter = .all
    @State private var sortOption: PortfolioSortOption = .valueDesc
    @State private var searchText: String = ""
    @State private var isRefreshing: Bool = false
    @State private var showSettings: Bool = false
    @State private var editingItem: OwnedItem? = nil
    @State private var didAutoRefresh: Bool = false
    @State private var pendingDelete: OwnedItem? = nil

    private var summary: PortfolioSummary {
        PortfolioMath.summarize(items: items)
    }

    private var filteredItems: [OwnedItem] {
        let byFilter = items.filter { item in
            switch selectedFilter {
            case .all: return true
            case .english: return !item.isGraded && item.category == .single && item.language == .english
            case .japanese: return !item.isGraded && item.category == .single && item.language == .japanese
            case .slabs: return item.isGraded
            case .sealed: return item.category == .sealed
            }
        }

        let bySearch: [OwnedItem]
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            bySearch = byFilter
        } else {
            bySearch = byFilter.filter {
                $0.name.localizedCaseInsensitiveContains(q) ||
                $0.setName.localizedCaseInsensitiveContains(q) ||
                ($0.cardNumber?.localizedCaseInsensitiveContains(q) ?? false)
            }
        }

        switch sortOption {
        case .valueDesc:
            return bySearch.sorted { $0.totalValue > $1.totalValue }
        case .gainPercentDesc:
            return bySearch.sorted { $0.unrealizedGainPercent > $1.unrealizedGainPercent }
        case .nameAsc:
            return bySearch.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .dateAddedDesc:
            return bySearch.sorted { $0.addedAt > $1.addedAt }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroSummaryCard

                    PriceHistoryChartView(
                        title: "Portfolio Value",
                        points: snapshots.map { ChartPoint(id: $0.dateKey, date: $0.date, value: $0.totalValue) },
                        emptyMessage: "Daily portfolio history starts tracking automatically as you add items and refresh prices."
                    )

                    filterAndSortBar

                    if filteredItems.isEmpty {
                        emptyCollectionCard
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredItems) { item in
                                Button {
                                    editingItem = item
                                } label: {
                                    ownedItemRow(item)
                                }
                                .buttonStyle(.plain)
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            // Ask for confirmation first (the dialog deletes via pendingDelete).
                                            pendingDelete = item
                                        } label: {
                                            Label("Remove from Collection", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(CollectorTheme.background.ignoresSafeArea())
            .navigationTitle("Portfolio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    CnGBrandTitleView(subtitle: "COLLECTION")
                }
            }
            .searchable(text: $searchText, prompt: "Filter your collection")
            .refreshable {
                await refreshAllPrices()
            }
            .confirmationDialog(
                "Remove this holding?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { item in
                Button("Remove", role: .destructive) {
                    deleteItem(item)
                    pendingDelete = nil
                }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            } message: { item in
                Text(item.name)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(CollectorTheme.textSecondary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await refreshAllPrices() }
                    } label: {
                        if isRefreshing {
                            ProgressView().tint(CollectorTheme.accent)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(CollectorTheme.accent)
                        }
                    }
                    .disabled(isRefreshing)
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(item: $editingItem) { item in
                EditHoldingSheet(item: item) {
                    recordTodaySnapshotIfNeeded()
                }
            }
            .onChange(of: items.count) { _, _ in
                recordTodaySnapshotIfNeeded()
            }
            .onChange(of: summary.totalValue) { _, _ in
                recordTodaySnapshotIfNeeded()
            }
            .task {
                // Backfill live prices for holdings saved at $0.00 by Build 1.
                guard !didAutoRefresh else { return }
                didAutoRefresh = true
                if items.contains(where: { $0.unitMarketPrice <= 0 }) {
                    await refreshAllPrices(onlyMissing: true)
                }
            }
            .onAppear {
                if let saved = PortfolioSortOption(rawValue: defaultSortRaw) {
                    sortOption = saved
                }
                recordTodaySnapshotIfNeeded()
            }
        }
    }

    private var heroSummaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TOTAL PORTFOLIO VALUE")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(CollectorTheme.textSecondary)
                        .tracking(1.0)
                    Text(PriceFormatter.usd(summary.totalValue))
                        .font(CollectorTheme.display(38, weight: .heavy).monospacedDigit())
                        .foregroundStyle(CollectorTheme.textPrimary)
                }
                Spacer()
                Text("\(summary.totalUnits) \(summary.totalUnits == 1 ? "item" : "items")")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).fill(CollectorTheme.surfaceElevated).overlay(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).stroke(CollectorTheme.border, lineWidth: 1)))
                    .foregroundStyle(CollectorTheme.textSecondary)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cost Basis")
                        .font(.caption2)
                        .foregroundStyle(CollectorTheme.textSecondary)
                    Text(PriceFormatter.usd(summary.totalCostBasis))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(CollectorTheme.textPrimary)
                }

                Divider().frame(height: 28).overlay(CollectorTheme.border)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Unrealized P&L")
                        .font(.caption2)
                        .foregroundStyle(CollectorTheme.textSecondary)
                    HStack(spacing: 6) {
                        Text(PriceFormatter.signedUSD(summary.unrealizedGain))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(summary.unrealizedGain >= 0 ? CollectorTheme.emerald : CollectorTheme.crimson)
                        Text(PriceFormatter.gainPercent(summary.unrealizedGainPercent, costBasis: summary.totalCostBasis))
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).fill(summary.unrealizedGain >= 0 ? CollectorTheme.successSoft : CollectorTheme.dangerSoft)
                            )
                            .foregroundStyle(summary.unrealizedGain >= 0 ? CollectorTheme.emerald : CollectorTheme.crimson)
                    }
                }
                Spacer()
            }
        }
        .padding(18)
        .background(
            ZStack {
                CollectorTheme.surface
                RadialGradient(
                    colors: [Color.white.opacity(0.07), Color.clear],
                    center: .topTrailing,
                    startRadius: 8,
                    endRadius: 240
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: CollectorTheme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CollectorTheme.cardRadius, style: .continuous)
                    .stroke(CollectorTheme.border, lineWidth: 1)
            )
        )
    }

    private var filterAndSortBar: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PortfolioFilter.allCases) { filter in
                        Button {
                            selectedFilter = filter
                        } label: {
                            Text(filter.rawValue)
                                .cngFilterChip(isActive: selectedFilter == filter)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Text("\(filteredItems.count) \(filteredItems.count == 1 ? "holding" : "holdings")")
                    .font(.caption)
                    .foregroundStyle(CollectorTheme.textSecondary)
                Spacer()
                Menu {
                    ForEach(PortfolioSortOption.allCases) { opt in
                        Button {
                            sortOption = opt
                        } label: {
                            HStack {
                                Text(opt.rawValue)
                                if sortOption == opt {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label("Sort: \(sortOption.rawValue)", systemImage: "arrow.up.arrow.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CollectorTheme.emerald)
                }
            }
        }
    }

    private var emptyCollectionCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles.rectangle.stack.fill")
                .font(.largeTitle)
                .foregroundStyle(CollectorTheme.emerald)
            Text(items.isEmpty ? "Start Your CnG Collection" : "No items match this filter")
                .font(.headline)
                .foregroundStyle(CollectorTheme.textPrimary)
            Text(items.isEmpty
                 ? "Use Search or Scan to look up English & Japanese singles, graded slabs, and sealed products."
                 : "Try switching filter pills or clearing your search text.")
                .font(.caption)
                .foregroundStyle(CollectorTheme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .collectorCard()
    }

    private func ownedItemRow(_ item: OwnedItem) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: item.imageUrl.flatMap(URL.init(string:))) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFit()
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(CollectorTheme.surfaceElevated)
                        .overlay(
                            Image(systemName: item.category == .sealed ? "shippingbox.fill" : "rectangle.portrait.fill")
                                .foregroundStyle(CollectorTheme.textSecondary)
                        )
                }
            }
            .frame(width: 48, height: 66)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CollectorTheme.textPrimary)
                    .lineLimit(1)

                Text("\(item.setName)\(item.cardNumber.map { " #\($0)" } ?? "")")
                    .font(.caption)
                    .foregroundStyle(CollectorTheme.textSecondary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    BadgePill(text: "×\(item.quantity)", color: CollectorTheme.textSecondary)
                    BadgePill(text: item.language.label, color: item.language == .japanese ? CollectorTheme.gold : CollectorTheme.emerald)
                    if let badge = item.statusBadge {
                        BadgePill(
                            text: badge,
                            color: item.isGraded ? CollectorTheme.gold : (item.category == .sealed ? .blue : CollectorTheme.textPrimary)
                        )
                    }
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    if item.isEstimatedValue {
                        Text("EST.")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(CollectorTheme.borderStrong, lineWidth: 1))
                            .foregroundStyle(CollectorTheme.textSecondary)
                    }
                    Text(PriceFormatter.usd(item.totalValue))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(CollectorTheme.textPrimary)
                }

                let gain = item.unrealizedGain
                Text("\(PriceFormatter.signedUSD(gain)) (\(PriceFormatter.gainPercent(item.unrealizedGainPercent, costBasis: item.totalCostBasis)))")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(gain >= 0 ? CollectorTheme.emerald : CollectorTheme.crimson)
            }
        }
        .padding(12)
        .collectorCard()
    }

    private func deleteItem(_ item: OwnedItem) {
        modelContext.delete(item)
        try? modelContext.save()
        recordTodaySnapshotIfNeeded()
    }

    private func recordTodaySnapshotIfNeeded() {
        let key = PortfolioMath.todayDateKey()
        let currentSummary = PortfolioMath.summarize(items: items)
        if let existing = snapshots.first(where: { $0.dateKey == key }) {
            existing.totalValue = currentSummary.totalValue
            existing.totalCostBasis = currentSummary.totalCostBasis
        } else if !items.isEmpty {
            modelContext.insert(
                PortfolioSnapshot(
                    dateKey: key,
                    date: Date(),
                    totalValue: currentSummary.totalValue,
                    totalCostBasis: currentSummary.totalCostBasis
                )
            )
        }
        try? modelContext.save()
    }

    private func refreshAllPrices(onlyMissing: Bool = false) async {
        isRefreshing = true
        defer { isRefreshing = false }

        for item in items {
            if onlyMissing && item.unitMarketPrice > 0 { continue }
            guard let detail = try? await PricingAPIClient.shared.fetchItemDetail(id: item.catalogId) else { continue }
            // Prefer the price of the exact variant the holding was added with.
            let variantPrice = detail.variants.first(where: {
                $0.name.caseInsensitiveCompare(item.variantName) == .orderedSame
            })?.marketPrice
            if let mkt = [variantPrice, detail.marketPrice].compactMap({ $0 }).first(where: { $0 > 0 }) {
                // Only the live raw market price is updated; a custom market value the user
                // entered (customGradedValueOverride) is always preserved.
                item.unitMarketPrice = mkt
                item.lastPriceSyncAt = Date()
            }
        }
        try? modelContext.save()
        recordTodaySnapshotIfNeeded()
    }
}
