// MiniKeys: keyboard shortcuts for the whole Mac + a black overview with search (⌘ + Enter)
// in the same black and white design as MiniDock and MiniBar.
import AppKit
import ApplicationServices
import Carbon

let kSyntheticTag: Int64 = 0x4D4B5953 // "MKYS"
let paletteLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 5)

// MARK: - What a shortcut is

struct NewWindowKey { let key: CGKeyCode; let shift: Bool }

enum ShortcutKind {
    case open(AppShortcut)
    case symbol(char: String)
    case system(action: () -> Void)
    case passive // such as ⌘C / ⌘V in the overview
}

struct ShortcutEntry {
    let title: String           // sorted by this name
    let subtitle: String        // kind / description
    let keycaps: [String]       // such as ["⌘", "K"] or ["⌘", "V", "S"] or ["⌥", "2"]
    let searchTags: String      // more words for the search
    let badgeText: String?      // such as "@" for signs
    let iconPath: String?       // path to an .app or a .png
    let sfIcon: String?         // SF Symbol for system actions
    let kind: ShortcutKind
}

// MARK: - Starting apps (the same logic as in MiniDock)

func mainInstances(_ bundleID: String) -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { !$0.isTerminated && $0.activationPolicy == .regular }
}

func axStandardWindows(pid: pid_t) -> [AXUIElement] {
    guard AXIsProcessTrusted() else { return [] }
    let ax = AXUIElementCreateApplication(pid)
    var val: CFTypeRef?
    guard AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &val) == .success,
          let list = val as? [AXUIElement] else { return [] }
    return list.filter { w in
        var r: CFTypeRef?, sr: CFTypeRef?
        AXUIElementCopyAttributeValue(w, kAXRoleAttribute as CFString, &r)
        AXUIElementCopyAttributeValue(w, kAXSubroleAttribute as CFString, &sr)
        let role = r as? String
        let sub = sr as? String
        return role == (kAXWindowRole as String) && (sub == nil || sub == (kAXStandardWindowSubrole as String))
    }
}

func emitSyntheticShortcut(keyCode: CGKeyCode, shift: Bool) {
    let src = CGEventSource(stateID: .privateState)
    var flags: CGEventFlags = .maskCommand
    if shift { flags.insert(.maskShift) }
    for down in [true, false] {
        guard let ev = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: down) else { continue }
        ev.flags = flags
        ev.setIntegerValueField(.eventSourceUserData, value: kSyntheticTag)
        ev.post(tap: .cghidEventTap)
    }
}

func runOpenApp(_ path: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = ["-a", path]
    try? p.run()
}

func hasAnyCGWindow(pid: pid_t) -> Bool {
    guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return false
    }
    return list.contains { w in
        let owner = w[kCGWindowOwnerPID as String] as? Int32
        let layer = w[kCGWindowLayer as String] as? Int ?? -1
        let bounds = w[kCGWindowBounds as String] as? [String: Any]
        let width = bounds?["Width"] as? Double ?? 0
        let height = bounds?["Height"] as? Double ?? 0
        return owner == pid && layer == 0 && width > 120 && height > 100
    }
}

func launchOrFocusApp(path: String, isFinder: Bool = false, newWindow: NewWindowKey? = nil) {
    let bid = Bundle(path: path)?.bundleIdentifier
    let running = bid.flatMap { mainInstances($0).first }

    // 1. The app is not running → start it with /usr/bin/open -a
    guard let app = running else {
        runOpenApp(path)
        return
    }

    // 2. Look for windows on ALL desktops (CGWindowList sees windows in other Spaces and in full screen too)
    let winsOnCurrentSpace = axStandardWindows(pid: app.processIdentifier)
    if !winsOnCurrentSpace.isEmpty {
        let allMinimized = winsOnCurrentSpace.allSatisfy { w in
            var m: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &m)
            return (m as? Bool) == true
        }
        if allMinimized, let first = winsOnCurrentSpace.first {
            AXUIElementSetAttributeValue(first, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(first, kAXRaiseAction as CFString)
        }
        runOpenApp(path)
        app.activate()
        return
    }

    if hasAnyCGWindow(pid: app.processIdentifier) {
        // There is a window on another desktop or in full screen → only switch to it, NEVER send ⌘N
        runOpenApp(path)
        app.activate()
        return
    }

    // 3. The app has NO window on any desktop (closed with ⌘W)
    runOpenApp(path)
    app.activate()

    if isFinder {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.15) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "tell application \"Finder\" to if (count of windows) = 0 then make new Finder window"]
            try? p.run()
        }
        return
    }

    if let nw = newWindow {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            if !hasAnyCGWindow(pid: app.processIdentifier) {
                app.activate()
                emitSyntheticShortcut(keyCode: nw.key, shift: nw.shift)
            }
        }
    }
}

func openURL(_ address: String, browser: String) {
    guard let url = URL(string: address) else { return }
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = true
    NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: browser), configuration: cfg)
}

// MARK: - Typing Unicode signs and sending shortcuts

func emitUnicode(_ text: String) {
    let utf16 = Array(text.utf16)
    guard !utf16.isEmpty else { return }
    let src = CGEventSource(stateID: .privateState)
    for down in [true, false] {
        guard let ev = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { continue }
        ev.flags = []
        ev.setIntegerValueField(.eventSourceUserData, value: kSyntheticTag)
        utf16.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                ev.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: base)
            }
        }
        ev.post(tap: .cghidEventTap)
    }
}

func emitSyntheticCmdKey(_ keyCode: CGKeyCode) {
    guard let front = NSWorkspace.shared.frontmostApplication else { return }
    let pid = front.processIdentifier
    let src = CGEventSource(stateID: .privateState)
    for down in [true, false] {
        guard let ev = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: down) else { continue }
        ev.flags = .maskCommand
        ev.setIntegerValueField(.eventSourceUserData, value: kSyntheticTag)
        ev.postToPid(pid)
    }
}

// MARK: - All the shortcuts

