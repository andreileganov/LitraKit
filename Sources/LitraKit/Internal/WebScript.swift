//
//  WebScript.swift
//  LitraKit
//

import Foundation

/// JavaScript LitraKit runs inside web content. Installed once per document at start.
///
/// - Tracks the last touch point in viewport coordinates (`touchstart` + `touchmove`), so
///   the lookup uses exactly where the finger was released — no native↔web coordinate
///   conversion, which differs between a bare `WKWebView` and readers like Readium.
/// - `lookup()` finds the word and its sentence under that point. Pages often disable
///   text selection (`user-select: none`), and WebKit's `caretRangeFromPoint` can miss
///   text then, so selection is unlocked for the duration of the hit test and the page's
///   own inline value is restored right after.
/// - The found word is wrapped in a `span.litra-kit-word` with an underline; earlier
///   underlines stay on the page.
/// - `locate` / `sentenceAround` are pure functions, unit-tested in JavaScriptCore.
enum WebScript {
    static let source = #"""
    (function () {
      if (window.__litraKit) { return; }

      var lastTouch = null;
      function track(e) {
        if (e.touches && e.touches.length === 1) {
          lastTouch = { x: e.touches[0].clientX, y: e.touches[0].clientY };
        }
      }
      document.addEventListener('touchstart', track, { passive: true, capture: true });
      document.addEventListener('touchmove', track, { passive: true, capture: true });

      var hasSegmenter = typeof Intl !== 'undefined' && typeof Intl.Segmenter === 'function';
      var wordChar = /[\p{L}\p{M}\p{N}'’\-]/u;

      // Word that contains text[offset] → { start, end, word } or null.
      function locate(text, offset) {
        if (offset < 0 || offset >= text.length) { return null; }
        if (hasSegmenter) {
          var segments = new Intl.Segmenter(undefined, { granularity: 'word' }).segment(text);
          var seg = segments.containing(offset);
          if (!seg || !seg.isWordLike) { return null; }
          return { start: seg.index, end: seg.index + seg.segment.length, word: seg.segment };
        }
        if (!wordChar.test(text[offset])) { return null; }
        var start = offset, end = offset;
        while (start > 0 && wordChar.test(text[start - 1])) { start--; }
        while (end < text.length && wordChar.test(text[end])) { end++; }
        var word = text.substring(start, end).replace(/^['’\-]+|['’\-]+$/g, '');
        if (!word) { return null; }
        start = text.indexOf(word, start);
        return { start: start, end: start + word.length, word: word };
      }

      // Sentence of `block` that contains block[index], trimmed.
      function sentenceAround(block, index) {
        if (hasSegmenter) {
          var seg = new Intl.Segmenter(undefined, { granularity: 'sentence' }).segment(block).containing(index);
          if (seg) { return seg.segment.trim(); }
        }
        var start = index, end = index;
        while (start > 0 && !/[.!?\n]/.test(block[start - 1])) { start--; }
        while (end < block.length && !/[.!?\n]/.test(block[end])) { end++; }
        return block.substring(start, Math.min(end + 1, block.length)).trim();
      }

      function caretRangeUnlocked(x, y) {
        var style = document.body.style;
        var props = ['-webkit-user-select', 'user-select'];
        var saved = props.map(function (p) {
          return { name: p, value: style.getPropertyValue(p), priority: style.getPropertyPriority(p) };
        });
        props.forEach(function (p) { style.setProperty(p, 'text', 'important'); });
        var range = document.caretRangeFromPoint(x, y);
        saved.forEach(function (s) {
          if (s.value) { style.setProperty(s.name, s.value, s.priority); }
          else { style.removeProperty(s.name); }
        });
        return range;
      }

      function blockOf(node) {
        var el = node.parentElement;
        while (el && el !== document.body && getComputedStyle(el).display.indexOf('inline') === 0) {
          el = el.parentElement;
        }
        return el || document.body;
      }

      function lookup(underlineColor) {
        var pt = lastTouch;
        if (!pt) { return null; }
        var caret = caretRangeUnlocked(pt.x, pt.y);
        if (!caret || caret.startContainer.nodeType !== Node.TEXT_NODE) { return null; }

        var node = caret.startContainer;
        var text = node.textContent;
        var found = locate(text, caret.startOffset) || locate(text, caret.startOffset - 1);
        if (!found) { return null; }

        var wordRange = document.createRange();
        wordRange.setStart(node, found.start);
        wordRange.setEnd(node, found.end);

        // Finger on empty space next to a word must not pick that word.
        var rects = wordRange.getClientRects();
        var hit = false;
        for (var i = 0; i < rects.length; i++) {
          var r = rects[i];
          if (pt.x >= r.left - 4 && pt.x <= r.right + 4 && pt.y >= r.top - 4 && pt.y <= r.bottom + 4) { hit = true; }
        }
        if (!hit) { return null; }

        var block = blockOf(node);
        var before = document.createRange();
        before.selectNodeContents(block);
        before.setEnd(node, found.start);
        var sentence = sentenceAround(block.textContent, before.toString().length);

        try {
          var span = document.createElement('span');
          span.className = 'litra-kit-word';
          span.style.textDecoration = 'underline';
          span.style.textDecorationColor = underlineColor;
          span.style.textUnderlineOffset = '3px';
          span.style.textDecorationThickness = '2px';
          wordRange.surroundContents(span);
        } catch (e) {}

        return JSON.stringify({ word: found.word, sentence: sentence });
      }

      function clearUnderlines() {
        var spans = document.querySelectorAll('span.litra-kit-word');
        for (var i = 0; i < spans.length; i++) {
          var span = spans[i];
          var parent = span.parentNode;
          while (span.firstChild) { parent.insertBefore(span.firstChild, span); }
          parent.removeChild(span);
          parent.normalize();
        }
      }

      window.__litraKit = { lookup: lookup, clearUnderlines: clearUnderlines,
                            locate: locate, sentenceAround: sentenceAround };
    })();
    """#
}
