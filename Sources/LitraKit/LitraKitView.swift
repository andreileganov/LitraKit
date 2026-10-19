//
//  LitraKitView.swift
//  LitraKit
//

import SwiftUI
import UIKit
import WebKit

/// Adds word lookup on long press to your `UITextView` or web content.
///
/// Press and hold → a loupe shows the text under your finger. Release on a word → the
/// word is underlined, your `translator` is asked for a translation, and the result is
/// shown in a strip at the top: the translated sentence with the word centered.
/// LitraKit doesn't lay out, paginate or style the text — that stays with your view.
///
/// ```swift
/// let litra = LitraKitView(textView: myTextView)   // or LitraKitView(webContent: webView)
/// litra.translator = MyTranslator()
/// litra.delegate = self
/// ```
public final class LitraKitView: UIView {
    /// JavaScript web content needs at document start. Added automatically for a
    /// `WKWebView`; inject it yourself for other web readers (see `LitraWebContent`).
    public static var webUserScript: String { WebScript.source }

    /// The wrapped text view, when created with `init(textView:)`.
    public let textView: UITextView?

    /// The wrapped web content, when created with `init(webContent:)`.
    public let webContent: LitraWebContent?

    /// Asked for a translation each time a word is selected. Held strongly.
    public var translator: LitraTranslating?

    public weak var delegate: LitraKitDelegate?

    public var configuration: LitraKitConfiguration {
        didSet { applyConfiguration() }
    }

    /// The most recently selected word, if any.
    public private(set) var selectedWord: String?

    /// Whether the translation strip is on screen.
    public var isShowingTranslation: Bool { strip.state != nil }

    /// Turn word lookup off and on, for example while your own text selection is active.
    public var isLookupEnabled: Bool {
        get { longPress.isEnabled }
        set { longPress.isEnabled = newValue }
    }

    private let strip = StripModel()
    private lazy var stripHost = UIHostingController(rootView: SentenceTranslationStripHost(model: strip))
    private let stripBackground = StripBackgroundView()
    private let loupe = LoupeView()
    private let underline = UnderlineLayer()
    private let requests = TranslationRequestController()
    private lazy var longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
    private var selectedRange: NSRange?
    private var holdTimer: DispatchWorkItem?
    private var heldTooLong = false

    /// Wraps a `UITextView`. A tap on the text hides the strip.
    public init(textView: UITextView, configuration: LitraKitConfiguration = LitraKitConfiguration()) {
        self.textView = textView
        self.webContent = nil
        self.configuration = configuration
        super.init(frame: .zero)
        setUp(contentView: textView)
    }

