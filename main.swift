// Tokenstrip: Claude + GPT (Codex) quota % on the Touch Bar. No menu bar icon, no Dock icon.
import AppKit
import ServiceManagement

// MARK: - Language (English default, Thai switch in the window)

var isEN: Bool { UserDefaults.standard.string(forKey: "lang") != "th" }
func T(_ th: String, _ en: String) -> String { isEN ? en : th }

// MARK: - Model

struct Win { var pct: Double; var resetsAt: Date? }

struct Usage {
    var five: Win? = nil
    var week: Win? = nil
    var error: String? = nil
    // Main bar shows the tighter window, so a nearly-full weekly quota is never hidden.
    var headline: (win: Win, isWeek: Bool)? {
        switch (five, week) {
        case let (f?, w?): return w.pct > f.pct ? (w, true) : (f, false)
        case let (f?, nil): return (f, false)
        case let (nil, w?): return (w, true)
        default: return nil
        }
    }
}

func expireAware(_ pct: Double, _ reset: Date?, now: Date) -> Win {
    if let r = reset, r < now { return Win(pct: 0, resetsAt: nil) } // window rolled over since the data was written
    return Win(pct: pct, resetsAt: reset)
}

// MARK: - GPT: Codex writes rate_limits into its own session logs, no token needed

func findRateLimits(_ o: Any) -> [String: Any]? {
    guard let d = o as? [String: Any] else { return nil }
    if let r = d["rate_limits"] as? [String: Any] { return r }
    for v in d.values { if let r = findRateLimits(v) { return r } }
    return nil
}

func parseCodexLine(_ line: String, now: Date = Date()) -> Usage? {
    guard let data = line.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data),
          let rl = findRateLimits(obj) else { return nil }
    func win(_ k: String) -> Win? {
        guard let w = rl[k] as? [String: Any], let p = (w["used_percent"] as? NSNumber)?.doubleValue else { return nil }
        let r = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        return expireAware(p, r, now: now)
    }
    let u = Usage(five: win("primary"), week: win("secondary"))
    return u.five == nil && u.week == nil ? nil : u
}

func readCodex() -> Usage {
    let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
    guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else {
        return Usage(error: T("ไม่พบ ~/.codex: ติดตั้งและใช้ Codex ก่อน", "~/.codex not found: install and use Codex first"))
    }
    // shortcut: stats every session file each refresh; fine for thousands, walk the date folders if it gets slow
    var files: [(URL, Date)] = []
    for case let u as URL in en where u.pathExtension == "jsonl" {
        files.append((u, (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast))
    }
    for (u, _) in files.sorted(by: { $0.1 > $1.1 }).prefix(5) {
        guard let h = try? FileHandle(forReadingFrom: u) else { continue }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 512_000 ? size - 512_000 : 0)
        let text = String(decoding: h.readDataToEndOfFile(), as: UTF8.self)
        try? h.close()
        for line in text.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            if let usage = parseCodexLine(String(line)) { return usage }
        }
    }
    return Usage(error: T("ยังไม่มีข้อมูลโควต้าใน log ของ Codex: ใช้ Codex สักครั้ง", "No quota data in Codex logs yet: use Codex once"))
}

// MARK: - Claude: reuses Claude Code's own sign-in, so this app never sees a password

func claudeToken(now: Date) -> (String?, String?) { // (token, why it failed); both = the token has expired
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = Pipe()
    guard (try? p.run()) != nil else { return (nil, T("เรียก /usr/bin/security ไม่ได้", "Couldn't run /usr/bin/security")) }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else {
        return (nil, T("อ่าน Keychain ไม่ได้ (security exit \(p.terminationStatus)): ถ้า macOS ถามรหัส ให้กด Always Allow", "Couldn't read Keychain (security exit \(p.terminationStatus)): if macOS asks, choose Always Allow"))
    }
    guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let o = j["claudeAiOauth"] as? [String: Any], let t = o["accessToken"] as? String else {
        // key names only (no values) so the mismatch can be diagnosed safely
        func keys(_ o: Any, _ pre: String = "") -> [String] {
            guard let d = o as? [String: Any] else { return [] }
            return d.flatMap { k, v in [pre + k] + keys(v, pre + k + ".") }
        }
        let shape = (try? JSONSerialization.jsonObject(with: data)).map { keys($0).sorted().joined(separator: ", ") } ?? "not JSON (\(data.count) bytes)"
        if (try? JSONSerialization.jsonObject(with: data)) is [String: Any] {
            return (nil, T("ยังไม่ได้ล็อกอิน Claude Code ใน Terminal (แอป Claude บนเดสก์ท็อปเก็บล็อกอินแยกไว้): รัน claude แล้ว /login หนึ่งครั้ง",
                           "Claude Code isn't signed in from Terminal (the Claude desktop app keeps its own sign-in): run claude, then /login once"))
        }
        return (nil, T("รูปแบบข้อมูลล็อกอินใน Keychain ไม่ใช่แบบที่คาดไว้", "Unexpected sign-in format in Keychain") + ": [\(shape)]")
    }
    if let e = (o["expiresAt"] as? NSNumber)?.doubleValue, e / 1000 < now.timeIntervalSince1970 {
        return (t, T("สิทธิ์ล็อกอินใน Keychain หมดอายุ: เปิด claude ใน Terminal แล้วส่งข้อความสักครั้ง", "Sign-in in Keychain expired: run claude in Terminal and send one message"))
    }
    return (t, nil)
}

