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
    @State private var errorMessage: String? = nil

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
                                .foregroundStyle(CollectorTheme.accent)
                            Text("Daily % movers appear automatically once 2 daily price snapshots are recorded. Showing popular tracked cards for now.")
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.textSecondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .collectorCard()
                    } else if response?.hasDailyChange == true {
                        HStack(spacing: 8) {
                            ForEach(MoverSegment.allCases) { seg in
                                Button {
                                    selectedSegment = seg
                                } label: {
                                    Text(seg.rawValue)
                                        .frame(maxWidth: .infinity)
                                        .cngFilterChip(isActive: selectedSegment == seg)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Keep an already-loaded list visible during pull-to-refresh.
                    if isLoading && displayedItems.isEmpty {
                        ProgressView("LOADING MOVERS...")
                            .font(CollectorTheme.display(13, weight: .bold))
                            .tracking(0.8)
                            .tint(CollectorTheme.accent)
                            .padding(.top, 48)
                    } else if let errorMessage, displayedItems.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.title2)
                                .foregroundStyle(CollectorTheme.crimson)
                            Text("Couldn't load movers")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CollectorTheme.textPrimary)
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.textSecondary)
                                .multilineTextAlignment(.center)
                            Button {
                                Task { await loadMovers() }
                            } label: {
                                Label("Retry", systemImage: "arrow.clockwise")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).fill(CollectorTheme.accent))
                                    .foregroundStyle(Color.black)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 48)
                    } else if displayedItems.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "chart.line.uptrend.xyaxis")
                                .font(.title2)
                                .foregroundStyle(CollectorTheme.textSecondary)
                            Text("No movers to show yet")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CollectorTheme.textPrimary)
                            Text("Pull down to refresh.")
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.textSecondary)
                        }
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
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(CollectorTheme.background.ignoresSafeArea())
            .navigationTitle("Movers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    CnGBrandTitleView(subtitle: "MOVERS")
                }
            }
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
        do {
            response = try await PricingAPIClient.shared.fetchMovers()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
