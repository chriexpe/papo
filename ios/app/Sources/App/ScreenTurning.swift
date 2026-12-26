//! Which way up the app may be: upright, as Info.plist says, and any way that the phone is held while a
//! video fills the screen or a call shows pictures. The lock in Control Center is iOS's own and goes before this.

import SwiftUI
import UIKit

enum ScreenTurning {
    /// The video that fills the screen, or did last.
    static weak var video: PlayingVideo?

    /// The pages of calls with pictures that are on the screen. While one comes in place of another, both.
    fileprivate static var calls: Set<UUID> = [] {
        didSet { if calls.isEmpty != oldValue.isEmpty { update() } }
    }

    fileprivate static var allowed: UIInterfaceOrientationMask {
        !calls.isEmpty || video?.mayTurn == true ? .allButUpsideDown : .portrait
    }

    /// Has UIKit ask again, which it does not do by itself. It turns the screen when the phone is held
    /// another way.
    static func update() {
        for controller in UIViewController.allOverPages {
            controller.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

extension View {
    /// For a page of a call. The screen is upright again as soon as the page goes.
    func turnsWithThePhone(_ mayTurn: Bool) -> some View {
        modifier(TurnsWithThePhone(mayTurn: mayTurn))
    }
}

private struct TurnsWithThePhone: ViewModifier {
    let mayTurn: Bool

    @State private var page = UUID()
    /// A covered page keeps its state and only disappears.
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onAppear { isShown = true }
            .onDisappear {
                isShown = false
                ScreenTurning.calls.remove(page)
            }
            .onChange(of: isShown && mayTurn) { _, turns in
                if turns {
                    ScreenTurning.calls.insert(page)
                } else {
                    ScreenTurning.calls.remove(page)
                }
            }
    }
}

/// Whom iOS 26 asks. SwiftUI has nothing that would answer.
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Swiping the app away in the middle of a call would leave the call's card on the lock screen.
    func applicationWillTerminate(_ application: UIApplication) { CallCard.endAllNow() }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        ScreenTurning.allowed
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(
            name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowApplication {
            configuration.delegateClass = SceneDelegate.self
        }
        return configuration
    }
}

/// Whom iOS 27 asks instead.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func supportedInterfaceOrientations(
        for windowScene: UIWindowScene
    ) -> UIInterfaceOrientationMask {
        ScreenTurning.allowed
    }
}
