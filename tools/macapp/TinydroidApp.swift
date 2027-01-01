import AppKit
import AVFoundation

struct SharedFrame {
    let ptr: UnsafeMutableRawPointer
    init?(path: String) {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_size == 16 << 20 else { return nil }
        guard let p = mmap(nil, 16 << 20, PROT_READ, MAP_SHARED, fd, 0) else { return nil }
        guard p != MAP_FAILED else { return nil }
        ptr = p
    }
    func unmap() { munmap(ptr, 16 << 20) }
}

final class Screen: NSView {
    var socket: URLSessionWebSocketTask?
    var base = "127.0.0.1:8080"
    var bitmap: NSBitmapImageRep?
    var shared: SharedFrame?
    var onText: ((String) -> Void)?
    var onStatus: ((String) -> Void)?
    var onSize: ((Int, Int) -> Void)?
    let audio = AVAudioEngine(), player = AVAudioPlayerNode()
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    var queued = 0
    var picking = false
    var files: [URL] = []
    var file: FileHandle?
    var pressed = false
    var release: String?
    var gesture = 0
    var downAt = 0.0

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    var area: NSRect {
        guard let b = bitmap else { return .zero }
        let bw = CGFloat(b.pixelsWide), bh = CGFloat(b.pixelsHigh)
        let scale = min(bounds.width / bw, bounds.height / bh)
        let w = bw * scale, h = bh * scale
        return NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor(calibratedRed: 0.058, green: 0.058, blue: 0.072, alpha: 1).cgColor)
        ctx.fill(bounds)
        guard let b = bitmap, area.width > 1 else { return }
        let r = min(area.width, area.height) * 0.05
        let path = CGPath(roundedRect: area, cornerWidth: r, cornerHeight: r, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        b.draw(in: area, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.10).cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()
    }

    func send(_ text: String) {
        socket?.send(.string(text)) { error in
            if let error { NSLog("Send failed: %@", error.localizedDescription) }
        }
    }

    func connect() {
        var r = URLRequest(url: URL(string: "ws://\(base)/ws")!)
        r.setValue("http://\(base)", forHTTPHeaderField: "Origin")
        if shared != nil { r.setValue("1", forHTTPHeaderField: "X-TinyDroid-Frame") }
        let s = URLSession.shared.webSocketTask(with: r)
        s.maximumMessageSize = 32 << 20
        socket = s
        s.resume()
        receive(s)
        if audio.isRunning { send("sound") }
    }

    func receive(_ s: URLSessionWebSocketTask) {
        s.receive { result in DispatchQueue.main.async {
            guard s === self.socket else { return }
            switch result {
            case .failure(let e):
                NSLog("%@", e.localizedDescription)
                self.onStatus?("Disconnected · ⌘R")
                self.socket = nil
                self.files = []; self.file = nil
                return
            case .success(.string(let t)):
                if t == "pick" { self.pick() } else if t == "more" { self.more() } else { self.onText?(t) }
            case .success(.data(let d)):
                if d.count >= 4 && d[0] == 0 && d[1] == 0 { self.sound(d) }
                else if self.frameData(d) { self.needsDisplay = true; self.send("ok") }
                else { NSLog("Invalid frame"); s.cancel(); return }
            default: break
            }
            self.receive(s)
        }}
    }

