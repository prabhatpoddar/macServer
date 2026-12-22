import Foundation
import LocalAuthentication

enum DeviceAuth {
    enum Result: Equatable {
        case authenticated
        case cancelled
        case failed(String)
    }

    @MainActor
    static func authenticate(reason: String) async -> Result {
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"

        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            if let laError = error as? LAError, laError.code == .passcodeNotSet {
                return .authenticated
            }
            return .failed(error?.localizedDescription ?? "Mac user authentication is unavailable.")
        }

        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return success ? .authenticated : .cancelled
        } catch let laError as LAError {
            switch laError.code {
            case .userCancel, .appCancel, .systemCancel:
                return .cancelled
            case .passcodeNotSet:
                return .authenticated
            default:
                return .failed(laError.localizedDescription)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
