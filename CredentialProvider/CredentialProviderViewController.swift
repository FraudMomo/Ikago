import AuthenticationServices
import Foundation

/// Minimal Credential Provider Extension required by macOS 26 so Ikago can hand passwords directly
/// to Apple Passwords via `ASCredentialExportManager`, without writing plain-text CSV files to disk.
@objc(CredentialProviderViewController)
final class CredentialProviderViewController: ASCredentialProviderViewController {
    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        extensionContext.cancelRequest(withError: NSError(
            domain: ASExtensionErrorDomain,
            code: ASExtensionError.userCanceled.rawValue
        ))
    }
}