    static func isApp(_ u: URL) -> Bool { ["apk", "xapk", "apks", "apkm", "apk+"].contains(u.pathExtension.lowercased()) }
    static func order(_ l: [URL]) -> [URL]? {
        let apps = l.filter(isApp)
        guard !l.isEmpty, apps.count < 2, l.allSatisfy({ (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }) else { return nil }
        return l.filter { !isApp($0) } + apps
    }

    func pick() {
        guard !picking, let window else { return }
        picking = true
        let panel = NSOpenPanel()
        panel.message = "Choose an APK to install. Other files go to Downloads."
        panel.beginSheetModal(for: window) { answer in
            self.picking = false
            if answer == .OK { self.put(panel.urls) }
        }
    }

    func put(_ l: [URL]) {
        guard socket != nil, let l = Screen.order(l) else { NSSound.beep(); return }
        files += l
        if file == nil { next() }
    }

    func next() {
        while !files.isEmpty {
            let u = files.removeFirst()
            guard let f = try? FileHandle(forReadingFrom: u), let n = try? f.seekToEnd(), (try? f.seek(toOffset: 0)) != nil else { NSSound.beep(); continue }
            file = f
            onStatus?("Copying \(u.lastPathComponent)…")
            send("file \(n) \(u.lastPathComponent)")
            more()
            return
        }
        onStatus?("")
    }

    func more() {
        guard let f = file else { return }
        if let d = try? f.read(upToCount: 32768), !d.isEmpty {
            socket?.send(.data(d)) { error in if let error { NSLog("Send failed: %@", error.localizedDescription) } }
        } else { file = nil; send("done"); next() }
    }

    func dropped(_ s: NSDraggingInfo) -> [URL]? {
        Screen.order(s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { dropped(s) == nil ? [] : .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        guard let l = dropped(s) else { return false }
        put(l)
        return true
    }

    func sound(_ d: Data) {
        let n = (d.count - 4) / 4
        guard n > 0, n <= 48000, queued < 9600, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(n)) else { return }
        b.frameLength = UInt32(n)
        d.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: Int16.self)
            for ch in 0...1 {
                let dest = b.floatChannelData![ch]
                for i in 0..<n { dest[i] = Float(p[2 + i * 2 + ch]) / 32768 }
            }
        }
        queued += n
        player.scheduleBuffer(b) { DispatchQueue.main.async { self.queued -= n } }
    }

