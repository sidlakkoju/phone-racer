import SwiftUI

@main
struct PhoneRacerApp: App {
    @State private var link: ControllerLink
    @State private var tuning: TuningStore
    @State private var haptics: HapticsPlayer
    @State private var menu: MenuStore

    init() {
        let link = ControllerLink()
        _link = State(initialValue: link)
        _tuning = State(initialValue: TuningStore(link: link))
        _menu = State(initialValue: MenuStore(link: link))
        let haptics = HapticsPlayer()
        link.onHaptics = { [haptics] payload in haptics.receive(payload: payload) }
        _haptics = State(initialValue: haptics)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(link: link, tuning: tuning, haptics: haptics, menu: menu)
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