    /// Wraps web content. Taps stay with your app (page turns, menus); call
    /// `dismissTranslation()` when a tap should hide the strip.
    public init(webContent: LitraWebContent, configuration: LitraKitConfiguration = LitraKitConfiguration()) {
        self.textView = nil
        self.webContent = webContent
        self.configuration = configuration
        super.init(frame: .zero)
        setUp(contentView: webContent.hostView)
        if let webView = webContent as? WKWebView {
            webView.configuration.userContentController.addUserScript(
                WKUserScript(source: WebScript.source, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            )
            webView.evaluateJavaScript(WebScript.source)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Public

    /// Hides the strip and cancels a pending translation. Underlines stay.
    public func dismissTranslation() {
        requests.cancel()
        setStripState(nil)
    }

    /// Shows your own text in the strip (for example, the result of an app action).
    /// It stays until `dismissTranslation()` or the next lookup.
    public func showMessage(_ text: String) {
        requests.cancel()
        setStripState(.loaded(word: text, translation: text, sentenceTranslation: nil, translatedWord: nil))
    }

    /// Shows the loading spinner in the strip, for a long-running app action.
    public func showProgress() {
        requests.cancel()
        setStripState(.loading(word: ""))
    }

    /// Removes the underlines, hides the strip and cancels a pending translation.
    public func clearSelection() {
        dismissTranslation()
        selectedWord = nil
        selectedRange = nil
        refreshUnderline()
        if let webContent {
            Task { _ = try? await webContent.runJavaScript("window.__litraKit && window.__litraKit.clearUnderlines()") }
        }
    }

    // MARK: - Setup

    private var contentView: UIView { textView ?? webContent!.hostView }

    private func setUp(contentView: UIView) {
        contentView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentView)
        if let textView {
            textView.layer.addSublayer(underline)
        }

        // Covers the content behind the strip, from the very top (behind the status bar)
        // down to the strip, so scrolled text never shows through.
        stripBackground.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stripBackground)

        let stripView = stripHost.view!
        stripView.backgroundColor = .clear
        stripView.isUserInteractionEnabled = false
        stripView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stripView)

        addSubview(loupe)

        NSLayoutConstraint.activate([
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentView.bottomAnchor.constraint(equalTo: bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stripView.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            stripView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stripView.trailingAnchor.constraint(equalTo: trailingAnchor),
            // Row height (30) + top padding (4) from SentenceTranslationStrip.
            stripView.heightAnchor.constraint(equalToConstant: 34),
            stripBackground.topAnchor.constraint(equalTo: topAnchor),
            stripBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
            stripBackground.trailingAnchor.constraint(equalTo: trailingAnchor),
            stripBackground.bottomAnchor.constraint(
                equalTo: stripView.bottomAnchor, constant: StripBackgroundView.fadeHeight
            ),
        ])

        longPress.delegate = self
        contentView.addGestureRecognizer(longPress)

        if let textView {
            // Like Litra's reader: a tap anywhere dismisses the strip.
            tap.cancelsTouchesInView = false
            tap.require(toFail: longPress)
            textView.addGestureRecognizer(tap)
        }

        applyConfiguration()
    }

    private func applyConfiguration() {
        longPress.minimumPressDuration = configuration.minimumPressDuration
        strip.accent = Color(configuration.stripHighlightColor ?? configuration.underlineColor)
        loupe.bounds = CGRect(origin: .zero, size: configuration.loupeSize)
        refreshUnderline()
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        // Line breaks may move after a size change; redraw under the same characters.
        refreshUnderline()
        stripBackground.color = configuration.stripBackgroundColor
            ?? textView?.backgroundColor
            ?? .systemBackground
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshUnderline()
    }

    /// Every strip change goes through here so the background fades together with the
    /// strip (same duration and curve Litra's reader uses for the strip).
    private func setStripState(_ state: StripState?) {
        strip.state = state
        let visible = state != nil
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            self.stripBackground.alpha = visible ? 1 : 0
        }
    }

    private func refreshUnderline() {
        guard let textView else { return }
        underline.update(
            range: selectedRange,
            in: textView,
            color: configuration.underlineColor,
            thickness: configuration.underlineThickness
        )
    }

    // MARK: - Gesture

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        let point = gesture.location(in: contentView)