let optionSymbolMap: [CGKeyCode: (char: String, name: String, keycap: String, tags: String)] = [
    0x12: ("!", "Exclamation (!)", "1", "exclamation bang vykricnik !"),
    0x13: ("@", "At Sign (@)", "2", "at email zavinac @"),
    0x14: ("#", "Hashtag (#)", "3", "hashtag hash sharp number mrizka #"),
    0x15: ("$", "Dollar ($)", "4", "dollar money dolar $"),
    0x17: ("~", "Tilde (~)", "5", "tilde home vlnovka ~"),
    0x16: ("^", "Caret (^)", "6", "caret power hat striska ^"),
    0x1A: ("&", "Ampersand (&)", "7", "ampersand and &"),
    0x1C: ("*", "Asterisk (*)", "8", "asterisk star multiply hvezdicka *"),
    0x19: ("{", "Left Brace ({)", "9", "left open curly brace bracket slozena zavorka {"),
    0x1D: ("}", "Right Brace (})", "0", "right close curly brace bracket slozena zavorka }"),
    0x32: ("%", "Percent (%)", "`", "percent modulo procento %"),
    0x0A: ("%", "Percent (%)", "`", "percent modulo procento %"),
    0x1B: ("_", "Underscore (_)", "-", "underscore podtrzitko _"),
    0x18: ("+", "Plus (+)", "=", "plus add +"),
    0x21: ("[", "Left Bracket ([)", "[", "left open square bracket hranata zavorka u ú ["),
    0x1E: ("]", "Right Bracket (])", "]", "right close square bracket hranata zavorka ) ]"),
    0x2A: ("|", "Pipe (|)", "\\", "pipe vertical bar or svislitko |"),
    0x29: (";", "Semicolon (;)", ";", "semicolon strednik u ů ;"),
    0x27: ("'", "Single Quote (')", "'", "single quote apostrophe apostrof § '"),
    0x2B: ("<", "Less Than (<)", ",", "less than angle bracket mensi <"),
    0x2F: (">", "Greater Than (>)", ".", "greater than angle bracket vetsi >"),
    0x2C: ("?", "Question Mark (?)", "/", "question mark otaznik ?"),
]

/// Shortcuts for apps. On the first start MiniKeys writes only a skeleton into the file; an AI changes it there and the change shows by itself.
let configPath = NSHomeDirectory() + "/.config/minikeys/shortcuts.json"

let defaultShortcuts = """
[
  { "keys": "1", "name": "Finder",   "app": "/System/Library/CoreServices/Finder.app" },
  { "keys": "2", "name": "Apps",     "app": "/System/Applications/Apps.app" },
  { "keys": "0", "name": "Settings", "app": "/System/Applications/System Settings.app" }
]

"""

/// Places of the keys on the keyboard; the same for Czech and English.
let keyCodes: [String: CGKeyCode] = [
    "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17, "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19, "0": 0x1D,
    "A": 0x00, "B": 0x0B, "D": 0x02, "E": 0x0E, "F": 0x03, "G": 0x05, "H": 0x04, "I": 0x22, "J": 0x26, "K": 0x28,
    "M": 0x2E, "O": 0x1F, "P": 0x23, "Q": 0x0C, "R": 0x0F, "T": 0x11, "U": 0x20, "W": 0x0D, "X": 0x07, "Y": 0x10, "Z": 0x06,
]   // C, L, N, S and V are missing on purpose: MiniKeys uses them itself

struct AppShortcut {
    let keys: String
    let name: String
    let target: String      // path to an app, or an address
    let browser: String?    // for addresses: what to open them in
    let icon: String?
    let newWindow: NewWindowKey?

    /// The app without which the shortcut has nothing to open.
    var needs: String { browser ?? target }
    var available: Bool { FileManager.default.fileExists(atPath: needs) }

    func open() {
        if let browser { openURL(target, browser: browser); return }
        launchOrFocusApp(path: target, isFinder: target.hasSuffix("/Finder.app"), newWindow: newWindow)
    }

    var entry: ShortcutEntry {
        ShortcutEntry(
            title: name, subtitle: browser == nil ? "App" : "Web App",
            keycaps: ["⌘"] + keys.map { String($0) },
            searchTags: name.lowercased(), badgeText: nil,
            iconPath: icon ?? needs, sfIcon: nil,
            kind: .open(self)
        )
    }
}

/// Text for an AI: the person copies it and adds what to change.
let promptForAI = #"""
Change my MiniKeys, keyboard shortcuts for the Mac. They are in ~/.config/minikeys/shortcuts.json, a JSON list.
- An app: { "keys": "1", "name": "Finder", "app": "/System/Library/CoreServices/Finder.app", "newWindow": "cmd+N" }. newWindow is "cmd+N" or "cmd+shift+N", whichever the app uses for a new window; leave it out if it has none.
- A website: { "keys": "7", "name": "Wikipedia", "url": "https://wikipedia.org", "browser": "/Applications/Safari.app", "icon": "~/Pictures/w.png" }. icon can be left out.
- keys is one digit or one letter, pressed with Command. C, L, N, S and V cannot be used. "VS" means Command with V and S together. No key can be there twice.
Read the file first and keep everything I do not mention. Check that each app exists on this Mac. The file must stay valid JSON without comments. MiniKeys reads it by itself after saving, so restart nothing. If you cannot open files on my Mac, ask me for the file and give me the whole new one.

