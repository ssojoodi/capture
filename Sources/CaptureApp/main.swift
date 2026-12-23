import AppKit
import CaptureCore

// Handle explicit CLI commands before creating NSApplication or starting agent control.
private func runCommand(_ args: [String]) -> Int32 {
    let usage = "Usage: Capture validate FILE.capture | Capture render FILE.capture -o OUTPUT.png [--force]"
    func fail(_ message: String, code: Int32 = 1) -> Int32 {
        FileHandle.standardError.write(Data(("Capture: " + message + "\n").utf8))
        return code
    }
    if args == ["--help"] { print(usage); return 0 }
    let force = args.count == 5 && args.last == "--force"
    guard (args.first == "validate" && args.count == 2) ||
          (args.first == "render" && (args.count == 4 || force) && args[2] == "-o") else {
        return fail(usage, code: 2)
    }
    do {
        let input = URL(fileURLWithPath: args[1])
        if args[0] == "validate" {
            let package = try CapturePackage(reading: input)
            print("Valid Capture v1, \(package.width) × \(package.height), \(package.document.annotations.count) annotations")
            return 0
        }
        let output = URL(fileURLWithPath: args[3]).standardizedFileURL
        guard output.pathExtension.lowercased() == "png",
              output.deletingLastPathComponent().resolvingSymlinksInPath().pathExtension != "capture" else {
            return fail("Choose a PNG destination outside a .capture package.")
        }
        let state = AnnotationDocumentState()
        _ = try EditableDocument.open(input, in: state)
        guard let png = state.imageData() else { return fail("Could not render this document.") }
        if !force && FileManager.default.fileExists(atPath: output.path) {
            return fail("Output exists. Use --force to replace it.")
        }
        try png.write(to: output, options: force ? .atomic : .withoutOverwriting)
        return 0
    } catch let error as DecodingError {
        return fail("Invalid document.json. \(error)")
    } catch {
        return fail(error.localizedDescription)
    }
}

if let verb = CommandLine.arguments.dropFirst().first,
   !verb.hasPrefix("-") || (verb.hasPrefix("--") && verb != "--agent-background") {
    exit(runCommand(Array(CommandLine.arguments.dropFirst())))
}

let app = NSApplication.shared
app.appearance = NSAppearance(named: .aqua)
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.mainMenu = AppMenu.makeMenu()
app.run()