    func frameData(_ d: Data) -> Bool {
        guard d.count >= 12, d.count % 4 == 0 else { return false }
        return d.withUnsafeBytes { raw in
            let h = raw.bindMemory(to: UInt16.self)
            let w = Int(h[0]), height = Int(h[1]), x = Int(h[2]), y = Int(h[3]), width = Int(h[4]), rows = Int(h[5])
            guard w > 0, height > 0, w * height <= 16777216, x + width <= w, y + rows <= height else { return false }
            if bitmap?.pixelsWide != w || bitmap?.pixelsHigh != height {
                bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32)
                guard let pixels = bitmap?.bitmapData else { return false }
                memset(pixels, 0, w * height * 4)
                onSize?(w, height)
            }
            guard let pixels = bitmap?.bitmapData else { return false }
            if d.count == 12 {
                guard let shared, w * height <= 4194304, width > 0, rows > 0 else { return false }
                for row in y..<(y + rows) {
                    let offset = (row * w + x) * 4
                    memcpy(pixels + offset, shared.ptr + offset, width * 4)
                }
                return true
            }
            let src = raw.bindMemory(to: UInt32.self)
            var i = 3
            for row in y..<(y + rows) {
                var col = x
                while col < x + width {
                    guard i < src.count else { return false }
                    let k = src[i]; i += 1
                    let literal = k & 0x80000000 != 0
                    let count = literal ? Int(k & 65535) : Int(k)
                    let words = literal ? count : 1
                    guard count > 0, col + count <= x + width, i + words <= src.count else { return false }
                    let dest = pixels.advanced(by: 4 * (row * w + col))
                    if literal { memcpy(dest, src.baseAddress! + i, 4 * count) }
                    else { memset_pattern4(dest, src.baseAddress! + i, 4 * count) }
                    col += count; i += words
                }
            }
            return i == src.count
        }
    }

    func point(_ event: NSEvent) -> String? {
        guard let b = bitmap, area.width > 0 else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        let x = max(0, min(b.pixelsWide - 1, Int((p.x - area.minX) * CGFloat(b.pixelsWide) / area.width)))
        let y = max(0, min(b.pixelsHigh - 1, Int((p.y - area.minY) * CGFloat(b.pixelsHigh) / area.height)))
        return "\(x) \(y)"
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func rightMouseDown(with event: NSEvent) { tap(4) }

    func finishTouch() {
        if let p = release { send("t 1 " + p); release = nil }
    }

    override func mouseDown(with e: NSEvent) {
        if area.contains(convert(e.locationInWindow, from: nil)), let p = point(e) {
            finishTouch(); gesture += 1; pressed = true; downAt = ProcessInfo.processInfo.systemUptime; send("t 0 " + p)
        }
    }
    override func mouseDragged(with e: NSEvent) { if pressed, let p = point(e) { send("t 2 " + p) } }
    override func mouseUp(with e: NSEvent) {
        guard pressed, let p = point(e) else { return }
        pressed = false
        release = p
        let id = gesture
        let delay = max(0, 0.24 - (ProcessInfo.processInfo.systemUptime - downAt))
        if delay > 0.10 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                if self.gesture == id, self.release != nil { self.send("t 2 " + p) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { if self.gesture == id { self.finishTouch() } }
    }
    var touchCount = 0
    var touchStart = NSPoint.zero, touchLast = NSPoint.zero

    func avg(_ ts: Set<NSTouch>) -> NSPoint {
        var x: CGFloat = 0, y: CGFloat = 0
        for t in ts { x += t.normalizedPosition.x; y += t.normalizedPosition.y }
        let n = CGFloat(max(1, ts.count))
        return NSPoint(x: x / n, y: y / n)
    }

    override func touchesBegan(with e: NSEvent) {
        let ts = e.touches(matching: .touching, in: self)
        if ts.count >= 3 { touchCount = ts.count; touchStart = avg(ts); touchLast = touchStart } else { touchCount = 0 }
    }
    override func touchesMoved(with e: NSEvent) {
        let ts = e.touches(matching: .touching, in: self)
        if touchCount >= 3, ts.count >= 3 { touchLast = avg(ts) }
    }
    override func touchesEnded(with e: NSEvent) {
        guard touchCount >= 3 else { return }
        touchCount = 0
        guard (UserDefaults.standard.object(forKey: "gestures.enabled") as? Bool) ?? true else { return }
        let dx = touchLast.x - touchStart.x, dy = touchLast.y - touchStart.y
        guard abs(dy) > 0.12, abs(dy) > abs(dx) * 1.5 else { return }
        if dy < 0 { pullShade() } else { tap(3) }
    }
    override func touchesCancelled(with e: NSEvent) { touchCount = 0 }

    /** Three fingers from the top: the shade comes down as from the status bar itself. */
    func pullShade() {
        guard let b = bitmap else { return }
        let x = b.pixelsWide / 2, h = b.pixelsHigh
        send("t 0 \(x) 4")
        for i in 1...10 { send("t 2 \(x) \(4 + (h / 2 - 4) * i / 10)") }
        send("t 1 \(x) \(h / 2)")
    }

    var swipeX: CGFloat = 0, swipeY: CGFloat = 0

    override func scrollWheel(with e: NSEvent) {
        guard (UserDefaults.standard.object(forKey: "gestures.enabled") as? Bool) ?? true, let p = point(e) else { return }
        // same numbers as the page: one notch is 33 lines, clamped and flipped for Android's wheel
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 33
        let far: (CGFloat) -> Int = { Int(-max(-120, min(120, $0 * k)) * 1.4) }
        let fling = (abs(e.scrollingDeltaX) + abs(e.scrollingDeltaY)) * k >= 50 ? 1 : 0
        send("w \(p) \(far(e.scrollingDeltaX)) \(far(e.scrollingDeltaY)) \(fling)")
        // a quick two-finger swipe to the left goes back, as on the phone's edge
        guard e.hasPreciseScrollingDeltas, e.momentumPhase == [] else { return }
        swipeX += e.scrollingDeltaX
        swipeY += e.scrollingDeltaY
        if e.phase == .ended || e.phase == .cancelled {
            if e.phase == .ended, swipeX > 120, swipeX > abs(swipeY) * 2 { tap(4) }
            swipeX = 0
            swipeY = 0
        }
    }

    func tap(_ k: Int) { send("k 0 \(k) 0"); send("k 1 \(k) 0") }

    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) {
            if e.charactersIgnoringModifiers?.lowercased() == "v", let s = NSPasteboard.general.string(forType: .string) { send("x " + s) }
            return
        }
        if let k = [53: 4, 36: 66, 51: 67, 48: 61, 123: 21, 124: 22, 125: 20, 126: 19][Int(e.keyCode)] { tap(k) }
        else if let text = e.characters { send("x " + text) }
    }
}

