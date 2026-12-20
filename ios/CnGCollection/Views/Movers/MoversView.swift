import SwiftUI

struct MoversView: View {
    enum MoverSegment: String, CaseIterable, Identifiable {
        case gainers = "Gainers"
        case losers = "Losers"
        case trending = "Tracked"
        var id: String { rawValue }
    }

    @State private var response: MoversResponse? = nil
    @State private var selectedSegment: MoverSegment = .gainers
    @State private var isLoading: Bool = false

    private var displayedItems: [MoverItem] {
        guard let response else { return [] }
        if !response.hasDailyChange {
            return response.trending
        }
        switch selectedSegment {
        case .gainers: return response.gainers
        case .losers: return response.losers
        case .trending: return response.trending
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let response, !response.hasDailyChange {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(CollectorTheme.gold)
                            Text("Daily % movers appear automatically once 2 daily price snapshots are recorded. Showing popular tracked cards for now.")
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.textSecondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .collectorCard(cornerRadius: 12)
                    } else if response?.hasDailyChange == true {
                        Picker("Category", selection: $selectedSegment) {
                            ForEach(MoverSegment.allCases) { seg in
                                Text(seg.rawValue).tag(seg)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if isLoading {
                        ProgressView("Loading movers...")
                            .tint(CollectorTheme.emerald)
                            .padding(.top, 48)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(displayedItems) { mover in
                                NavigationLink(value: mover.asCatalogItem()) {
                                    CatalogRowView(
                                        item: mover.asCatalogItem(),
                                        changePercent: mover.hasDailyChange ? mover.changePercent : nil
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(CollectorTheme.background.ignoresSafeArea())
            .navigationTitle("Movers")
            .refreshable {
                await loadMovers()
            }
            .navigationDestination(for: CatalogItem.self) { item in
                ItemDetailView(initialItem: item)
            }
            .task {
                if response == nil {
                    await loadMovers()
                }
            }
        }
    }

    @MainActor
    private func loadMovers() async {
        isLoading = true
        response = try? await PricingAPIClient.shared.fetchMovers()
        isLoading = false
    }
}
