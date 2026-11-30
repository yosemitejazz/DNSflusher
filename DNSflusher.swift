import SwiftUI
import AppKit
import os

// MARK: - Logging

/// Writes to ~/Library/Logs/DNSflusher/DNSflusher.log (and the system log, subsystem com.dnsflusher.app).
enum Log {
    static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/DNSflusher", isDirectory: true)
    static let file = directory.appendingPathComponent("DNSflusher.log")

    private static let queue = DispatchQueue(label: "com.dnsflusher.log")
    private static let systemLog = Logger(subsystem: "com.dnsflusher.app", category: "app")
    private static let formatter = ISO8601DateFormatter()
    private static let maxBytes = 512 * 1024

    static func write(_ message: String) {
        systemLog.notice("\(message, privacy: .public)")
        let line = "\(formatter.string(from: Date())) \(message)\n"
        queue.sync {
            let fm = FileManager.default
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)

            if let attrs = try? fm.attributesOfItem(atPath: file.path),
               let size = attrs[.size] as? Int, size > maxBytes {
                let old = directory.appendingPathComponent("DNSflusher.old.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: file, to: old)
            }
            if !fm.fileExists(atPath: file.path) {
                fm.createFile(atPath: file.path, contents: nil)
            }
            if let handle = try? FileHandle(forWritingTo: file) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            }
        }
    }

    static func revealInFinder() {
        if !FileManager.default.fileExists(atPath: file.path) { write("Log opened (file was empty)") }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if arch(arm64)
        let arch = "arm64 (Apple Silicon)"
        #else
        let arch = "x86_64 (Intel)"
        #endif
        Log.write("---- DNSflusher started ----")
        Log.write("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString), arch: \(arch)")
        Log.write("App path: \(Bundle.main.bundlePath)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        Log.write("DNSflusher quit")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct DNSflusherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        // No tabs, ever.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    var body: some Scene {
        // A single window (not a WindowGroup), so there is no "New Window" / tabs.
        Window("DNSflusher", id: "main") {
            ContentView()
                .frame(width: 360, height: 420)
                .background(WindowLocker())
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .windowSize) {}
        }
    }
}

/// Locks the window: fixed size, no maximize/zoom, no full screen, no tabs, no tiling.
final class LockView: NSView {
    private var observers: [NSObjectProtocol] = []
    private let fixedSize = NSSize(width: 360, height: 420)

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window = window else { return }
        lock(window)
        window.center()

        let center = NotificationCenter.default
        observers.forEach { center.removeObserver($0) }
        observers = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResizeNotification,
            NSWindow.didExitFullScreenNotification
        ].map { name in
            center.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                if let w = note.object as? NSWindow { self?.lock(w) }
            }
        }
    }

    private func lock(_ window: NSWindow) {
        window.styleMask.remove(.resizable)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.collectionBehavior.remove(.fullScreenPrimary)
        window.collectionBehavior.insert(.fullScreenNone)
        window.collectionBehavior.insert(.fullScreenDisallowsTiling)
        window.tabbingMode = .disallowed
        window.contentMinSize = fixedSize
        window.contentMaxSize = fixedSize
        if window.contentLayoutRect.size != fixedSize {
            window.setContentSize(fixedSize)
        }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }
}

struct WindowLocker: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { LockView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - Flush

enum FlushResult {
    case success
    case cancelled
    case failure(String)
}

/// Runs the flush commands as administrator through the standard macOS admin prompt.
func performDNSFlush() -> FlushResult {
    Log.write("Flush requested")

    let command = "/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder"
    let source = "do shell script \"\(command)\" with administrator privileges"
    Log.write("Running as administrator: \(command)")

    guard let script = NSAppleScript(source: source) else {
        Log.write("ERROR: could not create the AppleScript")
        return .failure("Could not prepare the flush command.")
    }

    var errorInfo: NSDictionary?
    let output = script.executeAndReturnError(&errorInfo)

    if let errorInfo = errorInfo {
        let code = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
        let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "Unknown error."
        Log.write("Command failed. code=\(code) message=\(message)")
        Log.write("Full error info: \(errorInfo)")
        if code == -128 {
            Log.write("Result: cancelled by the user")
            return .cancelled
        }
        return .failure(message)
    }

    let text = output.stringValue ?? ""
    Log.write("Command output: \(text.isEmpty ? "(none)" : text)")
    Log.write("Result: success")
    return .success
}

// MARK: - UI

enum FlushState: Equatable {
    case idle
    case running
    case success
    case failure(String)
}

struct ContentView: View {
    @State private var state: FlushState = .idle

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 128, height: 128)

            Text("DNSflusher")
                .font(.title)
                .bold()

            Text("Press Flush to clear all the cache on your DNS.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal, 24)

            Button(action: flush) {
                if state == .running {
                    ProgressView().scaleEffect(0.6)
                } else {
                    Text("Flush")
                }
            }
            .frame(width: 120)
            .keyboardShortcut(.defaultAction)
            .disabled(state == .running)

            statusView
                .frame(height: 64, alignment: .top)
        }
        .padding()
    }

    @ViewBuilder
    private var statusView: some View {
        switch state {
        case .success:
            Text("DNS cache flushed successfully.")
                .foregroundColor(.green)
        case .failure(let message):
            VStack(spacing: 6) {
                Text(message)
                    .foregroundColor(.red)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Button("Show Log") { Log.revealInFinder() }
                    .buttonStyle(.link)
                    .font(.footnote)
            }
        default:
            Text("")
        }
    }

    private func flush() {
        state = .running
        DispatchQueue.global(qos: .userInitiated).async {
            let result = performDNSFlush()
            DispatchQueue.main.async {
                switch result {
                case .success:
                    state = .success
                case .cancelled:
                    state = .failure("Cancelled. Nothing was flushed.")
                case .failure(let message):
                    state = .failure(message)
                }
            }
        }
    }
}