struct DevicePreset {
    let name, brand, maker, model, device, fingerprint: String
    let w, h, dpi: Int
}

let devicePresets: [DevicePreset] = [
    .init(name: "Default (Tinydroid)", brand: "Tinydroid", maker: "Tinydroid", model: "Tinydroid", device: "tinydroid", fingerprint: "", w: 720, h: 1280, dpi: 320),
    .init(name: "Pixel 5 (Google)", brand: "google", maker: "Google", model: "Pixel 5", device: "redfin", fingerprint: "google/redfin/redfin:11/RQ3A.211001.001/7641976:user/release-keys", w: 1080, h: 2340, dpi: 440),
    .init(name: "Pixel 4a (Google)", brand: "google", maker: "Google", model: "Pixel 4a", device: "sunfish", fingerprint: "google/sunfish/sunfish:11/RQ3A.211001.001/7641976:user/release-keys", w: 1080, h: 2340, dpi: 440),
    .init(name: "Galaxy S21 (Samsung)", brand: "samsung", maker: "samsung", model: "SM-G991B", device: "o1s", fingerprint: "samsung/o1sxxx/o1s:11/RP1A.200720.012/G991BXXU3AUDA:user/release-keys", w: 1080, h: 2400, dpi: 420),
    .init(name: "Galaxy S20 (Samsung)", brand: "samsung", maker: "samsung", model: "SM-G981B", device: "x1s", fingerprint: "samsung/x1sxxx/x1s:11/RP1A.200720.012/G981BXXU3AUDA:user/release-keys", w: 1440, h: 3200, dpi: 560),
    .init(name: "OnePlus 9", brand: "OnePlus", maker: "OnePlus", model: "LE2113", device: "OnePlus9", fingerprint: "OnePlus/OnePlus9_EEA/OnePlus9:11/RKQ1.201105.002/2104011638:user/release-keys", w: 1080, h: 2400, dpi: 420),
    .init(name: "Custom", brand: "", maker: "", model: "", device: "", fingerprint: "", w: 720, h: 1280, dpi: 320),
]

final class Controller: NSObject, NSApplicationDelegate, NSToolbarDelegate {
    let screen = Screen(frame: .zero)
    var window: NSWindow!
    var engine: Process?
    var frameURL: URL!
    var memText = ""
    var note = ""
    var lastDims = (0, 0)
    var base = "127.0.0.1:8080"
    var stopping = false
    var settingsPanel: NSPanel?
    var presetPopup: NSPopUpButton?
    var brandField, makerField, modelField, deviceField, wField, hField, dpiField: NSTextField?
    var selectedFingerprint = ""

    func applicationDidFinishLaunching(_ n: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 372, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Tinydroid"
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = screen
        screen.allowedTouchTypes = [.indirect]
        let tb = NSToolbar(identifier: "main")
        tb.delegate = self
        tb.displayMode = .iconOnly
        tb.allowsUserCustomization = false
        window.toolbar = tb
        window.toolbarStyle = .unifiedCompact
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(screen)

        screen.onSize = { [weak self] w, h in self?.screenSizeChanged(w, h) }
        screen.onText = { [weak self] t in self?.engineText(t) }
        screen.onStatus = { [weak self] t in self?.setNote(t) }

        NSApp.mainMenu = buildMenu()
        screen.audio.attach(screen.player)
        screen.audio.connect(screen.player, to: screen.audio.mainMixerNode, format: screen.format)
        do { try screen.audio.start(); screen.player.play() } catch { NSLog("Audio: %@", error.localizedDescription) }
        NSApp.activate(ignoringOtherApps: true)
        startEngine()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ n: Notification) {
        stopping = true
        engine?.terminate()
        if let frameURL { try? FileManager.default.removeItem(at: frameURL) }
    }

    // MARK: menu

