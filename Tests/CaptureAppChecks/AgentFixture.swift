import AppKit
import CaptureCore

/// Runs a real app delegate/server with isolated preferences, never enabling the installed app.
@main
enum AgentFixture {
    /// Drive the same selection and drag path a reviewer uses, with no global input events.
    static func review(_ folder: URL, revise: Bool) throws {
        let state = AnnotationDocumentState()
        let controller = MainWindowController(state: state)
        controller.showWindow(nil)
        let window = controller.window!
        window.layoutIfNeeded()
        precondition(controller.openDroppedFile(folder.appendingPathComponent("toolbar.capture")))
        if revise {
            let canvas = window.contentView!.subviews.compactMap { $0 as? AnnotationCanvasView }.first!
            let step = state.annotations[1] as! StepAnnotation
            let center = step.center
            func event(_ type: NSEvent.EventType, dx: CGFloat) -> NSEvent {
                let p = canvas.viewPoint(forImagePoint: CGPoint(x: center.x + dx, y: center.y))
                return NSEvent.mouseEvent(with: type, location: canvas.convert(p, to: nil), modifierFlags: [],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            canvas.mouseDown(with: event(.leftMouseDown, dx: 0))
            canvas.mouseDragged(with: event(.leftMouseDragged, dx: 115))
            canvas.mouseUp(with: event(.leftMouseUp, dx: 115))
            precondition(abs(step.center.x - 465) < 0.01)
            controller.save(nil)
        } else {
            try state.imageData()!.write(to: folder.appendingPathComponent("native.png"))
        }
        controller.close()
    }

    static func main() {
        // A temporary app bundle exercises Launch Services without touching installed Capture.
        let bundledFolder = Bundle.main.object(forInfoDictionaryKey: "CaptureFixtureFolder") as? String
        let folder = URL(fileURLWithPath: bundledFolder ?? CommandLine.arguments[1])
        let identity = bundledFolder == nil ? folder.path : Bundle.main.bundlePath
        if bundledFolder != nil {
            let counter = folder.appendingPathComponent("launches")
            let count = (try? String(contentsOf: counter, encoding: .utf8)).flatMap(Int.init) ?? 0
            try! String(count + 1).write(to: counter, atomically: true, encoding: .utf8)
            try! String(getpid()).write(to: folder.appendingPathComponent("pid"), atomically: true, encoding: .utf8)
        }
        let suite = "Capture.AgentFixture." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(true, forKey: "agentControl.enabled")
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.appearance = NSAppearance(named: .aqua)
        let delegate = AppDelegate(agentDefaults: defaults, agentSocketIdentity: identity)
        app.delegate = delegate
        app.mainMenu = AppMenu.makeMenu()
        let cg = CGContext(data: nil, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        cg.setFillColor(NSColor.white.cgColor); cg.fill(CGRect(x: 20, y: 20, width: 600, height: 360))
        cg.setFillColor(NSColor.systemBlue.cgColor); cg.fill(CGRect(x: 80, y: 100, width: 220, height: 100))
        let png = NSBitmapImageRep(cgImage: cg.makeImage()!).representation(using: .png, properties: [:])!
        try! png.write(to: folder.appendingPathComponent("input.png"))
        cg.setFillColor(NSColor.systemOrange.cgColor)
        cg.fill(CGRect(x: 0, y: 0, width: 640, height: 400))
        let replacement = NSBitmapImageRep(cgImage: cg.makeImage()!).representation(using: .png, properties: [:])!
        try! replacement.write(to: folder.appendingPathComponent("replacement.png"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            try! Data(AgentWire.directory(for: identity).utf8).write(to: folder.appendingPathComponent("ready"))
        }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            let control = folder.appendingPathComponent("control.json")
            guard let data = try? Data(contentsOf: control), let value = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return }
            try? FileManager.default.removeItem(at: control)
            let controllers = app.windows.compactMap { $0.windowController as? MainWindowController }
            let controller = controllers.first { $0.agentDocument.id == value["documentID"] }
            switch value["action"] {
            case "review", "render": try! review(folder, revise: value["action"] == "review")
            case "toggle": delegate.toggleAgentControl(nil)
            case "user_edit": controller?.agentDocument.state.addAnnotation(RectangleAnnotation(bounds: CGRect(x: 5, y: 5, width: 10, height: 10)))
            case "busy": if let window = controller?.window { window.beginSheet(NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 80), styleMask: [.titled], backing: .buffered, defer: false)) }
            case "resume": if let window = controller?.window, let sheet = window.attachedSheet { window.endSheet(sheet) }
            case "quit":
                defaults.removePersistentDomain(forName: suite)
                delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
                exit(0)
            default: break
            }
            try! Data("ok".utf8).write(to: folder.appendingPathComponent("ack"))
        }
        _ = timer
        app.run()
    }
}
