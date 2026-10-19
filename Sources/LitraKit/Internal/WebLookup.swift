//
//  WebLookup.swift
//  LitraKit
//

import UIKit

/// Swift side of `WebScript.lookup()`: parses its JSON and formats colors for CSS.
enum WebLookup {
    struct Found: Equatable {
        let word: String
        let sentence: String
    }

    /// `lookup()` returns a JSON string `{word, sentence}`, or null when nothing was hit.
    static func parse(_ result: Any?) -> Found? {
        guard let json = result as? String,
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let word = object["word"] as? String, !word.isEmpty else { return nil }
        let sentence = (object["sentence"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? word
        return Found(word: word, sentence: sentence)
    }

    /// `rgba(r, g, b, a)` for a resolved UIColor.
    static func cssColor(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func channel(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return "rgba(\(channel(r)), \(channel(g)), \(channel(b)), \(String(format: "%.2f", a)))"
    }
}
