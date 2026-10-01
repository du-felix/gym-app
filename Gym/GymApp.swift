import SwiftUI
import SwiftData

@main
struct GymApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [
            Exercise.self, SplitDay.self, PlanItem.self,
            WorkoutSession.self, SessionExercise.self, SetEntry.self,
            BodyWeightEntry.self,
        ])
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @State private var presented: WorkoutSession?

    var body: some View {
        TabView {
            HomeView(onOpen: { presented = $0 })
                .tabItem { Label("Today", systemImage: "house") }
            StatsView()
                .tabItem { Label("Progress", systemImage: "chart.xyaxis.line") }
            WeightView()
                .tabItem { Label("Weight", systemImage: "scalemass") }
            PlanView()
                .tabItem { Label("Plan", systemImage: "list.bullet") }
        }
        .tint(.primary)
        .fullScreenCover(item: $presented) { session in
            SessionView(session: session)
        }
        .task { Seed.ensureLibrary(context) }
    }
}
