import Foundation
import UIKit

/// Acesso serializado ao motor do MuseScore. Todas as chamadas ao motor passam por aqui,
/// uma de cada vez, fora da thread principal.
actor EngineSession {
    private let bridge = MuseScoreRenderCoreBridge()
    private var session: MSRRenderSession?

    struct RenderedPage: Identifiable {
        let id: Int
        let image: UIImage
    }

    var pageCount: Int { session?.totalPageCount ?? 0 }
    var isOpen: Bool { session != nil }

    func open(url: URL) throws -> Int {
        let s = try bridge.openSession(at: url)
        session = s
        return s.totalPageCount
    }

    func close() { session = nil }

    func renderPages(dpi: Int) throws -> [RenderedPage] {
        guard let s = session else { return [] }
        var count: Int = s.totalPageCount
        _ = try? s.refreshTotalPageCount(&count)
        var result: [RenderedPage] = []
        for i in 0..<count {
            let page = try s.renderPage(index: i, dpi: dpi)
            if let img = UIImage(data: page.imageData) {
                result.append(RenderedPage(id: i, image: img))
            }
        }
        return result
    }

    /// Executa uma edição e devolve o novo estado (seleção, desfazer/refazer, modo nota).
    func edit(_ body: (MSRRenderSession) throws -> MSREditState?) throws -> MSREditState? {
        guard let s = session else { return nil }
        return try body(s)
    }

    func save(to url: URL) throws {
        guard let s = session else { return }
        try s.save(to: url)
    }

    func mixedAudio(soundFont: String) throws -> MSRPlaybackAudioData? {
        guard let s = session else { return nil }
        return try s.playbackMixedAudioData(soundFontPath: soundFont,
                                            startTimeSeconds: 0,
                                            durationSeconds: 0,
                                            metronomeEnabled: false,
                                            partMixSettings: [:])
    }
}
