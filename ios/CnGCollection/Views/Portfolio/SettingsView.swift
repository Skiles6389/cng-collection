import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var workerURL: String = PricingAPIClient.shared.workerBaseURLString
    @AppStorage("cng_default_sort") private var defaultSortRaw: String = PortfolioSortOption.valueDesc.rawValue
    /// Local draft so Cancel discards an unsaved sort change.
    @State private var draftSortRaw: String = PortfolioSortOption.valueDesc.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image("CnGBrandMark")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("COME N GO COLLECTIBLES")
                                .font(CollectorTheme.display(16, weight: .bold))
                                .tracking(0.5)
                                .foregroundStyle(CollectorTheme.textPrimary)
                            Text("cngcollect.com · Native iOS Price Checker")
                                .font(.caption)
                                .foregroundStyle(CollectorTheme.textSecondary)
                        }
                    }
                    .listRowBackground(CollectorTheme.surface)
                }

                Section {
                    TextField("https://cng-collection-api.<subdomain>.workers.dev", text: $workerURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(CollectorTheme.textPrimary)
                        .listRowBackground(CollectorTheme.surface)
                } header: {
                    Text("PRICING BACKEND (CLOUDFLARE WORKER)")
                        .font(CollectorTheme.display(12, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(CollectorTheme.textSecondary)
                } footer: {
                    Text("Leave blank to use the built-in direct TCGdex live pricing fallback. Add your deployed Cloudflare Worker URL for cached sealed products, Movers, and daily price history.")
                        .foregroundStyle(CollectorTheme.textSecondary)
                }

                Section {
                    Picker("Default Portfolio Sort", selection: $draftSortRaw) {
                        ForEach(PortfolioSortOption.allCases) { option in
                            Text(option.rawValue).tag(option.rawValue)
                        }
                    }
                    .listRowBackground(CollectorTheme.surface)
                } header: {
                    Text("PORTFOLIO")
                        .font(CollectorTheme.display(12, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(CollectorTheme.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(CollectorTheme.background.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(CollectorTheme.textSoft)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        PricingAPIClient.shared.workerBaseURLString = workerURL
                        defaultSortRaw = draftSortRaw
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(CollectorTheme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { draftSortRaw = defaultSortRaw }
    }
}
