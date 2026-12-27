import SwiftUI
import UserNotifications

final class ChaDaoNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ChaDaoNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let route = userInfo["route"] as? String {
            DispatchQueue.main.async {
                ChaDaoDeepLinkCenter.shared.dispatch(route: route)
            }
        }
        completionHandler()
    }
}

@main
struct ChaDaoApp: App {
    @StateObject private var account = AccountStore()
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue

    init() {
        UNUserNotificationCenter.current().delegate = ChaDaoNotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if !Shot.screen.isEmpty {
                    LegacyNativeRoot()
                } else {
                    ChaDaoWebShell()
                }
                #else
                ChaDaoWebShell()
                #endif
            }
            .environmentObject(account)
            .preferredColorScheme((Appearance(rawValue: appearance) ?? .system).scheme)
            .tint(Parch.accent)
            .onOpenURL { url in
                ChaDaoDeepLinkCenter.shared.handle(url: url)
            }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL {
                    ChaDaoDeepLinkCenter.shared.handle(url: url)
                }
            }
            .task {
                await account.verifyRemote()
            }
        }
    }
}

#if DEBUG
private struct LegacyNativeRoot: View {
    @EnvironmentObject private var account: AccountStore
    @State private var store = Store()
    @State private var fonts = SongFontLoader()
    @State private var user = UserData()
    @StateObject private var sync = SyncEngine()
    @AppStorage("textSize") private var textSize = TextSize.standard.rawValue
    @AppStorage("uiLang") private var uiLang = Lang.zh

    var body: some View {
        Group {
            if Shot.screen.isEmpty {
                RootView()
            } else {
                ShotRoute().task { Shot.seed(user, store) }
            }
        }
        .environment(store).environment(user).environmentObject(sync)
        .font(.song(.body))
        .dynamicTypeSize((TextSize(rawValue: textSize) ?? .standard).dynamic)
        .id("\(fonts.generation)-\(uiLang)")
        .task {
            fonts.start()
            await sync.sync(account: account, user: user)
        }
    }
}
#endif
