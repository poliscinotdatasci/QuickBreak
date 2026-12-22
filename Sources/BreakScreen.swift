import AppKit
import AVFoundation

// MARK: - Break screen

final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { return true }
    override var canBecomeMain: Bool { return true }
}

func makeLabel(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular,
               _ color: NSColor = .white) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.font = NSFont.systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.alignment = .center
    return l
}

final class BreakController: NSObject {
    let cfg: Config
    var onFinish: ((Bool) -> Void)?
    private var windows: [NSWindow] = []
    private let engine = PoseEngine()
    private var timer: Timer?
    private var deadline = Date()
    private var finished = false
    private var routine: [Exercise] = []
    private var index = 0
    private var exStart = Date()
    private var pausedUntil = Date.distantPast   // short pause between exercises
    private var skipTarget: ClosureTarget?

    private let header = makeLabel("", 18, .regular, NSColor(white: 0.65, alpha: 1))
    private let nameLabel = makeLabel("", 40, .bold)
    private let howLabel = makeLabel("", 20, .regular, NSColor(white: 0.88, alpha: 1))
    private let meter = makeLabel("", 20, .regular, NSColor(white: 0.85, alpha: 1))
    private let progress = makeLabel("", 28, .semibold)
    private let hint = makeLabel("", 18, .regular, NSColor(white: 0.75, alpha: 1))
    private let countdown = makeLabel("", 16, .regular, NSColor(white: 0.55, alpha: 1))
    private let skeleton = SkeletonView(frame: .zero)

    init(cfg: Config) {
        self.cfg = cfg
        super.init()
        routine = nextRoutine(cfg)
    }

