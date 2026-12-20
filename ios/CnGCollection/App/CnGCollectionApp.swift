import SwiftData
import SwiftUI

@main
struct CnGCollectionApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
                .preferredColorScheme(.dark)
        }
        .modelContainer(for: [OwnedItem.self, PortfolioSnapshot.self])
    }
}

struct RootTabView: View {
    var body: some View {
        TabView {
            PortfolioView()
                .tabItem {
                    Label("Portfolio", systemImage: "chart.pie.fill")
                }

            SearchView()
                .tabItem {
                    Label("Search", systemImage: "magnifyingglass")
                }

            ScannerView()
                .tabItem {
                    Label("Scan", systemImage: "camera.viewfinder")
                }

            MoversView()
                .tabItem {
                    Label("Movers", systemImage: "flame.fill")
                }
        }
        .tint(CollectorTheme.emerald)
    }
}