func parseISO(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

func parseClaude(_ data: Data, now: Date = Date()) -> Usage? {
    guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    func win(_ k: String) -> Win? {
        guard let w = j[k] as? [String: Any], let p = (w["utilization"] as? NSNumber)?.doubleValue else { return nil }
        return expireAware(p, (w["resets_at"] as? String).flatMap(parseISO), now: now)
    }
    let u = Usage(five: win("five_hour"), week: win("seven_day"))
    return u.five == nil && u.week == nil ? nil : u
}

// The sign-in lasts a few hours and only Claude Code in Terminal renews it. Its /usage does so without a prompt to the model.
func renewClaude(_ done: @escaping () -> Void) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["claude", "-p", "/usage", "--no-session-persistence"]
    p.currentDirectoryURL = FileManager.default.temporaryDirectory
    // apps opened at login don't get the Terminal's PATH
    p.environment = ProcessInfo.processInfo.environment.merging(["PATH": "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    p.terminationHandler = { _ in DispatchQueue.main.async(execute: done) }
    guard (try? p.run()) != nil else { return done() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 45) { if p.isRunning { p.terminate() } }
}

func fetchClaude(now: Date = Date(), canRenew: Bool = true, _ done: @escaping (Usage) -> Void) {
    let (token, why) = claudeToken(now: now)
    if token != nil, why != nil, canRenew { return renewClaude { fetchClaude(canRenew: false, done) } }
    guard let t = token, why == nil else { return done(Usage(error: why)) }
    // shortcut: undocumented endpoint (same one /usage uses); if Anthropic changes it, this shows an error
    var r = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
    r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
    r.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
    r.timeoutInterval = 15
    URLSession.shared.dataTask(with: r) { d, resp, err in
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let u: Usage
        if code == 401 { u = Usage(error: T("สิทธิ์หมดอายุ: เปิด claude ใน Terminal สักครั้งแล้วจะกลับมาเอง", "Sign-in expired: run claude in Terminal once and it recovers")) }
        else if code == 200, let d, let p = parseClaude(d) { u = p }
        else {
            let body = d.map { String(decoding: $0.prefix(200), as: UTF8.self) } ?? ""
            u = Usage(error: err?.localizedDescription ?? T("Claude ตอบกลับรหัส", "Claude replied with code") + " \(code) \(body)")
        }
        DispatchQueue.main.async { done(u) }
    }.resume()
}

// MARK: - Drawing

func hex(_ v: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
}
let claudeColor = hex(0xD85A30), gptColor = hex(0x1D9E75)
func level(_ p: Double) -> NSColor { p >= 90 ? hex(0xE24B4A) : p >= 75 ? hex(0xEF9F27) : hex(0x1D9E75) }

enum Part { case dot(NSColor), text(String), dim(String), bar(Double, CGFloat = 56) }

func pill(_ parts: [Part]) -> NSImage {
    let font = NSFont.systemFont(ofSize: 13)
    func attr(_ s: String, _ dim: Bool) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: dim ? NSColor(white: 0.62, alpha: 1) : NSColor.white])
    }
    func width(_ p: Part) -> CGFloat {
        switch p {
        case .dot: return 8
        case let .text(s): return ceil(attr(s, false).size().width)
        case let .dim(s): return ceil(attr(s, true).size().width)
        case let .bar(_, w): return w
        }
    }
    let gap: CGFloat = 6, h: CGFloat = 22
    let total = parts.map(width).reduce(0, +) + gap * CGFloat(max(parts.count - 1, 0))
    return NSImage(size: NSSize(width: max(total, 1), height: h), flipped: false) { _ in
        var x: CGFloat = 0
        for p in parts {
            switch p {
            case let .dot(c):
                c.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: h / 2 - 4, width: 8, height: 8)).fill()
            case let .text(s):
                let a = attr(s, false); a.draw(at: NSPoint(x: x, y: (h - a.size().height) / 2))
            case let .dim(s):
                let a = attr(s, true); a.draw(at: NSPoint(x: x, y: (h - a.size().height) / 2))
            case let .bar(v, w):
                NSColor(white: 0.3, alpha: 1).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: h / 2 - 3, width: w, height: 6), xRadius: 3, yRadius: 3).fill()
                level(v).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: h / 2 - 3, width: w * CGFloat(min(max(v, 0), 100) / 100), height: 6), xRadius: 3, yRadius: 3).fill()
            }
            x += width(p) + gap
        }
        return true
    }
}

