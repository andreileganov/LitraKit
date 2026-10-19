import SwiftUI
import UIKit
import WebKit
import LitraKit

/// Web content: a WKWebView paginated into columns (like Readium) with text selection
/// disabled (like Litra), plus a long-hold hand-off after 1 s.
final class WebReaderViewController: UIViewController, LitraKitDelegate {
    private let translator = MockTranslator()
    private let logLabel = UILabel()
    private var litra: LitraKitView!

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let webView = WKWebView()
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.isPagingEnabled = true
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.loadHTMLString(Self.html, baseURL: nil)

        var config = LitraKitConfiguration()
        config.maximumPressDuration = 1.0
        litra = LitraKitView(webContent: webView, configuration: config)
        litra.translator = translator
        litra.delegate = self
        litra.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(litra)

        // Taps belong to the app with web content: here a tap hides the strip.
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        webView.addGestureRecognizer(tap)

        logLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        logLabel.textColor = .secondaryLabel
        logLabel.numberOfLines = 2
        logLabel.backgroundColor = .secondarySystemBackground
        logLabel.text = " delegate: —"
        logLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logLabel)

        NSLayoutConstraint.activate([
            litra.topAnchor.constraint(equalTo: view.topAnchor),
            litra.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            litra.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            litra.bottomAnchor.constraint(equalTo: logLabel.topAnchor),
            logLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            logLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            logLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            logLabel.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    @objc private func tapped() {
        if litra.isShowingTranslation { litra.dismissTranslation() }
    }

    func litraKit(_ view: LitraKitView, didSelect word: String, in sentence: String) {
        log("didSelect \(word) | \(sentence)")
    }

    func litraKit(_ view: LitraKitView, didTranslate word: String, in sentence: String, translation: LitraTranslation) {
        log("didTranslate \(word) → \(translation.translation) | \(translation.sentenceTranslation ?? "—")")
    }

    func litraKit(_ view: LitraKitView, didFailToTranslate word: String, error: Error) {
        log("didFail \(word): \(error.localizedDescription)")
    }

    func litraKit(_ view: LitraKitView, didHoldBeyondMaximumAt point: CGPoint) {
        log("didHoldBeyondMaximum at \(Int(point.x)),\(Int(point.y))")
        view.showMessage("Долгое удержание — тут приложение делает своё")
    }

    private func log(_ message: String) {
        print("[LitraKitDemo] \(message)")
        logLabel.text = " " + message
    }

    /// Three screen-wide pages side by side; the scroll view pages between them.
    private static var html: String {
        let paragraphs = sampleText.components(separatedBy: "\n\n").map { "<p>\($0)</p>" }
        let pages = [
            paragraphs[0...1].joined(),
            paragraphs[2...3].joined(),
            paragraphs[4...].joined() + paragraphs[0]
        ]
        return """
        <!doctype html>
        <html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
          :root { color-scheme: light dark; }
          html, body { margin: 0; height: 100%; overflow-y: hidden; }
          body {
            -webkit-user-select: none !important; user-select: none !important;
            -webkit-touch-callout: none;
            font: 20px Georgia, serif; line-height: 1.5;
            display: flex; width: \(pages.count * 100)vw;
          }
          .page { flex: 0 0 100vw; box-sizing: border-box; padding: 80px 24px 40px; }
          p { margin: 0 0 0.8em; }
        </style></head>
        <body>\(pages.map { "<div class=\"page\">\($0)</div>" }.joined())</body></html>
        """
    }
}

struct WebDemo: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> WebReaderViewController { WebReaderViewController() }
    func updateUIViewController(_ controller: WebReaderViewController, context: Context) {}
}
