import CoreImage.CIFilterBuiltins
import SwiftUI

/// The server address, the email and the password; or the browser, where one is likely signed in already.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("server") private var savedServer = ""
    @State private var server = ""
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var registering = false
    @State private var canRegister = false
    @State private var error: String?
    @State private var authorizing: Destination?

    private struct Destination: Identifiable {
        let server: URL
        var id: URL { server }
    }

    var body: some View {
        VStack(spacing: 0) {
            Image("Mark").resizable().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous)).accessibilityHidden(true)
            Text("Keduly").font(.app(26, .bold)).padding(.top, 12)
            Text(registering ? L("auth.registerLead") : L("auth.loginLead")).foregroundStyle(Palette.label2).padding(.top, 2)
            Form {
                TextField(L("auth.server"), text: $server, prompt: Text(L("auth.serverPlaceholder"))).textContentType(.URL)
                if registering { TextField(L("auth.name"), text: $name).textContentType(.name) }
                TextField(L("auth.email"), text: $email, prompt: Text("me@example.com")).textContentType(.username)
                SecureField(L("auth.password"), text: $password, prompt: Text(registering ? L("auth.passwordTip") : "")).textContentType(registering ? .newPassword : .password)
            }
            .formStyle(.grouped).scrollDisabled(true).scrollContentBackground(.hidden).frame(height: registering ? 210 : 170)
            if let error { Text(error).font(.app(12)).foregroundStyle(Palette.red).padding(.bottom, 10) }
            AsyncButton { await submit() } label: { Text(registering ? L("auth.register") : L("auth.login")).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                .disabled(server.isEmpty || email.isEmpty || password.isEmpty || (registering && name.isEmpty))
                .padding(.horizontal, 20)
            HStack(spacing: 16) {
                if !registering {
                    Button(M("auth.browser")) {
                        do { authorizing = Destination(server: try ServerAddress.parse(server)); error = nil } catch { self.error = refusal(error) }
                    }
                    .disabled(server.isEmpty)
                }
                if canRegister || registering { Button(registering ? L("auth.toLogin") : L("auth.toRegister")) { registering.toggle(); error = nil } }
            }
            .buttonStyle(.link).padding(.top, 14)
        }
        .frame(width: 380)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar(removing: .title)
        .sheet(item: $authorizing) { BrowserSignIn(server: $0.server).accountEnvironment(model) }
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

    private func refusal(_ error: any Error) -> String {
        (error as? ServerAddress.Problem) == .insecure ? L("auth.serverInsecure") : L("auth.serverInvalid")
    }

    private func submit() async {
        let url: URL
        do { url = try ServerAddress.parse(server) } catch {
            self.error = refusal(error)
            return
        }
        do {
            try await model.signIn(server: url, email: email.trimmingCharacters(in: .whitespaces), password: password, registerAs: registering ? name.trimmingCharacters(in: .whitespaces) : nil)
            savedServer = url.absoluteString
        } catch APIError.unauthenticated {
            error = L("auth.wrong")
        } catch let failure as APIError {
            error = failure.status == 409 ? L("auth.taken") : failure.message
        } catch { self.error = L("error.unknown") }
    }
}

/// Signing in through a device that is signed in: this Mac's browser by its button, a phone by the code.
/// The claim secret stays in memory; only the public approval link is shown.
private struct BrowserSignIn: View {
    let server: URL
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("server") private var savedServer = ""
    @State private var request: DeviceLoginRequest?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 14) {
            Text(L("auth.authorizationTitle")).font(.headline)
            Text(M("auth.browserHelp")).foregroundStyle(Palette.label2).multilineTextAlignment(.center)
            if let error {
                Text(error).foregroundStyle(Palette.red)
                Button(L("auth.authorizationRetry")) { attempt += 1 }
            } else if let request, let url = request.approvalURL(server: server) {
                if let code = QR.image(url.absoluteString) {
                    // Always dark on white, in both themes.
                    Image(nsImage: code).interpolation(.none).resizable().frame(width: 150, height: 150).padding(10).background(.white, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel(L("auth.authorizationTitle"))
                }
                Text(request.pin).font(.system(size: 30, weight: .semibold, design: .monospaced)).textSelection(.enabled)
                Button(L("auth.authorizationOpen")) { NSWorkspace.shared.open(url) }.buttonStyle(.borderedProminent)
                Text(L("auth.authorizationWaiting")).font(.app(12)).foregroundStyle(Palette.label2)
            } else {
                ProgressView().controlSize(.small)
            }
            Button(L("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(24).frame(width: 340)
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
            while Date() < current.request.expiresAt {
                // Goes on while the browser is in front: that is where the approval happens.
                try await Task.sleep(for: .seconds(2))
                if try await model.api.claimLoginRequest(current) {
                    try Task.checkCancellation()
                    savedServer = server.absoluteString
                    try await model.finishDeviceSignIn(server: server)
                    NSApp.activate()
                    dismiss()
                    return
                }
            }
            error = L("auth.authorizationExpired")
        } catch is CancellationError {
        } catch let failure as APIError {
            error = failure.status == 404 ? L("auth.authorizationExpired") : failure.message
        } catch { self.error = L("error.unknown") }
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