func pctText(_ p: Double) -> String { "\(Int(p.rounded()))%" }

func resetText(_ d: Date?, now: Date = Date()) -> String {
    guard let d else { return "" }
    let s = Int(d.timeIntervalSince(now))
    if s < 86_400 { return String(format: T("รีเซ็ตอีก %d:%02d", "resets in %d:%02d"), max(s, 0) / 3600, max(s, 0) % 3600 / 60) }
    let f = DateFormatter()
    f.locale = Locale(identifier: T("th_TH", "en_US"))
    f.calendar = Calendar(identifier: .gregorian)
    f.dateFormat = "EEE HH:mm"
    return T("รีเซ็ต ", "resets ") + f.string(from: d)
}

// MARK: - Private Touch Bar API (same approach as MTMR / Pock; not allowed on the App Store)

func dfr(_ name: String) -> UnsafeMutableRawPointer? {
    dlsym(dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW), name)
}

// MARK: - App

typealias ID = NSTouchBarItem.Identifier

final class App: NSObject, NSApplicationDelegate {
    var claude = Usage(error: T("ยังไม่เชื่อมต่อ", "Not connected")), codex = Usage(error: T("ยังไม่เชื่อมต่อ", "Not connected"))
    var claudeFetchedAt = Date.distantPast
    var showing: String? // nil = main, "claude" / "gpt" = detail

    let stripID = ID("local.tokenstrip.strip")
    let ids = (claude: ID("ts.claude"), gpt: ID("ts.gpt"), back: ID("ts.back"), five: ID("ts.five"), week: ID("ts.week"), esc: ID("ts.esc"))
    var buttons: [ID: NSButton] = [:]
    var stripItem: NSCustomTouchBarItem!
    let modalBar = NSTouchBar()

    var window: NSWindow!
    var claudeStatus = NSTextField(wrappingLabelWithString: ""), codexStatus = NSTextField(wrappingLabelWithString: "")
    var claudeBtn = NSButton(), codexBtn = NSButton(), loginBox = NSButton()

