import SwiftUI

struct SearchView: View {
    @State private var query: String = ""
    @State private var selectedFilter: SearchFilterType = .all
    @State private var results: [CatalogItem] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String? = nil
    @State private var searchTask: Task<Void, Never>? = nil

    private let quickSearches: [(label: String, query: String, filter: SearchFilterType)] = [
        ("Umbreon VMAX", "Umbreon VMAX", .english),
        ("Charizard ex", "Charizard ex", .all),
        ("151 Booster Box", "151 Booster", .sealed),
        ("Pikachu Japanese", "Pikachu", .japanese),
        ("Prismatic Evolutions", "Prismatic Evolutions", .all)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    filterPills

                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        popularSearchesSection
                    } else if isLoading {
                        ProgressView("Searching prices...")
                            .tint(CollectorTheme.accent)
                            .foregroundStyle(CollectorTheme.textSecondary)
                            .padding(.top, 48)
                    } else if let errorMessage {
                        VStack(spacing: 10) {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.title2)
                                .foregroundStyle(CollectorTheme.crimson)
                            Text("Couldn't load prices")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CollectorTheme.textPrimary)
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.textSecondary)
                                .multilineTextAlignment(.center)
                            Button {
                                scheduleSearch()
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
                    } else if results.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(CollectorTheme.textSecondary)
                            Text("No matches for \"\(query)\"")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CollectorTheme.textPrimary)
                            Text(selectedFilter == .sealed
                                 ? "Try a product type (\"booster box\", \"Elite Trainer Box\") with or without a set name."
                                 : (selectedFilter == .japanese
                                    ? "Try a Pokémon name in English or Japanese, a set name, or a card number."
                                    : "Try searching by Pokémon name, set name, or card number."))
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 48)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(results) { item in
                                NavigationLink(value: item) {
                                    CatalogRowView(item: item)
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
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    CnGBrandTitleView(subtitle: "SEARCH")
                }
            }
            .searchable(text: $query, prompt: "Cards, Japanese, slabs, sealed...")
            .onChange(of: query) { _, _ in scheduleSearch() }
            .onChange(of: selectedFilter) { _, _ in scheduleSearch() }
            .navigationDestination(for: CatalogItem.self) { item in
                ItemDetailView(initialItem: item)
            }
        }
    }

    private var filterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchFilterType.allCases) { filter in
                    Button {
                        selectedFilter = filter
                    } label: {
                        Text(filter.title)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                .fill(selectedFilter == filter ? CollectorTheme.accent : Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                        .stroke(selectedFilter == filter ? CollectorTheme.accent : CollectorTheme.border, lineWidth: 1)
                                )
                            )
                            .foregroundStyle(
                                selectedFilter == filter ? CollectorTheme.accentInk : CollectorTheme.textSoft
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var popularSearchesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Popular Searches")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CollectorTheme.textSecondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], spacing: 10) {
                ForEach(quickSearches, id: \.label) { entry in
                    Button {
                        selectedFilter = entry.filter
                        query = entry.query
                    } label: {
                        HStack {
                            Image(systemName: "magnifyingglass")
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.accent)
                            Text(entry.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CollectorTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(12)
                        .collectorCard()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 8)
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            isLoading = false
            errorMessage = nil
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await runSearch(query: trimmed, filter: selectedFilter)
        }
    }

    @MainActor
    private func runSearch(query: String, filter: SearchFilterType) async {
        isLoading = true
        errorMessage = nil
        do {
            let found = try await PricingAPIClient.shared.search(query: query, type: filter, limit: 30)
            // A slow older search must never overwrite the results of a newer one.
            guard !Task.isCancelled else { return }
            results = found
        } catch {
            // Cancelled searches (fast typing, switching tabs) must never flash an error banner.
            guard !Task.isCancelled, !PricingAPIClient.isCancellation(error) else { return }
            results = []
            errorMessage = error.localizedDescription
        }
        guard !Task.isCancelled else { return }
        isLoading = false
    }
}
