import AppKit
import CaptureCore
#if canImport(CaptureAutomation)
import CaptureAutomation
#endif

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var settingsWindow: NSWindow?
    @objc func showSettings(_ sender: Any?) {
        if let settingsWindow { settingsWindow.makeKeyAndOrderFront(nil); return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 390, height: 130), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        let label = NSTextField(labelWithString: "Resize magnification")
        label.frame = NSRect(x: 24, y: 80, width: 190, height: 24)
        let popup = NSPopUpButton(frame: NSRect(x: 230, y: 76, width: 130, height: 28))
        for value in [4, 6, 8, 12, 16] {
            popup.addItem(withTitle: value == 4 ? "4× (default)" : "\(value)×")
            popup.lastItem?.tag = value
        }
        let stored = UserDefaults.standard.integer(forKey: "Capture.resizeMagnification")
        popup.selectItem(withTag: [4, 6, 8, 12, 16].contains(stored) ? stored : 4)
        popup.target = self
        popup.action = #selector(changeMagnification(_:))
        let hint = NSTextField(wrappingLabelWithString: "Hold Command while resizing to magnify the handle.")
        hint.frame = NSRect(x: 24, y: 22, width: 340, height: 40)
        for view in [label, popup, hint] { window.contentView?.addSubview(view) }
        settingsWindow = window
        window.center()
        window.makeKeyAndOrderFront(nil)
    }
    @objc private func changeMagnification(_ sender: NSPopUpButton) {
        UserDefaults.standard.set(sender.selectedTag(), forKey: "Capture.resizeMagnification")
    }
    private let updates = UpdateController()
    private let agentServer: AgentServer
    private let agentDefaults: UserDefaults
    init(agentDefaults: UserDefaults = .standard, agentSocketIdentity: String = Bundle.main.bundlePath) {
        self.agentDefaults = agentDefaults
        agentServer = AgentServer(appPath: agentSocketIdentity)
        super.init()
    }
    private var agentStatus = "Agent control off"
    private var agentEnabled: Bool { agentDefaults.bool(forKey: "agentControl.enabled") }
    private var sessions: [String: AgentDocument] = [:]
    private var windowControllers: [MainWindowController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        agentServer.handle = { [weak self] request in self?.handleAgentRequest(request) ?? AgentError("unavailable", "Capture is closing.").response }
        agentServer.connectionChanged = { [weak self] count in
            guard let self else { return }
            self.agentStatus = self.agentEnabled ? "Agent connections: \(count)" : "Agent control off"
        }
        if agentEnabled { startAgentServer() }
        if agentEnabled && CommandLine.arguments.contains("--agent-background") { return }
        if windowControllers.isEmpty { newDocument(nil) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag && windowControllers.isEmpty { newDocument(nil) }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) { updates.applicationDidBecomeActive() }
    func applicationDidResignActive(_ notification: Notification) { updates.applicationDidResignActive() }
    @objc func checkForUpdates(_ sender: Any?) { updates.checkForUpdates(sender) }
    @objc func toggleAutomaticChecks(_ sender: Any?) { updates.toggleAutomaticChecks(sender) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleAgentControl(_:)) { item.state = agentEnabled ? .on : .off; return true }
        if item.action == #selector(showAgentStatus(_:)) { item.title = agentStatus; return false }
        return updates.validateMenuItem(item)
    }
    @objc func showAgentStatus(_ sender: Any?) {}
    @objc func toggleAgentControl(_ sender: Any?) {
        agentDefaults.set(!agentEnabled, forKey: "agentControl.enabled")
        if agentEnabled { startAgentServer() } else { agentServer.stop(); sessions.removeAll(); agentStatus = "Agent control off" }
    }
    private func startAgentServer() {
        do { try agentServer.start(); agentStatus = "Agent connections: 0" }
        catch { agentStatus = "Agent control unavailable: " + error.localizedDescription }
    }
    @objc func copyMCPConfiguration(_ sender: Any?) {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/capture-mcp").path
        let config: [String: Any] = ["mcpServers": ["capture": ["command": helper, "args": [] as [String]]]]
        guard let data = try? JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys]), let text = String(data: data, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
    }
    func handleAgentRequest(_ request: [String: Any]) -> [String: Any] {
        guard agentEnabled else { return AgentError("access_disabled", "Enable Capture → Allow Agent Control.").response }
        do {
            guard let method = request["method"] as? String, let arguments = request["arguments"] as? [String: Any] else { throw AgentError("invalid_request", "Expected method and arguments.") }
            try AgentTools.validate(method, arguments: arguments)
            if method == "list_documents" {
                return ["documents": windowControllers.map { controller -> [String: Any] in
                    var value = controller.agentDocument.summary(busy: controller.agentBusy)
                    value["title"] = controller.window?.title ?? "Capture"
                    return value
                } + sessions.values.map { $0.summary(busy: false) }]
            }
            if method == "create_document" || method == "open_document" || method == "compare_images" || method == "redact_region" {
                guard sessions.count < 16 else { throw AgentError("limit_exceeded", "Close a windowless session first.") }
                let session: AgentDocument
                if method == "redact_region" {
                    let id = arguments["documentID"] as! String
                    let controller = windowControllers.first { $0.agentDocument.id == id }
                    guard let source = sessions[id] ?? controller?.agentDocument else {
                        throw AgentError("document_not_found", "Inspect the source document first.")
                    }
                    guard controller?.agentBusy != true else { throw AgentError("document_busy", "Finish editing first.") }
                    session = try source.redactedCopy(arguments)
                } else if method == "compare_images" {
                    let before = try AgentDocument.fileURL(arguments["beforePath"] as! String)
                    let after = try AgentDocument.fileURL(arguments["afterPath"] as! String)
                    session = try AgentDocument.windowless(state: LocalImage.compare(before, after).makeState())
                } else {
                    session = try AgentDocument.windowless(path: arguments["path"] as! String, package: method == "open_document")
                }
                sessions[session.id] = session
                return session.inspect()
            }
            if let id = arguments["documentID"] as? String, let session = sessions[id] {
                let result = try session.perform(method, arguments)
                if method == "close_document" { sessions.removeValue(forKey: id) }
                return result
            }
            if method == "save_document" || method == "close_document" {
                throw AgentError("document_not_found", "Expected a windowless session ID.")
            }
            if method == "open_image" {
                guard NSApp.modalWindow == nil else { throw AgentError("document_busy", "Dismiss the active dialog first.") }
                let path = arguments["path"] as! String
                let image = try AgentDocument.image(at: path)
                let controller = MainWindowController()
                controller.agentLoad(image, url: try AgentDocument.fileURL(path))
                controller.onWindowClosed = { [weak self] closed in self?.windowControllers.removeAll { $0 === closed } }
                windowControllers.append(controller)
                controller.window?.orderFront(nil)
                return controller.agentDocument.inspect()
            }
            guard let id = arguments["documentID"] as? String, let controller = windowControllers.first(where: { $0.agentDocument.id == id }) else { throw AgentError("document_not_found", "List documents to obtain a current document ID.") }
            return try controller.agentPerform(method, arguments: arguments)
        } catch EditableError.size { return AgentError("limit_exceeded", EditableError.size.localizedDescription).response }
        catch let error as AgentError { return error.response }
        catch { return AgentError("operation_failed", error.localizedDescription).response }
    }
    func applicationWillTerminate(_ notification: Notification) { agentServer.stop() }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.pathExtension == "capture" {
            newDocument(nil)
            _ = windowControllers.last?.openDroppedFile(url)
        }
    }

    @objc func newDocument(_ sender: Any?) { showDocument() }

    @discardableResult
    func showDocument(comparison: ImageComparison? = nil) -> MainWindowController {
        showDocument(state: comparison?.makeState() ?? AnnotationDocumentState(), kind: comparison == nil ? nil : .comparison)
    }

    @discardableResult
    func showDocument(state: AnnotationDocumentState, kind: MainWindowController.CopyKind?) -> MainWindowController {
        let previousWindow = NSApp.keyWindow ?? windowControllers.last?.window
        let screen = previousWindow?.screen ?? NSScreen.main
        let controller = MainWindowController(state: state, screen: screen)
        controller.onWindowClosed = { [weak self] closedController in
            self?.windowControllers.removeAll { $0 === closedController }
        }
        windowControllers.append(controller)
        if let previousWindow {
            let topLeft = NSPoint(x: previousWindow.frame.minX + 24, y: previousWindow.frame.maxY - 24)
            controller.window?.cascadeTopLeft(from: topLeft)
            if let window = controller.window, let visibleFrame = screen?.visibleFrame {
                window.setFrame(window.frame.fitted(inside: visibleFrame), display: false)
            }
        }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        if let kind { controller.prepareCopy(kind) }
        return controller
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        sessions.isEmpty && !PNGShareSession.hasActiveSessions
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let pending = windowControllers.filter { $0.prepareForQuit() }
        for (index, controller) in pending.enumerated() {
            switch controller.confirmChanges(remainingAtQuit: pending.count - index) {
            case .proceed: continue
            case .discardAll: return .terminateNow
            case .cancel: return .terminateCancel
            }
        }
        return .terminateNow
    }
}
