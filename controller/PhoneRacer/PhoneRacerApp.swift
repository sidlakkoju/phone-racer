import SwiftUI

@main
struct PhoneRacerApp: App {
    @State private var link: ControllerLink
    @State private var tuning: TuningStore
    @State private var haptics: HapticsPlayer

    init() {
        let link = ControllerLink()
        _link = State(initialValue: link)
        _tuning = State(initialValue: TuningStore(link: link))
        let haptics = HapticsPlayer()
        link.onHaptics = { [haptics] payload in haptics.receive(payload: payload) }
        _haptics = State(initialValue: haptics)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(link: link, tuning: tuning, haptics: haptics)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .defersSystemGestures(on: .all)
                .preferredColorScheme(.dark)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                    haptics.start()
                }
        }
    }
}
