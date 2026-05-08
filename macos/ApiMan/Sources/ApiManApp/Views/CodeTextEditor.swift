import AppKit
import STTextView
import SwiftUI

enum PlainTextInputDefaults {
    static func configure() {
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: "NSAutomaticQuoteSubstitutionEnabled")
        defaults.set(false, forKey: "NSAutomaticDashSubstitutionEnabled")
        defaults.set(false, forKey: "NSAutomaticTextReplacementEnabled")
        defaults.set(false, forKey: "NSAutomaticSpellingCorrectionEnabled")
        defaults.set(false, forKey: "NSAutomaticPeriodSubstitutionEnabled")
        defaults.set(false, forKey: "NSAutomaticCapitalizationEnabled")
    }
}

struct CodeTextEditor: NSViewRepresentable {
    @Binding var text: String
    var isEditable = true
    var font: NSFont = .monospacedSystemFont(ofSize: 12, weight: .regular)
    var accessibilityLabel = "Code editor"

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = CodeEditorScrollView()
        let textView = STTextView()

        scrollView.documentView = textView
        scrollView.codeTextView = textView
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true

        textView.textDelegate = context.coordinator
        textView.text = text
        textView.isHorizontallyResizable = true
        textView.highlightSelectedLine = false
        textView.showsLineNumbers = false
        textView.backgroundColor = .clear
        applyPlainTextStyle(to: textView, isEditable: isEditable, font: font, accessibilityLabel: accessibilityLabel)
        configurePlainTextInput(textView)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? STTextView else {
            return
        }

        context.coordinator.text = $text
        if textView.text != text {
            textView.text = text
        }
        applyPlainTextStyle(to: textView, isEditable: isEditable, font: font, accessibilityLabel: accessibilityLabel)
        configurePlainTextInput(textView)
    }

    final class Coordinator: NSObject, STTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textViewDidChangeText(_ notification: Notification) {
            guard let textView = notification.object as? STTextView else {
                return
            }
            text.wrappedValue = textView.text ?? ""
        }
    }
}

private final class CodeEditorScrollView: NSScrollView {
    weak var codeTextView: STTextView?

    override func layout() {
        super.layout()
        syncDocumentMinimumSize()
    }

    override func mouseDown(with event: NSEvent) {
        let locationInClipView = contentView.convert(event.locationInWindow, from: nil)
        if let codeTextView, !codeTextView.frame.contains(locationInClipView) {
            window?.makeFirstResponder(codeTextView)
            return
        }
        super.mouseDown(with: event)
    }

    private func syncDocumentMinimumSize() {
        guard let codeTextView else {
            return
        }

        let visibleSize = contentView.bounds.size
        var frame = codeTextView.frame
        let targetWidth = max(frame.width, visibleSize.width)
        let targetHeight = max(frame.height, visibleSize.height)

        guard targetWidth != frame.width || targetHeight != frame.height else {
            return
        }

        frame.size = NSSize(width: targetWidth, height: targetHeight)
        codeTextView.frame = frame
    }
}

private func configurePlainTextInput(_ textView: STTextView) {
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticTextReplacementEnabled = false
    textView.isAutomaticSpellingCorrectionEnabled = false
    textView.isAutomaticTextCompletionEnabled = false
    textView.isContinuousSpellCheckingEnabled = false
    textView.isGrammarCheckingEnabled = false
}

@MainActor
private func applyPlainTextStyle(
    to textView: STTextView,
    isEditable: Bool,
    font: NSFont,
    accessibilityLabel: String
) {
    let foreground = isEditable
        ? NSColor(calibratedRed: 0.10, green: 0.09, blue: 0.07, alpha: 1)
        : NSColor(calibratedRed: 0.46, green: 0.43, blue: 0.38, alpha: 1)

    textView.font = font
    textView.isEditable = isEditable
    textView.isSelectable = true
    textView.textColor = foreground
    textView.insertionPointColor = foreground
    textView.backgroundColor = .clear
    textView.typingAttributes = [
        .font: font,
        .foregroundColor: foreground
    ]
    textView.setAccessibilityLabel(accessibilityLabel)
}
