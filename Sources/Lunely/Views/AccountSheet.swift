import SwiftUI
import WebKit

struct AccountSheet: View {
    let step: AccountStep
    let finished: () -> Void
    @State private var flow = AccountFlow()
    @Environment(MusicSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(flow.step == .login ? "Google sign-in" : "YouTube consent", systemImage: "lock")
                    .font(.headline)
                Spacer()
                if flow.loading && !flow.returned { ProgressView().controlSize(.small) }
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding()
            Divider()
            if let issue = flow.issue, !flow.returned {
                HStack {
                    Text(issue)
                    Spacer()
                    Button("Choose Account") { flow.start(.login) }
                }.padding()
            }
            WebSurface(view: flow.view)
                .opacity(flow.returned ? 0 : 1)
                .allowsHitTesting(!flow.returned)
                .accessibilityHidden(flow.returned)
                .overlay { if flow.returned { verification } }
        }
        .frame(width: 535, height: 590)
        .onAppear { session.account.cancel(); flow.start(step) }
        .onChange(of: flow.returned) {
            if flow.returned { session.checkAccount() }
            else { session.account.cancel() }
        }
        .onChange(of: session.account.status) {
            guard flow.returned else { return }
            if session.account.status == .signedIn ||
                (!flow.requiresLogin && session.account.status == .signedOut) {
                finished()
            }
        }
        .onDisappear { flow.stop() }
    }

    private var verification: some View {
        VStack(spacing: 16) {
            switch session.account.status {
            case .checking, .unchecked, .signedIn:
                ProgressView("Checking YouTube Music…")
            case .consentRequired:
                Text("YouTube needs a consent choice to continue.")
                Button("Review Consent") { flow.start(.consent) }
            case .signedOut, .unavailable:
                Text(session.account.status == .signedOut
                     ? "YouTube Music still shows you as signed out."
                     : "Lunely couldn’t confirm your YouTube Music session.")
                HStack {
                    Button("Choose Account") { flow.start(.login) }
                    Button("Check Again") { session.checkAccount() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }.multilineTextAlignment(.center).padding()
    }
}

struct WebSurface: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