    var claudeOn: Bool { get { UserDefaults.standard.bool(forKey: "claude") } set { UserDefaults.standard.set(newValue, forKey: "claude") } }
    var codexOn: Bool { get { UserDefaults.standard.bool(forKey: "codex") } set { UserDefaults.standard.set(newValue, forKey: "codex") } }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupTouchBar()
        buildWindow()
        refresh(forceClaude: true)
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh(forceClaude: false) }
        if !(claudeOn && codexOn) { showWindow() }
        openMain() // full bar by default; the close button collapses it to the small Control Strip button
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(openMain), name: NSWorkspace.screensDidWakeNotification, object: nil)
        if CommandLine.arguments.contains("--show-gpt") { openGPT() } // test hook
        if CommandLine.arguments.contains("--full") { // test hook: widest possible content must still fit
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { // after the real fetch, so it isn't overwritten
                let full = Usage(five: Win(pct: 100, resetsAt: Date().addingTimeInterval(17_990)), week: Win(pct: 100, resetsAt: Date().addingTimeInterval(400_000)))
                self.claude = full; self.codex = full; self.render()
            }
        }
    }

    // Opening the app again (Spotlight / Finder) brings back the settings window.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return true }

    // MARK: Touch Bar

    func button(_ id: ID, _ action: Selector?) -> NSCustomTouchBarItem {
        let b = NSButton(title: "", target: self, action: action)
        b.imagePosition = .imageOnly
        buttons[id] = b
        let item = NSCustomTouchBarItem(identifier: id)
        item.view = b
        return item
    }

    func setupTouchBar() {
        stripItem = button(stripID, #selector(openMain))
        modalBar.templateItems = [
            button(ids.claude, #selector(openClaude)), button(ids.gpt, #selector(openGPT)),
            button(ids.back, #selector(backToMain)), button(ids.esc, #selector(sendEsc)),
            button(ids.five, nil), button(ids.week, nil),
        ]
        _ = (NSTouchBarItem.self as AnyObject).perform(NSSelectorFromString("addSystemTrayItem:"), with: stripItem)
        typealias SetPresence = @convention(c) (CFString, Bool) -> Void
        typealias ShowClose = @convention(c) (Bool) -> Void
        if let f = dfr("DFRElementSetControlStripPresenceForIdentifier") { unsafeBitCast(f, to: SetPresence.self)(stripID.rawValue as CFString, true) }
        if let f = dfr("DFRSystemModalShowsCloseBoxWhenFrontMost") { unsafeBitCast(f, to: ShowClose.self)(true) }
        layoutBar()
    }

    @objc func openMain() {
        refresh(forceClaude: Date().timeIntervalSince(claudeFetchedAt) > 60)
        showing = nil
        layoutBar()
        _ = (NSTouchBar.self as AnyObject).perform(NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:"),
                                               with: modalBar, with: stripID.rawValue as NSString)
    }
    @objc func openClaude() { showing = "claude"; layoutBar() }
    @objc func openGPT() { showing = "gpt"; layoutBar() }
    @objc func backToMain() { showing = nil; layoutBar() }

    // Our bar covers the system esc key, so it sends a real one. macOS requires Accessibility permission for that.
    @objc func sendEsc() {
        guard AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) else { return }
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap) }
    }

    func layoutBar() {
        modalBar.defaultItemIdentifiers = showing == nil
            ? [ids.esc, .flexibleSpace, ids.claude, ids.gpt, .flexibleSpace]
            : [ids.esc, ids.back, .flexibleSpace, ids.five, ids.week, .flexibleSpace]
        render()
    }

    func render() {
        func set(_ id: ID, _ parts: [Part]) { buttons[id]?.image = pill(parts) }
        func main(_ name: String, _ c: NSColor, _ u: Usage, _ on: Bool) -> [Part] {
            guard on else { return [.dot(c), .text(name), .dim(T("เชื่อมต่อในแอป", "connect in app"))] }
            guard u.headline != nil else { return [.dot(c), .text(name), .dim("–")] }
            // 20pt bars: macOS silently drops items that overflow the ~700pt left of the Control Strip
            func w(_ label: String, _ w: Win?) -> [Part] { w.map { [.dim(label), .bar($0.pct, 20), .text(pctText($0.pct))] } ?? [] }
            return [.dot(c), .text(name)] + w(T("5 ชม.", "5h"), u.five) + w(T("สัปดาห์", "week"), u.week)
        }
        set(ids.claude, main("Claude", claudeColor, claude, claudeOn))
        set(ids.gpt, main("GPT", gptColor, codex, codexOn))

        set(ids.esc, [.text("esc")])

        let isClaude = showing == "claude"
        let u = isClaude ? claude : codex
        set(ids.back, [.text("‹"), .dot(isClaude ? claudeColor : gptColor), .text(isClaude ? "Claude" : "GPT")])
        func row(_ label: String, _ w: Win?) -> [Part] {
            guard let w else { return [.text(label), .dim(u.error ?? "–")] }
            return [.text(label), .bar(w.pct), .text(pctText(w.pct)), .dim(resetText(w.resetsAt))]
        }
        set(ids.five, row(T("5 ชม.", "5h"), u.five))
        set(ids.week, row(T("สัปดาห์", "Week"), u.week))
        buttons[ids.week]?.isHidden = u.five == nil && u.week == nil

        func short(_ u: Usage, _ on: Bool) -> String { on ? (u.headline.map { pctText($0.win.pct) } ?? "–") : "–" }
        set(stripID, [.dot(claudeColor), .text(short(claude, claudeOn)), .dot(gptColor), .text(short(codex, codexOn))])
        updateWindow()
    }

    // MARK: Data

    func refresh(forceClaude: Bool) {
        if codexOn { codex = readCodex() }
        if claudeOn && (forceClaude || Date().timeIntervalSince(claudeFetchedAt) >= 300) { // Claude: at most every 5 min
            claudeFetchedAt = Date()
            fetchClaude { [weak self] u in self?.claude = u; self?.render() }
        }
        render()
    }

    // MARK: Settings window

    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Tokenstrip"
        window.isReleasedWhenClosed = false
        claudeBtn = NSButton(title: "", target: self, action: #selector(toggleClaude))
        codexBtn = NSButton(title: "", target: self, action: #selector(toggleCodex))
        loginBox = NSButton(checkboxWithTitle: T("เปิดแอปเองทุกครั้งที่เข้าเครื่อง", "Open at login"), target: self, action: #selector(toggleLogin))
        loginBox.state = SMAppService.mainApp.status == .enabled ? .on : .off

        func row(_ name: String, _ status: NSTextField, _ btn: NSButton) -> NSView {
            let title = NSTextField(labelWithString: name)
            title.font = .boldSystemFont(ofSize: 13)
            status.textColor = .secondaryLabelColor
            status.preferredMaxLayoutWidth = 290
            let text = NSStackView(views: [title, status])
            text.orientation = .vertical
            text.alignment = .leading
            let r = NSStackView(views: [text, btn])
            r.alignment = .centerY
            btn.setContentHuggingPriority(.required, for: .horizontal)
            return r
        }
        let hint = NSTextField(wrappingLabelWithString: T("แตะปุ่ม % ทางขวาของ Touch Bar เพื่อเปิดแถบ แล้วแตะ Claude หรือ GPT เพื่อดูรอบ 5 ชม. และรายสัปดาห์\nถ้าไม่เห็นปุ่ม: System Settings › Keyboard › Touch Bar Settings › เปิด Show Control Strip", "Tap the % button on the right of the Touch Bar, then tap Claude or GPT for the 5-hour and weekly windows.\nNo button? System Settings › Keyboard › Touch Bar Settings › turn on Show Control Strip"))
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 11)
        hint.preferredMaxLayoutWidth = 400
        let quit = NSButton(title: T("ปิดแอป", "Quit"), target: NSApp, action: #selector(NSApplication.terminate(_:)))

        let lang = NSSegmentedControl(labels: ["English", "ไทย"], trackingMode: .selectOne, target: self, action: #selector(switchLang(_:)))
        lang.selectedSegment = isEN ? 0 : 1
        let stack = NSStackView(views: [lang, row("Claude", claudeStatus, claudeBtn), row("GPT (Codex)", codexStatus, codexBtn), loginBox, hint, quit])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        window.contentView = stack
        window.center()
    }

    @objc func switchLang(_ c: NSSegmentedControl) {
        UserDefaults.standard.set(c.selectedSegment == 0 ? "en" : "th", forKey: "lang")
        let frame = window.frame
        window.close()
        buildWindow()
        window.setFrame(frame, display: true)
        if claudeOn { refresh(forceClaude: true) } else { claude = Usage(error: T("ยังไม่เชื่อมต่อ", "Not connected")) }
        if !codexOn { codex = Usage(error: T("ยังไม่เชื่อมต่อ", "Not connected")) }
        render()
        showWindow()
    }

    func updateWindow() {
        guard window != nil else { return }
        func status(_ u: Usage, _ on: Bool, _ off: String) -> String {
            guard on else { return off }
            if let e = u.error { return e }
            return [u.five.map { T("5 ชม. ", "5h ") + pctText($0.pct) }, u.week.map { T("สัปดาห์ ", "week ") + pctText($0.pct) }].compactMap { $0 }.joined(separator: " · ")
        }
        claudeStatus.stringValue = status(claude, claudeOn, T("ใช้การล็อกอินของ Claude Code (Terminal) ไม่ต้องกรอกรหัสในแอปนี้", "Uses your Claude Code (Terminal) sign-in; no password in this app"))
        codexStatus.stringValue = status(codex, codexOn, T("อ่าน % จาก log ของ Codex ในเครื่อง ไม่ต้องใช้รหัส", "Reads % from local Codex logs; no password needed"))
        claudeBtn.title = claudeOn ? T("ยกเลิก", "Disconnect") : T("เชื่อมต่อ", "Connect")
        codexBtn.title = codexOn ? T("ยกเลิก", "Disconnect") : T("เชื่อมต่อ", "Connect")
    }

    func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc func toggleClaude() {
        if claudeOn { claudeOn = false; claude = Usage(error: T("ยังไม่เชื่อมต่อ", "Not connected")); return render() }
        claudeStatus.stringValue = T("กำลังเชื่อมต่อ…", "Connecting…")
        fetchClaude { [weak self] u in
            guard let self else { return }
            self.claude = u
            self.claudeFetchedAt = Date()
            self.claudeOn = u.error == nil
            self.render()
            if let e = u.error { self.claudeStatus.stringValue = e }
        }
    }

    @objc func toggleCodex() {
        if codexOn { codexOn = false; codex = Usage(error: T("ยังไม่เชื่อมต่อ", "Not connected")); return render() }
        codex = readCodex()
        codexOn = codex.error == nil
        render()
        if let e = codex.error { codexStatus.stringValue = e }
    }

    @objc func toggleLogin() {
        do {
            if loginBox.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginBox.state = loginBox.state == .on ? .off : .on
            let a = NSAlert(); a.messageText = T("ตั้งค่าเปิดอัตโนมัติไม่ได้", "Couldn't set Open at login"); a.informativeText = error.localizedDescription; a.runModal()
        }
    }
}

// MARK: - Self-test (swift main.swift --selftest)

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }

if CommandLine.arguments.contains("--selftest") {
    let line = #"{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":83.0,"window_minutes":300,"resets_at":1797884583},"secondary":{"used_percent":47.0,"window_minutes":10080,"resets_at":1798333393}}}}"#
    let u = parseCodexLine(line, now: Date(timeIntervalSince1970: 1_797_880_000))
    check(u?.five?.pct == 83 && u?.week?.pct == 47, "codex parse")
    check(u?.headline?.win.pct == 83 && u?.headline?.isWeek == false, "headline picks 5h")
    let later = parseCodexLine(line, now: Date(timeIntervalSince1970: 1_797_884_584))
    check(later?.five?.pct == 0 && later?.headline?.isWeek == true, "expired 5h window resets to 0, weekly wins")
    check(parseCodexLine(#"{"payload":{"rate_limits":null}}"#) == nil, "null rate_limits ignored")
    let c = parseClaude(#"{"five_hour":{"utilization":12.5,"resets_at":"2026-12-21T10:00:00.123+00:00"},"seven_day":{"utilization":91,"resets_at":"2026-12-25T09:00:00+00:00"}}"#.data(using: .utf8)!,
                        now: parseISO("2026-12-21T09:00:00+00:00")!)
    check(c?.five?.pct == 12.5 && c?.week?.pct == 91 && c?.headline?.isWeek == true, "claude parse")
    let savedLang = UserDefaults.standard.string(forKey: "lang")
    UserDefaults.standard.set("th", forKey: "lang")
    check(resetText(Date(timeIntervalSince1970: 6120), now: Date(timeIntervalSince1970: 0)) == "รีเซ็ตอีก 1:42", "thai reset text")
    UserDefaults.standard.removeObject(forKey: "lang") // English is the default
    check(resetText(Date(timeIntervalSince1970: 6120), now: Date(timeIntervalSince1970: 0)) == "resets in 1:42", "english reset text")
    UserDefaults.standard.set(savedLang, forKey: "lang")
    print("selftest ok")
    exit(0)
}

if CommandLine.arguments.contains("--codex") { // prints GPT % only, no secrets
    let u = readCodex()
    print(u.error ?? "5h \(u.five.map { pctText($0.pct) } ?? "-") \(resetText(u.five?.resetsAt)) | week \(u.week.map { pctText($0.pct) } ?? "-") \(resetText(u.week?.resetsAt))")
    exit(0)
}

if CommandLine.arguments.contains("--claude") { // prints Claude % or the error only, never the token
    // --renew: test hook, treats the sign-in as expired
    fetchClaude(now: CommandLine.arguments.contains("--renew") ? .distantFuture : Date()) { u in
        print(u.error ?? "5h \(u.five.map { pctText($0.pct) } ?? "-") | week \(u.week.map { pctText($0.pct) } ?? "-")")
        exit(0)
    }
    RunLoop.main.run()
}

let delegate = App()
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
