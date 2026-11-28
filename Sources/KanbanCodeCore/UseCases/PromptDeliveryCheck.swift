import Foundation
import KanbanCodeRemoteKit

/// Whether a launch's first prompt really reached Claude (#45).
///
/// A launch sends the prompt once the pane looks ready, then counts it as
/// sent. A screen that looks ready but isn't the input (a first-run notice,
/// a login prompt) takes the keys and drops them. The only proof the prompt
/// arrived is Claude's transcript: its first prompt is the one we sent.
public enum PromptDeliveryCheck {
    /// How long a launch waits for the prompt to show in the transcript.
    public static let timeout: Duration = .seconds(90)
    public static let interval: Duration = .seconds(2)
    /// Characters of the sent prompt compared with the transcript.
    static let probeLength = 200

    /// The part of `sent` the transcript must contain: the text before the
    /// first image marker (images become paths or pasted images), without
    /// the text Kanban Code injects, whitespace collapsed, first
    /// `probeLength` characters. nil when there is no such text to check.
    public static func probe(for sent: String) -> String? {
        var text = InjectedPromptText.strip(sent)
        if let marker = text.range(of: PromptImageLayout.markerPrefix) {
            text = String(text[..<marker.lowerBound])
        }
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return nil }
        return String(normalized.prefix(probeLength))
    }

    /// Whether `firstPrompt`, the transcript's first prompt, is the prompt
    /// that was sent. A prompt with nothing to compare counts as delivered.
    public static func isDelivered(sent: String, firstPrompt: String?) -> Bool {
        guard let probe = probe(for: sent) else { return true }
        guard let firstPrompt else { return false }
        return normalize(firstPrompt).contains(probe)
    }

    /// Waits until the transcript at `transcriptPath()` shows `sent` as its
    /// first prompt. The path is asked again on every try: the session may
    /// be linked to the card only after the launch. Gives up after `timeout`.
    public static func waitForDelivery(
        sent: String,
        transcriptPath: @Sendable () async -> String?,
        timeout: Duration = PromptDeliveryCheck.timeout,
        interval: Duration = PromptDeliveryCheck.interval
    ) async -> Bool {
        guard probe(for: sent) != nil else { return true }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            if let path = await transcriptPath(),
               let metadata = try? await JsonlParser.extractMetadata(from: path, firstPromptLimit: nil),
               isDelivered(sent: sent, firstPrompt: metadata.firstPrompt) {
                return true
            }
            guard clock.now < deadline, !Task.isCancelled else { return false }
            try? await Task.sleep(for: interval)
        }
    }

    static func normalize(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The error shown when the prompt didn't arrive. It waits in the
    /// card's queue, where it can be sent again or edited.
    public static func notDeliveredMessage(assistant: CodingAssistant, cardName: String?) -> String {
        let card = cardName.map { " in \"\($0)\"" } ?? ""
        return "\(assistant.displayName)\(card) didn't show its first prompt in its session. "
            + "It may have been stopped by a screen in the terminal. "
            + "The prompt waits in the card's queue: check the terminal, then send it from there."
    }
}
