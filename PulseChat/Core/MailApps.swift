import SwiftUI
import UIKit

/// Email apps the app can open straight to the inbox.
/// Their URL schemes must also be listed under `LSApplicationQueriesSchemes` in Info.plist,
/// or `canOpenURL` always answers false for them.
struct MailApp: Identifiable, Equatable {
    let name: String
    let url: URL
    var id: String { name }

    static let all: [MailApp] = [
        MailApp(name: "Mail", url: URL(string: "message://")!),
        MailApp(name: "Gmail", url: URL(string: "googlegmail://")!),
        MailApp(name: "Outlook", url: URL(string: "ms-outlook://")!),
        MailApp(name: "Yahoo Mail", url: URL(string: "ymail://")!),
        MailApp(name: "Spark", url: URL(string: "readdle-spark://")!)
    ]

    /// The installed ones, with the best match for the address first
    /// (Gmail for @gmail.com, Outlook for Outlook/Hotmail/Live, Yahoo Mail for Yahoo).
    static func installed(preferringFor email: String? = nil) -> [MailApp] {
        let apps = all.filter { UIApplication.shared.canOpenURL($0.url) }
        guard let preferred = preferredName(for: email) else { return apps }
        return apps.sorted { lhs, _ in lhs.name == preferred }
    }

    /// The provider's inbox in the browser, for when no email app is installed
    /// (always the case on the simulator).
    static func webInbox(for email: String?) -> URL? {
        switch preferredName(for: email) {
        case "Gmail": return URL(string: "https://mail.google.com/mail/u/0/#inbox")
        case "Outlook": return URL(string: "https://outlook.live.com/mail/0/inbox")
        case "Yahoo Mail": return URL(string: "https://mail.yahoo.com")
        default: return nil
        }
    }

    private static func preferredName(for email: String?) -> String? {
        guard let domain = email?.split(separator: "@").last?.lowercased() else { return nil }
        if domain == "gmail.com" || domain == "googlemail.com" { return "Gmail" }
        if ["outlook.com", "hotmail.com", "live.com", "msn.com"].contains(domain) { return "Outlook" }
        if domain.hasPrefix("yahoo.") || domain == "ymail.com" { return "Yahoo Mail" }
        return nil
    }
}

/// "Open email app": opens the inbox directly when there's one email app,
/// asks which one when there are several. With none (for example, on the simulator), it opens
/// the provider's webmail in the browser for Gmail, Outlook and Yahoo addresses, and explains otherwise.
struct OpenMailAppButton: View {
    var email: String?
    var title = "Open email app"
    var prominent = true

    @State private var choices: [MailApp] = []
    @State private var isChoosing = false
    @State private var isShowingNoApp = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button(action: open) {
            Label(title, systemImage: "envelope.open")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .modifier(MailButtonStyle(prominent: prominent))
        .confirmationDialog("Open your inbox in", isPresented: $isChoosing, titleVisibility: .visible) {
            ForEach(choices) { app in
                Button(app.name) { openURL(app.url) }
            }
        }
        .alert("No email app found", isPresented: $isShowingNoApp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Open your email in a browser or on another device. The link works from anywhere.")
        }
    }

    private func open() {
        let apps = MailApp.installed(preferringFor: email)
        switch apps.count {
        case 0:
            if let web = MailApp.webInbox(for: email) {
                openURL(web)
            } else {
                isShowingNoApp = true
            }
        case 1:
            openURL(apps[0].url)
        default:
            choices = apps
            isChoosing = true
        }
    }
}

private struct MailButtonStyle: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if prominent {
            content
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: 14))
        } else {
            content
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: 14))
        }
    }
}
