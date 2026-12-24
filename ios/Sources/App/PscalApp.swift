import SwiftUI
import UIKit

@main
struct PscalApp: App {
    @UIApplicationDelegateAdaptor(PscalAppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            // `MainSceneDelegate` makes the window that shows the terminals and puts it in front of
            // this one. A second tab view here would show the same terminals behind it, and the two
            // would fight over each page and its size. The colour shows through at the top of the front
            // window and behind its row of keys.
            Color(UIColor.systemBackground)
                .ignoresSafeArea()
                .onAppear {
                    // Set default window background color to match terminal default
                    // This helps avoid white flashes during rotation/startup
                    if let windowScene = UIApplication.shared.connectedScenes
                        .compactMap({ $0 as? UIWindowScene })
                        .first(where: { $0.activationState == .foregroundActive }),
                       let window = windowScene.windows.first {
                        window.backgroundColor = .black
                    }
                }
        }
    }
}