    func begin() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: present(camera: true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async { self.present(camera: ok) }
            }
        default: present(camera: false)
        }
    }

    private func present(camera: Bool) {
        deadline = Date().addingTimeInterval(cfg.breakLockMin * 60)
        let cameraOK = camera && engine.start()
        NSApp.activate(ignoringOtherApps: true)
        for (i, screen) in NSScreen.screens.enumerated() {
            let w = KeyWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.isReleasedWhenClosed = false
            w.backgroundColor = NSColor(white: 0.07, alpha: 0.97)
            w.setFrame(screen.frame, display: false)
            let content = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            w.contentView = content
            if i == 0 { buildMain(in: content, camera: cameraOK) } else {
                let l = makeLabel(L("休息时间 · 请看主屏幕", "Break time · see your main screen"), 28, .semibold)
                l.translatesAutoresizingMaskIntoConstraints = false
                content.addSubview(l)
                l.centerXAnchor.constraint(equalTo: content.centerXAnchor).isActive = true
                l.centerYAnchor.constraint(equalTo: content.centerYAnchor).isActive = true
            }
            w.makeKeyAndOrderFront(nil)
            windows.append(w)
        }
        showExercise()
        if cameraOK {
            engine.onUpdate = { [weak self] r in self?.handle(r) }
        } else {
            hint.stringValue = L("摄像头不可用：时间到会自动解锁", "Camera unavailable: this unlocks by itself when the time is up")
        }
        tickCountdown()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tickCountdown() }
    }

    private func buildMain(in content: NSView, camera: Bool) {
        howLabel.maximumNumberOfLines = 3
        howLabel.lineBreakMode = .byWordWrapping
        howLabel.cell?.usesSingleLineMode = false
        howLabel.cell?.wraps = true
        howLabel.preferredMaxLayoutWidth = 680
        var views: [NSView] = [header, nameLabel, howLabel]
        if camera {
            let pv = NSView()
            let pl = AVCaptureVideoPreviewLayer(session: engine.session)
            pl.videoGravity = .resizeAspectFill
            pl.cornerRadius = 14
            pl.masksToBounds = true
            if let c = pl.connection, c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = true
            }
            pv.layer = pl
            pv.wantsLayer = true
            skeleton.mirrored = pl.connection?.isVideoMirrored ?? true
            let box = NSView()
            box.translatesAutoresizingMaskIntoConstraints = false
            let boxH = max(240, min(480, content.bounds.height - 470))   // smaller on small screens
            box.widthAnchor.constraint(equalToConstant: boxH * 4 / 3).isActive = true
            box.heightAnchor.constraint(equalToConstant: boxH).isActive = true
            for v in [pv, skeleton] as [NSView] {
                v.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(v)
                v.leadingAnchor.constraint(equalTo: box.leadingAnchor).isActive = true
                v.trailingAnchor.constraint(equalTo: box.trailingAnchor).isActive = true
                v.topAnchor.constraint(equalTo: box.topAnchor).isActive = true
                v.bottomAnchor.constraint(equalTo: box.bottomAnchor).isActive = true
            }
            views.append(box)
            meter.font = NSFont.monospacedSystemFont(ofSize: 20, weight: .regular)
            views.append(meter)
        }
        let skip = ClosureTarget { [weak self] in self?.skipExercise() }
        skipTarget = skip
        let skipButton = NSButton(title: L("这个动作认不出来，跳过", "Not being recognized? Skip this move"), target: skip, action: #selector(ClosureTarget.fire))
        skipButton.bezelStyle = .rounded
        let water = makeLabel(L("顺手倒杯水 💧", "Grab some water too 💧"), 16, .regular, NSColor(calibratedRed: 0.55, green: 0.8, blue: 1, alpha: 1))
        views += [progress, hint, skipButton, water, countdown]
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.setCustomSpacing(4, after: header)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        stack.centerXAnchor.constraint(equalTo: content.centerXAnchor).isActive = true
        stack.centerYAnchor.constraint(equalTo: content.centerYAnchor).isActive = true
    }

    private var current: Exercise? { return index < routine.count ? routine[index] : nil }

    private func showExercise() {
        guard let ex = current else { return }
        let parts = routine.map { $0.region.components(separatedBy: " · ").first ?? $0.region }
        header.stringValue = L("第 \(index + 1) / \(routine.count) 个动作 · ", "Move \(index + 1) of \(routine.count) · ") + parts.enumerated().map {
            $0.offset < index ? "✓\($0.element)" : ($0.offset == index ? L("【\($0.element)】", "[\($0.element)]") : $0.element)
        }.joined(separator: "  ")
        nameLabel.stringValue = L("\(ex.region)：\(ex.name)", "\(ex.region): \(ex.name)")
        howLabel.stringValue = ex.how
        progress.stringValue = " "
        meter.stringValue = " "
        exStart = Date()
    }

    private func handle(_ r: PoseReading) {
        if finished { return }
        guard let ex = current else { return }
        let now = Date()
        if now < pausedUntil {
            skeleton.update(r.points, good: true)
            return
        }
        let s = ex.step(Body(r: r), now: now)
        skeleton.update(r.points, good: s.meter != nil)
        progress.stringValue = s.text
        if !r.seen {
            hint.stringValue = L("看不到你：站到摄像头前，直到画面里出现骨架线", "Can't see you: stand in front of the camera until lines appear on your body")
        } else if s.meter == nil {
            hint.stringValue = ex.needs
        } else {
            hint.stringValue = L("骨架是绿色的，跟着做就行", "Green lines mean you are being tracked. Follow along")
        }
        if let m = s.meter {
            let n = 10, filled = max(0, min(n, Int((m * Double(n)).rounded())))
            meter.stringValue = L("动作幅度  ", "Range  ") + String(repeating: "█", count: filled)
                + String(repeating: "░", count: n - filled) + (m >= 1 ? L("  ✓ 到位", "  ✓ good") : "")
        } else {
            meter.stringValue = L("动作幅度  ░░░░░░░░░░", "Range  ░░░░░░░░░░")
        }
        if s.ding { NSSound(named: "Tink")?.play() }
        if s.done { completeExercise(skipped: false) }
    }

    private func completeExercise(skipped: Bool) {
        guard let ex = current else { return }
        logEvent("exercise", ["name": ex.name, "region": ex.region, "skipped": skipped,
                              "sec": Int(Date().timeIntervalSince(exStart))])
        if !skipped { NSSound(named: "Glass")?.play() }
        index += 1
        if index >= routine.count {
            finish(done: true)
            return
        }
        progress.stringValue = skipped ? L("已跳过", "Skipped") : L("✓ 完成，下一个", "✓ Done, next one")
        pausedUntil = Date().addingTimeInterval(1.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.showExercise() }
    }

    private func skipExercise() {
        if finished || Date() < pausedUntil { return }
        completeExercise(skipped: true)
    }

    private func tickCountdown() {
        let left = Int(deadline.timeIntervalSinceNow.rounded(.up))
        if left <= 0 { finish(done: false); return }
        countdown.stringValue = String(format: L("不做也行：%d:%02d 后自动解锁", "Not now? Unlocks by itself in %d:%02d"), left / 60, left % 60)
    }

    private func finish(done: Bool) {
        if finished { return }
        finished = true
        timer?.invalidate()
        engine.stop()
        if done {
            nameLabel.stringValue = L("全部完成 ✓", "All done ✓")
            howLabel.stringValue = L("全身都活动过了", "You moved from head to toe")
            progress.stringValue = " "
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.close(done: done) }
        } else {
            close(done: done)
        }
    }

    private func close(done: Bool) {
        for w in windows { w.orderOut(nil); w.close() }
        windows.removeAll()
        onFinish?(done)
    }
}
