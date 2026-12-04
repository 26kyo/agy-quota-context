import Cocoa
import Carbon.HIToolbox

// MARK: - Data Model

struct QuotaData: Decodable {
    let ok: Bool
    let err: String?
    let h: Double?
    let hReset: String?
    let w: Double?
    let wReset: String?
    let a: Double?
    let aReset: String?
    let ctx: Double?
    let ctxUsed: String?
    let ctxLimit: String?
    let ctxTitle: String?
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

enum HoverZone {
    case top, center, bot
}

// MARK: - Ring View

final class RingView: NSView {
    var data: QuotaData?
    var isHovered = false
    var hoverZone: HoverZone = .top
    var isLocked = true

    var onMouseEnter: (() -> Void)?
    var onMouseLeave: (() -> Void)?
    var onZoneChange: ((HoverZone) -> Void)?
    var onDragMoved: ((NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onToggleLock: ((Bool) -> Void)?
    var onExit: (() -> Void)?

    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var isDragging = false

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }

    required init?(coder: NSCoder) { fatalError() }

    func animateScale(_ scale: CGFloat, duration: CFTimeInterval = 0.14) {
        guard let layer = self.layer else { return }
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, bounds.midX, bounds.midY, 0)
        t = CATransform3DScale(t, scale, scale, 1)
        t = CATransform3DTranslate(t, -bounds.midX, -bounds.midY, 0)

        let anim = CABasicAnimation(keyPath: "transform")
        anim.fromValue = layer.presentation()?.transform ?? layer.transform
        anim.toValue = t
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.transform = t
        layer.add(anim, forKey: "scale")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let box = NSRect(x: 4, y: 4, width: 36, height: 36)
        let bg = isHovered ? NSColor(hex: 0x2E2D2A, alpha: 0.96) : NSColor(hex: 0x22211F, alpha: 0.90)
        let border = isHovered ? NSColor(hex: 0x6E6D68) : NSColor(hex: 0x52514D)

        let rounded = CGPath(roundedRect: box, cornerWidth: 9, cornerHeight: 9, transform: nil)
        ctx.addPath(rounded)
        ctx.setFillColor(bg.cgColor)
        ctx.fillPath()

        ctx.addPath(rounded)
        ctx.setStrokeColor(border.cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokePath()

        let center = CGPoint(x: 22, y: 22)
        let rOut: CGFloat = 11.5
        let rIn: CGFloat = 5.0
        ctx.setLineCap(.round)

        // Tracks
        strokeArc(ctx, center: center, r: rOut, startDeg: -160, sweepDeg: 140, width: 2.3, color: NSColor(hex: 0x3E3D3A))
        strokeArc(ctx, center: center, r: rOut, startDeg: 20, sweepDeg: 140, width: 2.3, color: NSColor(hex: 0x3E3D3A))
        ctx.addEllipse(in: CGRect(x: center.x - rIn, y: center.y - rIn, width: rIn * 2, height: rIn * 2))
        ctx.setStrokeColor(NSColor(hex: 0x3E3D3A).cgColor)
        ctx.setLineWidth(2.0)
        ctx.strokePath()

        guard let d = data, d.ok else { return }

        let h = clampPct(d.h)
        let w = clampPct(d.w ?? d.a)
        let c = clampPct(d.ctx)

        let topColor: NSColor = h <= 10 ? NSColor(hex: 0xE05252) : (h <= 25 ? NSColor(hex: 0xE5A93C) : NSColor(hex: 0xD8D7D4))
        let botColor: NSColor = (isHovered && hoverZone == .bot) ? NSColor(hex: 0xF2F1EE) : NSColor(hex: 0x9E9D99)
        let ctxColor: NSColor = c >= 90 ? NSColor(hex: 0xE05252) : (c >= 75 ? NSColor(hex: 0xE5A93C) : NSColor(hex: 0x6CB6FF))

        let topW: CGFloat = isHovered ? (hoverZone == .top ? 2.7 : 2.1) : 2.3
        let botW: CGFloat = isHovered ? (hoverZone == .bot ? 2.7 : 2.1) : 2.3
        let ctxW: CGFloat = isHovered ? (hoverZone == .center ? 2.6 : 1.9) : 2.0

        strokeArc(ctx, center: center, r: rOut, startDeg: -160, sweepDeg: 140.0 * h / 100.0, width: topW, color: topColor)
        strokeArc(ctx, center: center, r: rOut, startDeg: 20, sweepDeg: 140.0 * w / 100.0, width: botW, color: botColor)
        strokeArc(ctx, center: center, r: rIn, startDeg: -90, sweepDeg: 359.5 * c / 100.0, width: ctxW, color: ctxColor)
    }

    private func clampPct(_ v: Double?) -> CGFloat {
        guard let v = v else { return 0 }
        return CGFloat(max(0.0, min(100.0, v)))
    }

    private func strokeArc(_ ctx: CGContext, center: CGPoint, r: CGFloat, startDeg: CGFloat, sweepDeg: CGFloat, width: CGFloat, color: NSColor) {
        if abs(sweepDeg) < 0.5 { return }
        let start = startDeg * .pi / 180.0
        let end = (startDeg + min(359.5, sweepDeg)) * .pi / 180.0
        ctx.addArc(center: center, radius: r, startAngle: start, endAngle: end, clockwise: false)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.strokePath()
    }

    override func mouseEntered(with event: NSEvent) {
        onMouseEnter?()
    }

    override func mouseExited(with event: NSEvent) {
        onMouseLeave?()
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let dx = p.x - 22.0
        let dy = p.y - 22.0
        let zone: HoverZone = (dx * dx + dy * dy) <= 56.25 ? .center : (p.y < 22.0 ? .top : .bot)
        if zone != hoverZone {
            hoverZone = zone
            needsDisplay = true
            onZoneChange?(zone)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if isLocked { return }
        guard let win = window else { return }
        isDragging = true
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = win.frame.origin
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging, !isLocked else { return }
        let cur = NSEvent.mouseLocation
        let newOrigin = NSPoint(
            x: dragStartOrigin.x + (cur.x - dragStartMouse.x),
            y: dragStartOrigin.y + (cur.y - dragStartMouse.y)
        )
        onDragMoved?(newOrigin)
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            isDragging = false
            onDragEnded?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        let miRefresh = NSMenuItem(title: "立即刷新", action: #selector(handleRefresh), keyEquivalent: "")
        miRefresh.target = self
        let miLock = NSMenuItem(title: "锁定位置", action: #selector(handleToggleLock), keyEquivalent: "")
        miLock.target = self
        miLock.state = isLocked ? .on : .off
        let miExit = NSMenuItem(title: "退出", action: #selector(handleExit), keyEquivalent: "")
        miExit.target = self
        m.addItem(miRefresh)
        m.addItem(miLock)
        m.addItem(.separator())
        m.addItem(miExit)
        return m
    }

    @objc private func handleRefresh() { onRefresh?() }
    @objc private func handleToggleLock() {
        isLocked.toggle()
        onToggleLock?(isLocked)
    }
    @objc private func handleExit() { onExit?() }
}

// MARK: - Tooltip Panel

final class TooltipPanel: NSPanel {
    private let box = NSView()
    private let stack = NSStackView()
    private let rowTop = NSTextField(labelWithString: "5 小时 · 读取中...")
    private let rowBot = NSTextField(labelWithString: "每周 · 读取中...")
    private let rowCtx = NSTextField(labelWithString: "上下文 · 读取中...")
    private let rowTitle = NSTextField(labelWithString: "")

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(hex: 0x22211F, alpha: 0.96).cgColor
        box.layer?.borderColor = NSColor(hex: 0x454440).cgColor
        box.layer?.borderWidth = 1.0
        box.layer?.cornerRadius = 11.0
        box.translatesAutoresizingMaskIntoConstraints = false

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false

        for row in [rowTop, rowBot, rowCtx] {
            row.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
            row.textColor = NSColor(hex: 0xB8B6B0)
            row.lineBreakMode = .byClipping
        }
        rowTitle.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        rowTitle.textColor = NSColor(hex: 0x8E8D88)
        rowTitle.lineBreakMode = .byTruncatingTail
        rowTitle.maximumNumberOfLines = 1
        rowTitle.preferredMaxLayoutWidth = 240
        rowTitle.isHidden = true

        stack.addArrangedSubview(rowTop)
        stack.addArrangedSubview(rowBot)
        stack.addArrangedSubview(rowCtx)
        stack.addArrangedSubview(rowTitle)

        box.addSubview(stack)
        guard let cv = contentView else { return }
        cv.addSubview(box)

        NSLayoutConstraint.activate([
            box.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 4),
            box.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -4),
            box.topAnchor.constraint(equalTo: cv.topAnchor, constant: 4),
            box.bottomAnchor.constraint(equalTo: cv.bottomAnchor, constant: -4),

            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -11),
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: 7),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -7),
            rowTitle.widthAnchor.constraint(lessThanOrEqualToConstant: 240),
        ])
    }

