import CoreImage.CIFilterBuiltins
import SwiftUI

/// Signing in: through a browser or phone that is signed in already, or with the password.
struct SignInView: View {
    private enum Way { case authorize, password, register }

    @Environment(AppModel.self) private var model
    @AppStorage("server") private var savedServer = ""
    @State private var way = Way.authorize
    @State private var server = ""
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var canRegister = false
    @State private var error: String?
    /// The server asked to let this Mac in, while the page waits for the approval.
    @State private var waitingFor: URL?

    var body: some View {
        VStack(spacing: 0) {
            if let waitingFor {
                Approval(server: waitingFor) { self.waitingFor = nil }
            } else {
                form
            }
        }
        .frame(width: 380)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar(removing: .title)
        .onAppear { if server.isEmpty { server = savedServer } }
        .task(id: server) {
            // Whether to offer registering depends on the server, once its address looks complete.
            canRegister = false
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let url = try? ServerAddress.parse(server) else { return }
            await model.api.use(server: url)
            if let config = try? await model.api.config(), !Task.isCancelled { canRegister = config.registration == .open }
        }
    }

    @ViewBuilder private var form: some View {
        Image("Mark").resizable().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous)).accessibilityHidden(true)
        Text("Keduly").font(.app(26, .bold)).padding(.top, 12)
        Text(lead).foregroundStyle(Palette.label2).padding(.top, 2)
        Form {
            TextField(L("auth.server"), text: $server, prompt: Text(L("auth.serverPlaceholder"))).textContentType(.URL)
            if way == .register { TextField(L("auth.name"), text: $name).textContentType(.name) }
            if way != .authorize {
                TextField(L("auth.email"), text: $email, prompt: Text("me@example.com")).textContentType(.username)
                SecureField(L("auth.password"), text: $password, prompt: Text(way == .register ? L("auth.passwordTip") : "")).textContentType(way == .register ? .newPassword : .password)
            }
        }
        .formStyle(.grouped).scrollDisabled(true).scrollContentBackground(.hidden).fixedSize(horizontal: false, vertical: true)
        if let error { Text(error).font(.app(12)).foregroundStyle(Palette.red).padding(.bottom, 10) }
        AsyncButton { await submit() } label: { Text(action).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).tint(Palette.tintFill).controlSize(.large).keyboardShortcut(.defaultAction)
            .disabled(incomplete)
            .padding(.horizontal, 20)
        HStack(spacing: 16) {
            if way == .authorize { link(M("auth.usePassword"), .password) } else { link(M("auth.useAuthorize"), .authorize) }
            if way == .register { link(L("auth.toLogin"), .password) } else if canRegister { link(L("auth.toRegister"), .register) }
        }
        .buttonStyle(.link).padding(.top, 14)
    }

    private var lead: String {
        switch way {
        case .authorize: M("auth.authorizeLead")
        case .password: L("auth.loginLead")
        case .register: L("auth.registerLead")
        }
    }

    private var action: String {
        switch way {
        case .authorize: L("auth.authorize")
        case .password: L("auth.login")
        case .register: L("auth.register")
        }
    }

    private var incomplete: Bool {
        server.isEmpty || (way != .authorize && (email.isEmpty || password.isEmpty)) || (way == .register && name.isEmpty)
    }

    private func link(_ title: String, _ to: Way) -> some View {
        Button(title) { way = to; error = nil }
    }

    private func submit() async {
        error = nil
        let url: URL
        do { url = try ServerAddress.parse(server) } catch {
            self.error = (error as? ServerAddress.Problem) == .insecure ? L("auth.serverInsecure") : L("auth.serverInvalid")
            return
        }
        if way == .authorize {
            waitingFor = url
            return
        }
        do {
            try await model.signIn(server: url, email: email.trimmingCharacters(in: .whitespaces), password: password, registerAs: way == .register ? name.trimmingCharacters(in: .whitespaces) : nil)
            savedServer = url.absoluteString
        } catch APIError.unauthenticated {
            error = L("auth.wrong")
        } catch let failure as APIError {
            error = failure.status == 409 ? L("auth.taken") : failure.message
        } catch { self.error = L("error.unknown") }
    }
}

/// Waits until a device that is signed in lets this Mac in: its browser by the button, a phone by the code.
/// The claim secret stays in memory; only the public approval link is shown.
private struct Approval: View {
    let server: URL
    let back: () -> Void
    @Environment(AppModel.self) private var model
    @AppStorage("server") private var savedServer = ""
    @State private var request: DeviceLoginRequest?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            if let error {
                Text(error).foregroundStyle(Palette.red)
                Button { attempt += 1 } label: { Text(L("auth.authorizationRetry")).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(Palette.tintFill).controlSize(.large).keyboardShortcut(.defaultAction).padding(.top, 20)
            } else if let request, let url = request.approvalURL(server: server) {
                Text(M("auth.pinLead")).foregroundStyle(Palette.label2)
                Text(request.pin).font(.system(size: 52, weight: .semibold, design: .rounded)).monospacedDigit().tracking(10).padding(.leading, 10)
                    .textSelection(.enabled).padding(.top, 6)
                    // One digit at a time: it is to be typed, not a quantity.
                    .accessibilityLabel(request.pin.map(String.init).joined(separator: " "))
                Button { NSWorkspace.shared.open(url) } label: { Text(L("auth.authorizationOpen")).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(Palette.tintFill).controlSize(.large).keyboardShortcut(.defaultAction).padding(.top, 18)
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(L("auth.authorizationWaiting"))
                }
                .font(.app(12)).foregroundStyle(Palette.label2).padding(.top, 12)
                if let code = QR.image(url.absoluteString) {
                    Text(M("auth.scanLead")).font(.app(12)).foregroundStyle(Palette.label2).padding(.top, 32)
                    // Always dark on white, in both themes.
                    Image(nsImage: code).interpolation(.none).resizable().frame(width: 120, height: 120).padding(8).background(.white, in: RoundedRectangle(cornerRadius: 10))
                        .padding(.top, 10).accessibilityLabel(M("auth.scanLead"))
                }
            } else {
                ProgressView().controlSize(.small)
            }
            Button(M("auth.back"), action: back).buttonStyle(.link).keyboardShortcut(.cancelAction).padding(.top, 20)
        }
        .padding(.horizontal, 20)
        .task(id: attempt) { await authorize() }
    }

    private func authorize() async {
        request = nil
        error = nil
        do {
            await model.api.use(server: server)
            let current = try await model.api.startLoginRequest()
            try Task.checkCancellation()
            request = current
            savedServer = server.absoluteString
            while Date() < current.request.expiresAt {
                // Goes on while the browser is in front: that is where the approval happens.
                try await Task.sleep(for: .seconds(2))
                if try await claimed(current) {
                    NSApp.activate()
                    try await model.finishDeviceSignIn(server: server)
                    return
                }
            }
            error = L("auth.authorizationExpired")
        } catch is CancellationError {
        } catch let failure as APIError {
            guard !Task.isCancelled else { return }
            error = failure.status == 404 ? L("auth.authorizationExpired") : failure.message
        } catch { self.error = L("error.unknown") }
    }

    /// A dropped connection is not an answer: the next round asks again.
    private func claimed(_ request: DeviceLoginRequest) async throws -> Bool {
        do { return try await model.api.claimLoginRequest(request) } catch APIError.network, APIError.timeout { return false }
    }
}

private enum QR {
    static func image(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage else { return nil }
        let rep = NSCIImageRep(ciImage: output), image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
