import Foundation
import SwiftData

/// Screenshot-demo support. Everything here is gated behind the
/// `--screenshot-demo` launch argument, which is only passed by the
/// CnGCollectionUITests screenshot run on CI. Normal user launches never
/// see sample data or a preconfigured pricing server.
@MainActor
enum ScreenshotDemo {
    static let launchArgument = "--screenshot-demo"
    static let apiBaseURLArgument = "--screenshot-api-base-url"

    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    /// Called once at app launch, before any view reads settings.
    static func configureIfNeeded() {
        guard isEnabled else { return }
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: apiBaseURLArgument), idx + 1 < args.count {
            let url = args[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !url.isEmpty {
                PricingAPIClient.shared.workerBaseURLString = url
            }
        }
    }

    static func makeModelContainer() -> ModelContainer {
        do {
            if isEnabled {
                // Fresh in-memory store so every demo launch starts from the same sample collection.
                let config = ModelConfiguration(isStoredInMemoryOnly: true)
                let container = try ModelContainer(
                    for: OwnedItem.self, PortfolioSnapshot.self,
                    configurations: config
                )
                seed(context: container.mainContext)
                return container
            }
            return try ModelContainer(for: OwnedItem.self, PortfolioSnapshot.self)
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }

    private static func seed(context: ModelContext) {
        guard isEnabled else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<OwnedItem>())) ?? 0
        guard existing == 0 else { return }

        let now = Date()
        let items: [OwnedItem] = [
            // English chase single
            OwnedItem(
                catalogId: "tcgcsv-3-2848-246723",
                name: "Umbreon VMAX (Alternate Art)",
                setName: "Evolving Skies",
                setCode: "EVS",
                cardNumber: "215/203",
                language: .english,
                category: .single,
                imageUrl: "https://tcgplayer-cdn.tcgplayer.com/product/246723_200w.jpg",
                variantName: "Holofoil",
                quantity: 1,
                unitCostBasis: 1500.00,
                unitMarketPrice: 2069.14
            ),
            // Graded PSA 10 slab
            OwnedItem(
                catalogId: "tcgcsv-3-23237-517045",
                name: "Charizard ex",
                setName: "Scarlet & Violet: 151",
                setCode: "MEW",
                cardNumber: "199/165",
                language: .english,
                category: .single,
                imageUrl: "https://tcgplayer-cdn.tcgplayer.com/product/517045_200w.jpg",
                variantName: "Holofoil",
                quantity: 1,
                isGraded: true,
                gradingCompany: .psa,
                gradeValue: "10",
                unitCostBasis: 540.00,
                unitMarketPrice: 299.39,
                customGradedValueOverride: 825.00
            ),
            // Japanese single
            OwnedItem(
                catalogId: "tcgcsv-85-23909-602700",
                name: "Pikachu ex (Japanese)",
                setName: "Terastal Fest ex (JP)",
                setCode: "SV8a",
                language: .japanese,
                category: .single,
                imageUrl: "https://tcgplayer-cdn.tcgplayer.com/product/602700_200w.jpg",
                variantName: "Holofoil",
                quantity: 2,
                unitCostBasis: 34.00,
                unitMarketPrice: 49.91
            ),
            // Sealed product
            OwnedItem(
                catalogId: "tcgcsv-3-23237-502000",
                name: "151 Booster Bundle",
                setName: "Scarlet & Violet: 151",
                setCode: "MEW",
                language: .english,
                category: .sealed,
                imageUrl: "https://tcgplayer-cdn.tcgplayer.com/product/502000_200w.jpg",
                variantName: "Sealed",
                quantity: 1,
                unitCostBasis: 119.00,
                unitMarketPrice: 169.35
            )
        ]
        for item in items {
            context.insert(item)
        }

        let summary = PortfolioMath.summarize(items: items)
        let calendar = Calendar(identifier: .gregorian)
        // Relative day-over-day shape for the last 10 days (ending at today's real total).
        let shape: [Double] = [0.905, 0.918, 0.912, 0.934, 0.951, 0.943, 0.962, 0.975, 0.968, 1.0]
        for (offset, factor) in shape.enumerated() {
            let daysAgo = shape.count - 1 - offset
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: now) else { continue }
            let value = daysAgo == 0 ? summary.totalValue : (summary.totalValue * factor * 100).rounded() / 100
            context.insert(
                PortfolioSnapshot(
                    dateKey: PortfolioMath.todayDateKey(date),
                    date: date,
                    totalValue: value,
                    totalCostBasis: summary.totalCostBasis
                )
            )
        }
        try? context.save()
    }
}
