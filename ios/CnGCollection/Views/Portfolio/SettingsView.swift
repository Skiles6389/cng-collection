import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PricingAPIClient.baseURLDefaultsKey) private var apiBaseURL: String = ""
    @AppStorage("cng_default_sort") private var defaultSort: String = PortfolioSortOption.valueDesc.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://cng-collection-api.<subdomain>.workers.dev", text: $apiBaseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Pricing API (Cloudflare Worker)")
                } footer: {
                    Text("Optional: Leave blank to use the built-in free TCGdex catalog fallback. Set your deployed Cloudflare Worker URL to enable live tcgcsv English/Japanese/Sealed pricing and daily movers.")
                }

                Section("Portfolio Defaults") {
                    Picker("Default Sort", selection: $defaultSort) {
                        ForEach(PortfolioSortOption.allCases) { opt in
                            Text(opt.rawValue).tag(opt.rawValue)
                        }
                    }
                }

                Section("About CnG Collection") {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
                    LabeledContent("Pricing Tier", value: "Free Start (TCGdex + tcgcsv + eBay Sold)")
                    LabeledContent("Scanner", value: "On-Device Apple Vision (Zero API cost)")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