        switch gesture.state {
        case .began:
            heldTooLong = false
            scheduleHoldLimit()
            if webContent != nil {
                // Idempotent; covers documents the host forgot to inject the script into.
                runWeb(WebScript.source)
            }
            if configuration.showsLoupe {
                loupe.begin(snapshot: snapshotContent(), magnification: configuration.loupeMagnification)
                moveLoupe(to: point)
            }
        case .changed:
            if configuration.showsLoupe, !heldTooLong { moveLoupe(to: point) }
        case .ended:
            cancelHoldLimit()
            loupe.end()
            guard !heldTooLong else { return }
            lookUpWord(at: point)
        default:
            cancelHoldLimit()
            loupe.end()
        }
    }

    private func scheduleHoldLimit() {
        cancelHoldLimit()
        guard let maximum = configuration.maximumPressDuration else { return }
        // The gesture begins after `minimumPressDuration`; the limit counts from touch-down.
        let delay = max(0, maximum - configuration.minimumPressDuration)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.heldTooLong = true
            self.loupe.end()
            let point = self.longPress.location(in: self)
            self.delegate?.litraKit(self, didHoldBeyondMaximumAt: point)
        }
        holdTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelHoldLimit() {
        holdTimer?.cancel()
        holdTimer = nil
    }

    /// One image of what the content shows right now; the loupe pans across it.
    private func snapshotContent() -> UIImage {
        let size = contentView.bounds.size
        return UIGraphicsImageRenderer(size: size).image { _ in
            contentView.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
    }

    private func moveLoupe(to point: CGPoint) {
        // Like the system loupe: follow the finger horizontally, but keep the line under
        // the finger vertically centered so the text never sits at the bubble's edge.
        // (Text views only — web line geometry isn't available synchronously.)
        var focusY = point.y
        if let textView, let position = textView.closestPosition(to: point) {
            let caret = textView.caretRect(for: position)
            if caret.height > 0, abs(caret.midY - point.y) < caret.height * 1.5 {
                focusY = caret.midY
            }
        }
        // Snapshot coordinates = visible part of the content view.
        let pointInSnapshot = CGPoint(
            x: point.x - contentView.bounds.minX,
            y: focusY - contentView.bounds.minY
        )
        loupe.focus(on: pointInSnapshot)

        let finger = contentView.convert(point, to: self)
        let size = configuration.loupeSize
        var center = CGPoint(x: finger.x, y: finger.y - configuration.loupeVerticalOffset - size.height / 2)
        center.x = min(max(center.x, size.width / 2 + 4), bounds.width - size.width / 2 - 4)
        if center.y - size.height / 2 < safeAreaInsets.top {
            // No room above the finger — show it below instead.
            center.y = finger.y + configuration.loupeVerticalOffset + size.height / 2
        }
        loupe.center = center
    }

    /// Text views only. Web content: taps belong to the host.
    @objc private func handleTap() {
        guard strip.state != nil else { return }
        dismissTranslation()
    }

    // MARK: - Word lookup

    private func lookUpWord(at point: CGPoint) {
        if textView != nil {
            if let found = locateWordInText(at: point) {
                selectedRange = found.wordRange
                refreshUnderline()
                select(word: found.word, sentence: found.sentence)
            }
        } else {
            lookUpWordInWeb()
        }
    }

    private func locateWordInText(at point: CGPoint) -> LocatedWord? {
        guard let textView, let text = textView.text, !text.isEmpty,
              let position = textView.closestPosition(to: point) else { return nil }
        let offset = textView.offset(from: textView.beginningOfDocument, to: position)

        // `closestPosition` lands between characters; try the character on each side.
        for index in [offset, offset - 1] {
            if let found = WordLocator.word(at: index, in: text), isPoint(point, inside: found.wordRange, of: textView) {
                return found
            }
        }
        return nil
    }

    /// Guards against picking the nearest word when the finger is on empty space.
    private func isPoint(_ point: CGPoint, inside range: NSRange, of textView: UITextView) -> Bool {
        guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
              let end = textView.position(from: start, offset: range.length),
              let textRange = textView.textRange(from: start, to: end) else { return false }
        return textView.selectionRects(for: textRange).contains { rect in
            rect.rect.insetBy(dx: -4, dy: -4).contains(point)
        }
    }

    private func lookUpWordInWeb() {
        guard let webContent else { return }
        let color = WebLookup.cssColor(configuration.underlineColor.resolvedColor(with: traitCollection))
        Task { [weak self] in
            let result = try? await webContent.runJavaScript(
                "window.__litraKit ? window.__litraKit.lookup('\(color)') : null"
            )
            guard let self, let found = WebLookup.parse(result) else { return }
            self.select(word: found.word, sentence: found.sentence)
        }
    }

    private func runWeb(_ script: String) {
        guard let webContent else { return }
        Task { _ = try? await webContent.runJavaScript(script) }
    }

    private func select(word: String, sentence: String) {
        selectedWord = word
        UISelectionFeedbackGenerator().selectionChanged()

        delegate?.litraKit(self, didSelect: word, in: sentence)

        guard let translator else {
            dismissTranslation()
            return
        }

        setStripState(.loading(word: word))
        requests.request(word: word, sentence: sentence, translator: translator) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .success(let translation):
                self.setStripState(.loaded(
                    word: word,
                    translation: translation.translation,
                    sentenceTranslation: translation.sentenceTranslation,
                    translatedWord: translation.translatedWord
                ))
                self.delegate?.litraKit(self, didTranslate: word, in: sentence, translation: translation)
            case .failure(let error):
                self.setStripState(.error(word: word, message: error.localizedDescription))
                self.delegate?.litraKit(self, didFailToTranslate: word, error: error)
            }
        }
    }
}

// MARK: - UIGestureRecognizerDelegate

extension LitraKitView: UIGestureRecognizerDelegate {
    /// Web content: WebKit's own recognizers stay "possible" while a finger rests, and an
    /// exclusive press would wait for them until touch-up — no loupe, no hold limit. Run
    /// alongside them, as Litra's reader does. Text views don't need it.
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        webContent != nil
    }

    /// Scrolling/paging and the content's own long presses (selection, system loupe) wait
    /// until our press fails, so a held finger means "look up", never "turn the page".
    /// Asked dynamically, so it also covers web views a reader creates later.
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === longPress,
              other is UIPanGestureRecognizer || other is UILongPressGestureRecognizer,
              let otherView = other.view, otherView.isDescendant(of: contentView) else { return false }
        return true
    }
}