What I want: 
"""#

func copyPromptForAI() {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(promptForAI, forType: .string)
}

func createConfigIfMissing() {
    guard !FileManager.default.fileExists(atPath: configPath) else { return }
    try? FileManager.default.createDirectory(atPath: (configPath as NSString).deletingLastPathComponent,
                                             withIntermediateDirectories: true)
    try? defaultShortcuts.write(toFile: configPath, atomically: true, encoding: .utf8)
}

func configDate() -> Date? {
    (try? FileManager.default.attributesOfItem(atPath: configPath))?[.modificationDate] as? Date
}

enum ConfigResult { case ok([AppShortcut]), wrong(String) }

func loadShortcuts() -> ConfigResult {
    guard let data = FileManager.default.contents(atPath: configPath),
          let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
        return .wrong("There is a mistake in the file, probably a comma or a quotation mark.")
    }
    var out: [AppShortcut] = []
    for d in list {
        func path(_ key: String) -> String? { (d[key] as? String).map { ($0 as NSString).expandingTildeInPath } }
        let name = d["name"] as? String ?? "?"
        let keys = (d["keys"] as? String ?? "").uppercased()
        guard keys == "VS" || keyCodes[keys] != nil else {
            return .wrong("“\(name)”: this key cannot be used. Use a digit or a letter, but not C, L, N, S or V.")
        }
        guard !out.contains(where: { $0.keys == keys }) else {
            return .wrong("“\(name)”: ⌘ \(keys) is there twice.")
        }
        var nw: NewWindowKey?
        switch (d["newWindow"] as? String)?.lowercased() {
        case "cmd+n": nw = NewWindowKey(key: 0x2D, shift: false)
        case "cmd+shift+n": nw = NewWindowKey(key: 0x2D, shift: true)
        default: break
        }
        if let app = path("app") {
            out.append(AppShortcut(keys: keys, name: name, target: app, browser: nil, icon: path("icon"), newWindow: nw))
        } else if let url = d["url"] as? String, let browser = path("browser") {
            out.append(AppShortcut(keys: keys, name: name, target: url, browser: browser, icon: path("icon"), newWindow: nil))
        } else {
            return .wrong("“\(name)” needs either “app”, or “url” and “browser”.")
        }
    }
    return .ok(out)
}

func buildAllShortcuts(_ apps: [AppShortcut], onTogglePalette: @escaping () -> Void, onToggleCaffeinate: @escaping () -> Void) -> [ShortcutEntry] {
    // What is not on this Mac is not shown in the overview
    var list = apps.filter(\.available).map(\.entry)
    list += [
        // System & Clipboard
        ShortcutEntry(
            title: "All Shortcuts", subtitle: "Searchable overview", keycaps: ["⌘", "↩"],
            searchTags: "all shortcuts overview search enter list", badgeText: nil,
            iconPath: nil, sfIcon: "command",
            kind: .system(action: onTogglePalette)
        ),
        ShortcutEntry(
            title: "Copy Prompt for AI", subtitle: "Let your AI change the shortcuts", keycaps: [],
            searchTags: "ai prompt edit change shortcuts upravit zkratky", badgeText: nil,
            iconPath: nil, sfIcon: "sparkles",
            kind: .system(action: {
                copyPromptForAI()
                BlackToast.show("Copied, paste it into your AI", symbol: "sparkles")
            })
        ),
        ShortcutEntry(
            title: "Caffeinate", subtitle: "Keep screen awake", keycaps: ["⌘", "L"],
            searchTags: "caffeinate awake sleep screen kava display", badgeText: nil,
            iconPath: nil, sfIcon: "cup.and.saucer.fill",
            kind: .system(action: onToggleCaffeinate)
        ),
        ShortcutEntry(
            title: "Copy", subtitle: "Clipboard", keycaps: ["⌘", "C"],
            searchTags: "copy clipboard kopirovat", badgeText: nil,
            iconPath: nil, sfIcon: "doc.on.doc",
            kind: .passive
        ),
        ShortcutEntry(
            title: "New Tab", subtitle: "Active app", keycaps: ["⌘", "N"],
            searchTags: "new tab novy tab karta", badgeText: nil,
            iconPath: nil, sfIcon: "plus.square",
            kind: .system(action: {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    emitSyntheticCmdKey(0x11)
                }
            })
        ),
        ShortcutEntry(
            title: "Paste", subtitle: "Clipboard", keycaps: ["⌘", "V"],
            searchTags: "paste clipboard vlozit", badgeText: nil,
            iconPath: nil, sfIcon: "doc.on.clipboard",
            kind: .passive
        ),
    ]

    // Symbols without Shift (deduplicate 0x0A/0x32 for %)
    var seenChars = Set<String>()
    for (_, info) in optionSymbolMap {
        if seenChars.contains(info.char) { continue }
        seenChars.insert(info.char)
        list.append(ShortcutEntry(
            title: info.name,
            subtitle: "Symbol (no Shift)",
            keycaps: ["⌥", info.keycap],
            searchTags: info.tags + " option symbol character no shift",
            badgeText: info.char,
            iconPath: nil,
            sfIcon: nil,
            kind: .symbol(char: info.char)
        ))
    }

    // Strict alphabetical sorting (English)
    let locale = Locale(identifier: "en_US")
    list.sort { $0.title.compare($1.title, options: [.caseInsensitive, .diacriticInsensitive], range: nil, locale: locale) == .orderedAscending }
    return list
}

// MARK: - Helper for SF Symbols

func sfSymbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .medium, color: NSColor = .white) -> NSImage? {
    let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else {
        return nil
    }
    let tinted = NSImage(size: img.size, flipped: false) { rect in
        img.draw(in: rect)
        color.set()
        rect.fill(using: .sourceAtop)
        return true
    }
    tinted.isTemplate = false
    return tinted
}

func normalizeForSearch(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "cs_CZ"))
}

// MARK: - Black overview of shortcuts (⌘ + Enter)

final class ShortcutRowCell: NSView {
    var entry: ShortcutEntry? { didSet { needsDisplay = true } }
    var isSelected = false { didSet { if isSelected != oldValue { needsDisplay = true } } }
    var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }
    var iconCache: NSImage?
    var onClick: (() -> Void)?
    var onHover: (() -> Void)?

    private static let titleFont = NSFont.systemFont(ofSize: 13.5, weight: .medium)
    private static let subFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)
    private static let keyFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    private static let badgeFont = NSFont.monospacedSystemFont(ofSize: 15, weight: .bold)

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let e = entry else { return }

        if isSelected || isHovered {
            NSColor(white: 1, alpha: isSelected ? 0.16 : 0.08).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 2), xRadius: 9, yRadius: 9).fill()
            if isSelected {
                NSColor(white: 1, alpha: 0.22).setStroke()
                let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 8.5, dy: 2.5), xRadius: 9, yRadius: 9)
                border.lineWidth = 1
                border.stroke()
            }
        }

        // Icon on the left, or a tile with the sign
        let iconRect = NSRect(x: 18, y: floor((bounds.height - 26) / 2), width: 26, height: 26)
        if let badge = e.badgeText {
            NSColor(white: 1, alpha: 0.10).setFill()
            let bp = NSBezierPath(roundedRect: iconRect, xRadius: 7, yRadius: 7)
            bp.fill()
            NSColor(white: 1, alpha: 0.22).setStroke()
            bp.lineWidth = 1
            bp.stroke()
            let attrs: [NSAttributedString.Key: Any] = [.font: Self.badgeFont, .foregroundColor: NSColor.white]
            let sz = (badge as NSString).size(withAttributes: attrs)
            (badge as NSString).draw(
                at: NSPoint(x: iconRect.midX - sz.width / 2, y: iconRect.midY - sz.height / 2 + 0.5),
                withAttributes: attrs
            )
        } else if let img = iconCache {
            img.draw(in: iconRect)
        } else if let sym = e.sfIcon, let img = sfSymbol(sym, size: 15, weight: .medium, color: .white) {
            NSColor(white: 1, alpha: 0.08).setFill()
            NSBezierPath(roundedRect: iconRect, xRadius: 7, yRadius: 7).fill()
            let sz = img.size
            img.draw(in: NSRect(x: iconRect.midX - sz.width / 2, y: iconRect.midY - sz.height / 2, width: sz.width, height: sz.height))
        }

        // The keys on the right (keycaps)
        var rightX = bounds.width - 18
        for cap in e.keycaps.reversed() {
            let capAttrs: [NSAttributedString.Key: Any] = [.font: Self.keyFont, .foregroundColor: NSColor.white]
            let tw = (cap as NSString).size(withAttributes: capAttrs).width
            let capW = max(24, ceil(tw) + 12)
            let capH: CGFloat = 22
            rightX -= capW
            let capRect = NSRect(x: rightX, y: floor((bounds.height - capH) / 2), width: capW, height: capH)
            let p = NSBezierPath(roundedRect: capRect, xRadius: 6, yRadius: 6)
            NSColor(white: 1, alpha: isSelected ? 0.18 : 0.10).setFill()
            p.fill()
            NSColor(white: 1, alpha: isSelected ? 0.34 : 0.22).setStroke()
            p.lineWidth = 1
            p.stroke()
            let sz = (cap as NSString).size(withAttributes: capAttrs)
            (cap as NSString).draw(
                at: NSPoint(x: capRect.midX - sz.width / 2, y: capRect.midY - sz.height / 2 + 0.5),
                withAttributes: capAttrs
            )
            rightX -= 5
        }

        // Name and subtitle
        let textX = iconRect.maxX + 12
        let textW = max(60, rightX - textX - 10)
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        (e.title as NSString).draw(
            in: NSRect(x: textX, y: bounds.midY - 1, width: textW, height: 18),
            withAttributes: [.font: Self.titleFont, .foregroundColor: NSColor.white, .paragraphStyle: para]
        )
        (e.subtitle as NSString).draw(
            in: NSRect(x: textX, y: bounds.midY - 16, width: textW, height: 15),
            withAttributes: [.font: Self.subFont, .foregroundColor: NSColor(white: 1, alpha: 0.48), .paragraphStyle: para]
        )
    }

    override func mouseEntered(with e: NSEvent) {
        isHovered = true
        onHover?()
    }
    override func mouseExited(with e: NSEvent) { isHovered = false }
    override func mouseDown(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) { onClick?() }
}

final class PaletteContainerView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        NSColor.black.setFill(); p.fill()
        NSColor(white: 1, alpha: 0.16).setStroke(); p.lineWidth = 1; p.stroke()

        // A soft line under the search box
        NSColor(white: 1, alpha: 0.14).setFill()
        NSRect(x: 14, y: bounds.height - 54, width: bounds.width - 28, height: 1).fill()

        // A soft line above the footer
        NSColor(white: 1, alpha: 0.12).setFill()
        NSRect(x: 14, y: 30, width: bounds.width - 28, height: 1).fill()
    }
}

final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

final class KeyPalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class ShortcutPaletteController: NSObject, NSTextFieldDelegate {
    let panel: KeyPalettePanel
    let searchField: NSTextField
    let countLabel: NSTextField
    let scrollView: NSScrollView
    let listDocView: FlippedDocumentView

    var allEntries: [ShortcutEntry] = []
    var activeEntries: [ShortcutEntry] = []
    var filtered: [ShortcutEntry] = []
    var rowViews: [ShortcutRowCell] = []
    var iconCache: [String: NSImage] = [:]
    var selectedIndex = 0
    var isVisible = false
    var currentMode: String = "shortcuts"
    var previousApp: NSRunningApplication?
    var monitors: [Any] = []

    private let panelW: CGFloat = 540
    private let panelH: CGFloat = 520
    private let rowH: CGFloat = 46

    override init() {
        let rect = NSRect(x: 0, y: 0, width: panelW, height: panelH)
        panel = KeyPalettePanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = paletteLevel
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let root = PaletteContainerView(frame: rect)
        panel.contentView = root

        // Magnifying glass at the top left
        let searchIcon = NSImageView(frame: NSRect(x: 18, y: panelH - 37, width: 18, height: 18))
        searchIcon.image = sfSymbol("magnifyingglass", size: 15, weight: .medium, color: NSColor(white: 1, alpha: 0.65))
        root.addSubview(searchIcon)

        // Search box
        searchField = NSTextField(frame: NSRect(x: 44, y: panelH - 40, width: panelW - 140, height: 24))
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = NSFont.systemFont(ofSize: 16, weight: .regular)
        searchField.textColor = .white
        searchField.placeholderAttributedString = NSAttributedString(
            string: "Search shortcuts, apps, or symbols…",
            attributes: [.foregroundColor: NSColor(white: 1, alpha: 0.38), .font: NSFont.systemFont(ofSize: 16)]
        )
        searchField.appearance = NSAppearance(named: .darkAqua)
        root.addSubview(searchField)

        // Count at the top right
        countLabel = NSTextField(labelWithString: "")
        countLabel.frame = NSRect(x: panelW - 102, y: panelH - 36, width: 84, height: 18)
        countLabel.alignment = .right
        countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        countLabel.textColor = NSColor(white: 1, alpha: 0.42)
        root.addSubview(countLabel)

        // Scrolling list of shortcuts
        scrollView = NSScrollView(frame: NSRect(x: 0, y: 32, width: panelW, height: panelH - 88))
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.appearance = NSAppearance(named: .darkAqua)
        listDocView = FlippedDocumentView(frame: NSRect(x: 0, y: 0, width: panelW, height: 100))
        scrollView.documentView = listDocView
        root.addSubview(scrollView)

        // Help at the bottom
        let footer = NSTextField(labelWithString: "↑↓ navigate    ↩ launch / insert    esc close")
        footer.frame = NSRect(x: 18, y: 7, width: panelW - 36, height: 16)
        footer.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        footer.textColor = NSColor(white: 1, alpha: 0.38)
        root.addSubview(footer)

        super.init()
        searchField.delegate = self
    }

    func setEntries(_ entries: [ShortcutEntry]) {
        allEntries = entries
        activeEntries = entries
        iconCache.removeAll()
        for e in entries {
            if let p = e.iconPath, iconCache[p] == nil {
                if p.hasSuffix(".png") {
                    if let img = NSImage(contentsOfFile: p) { iconCache[p] = img }
                    else if case .open(let a) = e.kind { iconCache[p] = NSWorkspace.shared.icon(forFile: a.needs) }
                } else {
                    iconCache[p] = NSWorkspace.shared.icon(forFile: p)
                }
            }
        }
        applyFilter("")
    }

    func toggle() {
        if isVisible && currentMode == "shortcuts" { hide() } else { showShortcuts() }
    }

    func toggleCustom(mode: String, placeholder: String, entries: [ShortcutEntry]) {
        if isVisible && currentMode == mode {
            hide()
            return
        }
        currentMode = mode
        activeEntries = entries
        searchField.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: NSColor(white: 1, alpha: 0.38), .font: NSFont.systemFont(ofSize: 16)]
        )
        showCurrent()
    }

    func showShortcuts() {
        currentMode = "shortcuts"
        activeEntries = allEntries
        searchField.placeholderAttributedString = NSAttributedString(
            string: "Search shortcuts, apps, or symbols…",
            attributes: [.foregroundColor: NSColor(white: 1, alpha: 0.38), .font: NSFont.systemFont(ofSize: 16)]
        )
        showCurrent()
    }

    private func showCurrent() {
        previousApp = NSWorkspace.shared.frontmostApplication
        isVisible = true
        searchField.stringValue = ""
        applyFilter("")

        // Centre it on the screen where the mouse is
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let sf = screen.frame
        let x = floor(sf.midX - panelW / 2)
        let y = floor(sf.midY - panelH / 2 + 40)
        panel.setFrameOrigin(NSPoint(x: x, y: y))

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)

        installMonitors()
    }

    func hide() {
        guard isVisible else { return }
        isVisible = false
        removeMonitors()
        panel.orderOut(nil)
    }

    private func installMonitors() {
        removeMonitors()
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            self?.hide()
        }) { monitors.append(g) }

        if let l = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] e in
            guard let self = self, self.isVisible else { return e }
            switch e.keyCode {
            case 53: // Esc
                self.hide()
                return nil
            case 125: // Down
                self.moveSelection(by: 1)
                return nil
            case 126: // Up
                self.moveSelection(by: -1)
                return nil
            case 36, 76: // Return / Enter
                if !e.modifierFlags.contains(.command) {
                    self.executeSelected()
                    return nil
                }
            default:
                break
            }
            return e
        }) { monitors.append(l) }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    func controlTextDidChange(_ obj: Notification) {
        applyFilter(searchField.stringValue)
    }

    func applyFilter(_ query: String) {
        let q = normalizeForSearch(query.trimmingCharacters(in: .whitespaces))
        if q.isEmpty {
            filtered = activeEntries
        } else {
            let terms = q.split(separator: " ").map(String.init)
            filtered = activeEntries.filter { e in
                let hay = normalizeForSearch("\(e.title) \(e.subtitle) \(e.keycaps.joined(separator: " ")) \(e.searchTags)")
                return terms.allSatisfy { hay.contains($0) }
            }
        }
        selectedIndex = 0
        if currentMode == "caffeinate" {
            countLabel.stringValue = "Caffeinate"
        } else {
            countLabel.stringValue = "\(filtered.count) \(filtered.count == 1 ? "shortcut" : "shortcuts")"
        }
        rebuildRows()
    }

    private func rebuildRows() {
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews.removeAll()

        let totalH = max(scrollView.bounds.height, CGFloat(filtered.count) * rowH + 12)
        listDocView.frame = NSRect(x: 0, y: 0, width: panelW, height: totalH)

        for (i, entry) in filtered.enumerated() {
            let cell = ShortcutRowCell(frame: NSRect(x: 0, y: 6 + CGFloat(i) * rowH, width: panelW, height: rowH))
            cell.entry = entry
            cell.iconCache = entry.iconPath.flatMap { iconCache[$0] }
            cell.isSelected = (i == selectedIndex)
            cell.onHover = { [weak self] in
                self?.setSelection(i, scroll: false)
            }
            cell.onClick = { [weak self] in
                self?.selectedIndex = i
                self?.executeSelected()
            }
            listDocView.addSubview(cell)
            rowViews.append(cell)
        }
        scrollView.contentView.scroll(to: .zero)
    }

    private func moveSelection(by delta: Int) {
        guard !filtered.isEmpty else { return }
        let next = (selectedIndex + delta + filtered.count) % filtered.count
        setSelection(next, scroll: true)
    }

    private func setSelection(_ idx: Int, scroll: Bool) {
        guard idx >= 0 && idx < rowViews.count else { return }
        if selectedIndex >= 0 && selectedIndex < rowViews.count {
            rowViews[selectedIndex].isSelected = false
        }
        selectedIndex = idx
        rowViews[idx].isSelected = true
        if scroll {
            listDocView.scrollToVisible(rowViews[idx].frame.insetBy(dx: 0, dy: -8))
        }
    }

    private func executeSelected() {
        guard selectedIndex >= 0 && selectedIndex < filtered.count else { return }
        let entry = filtered[selectedIndex]
        let prev = previousApp
        hide()

        switch entry.kind {
        case .open(let shortcut):
            shortcut.open()
        case .symbol(let ch):
            prev?.activate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                emitUnicode(ch)
            }
        case .system(let action):
            action()
        case .passive:
            prev?.activate()
            if entry.keycaps.contains("C") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { emitSyntheticCmdKey(0x08) }
            } else if entry.keycaps.contains("V") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { emitSyntheticCmdKey(0x09) }
            }
        }
    }
}

// MARK: - Black message and Caffeinate (⌘ + L)

final class BlackToastView: NSView {
    let text: String
    let symbol: String
    init(text: String, symbol: String, frame: NSRect) {
        self.text = text
        self.symbol = symbol
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        NSColor.black.setFill(); p.fill()
        NSColor(white: 1, alpha: 0.18).setStroke(); p.lineWidth = 1; p.stroke()

        if let img = sfSymbol(symbol, size: 15, weight: .medium, color: .white) {
            let sz = img.size
            img.draw(in: NSRect(x: 16, y: floor((bounds.height - sz.height) / 2), width: sz.width, height: sz.height))
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let sz = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(
            at: NSPoint(x: 40, y: floor((bounds.height - sz.height) / 2) + 0.5),
            withAttributes: attrs
        )
    }
}

final class BlackToast {
    static var panel: NSPanel?
    static var timer: Timer?

    static func show(_ text: String, symbol: String) {
        timer?.invalidate()
        panel?.orderOut(nil)

        let font = NSFont.systemFont(ofSize: 13.5, weight: .medium)
        let tw = (text as NSString).size(withAttributes: [.font: font]).width
        let w = ceil(tw) + 58
        let h: CGFloat = 40
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let sf = screen.frame
        let rect = NSRect(x: floor(sf.midX - w / 2), y: sf.maxY - 90, width: w, height: h)

        let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentView = BlackToastView(text: text, symbol: symbol, frame: NSRect(origin: .zero, size: rect.size))
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = paletteLevel
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.alphaValue = 0
        p.orderFrontRegardless()
        panel = p

        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.14
            p.animator().alphaValue = 1
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.9, repeats: false) { _ in
            NSAnimationContext.runAnimationGroup({ c in
                c.duration = 0.2
                p.animator().alphaValue = 0
            }, completionHandler: {
                p.orderOut(nil)
            })
        }
    }
}

final class CaffeinateManager {
    private var task: Process?
    private(set) var untilDate: Date?

    var isRunning: Bool {
        task?.isRunning ?? false
    }

    private static let hhmmFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df
    }()

    func stop(silent: Bool = false) {
        if let t = task, t.isRunning {
            t.terminate()
        }
        task = nil
        untilDate = nil
        if !silent {
            BlackToast.show("Caffeinate off", symbol: "moon.fill")
        }
    }

    func start(seconds: Int?, until explicitUntil: Date? = nil) {
        stop(silent: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        var args = ["-d", "-i"] // -d = display awake, -i = system awake
        if let s = seconds, s > 0 {
            args.append("-t")
            args.append(String(s))
            untilDate = explicitUntil ?? Date().addingTimeInterval(TimeInterval(s))
        } else {
            untilDate = nil
        }
        p.arguments = args
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                if self?.task === p {
                    self?.task = nil
                    self?.untilDate = nil
                }
            }
        }
        do {
            try p.run()
            task = p
            if let u = untilDate {
                BlackToast.show("Awake until \(Self.hhmmFormatter.string(from: u))", symbol: "cup.and.saucer.fill")
            } else {
                BlackToast.show("Awake indefinitely", symbol: "cup.and.saucer.fill")
            }
        } catch {
            BlackToast.show("Failed to start Caffeinate", symbol: "exclamationmark.triangle")
        }
    }

    func promptCustomTime() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Caffeinate"
        alert.informativeText = "Keep screen awake until what time? (e.g. 18:30 or 22)"
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = "18:30"
        alert.accessoryView = field
        alert.window.appearance = NSAppearance(named: .darkAqua)
        alert.window.level = paletteLevel
        DispatchQueue.main.async { alert.window.makeFirstResponder(field) }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if let parsed = Self.targetUntil(field.stringValue) {
            start(seconds: parsed.seconds, until: parsed.target)
        } else {
            BlackToast.show("Invalid time: \(field.stringValue)", symbol: "exclamationmark.triangle")
        }
    }

    private static func targetUntil(_ input: String) -> (seconds: Int, target: Date)? {
        let trimmed = input.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.replacingOccurrences(of: ".", with: ":").split(separator: ":")
        guard let h = Int(parts.first ?? ""), h >= 0, h <= 23 else { return nil }
        let m: Int
        if parts.count >= 2 {
            guard let mm = Int(parts[1]), mm >= 0, mm <= 59 else { return nil }
            m = mm
        } else {
            m = 0
        }
        let cal = Calendar.current
        let now = Date()
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = h
        comps.minute = m
        comps.second = 0
        guard var target = cal.date(from: comps) else { return nil }
        if target <= now {
            target = target.addingTimeInterval(24 * 3600)
        }
        let secs = max(1, Int(ceil(target.timeIntervalSince(now))))
        return (secs, target)
    }

    func chooserEntries() -> [ShortcutEntry] {
        var rows: [ShortcutEntry] = []
        if isRunning {
            let statusSub = untilDate.map { "Running until \(Self.hhmmFormatter.string(from: $0))" } ?? "Running indefinitely"
            rows.append(ShortcutEntry(
                title: "Turn Off Caffeinate",
                subtitle: statusSub,
                keycaps: ["OFF"],
                searchTags: "off stop vypnout disable",
                badgeText: nil, iconPath: nil, sfIcon: "moon.fill",
                kind: .system(action: { [weak self] in self?.stop() })
            ))
        }

        let presets: [(String, Int, String)] = [
            ("30 minutes", 30 * 60, "30m"),
            ("1 hour", 3600, "1h"),
            ("2 hours", 2 * 3600, "2h"),
            ("3 hours", 3 * 3600, "3h"),
            ("4 hours", 4 * 3600, "4h"),
            ("8 hours", 8 * 3600, "8h"),
        ]
        for (title, secs, cap) in presets {
            let untilStr = Self.hhmmFormatter.string(from: Date().addingTimeInterval(TimeInterval(secs)))
            rows.append(ShortcutEntry(
                title: title,
                subtitle: "Until \(untilStr)",
                keycaps: [cap],
                searchTags: "\(title) \(cap) \(untilStr)",
                badgeText: nil, iconPath: nil, sfIcon: "cup.and.saucer.fill",
                kind: .system(action: { [weak self] in self?.start(seconds: secs) })
            ))
        }

        rows.append(ShortcutEntry(
            title: "Until specific time…",
            subtitle: "Enter time like 18:30",
            keycaps: ["HH:MM"],
            searchTags: "custom time specific cas do",
            badgeText: nil, iconPath: nil, sfIcon: "clock",
            kind: .system(action: { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    self?.promptCustomTime()
                }
            })
        ))
        rows.append(ShortcutEntry(
            title: "Indefinitely",
            subtitle: "Keep awake until turned off",
            keycaps: ["∞"],
            searchTags: "forever indefinitely naporad infinity",
            badgeText: nil, iconPath: nil, sfIcon: "infinity",
            kind: .system(action: { [weak self] in self?.start(seconds: nil) })
        ))
        return rows
    }
}

// MARK: - Catches keys everywhere (CGEventTap)

final class HotkeyEngine {
    var eventTap: CFMachPort?
    var runLoopSource: CFRunLoopSource?
    var retryTimer: Timer?
    let palette: ShortcutPaletteController
    let onToggleCaffeinate: () -> Void

    // State for ⌘+V (Paste), ⌘+S (Save) and ⌘+V+S (an app from the list), so that they do not clash
    enum PendingChord { case none, cmdV, cmdS }
    var pending: PendingChord = .none
    var apps: [CGKeyCode: AppShortcut] = [:]
    var chordApp: AppShortcut?     // ⌘ + V + S

    func use(_ list: [AppShortcut]) {
        apps = [:]
        for a in list where a.available { if let k = keyCodes[a.keys] { apps[k] = a } }
        chordApp = list.first { $0.keys == "VS" && $0.available }
    }
    var chordTimer: Timer?
    var watchdogTimer: Timer?
    var swallowVUp = false
    var swallowSUp = false
    var remapNKeyUpToT = false
    var swallowedKeyUps = Set<CGKeyCode>()
    var displayBounds: [CGRect] = []

    init(palette: ShortcutPaletteController, onToggleCaffeinate: @escaping () -> Void) {
        self.palette = palette
        self.onToggleCaffeinate = onToggleCaffeinate
        refreshDisplays()
    }

    func refreshDisplays() {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        guard count > 0 else { return }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        displayBounds = ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }

    /// Returns the frame of a display if its right edge is an outer one (no other display to the right of it).
    private func outermostRightDisplay(for p: CGPoint) -> CGRect? {
        for b in displayBounds {
            if p.x >= b.minX && p.x <= b.maxX + 2 && p.y >= b.minY && p.y <= b.maxY {
                let hasRightNeighbor = displayBounds.contains { other in
                    other != b && abs(other.minX - b.maxX) < 10 && other.minY < b.maxY && other.maxY > b.minY
                }
                return hasRightNeighbor ? nil : b
            }
        }
        return nil
    }

    private func writeStatus(_ text: String) {
        NSLog("MiniKeys: %@", text)
    }

    func start() {
        let trusted = AXIsProcessTrusted()
        writeStatus("trusted=\(trusted) tap=starting")
        if !trusted {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        tryInstallTap()

        // Watchdog: if macOS stops the event tap after sleep or a timeout, switch it on again
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if let tap = self.eventTap {
                if !CGEvent.tapIsEnabled(tap: tap) {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            } else {
                self.tryInstallTap()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshDisplays()
            if let tap = self?.eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshDisplays()
        }
        CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0
    }

    private func tryInstallTap() {
        let trusted = AXIsProcessTrusted()
        guard trusted else {
            writeStatus("trusted=false tap=none")
            return
        }
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                let engine = Unmanaged<HotkeyEngine>.fromOpaque(refcon).takeUnretainedValue()
                return engine.handle(type: type, event: event)
            },
            userInfo: refcon
        ) else {
            writeStatus("trusted=true tap=failed")
            return
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        writeStatus("trusted=true tap=active")
        retryTimer?.invalidate()
        retryTimer = nil
    }

    private func flushPending() {
        let current = pending
        guard current != .none else { return }
        pending = .none
        chordTimer?.invalidate()
        chordTimer = nil
        switch current {
        case .cmdV:
            emitSyntheticCmdKey(0x09) // ⌘V Paste
        case .cmdS:
            emitSyntheticCmdKey(0x01) // ⌘S Save
        case .none:
            break
        }
    }

    private func cancelPending() {
        pending = .none
        chordTimer?.invalidate()
        chordTimer = nil
    }

    private func scheduleFlush(after seconds: TimeInterval) {
        chordTimer?.invalidate()
        chordTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.flushPending()
        }
    }

    private func triggerChord() {
        cancelPending()
        swallowVUp = true
        swallowSUp = true
        let target = chordApp
        DispatchQueue.main.async {
            self.palette.hide()
            target?.open()
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        // Guard of the right edge: keeps the mouse 3.5 px away from it, so that the original Dock never slides out in full screen
        if type == .mouseMoved || type == .leftMouseDragged {
            let loc = event.location
            if let b = outermostRightDisplay(for: loc), loc.x >= b.maxX - 2.0 {
                let clamped = CGPoint(x: b.maxX - 3.5, y: loc.y)
                CGWarpMouseCursorPosition(clamped)
                event.location = clamped
            }
            return Unmanaged.passUnretained(event)
        }

        // Let our own synthetic events through unchanged
        if event.getIntegerValueField(.eventSourceUserData) == kSyntheticTag {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let mods = event.flags.intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl])
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        // When ⌘ is released, finish a waiting ⌘+V or ⌘+S at once
        if type == .flagsChanged {
            if pending != .none && !mods.contains(.maskCommand) {
                flushPending()
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyUp {
            if keyCode == 0x2D && remapNKeyUpToT {
                remapNKeyUpToT = false
                event.setIntegerValueField(.keyboardEventKeycode, value: 0x11)
                return Unmanaged.passUnretained(event)
            }
            if swallowedKeyUps.remove(keyCode) != nil {
                return nil
            }
            if keyCode == 0x09 { // V
                if pending == .cmdV {
                    if mods.contains(.maskCommand) {
                        // V is released but ⌘ is still down → a short window for ⌘+V → S one after the other
                        scheduleFlush(after: 0.18)
                    } else {
                        flushPending()
                    }
                    return nil
                }
                if swallowVUp {
                    swallowVUp = false
                    return nil
                }
            }
            if keyCode == 0x01 { // S
                if pending == .cmdS {
                    flushPending()
                    return nil
                }
                if swallowSUp {
                    swallowSUp = false
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else { return Unmanaged.passUnretained(event) }

        // 1. The chord ⌘ + V + S (V+S together in any order, or V→S with ⌘ held down)
        if pending == .cmdV {
            if keyCode == 0x01 && mods.contains(.maskCommand) { // S
                triggerChord()
                return nil
            } else if keyCode == 0x09 && isRepeat {
                return nil
            } else {
                flushPending()
            }
        } else if pending == .cmdS {
            if keyCode == 0x09 && mods.contains(.maskCommand) { // V came just after S
                triggerChord()
                return nil
            } else if keyCode == 0x01 && isRepeat {
                return nil
            } else {
                flushPending()
            }
        }

        // 2. Only ⌘ (no Shift/Option/Control): leaves the ⌘⇧3/4/5 screenshots, ⌘⇧T and the like alone
        if mods == .maskCommand {
            if isRepeat {
                if [0x24, 0x4C, 0x25, 0x2D].contains(keyCode) || apps[keyCode] != nil {
                    return nil
                }
                return Unmanaged.passUnretained(event)
            }

            // An app from the list; if it is not on this Mac, the key goes to the app in use
            if let target = apps[keyCode] {
                swallowedKeyUps.insert(keyCode)
                DispatchQueue.main.async { self.palette.hide(); target.open() }
                return nil
            }

            switch keyCode {
            case 0x24, 0x4C: // ⌘ + Enter (also on the number pad) → overview of all shortcuts
                swallowedKeyUps.insert(keyCode)
                DispatchQueue.main.async { self.palette.toggle() }
                return nil
            case 0x25: // ⌘ + L → Caffeinate
                swallowedKeyUps.insert(keyCode)
                DispatchQueue.main.async { self.onToggleCaffeinate() }
                return nil
            case 0x2D: // ⌘ + N → new tab (sends a plain ⌘+T to the PID of the active app)
                swallowedKeyUps.insert(keyCode)
                DispatchQueue.main.async { emitSyntheticCmdKey(0x11) }
                return nil
            case 0x09 where chordApp != nil: // ⌘ + V → wait for S (⌘+V+S), otherwise Paste
                pending = .cmdV
                scheduleFlush(after: 0.45)
                return nil
            case 0x01 where chordApp != nil: // ⌘ + S → a short window of 140 ms for ⌘+S+V together, otherwise Save at once
                pending = .cmdS
                scheduleFlush(after: 0.14)
                return nil
            default:
                return Unmanaged.passUnretained(event)
            }
        }

        // 3. Only ⌥ (Option without Shift) → change the event in place, so that it works in every app
        if mods == .maskAlternate {
            if let sym = optionSymbolMap[keyCode] {
                let utf16 = Array(sym.char.utf16)
                event.flags = []
                event.setIntegerValueField(.keyboardEventKeycode, value: 0)
                utf16.withUnsafeBufferPointer { buf in
                    if let base = buf.baseAddress {
                        event.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: base)
                    }
                }
                swallowedKeyUps.insert(keyCode)
                return Unmanaged.passUnretained(event)
            }
        }

        return Unmanaged.passUnretained(event)
    }
}

// MARK: - AppDelegate

final class MiniKeysDelegate: NSObject, NSApplicationDelegate {
    let palette = ShortcutPaletteController()
    let caffeinate = CaffeinateManager()
    lazy var engine = HotkeyEngine(palette: palette) { [weak self] in
        self?.toggleCaffeinate()
    }

    func toggleCaffeinate() {
        palette.toggleCustom(
            mode: "caffeinate",
            placeholder: "Keep screen awake for…",
            entries: caffeinate.chooserEntries()
        )
    }

    var seen: Date?

    /// A saved change shows by itself; if there is a mistake in the file, the previous shortcuts stay.
    func reload() {
        seen = configDate()
        switch loadShortcuts() {
        case .ok(let apps):
            engine.use(apps)
            palette.setEntries(buildAllShortcuts(
                apps,
                onTogglePalette: { [weak self] in self?.palette.toggle() },
                onToggleCaffeinate: { [weak self] in self?.toggleCaffeinate() }
            ))
        case .wrong(let why):
            let a = NSAlert()
            a.messageText = "MiniKeys cannot use shortcuts.json"
            a.informativeText = why + " Ask your AI to repair it. Until then nothing changes."
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        createConfigIfMissing()
        reload()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, configDate() != self.seen else { return }
            self.reload()
        }
        engine.start()
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("local.minikeys.toggle"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.palette.toggle()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        caffeinate.stop(silent: true)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = MiniKeysDelegate()
app.delegate = delegate
app.run()
