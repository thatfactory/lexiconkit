import AppLogger

/// Only model lifecycle events may cross the diagnostics boundary.
enum LexiconLogging {
    /// Distinguishes companion verification from a lightweight open.
    enum Event {
        case equivalentsFailed
        case failed
        case morphologyFailed
        case morphologyOpened
        case opened
        case openedWithEquivalents
        case openedWithReadings

        case verificationFailed
        case verificationOpened

        var message: String {
            switch self {
            case .verificationFailed: "📖 Verification pack open failed"
            case .verificationOpened: "📖 Verification pack opened"
            case .equivalentsFailed: "📖 Lexicon model open with equivalents failed"
            case .failed: "📖 Lexicon model open failed"
            case .morphologyFailed: "📖 Morphology index open failed"
            case .morphologyOpened: "📖 Morphology index opened"
            case .opened: "📖 Lexicon model opened"
            case .openedWithEquivalents: "📖 Lexicon model opened with equivalents"
            case .openedWithReadings: "📖 Lexicon model opened with readings"
            }
        }
    }

    /// Emits one fixed, content-free outcome per model open.
    static func emit(_ event: Event) {
        let logger = AppLogger(subsystem: "com.thatfactory.lexiconkit", category: "model")
        switch event {
        case .verificationFailed, .equivalentsFailed, .failed, .morphologyFailed:
            logger.log(level: .error, event.message)
        case .verificationOpened, .morphologyOpened, .opened, .openedWithEquivalents, .openedWithReadings:
            logger.log(level: .info, event.message)
        }
    }
}
