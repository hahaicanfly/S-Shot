import Foundation
import CoreGraphics
import SShotCore

/// A finished recording waiting on its preview card (F-013 DEC-2). `fileURL` is a temporary file
/// until it is saved or discarded.
public struct PendingRecording: Sendable {
    public let id: Int
    public let fileURL: URL
    public let recordedAt: Date
    public let duration: Double
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let scale: CGFloat
    /// Its editor window is open; Save and ✕ on the card wait until it closes.
    public fileprivate(set) var isEditing = false

    public var durationText: String { RecordingText.duration(duration) }

    /// "14:32:07 · 00:12 · 1440 × 900", shown on expanded cards like a screenshot's info (F-012 DEC-3).
    public func infoText(timeZone: TimeZone = .current) -> String {
        let time = recordedAt.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: timeZone, calendar: Calendar(identifier: .gregorian)))
        return "\(time) · \(durationText) · \(pixelWidth) × \(pixelHeight)"
    }
}

/// The recordings shown as preview cards, newest first; mirrors `CaptureQueue`. Ids are never reused.
public struct RecordingQueue: Sendable {
    public private(set) var items: [PendingRecording] = []
    private var nextID = 1

    public init() {}

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    @discardableResult
    public mutating func add(file: URL, recordedAt: Date, duration: Double, pixelWidth: Int, pixelHeight: Int,
                             scale: CGFloat) -> Int {
        let id = nextID
        nextID += 1
        items.insert(PendingRecording(id: id, fileURL: file, recordedAt: recordedAt, duration: duration,
                                      pixelWidth: pixelWidth, pixelHeight: pixelHeight, scale: scale), at: 0)
        return id
    }

    public func item(_ id: Int) -> PendingRecording? { items.first { $0.id == id } }

    @discardableResult
    public mutating func remove(_ id: Int) -> PendingRecording? {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items.remove(at: i)
    }

    @discardableResult
    public mutating func beginEditing(_ id: Int) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), !items[i].isEditing else { return false }
        items[i].isEditing = true
        return true
    }

    public mutating func endEditing(_ id: Int) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].isEditing = false
    }

    public func canSaveOrDiscard(_ id: Int) -> Bool { item(id).map { !$0.isEditing } ?? false }

    /// Cards that "save all" / "discard all" act on, newest first; editing cards are skipped (F-012 DEC-2).
    public var batchIDs: [Int] { items.filter { !$0.isEditing }.map(\.id) }
}

/// Texts for a stack holding screenshots and recordings (DEC-12). Without recordings they are
/// exactly the screenshot texts, so screenshot-only behaviour does not change.
public enum MixedCards {
    public struct QuitTexts: Equatable, Sendable {
        public let message: String
        public let informative: String
        public let buttons: [String]
    }

    public static func quitPrompt(shots: Int, clips: Int) -> QuitTexts? {
        quitPrompt(shots: shots, clips: clips, in: .module)
    }

    static func quitPrompt(shots: Int, clips: Int, in bundle: Bundle) -> QuitTexts? {
        let base = QuitPrompt.make(pending: max(shots, 1))!
        guard clips > 0 else {
            return shots > 0 ? QuitTexts(message: base.message, informative: base.informative, buttons: base.buttons) : nil
        }
        let informative = L10n.text(shots > 0 ? "recording.quit.informative.both" : "recording.quit.informative.clips", in: bundle)
        return QuitTexts(message: L10n.text("recording.quit.message", in: bundle, [counted(shots: shots, clips: clips, in: bundle)]),
                         informative: informative,
                         buttons: base.buttons)
    }

    /// `hasRecordings`: the batch included recording cards (saved or not).
    public static func batchSummary(savedShots: [URL], savedClips: [URL], unsaved: Int, hasRecordings: Bool,
                                    error: String?) -> HUDContent {
        batchSummary(savedShots: savedShots, savedClips: savedClips, unsaved: unsaved, hasRecordings: hasRecordings,
                     error: error, in: .module)
    }

    static func batchSummary(savedShots: [URL], savedClips: [URL], unsaved: Int, hasRecordings: Bool,
                             error: String?, in bundle: Bundle) -> HUDContent {
        guard hasRecordings else { return BatchSaveSummary.content(saved: savedShots, unsaved: unsaved, error: error) }
        let saved = counted(shots: savedShots.count, clips: savedClips.count, in: bundle)
        guard let error else {
            return HUDContent(kind: .success, message: L10n.text("recording.saved", in: bundle, [saved]),
                              thumbnailURL: savedShots.first)
        }
        let message = saved.isEmpty
            ? L10n.text("recording.saveFailed", in: bundle, [unsaved])
            : L10n.text("recording.partial", in: bundle, [saved, unsaved])
        return HUDContent(kind: .failure, message: message, detail: error)
    }

    /// "2 張截圖、1 段錄影", leaving out a kind with none.
    private static func counted(shots: Int, clips: Int, in bundle: Bundle) -> String {
        [shots > 0 ? L10n.plural("recording.count.screenshots", shots, in: bundle) : nil,
         clips > 0 ? L10n.plural("recording.count.clips", clips, in: bundle) : nil]
            .compactMap { $0 }.joined(separator: L10n.text("recording.count.joiner", in: bundle))
    }
}