    func update(data: QuotaData?, isHovered: Bool, zone: HoverZone) {
        guard let d = data, d.ok else {
            let err = data?.err ?? "读取中..."
            rowTop.stringValue = "AGY · \(err)"
            rowTop.textColor = NSColor(hex: 0xE8E6E1)
            rowTop.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
            rowBot.isHidden = true
            rowCtx.isHidden = true
            rowTitle.isHidden = true
            fitSize()
            return
        }

        rowBot.isHidden = false
        rowCtx.isHidden = false

        if let h = d.h {
            rowTop.stringValue = "5 小时 · 剩余 \(fmtNum(h))%  (\(d.hReset ?? ""))"
        } else {
            rowTop.stringValue = "5 小时 · --"
        }

        let wVal = d.w ?? d.a
        let wRes = (d.wReset?.isEmpty == false ? d.wReset : d.aReset) ?? ""
        if let w = wVal {
            rowBot.stringValue = "每周   · 剩余 \(fmtNum(w))%  (\(wRes))"
        } else {
            rowBot.stringValue = "每周   · --"
        }

        if let c = d.ctx {
            rowCtx.stringValue = "上下文 · 已用 \(fmtNum(c))%  (\(d.ctxUsed ?? "")/\(d.ctxLimit ?? ""))"
        } else {
            rowCtx.stringValue = "上下文 · --"
        }

        if let title = d.ctxTitle, !title.isEmpty {
            rowTitle.stringValue = "会话   · \(title)"
            rowTitle.isHidden = false
        } else {
            rowTitle.stringValue = ""
            rowTitle.isHidden = true
        }

        let dim = NSColor(hex: 0xB8B6B0)
        let normalFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        let boldFont = NSFont.systemFont(ofSize: 11.5, weight: .semibold)

        for r in [rowTop, rowBot, rowCtx] {
            r.textColor = dim
            r.font = normalFont
        }
        if isHovered {
            let target = zone == .bot ? rowBot : (zone == .center ? rowCtx : rowTop)
            target.textColor = .white
            target.font = boldFont
        }

        fitSize()
    }

