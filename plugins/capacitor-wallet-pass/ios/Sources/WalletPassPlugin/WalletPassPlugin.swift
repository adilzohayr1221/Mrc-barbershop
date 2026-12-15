import Foundation
import Capacitor
import PassKit
import UIKit

/// Capacitor bridge for native Apple Wallet pass presentation.
///
/// The web layer (see src/lib/native-wallet-pass.ts) owns the flow up
/// to the tap: it mints a short-lived HMAC-signed pass URL with the
/// customer's session (POST /api/wallet/pass-link) and hands the
/// absolute URL to this plugin. This plugin owns exactly one thing —
/// turning that URL into Apple's own add-pass sheet INSIDE the app:
///
///   addPass({ url })  download the .pkpass with URLSession, build a
///                     PKPass, present PKAddPassesViewController.
///   addPass({ data }) same, from base64-encoded .pkpass bytes.
///   canAddPasses()    { canAdd } — PKPassLibrary.canAddPasses().
///
/// Why this exists (owner's order, 2026-12-14): inside the app's
/// WKWebView a .pkpass cannot be presented by web code at all — a
/// fetch→blob download is swallowed silently, and a target=_blank
/// navigation hands the file to Safari, which shows its own
/// "Safari Wants to Add 1 Pass to Wallet" sheet outside the app.
/// Only PassKit from native code presents the sheet in-app, on the
/// first tap.
///
/// Edge cases:
/// - canAddPasses() == false (no Wallet / restricted device): the
///   call rejects with code WALLET_UNAVAILABLE and the web layer
///   shows its plain in-app error line. Never a silent dead button.
/// - Pass already in the Wallet: resolves { status: "alreadyInWallet" }
///   and opens the existing pass in Wallet instead of erroring or
///   presenting a duplicate-add sheet.
/// - Download / parse failure: rejects with code PASS_FAILED and the
///   web layer shows the same in-app error line.
/// - A second addPass while a sheet is already up resolves
///   { status: "presenting" } instead of stacking sheets.
@objc(WalletPassPlugin)
public class WalletPassPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "WalletPassPlugin"
    public let jsName = "WalletPass"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "addPass", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "canAddPasses", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "addListener", returnType: CAPPluginReturnCallback),
        CAPPluginMethod(name: "removeListener", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "removeAllListeners", returnType: CAPPluginReturnPromise)
    ]

    /// The JS call waiting on the add sheet's dismissal, plus the sheet
    /// itself (PassKit does not retain the view controller for us).
    private var pendingCall: CAPPluginCall?
    private var addPassesController: PKAddPassesViewController?

    // MARK: - Public bridge methods

    @objc func canAddPasses(_ call: CAPPluginCall) {
        call.resolve(["canAdd": PKPassLibrary.isPassLibraryAvailable()])
    }

    @objc func addPass(_ call: CAPPluginCall) {
        guard PKPassLibrary.isPassLibraryAvailable() else {
            call.reject("Apple Wallet is not available on this device", "WALLET_UNAVAILABLE")
            return
        }
        // Raw pass bytes win when both are supplied.
        if let base64 = call.getString("data"),
           let data = Data(base64Encoded: base64),
           !data.isEmpty {
            presentPass(data: data, call: call)
            return
        }
        guard let urlString = call.getString("url"),
              let url = URL(string: urlString) else {
            call.reject("A pass URL or pass data is required", "PASS_FAILED")
            return
        }
        // The URL is HMAC-signed by the server (10-minute TTL, bound to
        // the customer + booking), so it needs no Authorization header;
        // the signature IS the credential for this one download.
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            if let error = error {
                call.reject("Could not download the pass: \(error.localizedDescription)", "PASS_FAILED")
                return
            }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                call.reject("Could not download the pass (HTTP \(http.statusCode))", "PASS_FAILED")
                return
            }
            guard let data = data, !data.isEmpty else {
                call.reject("Could not download the pass (empty response)", "PASS_FAILED")
                return
            }
            self.presentPass(data: data, call: call)
        }
        task.resume()
    }

    // MARK: - Pass presentation

    private func presentPass(data: Data, call: CAPPluginCall) {
        let pass: PKPass
        do {
            pass = try PKPass(data: data)
        } catch {
            call.reject("The wallet pass could not be read: \(error.localizedDescription)", "PASS_FAILED")
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else {
                call.reject("Wallet plugin is unavailable", "PASS_FAILED")
                return
            }
            // Already in the Wallet: open the existing pass instead of
            // erroring or offering a duplicate.
            if PKPassLibrary().containsPass(pass) {
                if let passURL = pass.passURL {
                    UIApplication.shared.open(passURL, options: [:], completionHandler: nil)
                }
                call.resolve(["status": "alreadyInWallet"])
                return
            }
            // One sheet at a time.
            if self.pendingCall != nil {
                call.resolve(["status": "presenting"])
                return
            }
            guard let controller = PKAddPassesViewController(pass: pass) else {
                call.reject("Apple Wallet could not show this pass", "PASS_FAILED")
                return
            }
            guard let presenter = self.bridge?.viewController else {
                call.reject("No screen is available to show the pass", "PASS_FAILED")
                return
            }
            controller.delegate = self
            self.pendingCall = call
            self.addPassesController = controller
            presenter.present(controller, animated: true, completion: nil)
        }
    }
}

extension WalletPassPlugin: PKAddPassesViewControllerDelegate {
    public func addPassesViewControllerDidFinish(_ controller: PKAddPassesViewController) {
        controller.dismiss(animated: true) { [weak self] in
            guard let self = self else { return }
            self.addPassesController = nil
            // PassKit does not report whether the customer tapped Add
            // or Cancel; the sheet having been shown and dismissed is
            // the success this layer can honestly report.
            self.pendingCall?.resolve(["status": "presented"])
            self.pendingCall = nil
        }
    }
}
