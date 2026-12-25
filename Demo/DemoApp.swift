import SpecPin
import SwiftUI

@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView(initial: Screen.fromLaunchArguments())
        }
    }
}

enum Screen: String, CaseIterable, Identifiable {
    case runs, rules, trap
    var id: String { rawValue }
    var title: String {
        switch self {
        case .runs: "Runs"
        case .rules: "Rules"
        case .trap: "Trap scan"
        }
    }

    /// `-screen runs|rules|trap`, used by the screenshot script.
    static func fromLaunchArguments() -> Screen {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screen"), i + 1 < args.count,
              let screen = Screen(rawValue: args[i + 1]) else { return .runs }
        return screen
    }
}

struct ContentView: View {
    @State var selection: Screen

    init(initial: Screen) {
        _selection = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Screen", selection: $selection) {
                    ForEach(Screen.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                switch selection {
                case .runs: RunsView()
                case .rules: RulesView()
                case .trap: TrapView()
                }
            }
            .navigationTitle("SpecPin: SE-0568")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