    private func fmtNum(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", v) : String(format: "%.1f", v)
    }

    private func fitSize() {
        contentView?.layoutSubtreeIfNeeded()
        let sz = box.fittingSize
        setContentSize(NSSize(width: sz.width + 8, height: sz.height + 8))
    }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: NSPanel!
    private var ringView: RingView!
    private var tipPanel: TooltipPanel!

    private var repoDir: URL!
    private var posFile: URL!
    private var pidFile: URL!
    private var getQuotaPath: String!

    private var isFetching = false
    private var hotkeyActive = false
    private var isMouseInside = false
    private var fetchTimer: Timer?
    private var syncTimer: Timer?
    private var hotkeyHideTimer: Timer?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let exeURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let macosDir = exeURL.deletingLastPathComponent()
        repoDir = macosDir.lastPathComponent == "macos" ? macosDir.deletingLastPathComponent() : macosDir
        posFile = repoDir.appendingPathComponent("pos.txt")
        pidFile = macosDir.appendingPathComponent("ring.pid")
        getQuotaPath = repoDir.appendingPathComponent("get_quota.py").path

        replaceExistingInstance()
        setupWindows()
        setupObservers()
        registerGlobalHotkey()

        syncVisibility()
        startQuotaFetch()

        fetchTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            self?.startQuotaFetch()
        }
        syncTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.syncVisibility()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        if let href = eventHandlerRef { RemoveEventHandler(href) }
        try? FileManager.default.removeItem(at: pidFile)
    }

    private func replaceExistingInstance() {
        if let raw = try? String(contentsOf: pidFile, encoding: .utf8),
           let oldPid = Int32(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
           oldPid != getpid(), oldPid > 1 {
            kill(oldPid, SIGTERM)
        }
        try? "\(getpid())\n".write(to: pidFile, atomically: true, encoding: .utf8)
    }

    private func setupWindows() {
        let origin = loadSavedOrigin()
        panel = NSPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: 44, height: 44)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        ringView = RingView(frame: NSRect(x: 0, y: 0, width: 44, height: 44))
        panel.contentView = ringView

        tipPanel = TooltipPanel()

        ringView.onMouseEnter = { [weak self] in
            guard let self = self else { return }
            self.isMouseInside = true
            self.hotkeyActive = false
            self.hotkeyHideTimer?.invalidate()
            self.enterHoverUI()
        }
        ringView.onMouseLeave = { [weak self] in
            guard let self = self else { return }
            self.isMouseInside = false
            self.leaveHoverUI()
        }
        ringView.onZoneChange = { [weak self] zone in
            guard let self = self else { return }
            self.tipPanel.update(data: self.ringView.data, isHovered: self.ringView.isHovered, zone: zone)
            self.positionTip()
        }
        ringView.onDragMoved = { [weak self] newOrigin in
            guard let self = self else { return }
            self.tipPanel.orderOut(nil)
            self.panel.setFrameOrigin(newOrigin)
        }
        ringView.onDragEnded = { [weak self] in
            self?.saveCurrentOrigin()
        }
        ringView.onRefresh = { [weak self] in
            self?.startQuotaFetch()
        }
        ringView.onExit = {
            NSApp.terminate(nil)
        }
    }

    private func loadSavedOrigin() -> NSPoint {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var pt = NSPoint(
            x: round(screen.midX - 22),
            y: round(screen.midY - 22)
        )
        if let raw = try? String(contentsOf: posFile, encoding: .utf8) {
            let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",")
            if parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) {
                pt.x = max(screen.minX, min(screen.maxX - 44, CGFloat(x)))
                pt.y = max(screen.minY, min(screen.maxY - 44, CGFloat(y)))
            }
        }
        return pt
    }

    private func saveCurrentOrigin() {
        let o = panel.frame.origin
        try? "\(Int(round(o.x))),\(Int(round(o.y)))\n".write(to: posFile, atomically: true, encoding: .utf8)
    }

    private func positionTip() {
        let pf = panel.frame
        let tf = tipPanel.frame
        let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = pf.maxX + 2
        if x + tf.width > screen.maxX {
            x = pf.minX - tf.width - 2
        }
        let y = pf.midY - tf.height / 2.0
        tipPanel.setFrameOrigin(NSPoint(x: x, y: max(screen.minY, min(screen.maxY - tf.height, y))))
    }

    private func enterHoverUI() {
        let wasHovered = ringView.isHovered
        ringView.isHovered = true
        ringView.needsDisplay = true
        ringView.animateScale(1.14)
        tipPanel.update(data: ringView.data, isHovered: true, zone: ringView.hoverZone)
        positionTip()
        if !wasHovered || !tipPanel.isVisible {
            tipPanel.alphaValue = 0
            tipPanel.orderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                tipPanel.animator().alphaValue = 1
            }
        }
    }

    private func leaveHoverUI() {
        hotkeyActive = false
        hotkeyHideTimer?.invalidate()
        ringView.isHovered = false
        ringView.needsDisplay = true
        ringView.animateScale(1.0)
        tipPanel.orderOut(nil)
    }

    private func setupObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ] {
            nc.addObserver(self, selector: #selector(onWorkspaceChange), name: name, object: nil)
        }
    }

    @objc private func onWorkspaceChange() {
        syncVisibility()
    }

    private func isAntigravityFrontmost() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        if app.processIdentifier == getpid() { return true }
        let name = app.localizedName ?? ""
        let bid = app.bundleIdentifier ?? ""
        return name.localizedCaseInsensitiveContains("antigravity") || bid.localizedCaseInsensitiveContains("antigravity")
    }

    private func syncVisibility() {
        if isAntigravityFrontmost() {
            if !panel.isVisible {
                panel.orderFront(nil)
            }
        } else {
            if panel.isVisible {
                leaveHoverUI()
                panel.orderOut(nil)
            }
        }
    }

    private func registerGlobalHotkey() {
        var hotKeyID = EventHotKeyID(signature: OSType(0x41475952), id: UInt32(1))
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handler: EventHandlerUPP = { _, _, userData in
            guard let ptr = userData else { return noErr }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(ptr).takeUnretainedValue()
            DispatchQueue.main.async {
                delegate.onHotkeyPressed()
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
        RegisterEventHotKey(
            UInt32(kVK_ANSI_Q),
            UInt32(controlKey | optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    private func onHotkeyPressed() {
        guard panel.isVisible else { return }
        if hotkeyActive {
            leaveHoverUI()
        } else {
            hotkeyActive = true
            enterHoverUI()
            startQuotaFetch()
            hotkeyHideTimer?.invalidate()
            hotkeyHideTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                if self.hotkeyActive && !self.isMouseInside {
                    self.leaveHoverUI()
                }
            }
        }
    }

    private func startQuotaFetch() {
        guard !isFetching else { return }
        isFetching = true

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = ["python3", "-B", getQuotaPath]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        proc.terminationHandler = { [weak self] _ in
            let raw = pipe.fileHandleForReading.readDataToEndOfFile()
            let decoded = try? JSONDecoder().decode(QuotaData.self, from: raw)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isFetching = false
                self.ringView.data = decoded
                self.ringView.needsDisplay = true
                self.tipPanel.update(data: decoded, isHovered: self.ringView.isHovered, zone: self.ringView.hoverZone)
                if self.tipPanel.isVisible {
                    self.positionTip()
                }
            }
        }

        do {
            try proc.run()
        } catch {
            isFetching = false
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
