import AppKit
import Foundation
import SShotCore

struct URLSessionUpdateClient: UpdateCheckClient {
    func fetchLatestRelease(from url: URL) async throws -> (statusCode: Int, data: Data) {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 10

        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("S-Shot/\(AppVersion.displayString())", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (http.statusCode, data)
    }
}

/// Handles user-initiated update checks (FR-77); zero background traffic.
@MainActor
final class UpdateCheckController {
    private var checking = false
    private let checker = UpdateChecker()
    private let client: any UpdateCheckClient
    var onCheckingChange: ((Bool) -> Void)?

    init(client: any UpdateCheckClient = URLSessionUpdateClient()) {
        self.client = client
    }

    func checkForUpdates() {
        guard !checking else { return }
        checking = true
        onCheckingChange?(true)

        let current = AppVersion.current() ?? SemanticVersion(major: 0, minor: 0, patch: 0)
        let checker = self.checker
        let client = self.client

        Task { @MainActor [weak self] in
            let outcome = await checker.check(currentVersion: current, client: client)
            guard let self else { return }
            defer {
                self.checking = false
                self.onCheckingChange?(false)
            }
            self.present(outcome)
        }
    }

    private func present(_ outcome: UpdateCheckOutcome) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        switch outcome {
        case .updateAvailable(let current, let latest):
            alert.messageText = L10n.tr("update.available.title")
            alert.informativeText = L10n.tr("update.available.body", latest.version.description, current.description)
            alert.addButton(withTitle: L10n.tr("update.available.download"))
            alert.addButton(withTitle: L10n.tr("update.available.later"))
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(latest.htmlURL)
            }

        case .upToDate(let current, _):
            alert.messageText = L10n.tr("update.upToDate.title")
            alert.informativeText = L10n.tr("update.upToDate.body", current.description)
            alert.addButton(withTitle: L10n.tr("update.ok"))
            alert.runModal()

        case .failed(let error):
            alert.messageText = L10n.tr("update.failed.title")
            alert.informativeText = Self.errorMessage(for: error)
            alert.addButton(withTitle: L10n.tr("update.close"))
            alert.addButton(withTitle: L10n.tr("update.openReleases"))
            if alert.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.open(checker.releasesPageURL)
            }
        }
    }

    private static func errorMessage(for error: UpdateCheckError) -> String {
        switch error {
        case .noReleases:
            L10n.tr("update.failed.noReleases")
        case .rateLimited:
            L10n.tr("update.failed.rateLimited")
        case .httpStatus(let code):
            L10n.tr("update.failed.httpStatus", code)
        case .invalidResponse:
            L10n.tr("update.failed.invalidResponse")
        case .untrustedURL:
            L10n.tr("update.failed.untrustedURL")
        case .network(let detail):
            L10n.tr("update.failed.network", detail)
        }
    }
}
