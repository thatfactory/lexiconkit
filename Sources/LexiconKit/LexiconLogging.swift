import AppLogger

/// Only model lifecycle events may cross the diagnostics boundary.
enum LexiconLogging {
    /// Distinguishes companion verification from a lightweight open.
    enum Event {
        case failed
        case morphologyFailed
        case morphologyOpened
        case opened
        case openedWithReadings

        var message: String {
            switch self {
            case .failed: "📖 Lexicon model open failed"
            case .morphologyFailed: "📖 Morphology index open failed"
            case .morphologyOpened: "📖 Morphology index opened"
            case .opened: "📖 Lexicon model opened"
            case .openedWithReadings: "📖 Lexicon model opened with readings"
            }
        }
    }

    /// Emits one fixed, content-free outcome per model open.
    static func emit(_ event: Event) {
        let logger = AppLogger(subsystem: "com.thatfactory.lexiconkit", category: "model")
        switch event {
        case .failed, .morphologyFailed: logger.log(level: .error, event.message)
        case .morphologyOpened, .opened, .openedWithReadings: logger.log(level: .info, event.message)
        }
    }
}