    func item(_ title: String, _ action: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = [.command], _ target: AnyObject? = nil) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.keyEquivalentModifierMask = mods
        it.target = target
        return it
    }

    func buildMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appm = NSMenu()
        appm.addItem(withTitle: "About Tinydroid", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appm.addItem(.separator())
        appm.addItem(item("Settings…", #selector(actSettings), ",", [.command], self))
        appm.addItem(.separator())
        appm.addItem(withTitle: "Hide Tinydroid", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appm.addItem(.separator())
        appm.addItem(withTitle: "Quit Tinydroid", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appm

        let devItem = NSMenuItem()
        main.addItem(devItem)
        let dev = NSMenu(title: "Device")
        devItem.submenu = dev
        dev.addItem(item("Back", #selector(actBack), "[", [.command], self))
        dev.addItem(item("Home", #selector(actHome), "h", [.command, .shift], self))
        dev.addItem(item("Rotate", #selector(actRotate), "t", [.command], self))
        dev.addItem(.separator())
        dev.addItem(item("Install APK…", #selector(actInstall), "o", [.command], self))
        dev.addItem(item("Connect Again", #selector(actReconnect), "r", [.command], self))
        dev.addItem(.separator())
        dev.addItem(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], window))

        let winItem = NSMenuItem()
        main.addItem(winItem)
        let winm = NSMenu(title: "Window")
        winItem.submenu = winm
        winm.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", [.command], nil))
        winm.addItem(item("Zoom", #selector(NSWindow.performZoom(_:)), "", [.command], nil))
        winm.addItem(.separator())
        winm.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), "", [.command], nil))
        NSApp.windowsMenu = winm
        return main
    }

    // MARK: toolbar

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("back"), .init("home"), .init("rotate"), .init("install"), .init("settings"), .flexibleSpace]
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("back"), .init("home"), .init("rotate"), .flexibleSpace, .init("install"), .init("settings")]
    }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let it = NSToolbarItem(itemIdentifier: id)
        it.isBordered = true
        it.target = self
        switch id.rawValue {
        case "back": it.label = "Back"; it.toolTip = "Back (⌘[)"; it.image = NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: "Back"); it.action = #selector(actBack)
        case "home": it.label = "Home"; it.toolTip = "Home (⇧⌘H)"; it.image = NSImage(systemSymbolName: "house", accessibilityDescription: "Home"); it.action = #selector(actHome)
        case "rotate": it.label = "Rotate"; it.toolTip = "Rotate (⌘T)"; it.image = NSImage(systemSymbolName: "rotate.right", accessibilityDescription: "Rotate"); it.action = #selector(actRotate)
        case "install": it.label = "Install APK"; it.toolTip = "Install APK… (⌘O)"; it.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: "Install APK"); it.action = #selector(actInstall)
        case "settings": it.label = "Settings"; it.toolTip = "Settings… (⌘,)"; it.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings"); it.action = #selector(actSettings)
        default: return nil
        }
        return it
    }

    @objc func actBack() { screen.tap(4) }
    @objc func actHome() { screen.tap(3) }
    @objc func actRotate() { screen.send("turn") }
    @objc func actInstall() { screen.pick() }
    func setNote(_ t: String) {
        note = t
        window?.subtitle = note.isEmpty ? memText : note
    }

    @objc func actReconnect() {
        setNote("Reconnecting…")
        screen.socket?.cancel()
        screen.socket = nil
        screen.bitmap = nil
        screen.needsDisplay = true
        screen.connect()
    }

    // MARK: engine

    static func freePort() -> Int? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard bound == 0 else { return nil }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let got = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) } }
        guard got == 0 else { return nil }
        return Int(UInt16(bigEndian: addr.sin_port))
    }

    func startEngine() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tinydroid", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let frame = FileManager.default.temporaryDirectory.appendingPathComponent("tinydroid-frame-\(getpid())")
        let fd = Darwin.open(frame.path, O_RDWR | O_CREAT | O_EXCL, 0o600)
        if fd >= 0 { ftruncate(fd, 16 << 20); close(fd) }
        frameURL = frame
        screen.shared = SharedFrame(path: frame.path)

        let port = Controller.freePort() ?? 8080
        base = "127.0.0.1:\(port)"
        screen.base = base
        setNote("Starting…")

        let exe = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("tinydroid-engine")
        let image = Bundle.main.resourceURL!.appendingPathComponent("image")
        let p = Process()
        p.executableURL = exe
        let s = storedSettings()
        var args = ["--sys", image.path, "--data", support.path, "--serve", "\(port)", "--net", "--no-stats", "--size", "\(s.w)x\(s.h)", "--dpi", "\(s.dpi)"]
        if !(s.brand == "Tinydroid" && s.maker == "Tinydroid" && s.model == "Tinydroid" && s.device == "tinydroid" && s.fingerprint.isEmpty) {
            args += ["--prop", "ro.product.brand=\(s.brand)", "--prop", "ro.product.manufacturer=\(s.maker)", "--prop", "ro.product.model=\(s.model)", "--prop", "ro.product.device=\(s.device)", "--prop", "ro.product.name=\(s.device)", "--prop", "ro.product.board=\(s.device)"]
            if !s.fingerprint.isEmpty { args += ["--prop", "ro.build.fingerprint=\(s.fingerprint)"] }
        }
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["TINYDROID_FRAME"] = frame.path
        p.environment = env
        let log = support.appendingPathComponent("engine.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        if let fh = try? FileHandle(forWritingTo: log) { p.standardOutput = fh; p.standardError = fh }
        p.terminationHandler = { [weak self] proc in DispatchQueue.main.async { self?.engineExited(proc.terminationStatus) } }
        do { try p.run() } catch {
            let a = NSAlert(); a.messageText = "Tinydroid could not start"; a.informativeText = error.localizedDescription; a.runModal()
            return
        }
        engine = p
        pollReady(0)
    }

    func pollReady(_ attempt: Int) {
        guard let engine, engine.isRunning else { return }
        if attempt > 200 { window.subtitle = "Not answering"; return }
        var req = URLRequest(url: URL(string: "http://\(base)/")!)
        req.timeoutInterval = 1
        URLSession.shared.dataTask(with: req) { [weak self] _, resp, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                    self.setNote("")
                    self.screen.connect()
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.pollReady(attempt + 1) }
                }
            }
        }.resume()
    }

    func engineExited(_ status: Int32) {
        if stopping { return }
        setNote("Stopped (\(status))")
        if status == 3 {
            let a = NSAlert(); a.messageText = "Tinydroid is already running"; a.informativeText = "Only one Tinydroid can run on this Mac."; a.runModal()
        }
    }

    func engineText(_ t: String) {
        if t.hasPrefix("mem ") {
            let full = String(t.dropFirst(4))
            memText = full.split(separator: ",").first.map(String.init) ?? full
            window?.subtitle = note.isEmpty ? memText : note
        }
    }

    // MARK: settings (device identity, display)

    func storedSettings() -> DevicePreset {
        let d = UserDefaults.standard
        guard let brand = d.string(forKey: "dev.brand") else { return devicePresets[0] }
        return DevicePreset(name: "Custom", brand: brand, maker: d.string(forKey: "dev.maker") ?? "", model: d.string(forKey: "dev.model") ?? "", device: d.string(forKey: "dev.device") ?? "", fingerprint: d.string(forKey: "dev.fingerprint") ?? "", w: d.integer(forKey: "dev.w"), h: d.integer(forKey: "dev.h"), dpi: d.integer(forKey: "dev.dpi"))
    }

    func row(_ label: String, _ views: [NSView]) -> NSStackView {
        let l = NSTextField(labelWithString: label)
        l.alignment = .right
        l.textColor = .secondaryLabelColor
        l.font = .systemFont(ofSize: 13)
        l.widthAnchor.constraint(equalToConstant: 110).isActive = true
        let r = NSStackView(views: [l] + views)
        r.orientation = .horizontal
        r.spacing = 8
        return r
    }

    func field(_ text: String, _ width: CGFloat) -> NSTextField {
        let f = NSTextField(string: text)
        f.font = .systemFont(ofSize: 13)
        f.widthAnchor.constraint(equalToConstant: width).isActive = true
        return f
    }

    @objc func actSettings() {
        guard settingsPanel == nil else { return }
        let s = storedSettings()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 420), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Settings"
        panel.isReleasedWhenClosed = false

        let preset = NSPopUpButton()
        preset.addItems(withTitles: devicePresets.map { $0.name })
        preset.target = self
        preset.action = #selector(presetChanged(_:))
        preset.widthAnchor.constraint(equalToConstant: 240).isActive = true
        if let i = devicePresets.firstIndex(where: { $0.brand == s.brand && $0.model == s.model && $0.device == s.device && $0.w == s.w && $0.h == s.h && $0.dpi == s.dpi && $0.fingerprint == s.fingerprint }) { preset.selectItem(at: i) } else { preset.selectItem(at: devicePresets.count - 1) }

        let brand = field(s.brand, 240), maker = field(s.maker, 240), model = field(s.model, 240), device = field(s.device, 240)
        let w = field("\(s.w)", 70), h = field("\(s.h)", 70), dpi = field("\(s.dpi)", 70)
        presetPopup = preset; brandField = brand; makerField = maker; modelField = model; deviceField = device; wField = w; hField = h; dpiField = dpi
        selectedFingerprint = s.fingerprint

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 16, right: 20)

        let h1 = NSTextField(labelWithString: "Device identity")
        h1.font = .boldSystemFont(ofSize: 13)
        stack.addArrangedSubview(h1)
        stack.addArrangedSubview(row("Preset", [preset]))
        stack.addArrangedSubview(row("Brand", [brand]))
        stack.addArrangedSubview(row("Manufacturer", [maker]))
        stack.addArrangedSubview(row("Model", [model]))
        stack.addArrangedSubview(row("Device", [device]))

        let h2 = NSTextField(labelWithString: "Display")
        h2.font = .boldSystemFont(ofSize: 13)
        let gap = NSView(); gap.heightAnchor.constraint(equalToConstant: 8).isActive = true
        stack.addArrangedSubview(gap)
        stack.addArrangedSubview(h2)
        stack.addArrangedSubview(row("Resolution", [w, NSTextField(labelWithString: "×"), h, NSTextField(labelWithString: "dpi"), dpi]))

        let h3 = NSTextField(labelWithString: "Gestures")
        h3.font = .boldSystemFont(ofSize: 13)
        stack.addArrangedSubview(h3)
        let g = NSButton(checkboxWithTitle: "Trackpad gestures — two-finger scroll, swipe left to go back", target: self, action: #selector(gesturesToggled(_:)))
        g.state = ((UserDefaults.standard.object(forKey: "gestures.enabled") as? Bool) ?? true) ? .on : .off
        stack.addArrangedSubview(g)

        let note = NSTextField(wrappingLabelWithString: "Applies when the device restarts (Apply & Restart). Installed apps and data stay.")
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 11)
        note.widthAnchor.constraint(equalToConstant: 440).isActive = true
        stack.addArrangedSubview(note)

        let reset = NSButton(title: "Defaults", target: self, action: #selector(settingsReset))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(settingsCancel))
        cancel.keyEquivalent = "\u{1b}"
        let apply = NSButton(title: "Apply & Restart", target: self, action: #selector(settingsApply))
        apply.keyEquivalent = "\r"
        let buttons = NSStackView(views: [reset, NSView(), cancel, apply])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.widthAnchor.constraint(equalToConstant: 460).isActive = true
        let bgap = NSView(); bgap.heightAnchor.constraint(equalToConstant: 10).isActive = true
        stack.addArrangedSubview(bgap)
        stack.addArrangedSubview(buttons)

        panel.contentView = stack
        settingsPanel = panel
        window.beginSheet(panel) { [weak self] _ in self?.settingsPanel = nil }
    }

    @objc func gesturesToggled(_ sender: NSButton) {
        UserDefaults.standard.set(sender.state == .on, forKey: "gestures.enabled")
    }

    @objc func presetChanged(_ sender: NSPopUpButton) {
        let p = devicePresets[sender.indexOfSelectedItem]
        guard p.name != "Custom" else { return }
        brandField?.stringValue = p.brand
        makerField?.stringValue = p.maker
        modelField?.stringValue = p.model
        deviceField?.stringValue = p.device
        wField?.stringValue = "\(p.w)"
        hField?.stringValue = "\(p.h)"
        dpiField?.stringValue = "\(p.dpi)"
        selectedFingerprint = p.fingerprint
    }

    @objc func settingsReset() {
        let p = devicePresets[0]
        brandField?.stringValue = p.brand; makerField?.stringValue = p.maker; modelField?.stringValue = p.model; deviceField?.stringValue = p.device
        wField?.stringValue = "\(p.w)"; hField?.stringValue = "\(p.h)"; dpiField?.stringValue = "\(p.dpi)"
        presetPopup?.selectItem(at: 0)
        selectedFingerprint = ""
    }

    @objc func settingsCancel() {
        guard let p = settingsPanel else { return }
        window.endSheet(p)
    }

    @objc func settingsApply() {
        guard let p = settingsPanel else { return }
        let w = Int(wField?.stringValue ?? "") ?? 0, h = Int(hField?.stringValue ?? "") ?? 0, dpi = Int(dpiField?.stringValue ?? "") ?? 0
        guard (320...4096).contains(w), (320...4096).contains(h), (120...800).contains(dpi) else {
            NSSound.beep()
            let a = NSAlert(); a.messageText = "Check the display values"; a.informativeText = "Resolution 320–4096 px each side, density 120–800 dpi."; a.beginSheetModal(for: p)
            return
        }
        let d = UserDefaults.standard
        d.set(brandField?.stringValue ?? "", forKey: "dev.brand"); d.set(makerField?.stringValue ?? "", forKey: "dev.maker"); d.set(modelField?.stringValue ?? "", forKey: "dev.model"); d.set(deviceField?.stringValue ?? "", forKey: "dev.device")
        d.set(selectedFingerprint, forKey: "dev.fingerprint"); d.set(w, forKey: "dev.w"); d.set(h, forKey: "dev.h"); d.set(dpi, forKey: "dev.dpi")
        window.endSheet(p)
        restartEngine()
    }

    func restartEngine() {
        stopping = true
        engine?.terminationHandler = nil
        engine?.terminate()
        engine = nil
        screen.socket?.cancel(); screen.socket = nil
        screen.bitmap = nil
        screen.needsDisplay = true
        lastDims = (0, 0)
        memText = ""
        setNote("Restarting…")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.stopping = false
            self?.startEngine()
        }
    }

    // MARK: window size follows the device

    func screenSizeChanged(_ w: Int, _ h: Int) {
        guard w > 0, h > 0 else { return }
        let first = lastDims.0 == 0
        let oldRatio = lastDims.0 > 0 ? CGFloat(lastDims.0) / CGFloat(lastDims.1) : 0
        let newRatio = CGFloat(w) / CGFloat(h)
        lastDims = (w, h)
        window.contentAspectRatio = NSSize(width: w, height: h)
        let changed = first || abs(newRatio - oldRatio) / newRatio > 0.01
        guard changed, !window.styleMask.contains(.fullScreen) else { return }
        let vis = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxW = vis.width * 0.86
        let maxH = vis.height * 0.82 - 60
        let scale = min(maxW / CGFloat(w), maxH / CGFloat(h))
        let content = NSSize(width: (CGFloat(w) * scale).rounded(), height: (CGFloat(h) * scale).rounded())
        let size = window.frameRect(forContentRect: NSRect(origin: .zero, size: content)).size
        window.contentMinSize = NSSize(width: 160, height: 160 * CGFloat(h) / CGFloat(w))
        if first {
            var f = NSRect(origin: .zero, size: size)
            f.origin = NSPoint(x: vis.midX - f.width / 2, y: vis.midY - f.height / 2)
            window.setFrame(f, display: true)
        } else {
            let old = window.frame
            var f = NSRect(origin: .zero, size: size)
            f.origin = NSPoint(x: old.midX - f.width / 2, y: old.maxY - f.height)
            if f.maxX > vis.maxX { f.origin.x = vis.maxX - f.width }
            if f.minX < vis.minX { f.origin.x = vis.minX }
            if f.maxY > vis.maxY { f.origin.y = vis.maxY - f.height }
            if f.minY < vis.minY { f.origin.y = vis.minY }
            window.setFrame(f, display: true, animate: true)
        }
    }
}

let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
