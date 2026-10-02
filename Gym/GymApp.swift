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
    @Environment(\.scenePhase) private var scenePhase
    @State private var presented: WorkoutSession?

    private let tick = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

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
        .task {
            Seed.ensureLibrary(context)
            closeIdleSessions()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { closeIdleSessions() }
        }
        .onReceive(tick) { _ in closeIdleSessions() }
    }

    private func closeIdleSessions() {
        let idle = Sessions.idle(context: context)
        guard !idle.isEmpty else { return }
        if let open = presented, idle.contains(open) {
            // Close the session screen first so no view reads a session that gets deleted.
            presented = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                Sessions.finishIdle(context: context)
            }
        } else {
            Sessions.finishIdle(context: context)
        }
    }
}
