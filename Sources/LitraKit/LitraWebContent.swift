//
//  LitraWebContent.swift
//  LitraKit
//

import UIKit
import WebKit

/// Web content LitraKit can attach to: a `WKWebView`, or a reader built on web views
/// (for example Readium's EPUB navigator), which doesn't expose its web views directly.
///
/// `WKWebView` already conforms. For other readers, conform a small adapter and make
/// sure `LitraKitView.webUserScript` is injected into every document at document start
/// (Readium: in `navigator(_:setupUserScripts:)`).
@MainActor
public protocol LitraWebContent: AnyObject {
    /// The view the user touches and sees. LitraKit attaches its gesture to it and
    /// takes the loupe snapshot from it.
    var hostView: UIView { get }

    /// Runs `script` in the document currently on screen and returns its result.
    func runJavaScript(_ script: String) async throws -> Any?
}

extension WKWebView: LitraWebContent {
    public var hostView: UIView { self }

    public func runJavaScript(_ script: String) async throws -> Any? {
        // The async `evaluateJavaScript` traps when the script returns null/undefined,
        // so bridge the completion-handler version instead.
        try await withCheckedThrowingContinuation { continuation in
            evaluateJavaScript(script) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: result)
                }
            }
        }
    }
}
