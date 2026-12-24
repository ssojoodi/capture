import AppKit
import CaptureCore

final class PresentationSheet: NSObject {
    enum Action { case copy, export, share }
    private let state: AnnotationDocumentState
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 584, height: 494),
                                styleMask: [.titled], backing: .buffered, defer: false)
    private let preview = NSImageView()
    private let dimensions = NSTextField(labelWithString: "")
    private let layout = NSSegmentedControl(labels: ["Fit", "16:9", "1:1"], trackingMode: .selectOne, target: nil, action: nil)
    private let background = NSSegmentedControl(labels: ["Match", "Light", "Dark"], trackingMode: .selectOne, target: nil, action: nil)
    private let density = NSSegmentedControl(labels: ["1×", "2×"], trackingMode: .selectOne, target: nil, action: nil)
    private var outputs = [NSButton]()
    private var presentation: Presentation?
    private var result: (Action, Data)?

    init(state: AnnotationDocumentState) {
        self.state = state
        super.init()
        panel.title = "Presentation"
        panel.appearance = NSAppearance(named: .aqua)
        panel.isReleasedWhenClosed = false
        let view = panel.contentView!
        preview.frame = NSRect(x: 22, y: 193, width: 540, height: 282)
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.setAccessibilityLabel("Presentation preview")
        view.addSubview(preview)
        dimensions.frame = NSRect(x: 16, y: 165, width: 552, height: 20)
        dimensions.alignment = .center
        dimensions.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        view.addSubview(dimensions)
        for (control, title, x, width) in [(layout, "Layout", 22, 170), (background, "Background", 208, 228),
                                           (density, "Output", 452, 110)] {
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.frame = NSRect(x: x + 2, y: 128, width: width, height: 18)
            view.addSubview(label)
            control.frame = NSRect(x: x, y: 93, width: width, height: 30)
            control.setAccessibilityLabel(title)
            control.selectedSegment = 0
            control.target = self
            control.action = #selector(refresh)
            view.addSubview(control)
        }
        let divider = NSBox(frame: NSRect(x: 22, y: 70, width: 540, height: 1))
        divider.boxType = .separator
        view.addSubview(divider)
        for (title, x, action) in [("Cancel", 22, #selector(cancel)), ("Share…", 222, #selector(share)),
                                   ("Export…", 338, #selector(exportPNG)), ("Copy PNG", 454, #selector(copyPNG))] {
            let button = NSButton(title: title, target: self, action: action)
            button.frame = NSRect(x: x, y: 16, width: 108, height: 36)
            if action == #selector(cancel) { button.keyEquivalent = "\u{1b}" } else { outputs.append(button) }
            if action == #selector(copyPNG) { button.keyEquivalent = "\r" }
            view.addSubview(button)
        }
        refresh()
    }

    func begin(on window: NSWindow, completion: @escaping (Action, Data) -> Void) {
        window.beginSheet(panel) { [self] _ in
            if let result { completion(result.0, result.1) }
        }
    }

    @objc private func refresh() {
        do {
            let style = try Presentation(bounds: state.cropRect ?? state.canvasBounds,
                layout: Presentation.Layout(rawValue: layout.selectedSegment) ?? .fit,
                background: Presentation.Background(rawValue: background.selectedSegment) ?? .matched,
                retina: density.selectedSegment == 1)
            let image = try style.render(state, preview: true)
            preview.image = NSImage(cgImage: image, size: style.size)
            dimensions.textColor = .secondaryLabelColor
            dimensions.stringValue = "\(Int(style.size.width)) × \(Int(style.size.height)) px  ·  PNG"
            presentation = style
        } catch {
            presentation = nil
            preview.image = nil
            dimensions.textColor = .systemRed
            dimensions.stringValue = "Cannot render this size. Try Fit at 1× or crop the image."
        }
        for button in outputs { button.isEnabled = presentation != nil }
    }

    @objc private func cancel() { panel.sheetParent?.endSheet(panel) }
    @objc private func copyPNG() { finish(.copy) }
    @objc private func exportPNG() { finish(.export) }
    @objc private func share() { finish(.share) }

    private func finish(_ action: Action) {
        guard let presentation else { return }
        do {
            result = (action, try presentation.png(state))
            panel.sheetParent?.endSheet(panel)
        } catch {
            dimensions.textColor = .systemRed
            dimensions.stringValue = "Couldn’t render the PNG. Try a smaller size."
        }
    }
}
