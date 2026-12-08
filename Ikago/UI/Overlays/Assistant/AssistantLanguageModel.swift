import Foundation
import FoundationModels

/// What answers the assistant's questions. It is Apple's on-device model; checks put a scripted one in its place.
@MainActor
protocol AssistantLanguageModel {
    /// Why the model can't answer on this Mac, in words for the person; nil when it can.
    var unavailable: String? { get }
    /// The answer so far, again and again as it grows, then ends; fails with an error whose text the person sees.
    func respond(instructions: String, prompt: String) -> AsyncThrowingStream<String, Error>
}

struct AssistantFailure: LocalizedError {
    let errorDescription: String?
}

/// Apple Foundation Models: runs on this Mac, nothing is sent anywhere. Each question starts a session of its own, given
/// the pages and the conversation so far (`AssistantPrompt`), so a longer conversation never outgrows the model's window.
struct FoundationAssistantModel: AssistantLanguageModel {
    static var unavailable: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.appleIntelligenceNotEnabled): "Enable Apple Intelligence in System Settings."
        case .unavailable(.deviceNotEligible): "Apple Intelligence isn’t supported on this Mac."
        case .unavailable(.modelNotReady): "The on-device model is still downloading."
        default: "Apple Intelligence is currently unavailable."
        }
    }

    var unavailable: String? { Self.unavailable }

    func respond(instructions: String, prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let session = LanguageModelSession(instructions: instructions)
                    let options = GenerationOptions(maximumResponseTokens: AssistantBudget.answerTokens)
                    for try await snapshot in session.streamResponse(to: prompt, options: options) {
                        continuation.yield(snapshot.content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: AssistantFailure(errorDescription: Self.explain(error)))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func explain(_ error: Error) -> String {
        switch error as? LanguageModelSession.GenerationError {
        case .exceededContextWindowSize: "This is more than the on-device model can read at once. Remove a tab or clear the conversation."
        case .guardrailViolation: "The on-device model won’t answer that."
        default: error.localizedDescription
        }
    }
}
