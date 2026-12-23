import AppKit
import AVFoundation
import Vision

// MARK: - Pose engine (runs only during a break)

typealias Joint = VNHumanBodyPoseObservation.JointName

struct PoseReading {
    var seen = false
    var kneesVisible = false
    var ratio: Double? = nil      // (hip - knee) height / torso length; ~0.9 standing, small when squatting
    var neckY: Double? = nil      // neck height in pixels (fallback when knees are out of frame)
    var shoulderW: Double? = nil  // shoulder width in pixels, used as a body-size scale
    var armsUp = false
    var points: [Joint: CGPoint] = [:]   // normalized, Vision coordinates (origin bottom-left)
    var imgW = 640.0
    var imgH = 480.0
}

let skeletonEdges: [(Joint, Joint)] = [
    (.nose, .neck), (.neck, .leftShoulder), (.neck, .rightShoulder),
    (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
    (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
    (.neck, .root), (.root, .leftHip), (.root, .rightHip),
    (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
    (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
]

/// Draws the detected body on top of the camera preview.
final class SkeletonView: NSView {
    private let lines = CAShapeLayer()
    private let dots = CAShapeLayer()
    var mirrored = true

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(lines)
        layer?.addSublayer(dots)
        lines.fillColor = nil
        lines.lineWidth = 5
        lines.lineCap = .round
        dots.lineWidth = 0
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ pts: [Joint: CGPoint], good: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lines.frame = bounds
        dots.frame = bounds
        let color = good ? NSColor.systemGreen : NSColor.systemOrange
        lines.strokeColor = color.cgColor
        dots.fillColor = NSColor.white.cgColor
        func v(_ p: CGPoint) -> CGPoint {
            let x = mirrored ? 1 - p.x : p.x
            return CGPoint(x: x * bounds.width, y: p.y * bounds.height)
        }
        let path = CGMutablePath()
        for (a, b) in skeletonEdges {
            if let pa = pts[a], let pb = pts[b] {
                path.move(to: v(pa))
                path.addLine(to: v(pb))
            }
        }
        lines.path = path
        let dp = CGMutablePath()
        for (_, p) in pts {
            let q = v(p)
            dp.addEllipse(in: CGRect(x: q.x - 6, y: q.y - 6, width: 12, height: 12))
        }
        dots.path = dp
        CATransaction.commit()
    }
}

/// USB cameras first, then the Mac's own. Never an iPhone or iPad (Continuity Camera) or Desk View:
/// macOS prefers a nearby iPhone, but pose tracking works poorly with it.
func pickCamera() -> AVCaptureDevice? {
    var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
    if #available(macOS 14.0, *) { types.append(.external) } else { types.append(.externalUnknown) }
    let all = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
    let usable = all.filter { d in
        let name = (d.localizedName + " " + d.modelID).lowercased()
        return d.isConnected && !["iphone", "ipad", "continuity", "desk view"].contains { name.contains($0) }
    }
    return usable.first { $0.deviceType != .builtInWideAngleCamera } ?? usable.first
}

final class PoseEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "quickbreak.pose")
    private var frame = 0
    var onUpdate: ((PoseReading) -> Void)?

    func start() -> Bool {
        guard let dev = pickCamera(),
              let input = try? AVCaptureDeviceInput(device: dev) else { return false }
        session.beginConfiguration()
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        if session.canAddInput(input) { session.addInput(input) }
        let out = AVCaptureVideoDataOutput()
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(out) { session.addOutput(out) }
        session.commitConfiguration()
        queue.async { self.session.startRunning() }
        return true
    }

    func stop() {
        onUpdate = nil
        queue.async {
            self.session.stopRunning()
            for i in self.session.inputs { self.session.removeInput(i) }
            for o in self.session.outputs { self.session.removeOutput(o) }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        frame += 1
        if frame % 2 != 0 { return }   // ~15 fps
        var r = PoseReading()
        let req = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cmSampleBuffer: sampleBuffer, orientation: .up, options: [:])
        var imgW = 640.0, imgH = 480.0
        if let pb = CMSampleBufferGetImageBuffer(sampleBuffer) {
            imgW = Double(CVPixelBufferGetWidth(pb))
            imgH = Double(CVPixelBufferGetHeight(pb))
        }
        r.imgW = imgW
        r.imgH = imgH
        do {
            try handler.perform([req])
            if let obs = req.results?.first {
                let pts = try obs.recognizedPoints(.all)
                func p(_ j: Joint) -> CGPoint? {
                    if let q = pts[j], q.confidence > 0.2 { return q.location }
                    return nil
                }
                for (j, q) in pts where q.confidence > 0.2 { r.points[j] = q.location }
                if let ls = p(.leftShoulder), let rs = p(.rightShoulder) {
                    let dx = Double(ls.x - rs.x) * imgW, dy = Double(ls.y - rs.y) * imgH
                    r.shoulderW = (dx * dx + dy * dy).squareRoot()
                }
                func avg(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
                    if let a = a, let b = b { return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
                    return a ?? b
                }
                let hip = avg(p(.leftHip), p(.rightHip))
                let knee = avg(p(.leftKnee), p(.rightKnee))
                let neck = p(.neck) ?? avg(p(.leftShoulder), p(.rightShoulder))
                let head = p(.nose) ?? neck
                r.seen = neck != nil || hip != nil
                if let n = neck { r.neckY = Double(n.y) * imgH }
                if let h = head, let l = p(.leftWrist), let w = p(.rightWrist),
                   l.y > h.y + 0.03, w.y > h.y + 0.03 {
                    r.armsUp = true
                }
                if let h = hip, let k = knee, let n = neck {
                    r.kneesVisible = true
                    let torso = n.y - h.y
                    if torso > 0.04 { r.ratio = Double((h.y - k.y) / torso) }
                }
            }
        } catch {}
        let reading = r
        DispatchQueue.main.async { self.onUpdate?(reading) }
    }
}
