import Flutter
import UIKit
import ARKit
import SceneKit
import CoreLocation
import simd

public class CampusArPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "msutcto/campus_ar/availability", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { call, result in
            guard call.method == "check" else { result(FlutterMethodNotImplemented); return }
            result(ARWorldTrackingConfiguration.isSupported ? "installed" : "unsupported")
        }
        registrar.register(CampusArFactory(messenger: registrar.messenger()), withId: "msutcto/campus_ar")
    }
}

private class CampusArFactory: NSObject, FlutterPlatformViewFactory {
    let messenger: FlutterBinaryMessenger
    init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }
    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }
    func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?) -> FlutterPlatformView {
        CampusArView(frame: frame, id: id, messenger: messenger, packet: args as? [String: Any] ?? [:])
    }
}

private class CampusArView: NSObject, FlutterPlatformView, ARSCNViewDelegate, ARSessionDelegate {
    let scene: ARSCNView
    let channel: FlutterMethodChannel
    let lock = NSLock()
    var packet: [String: Any]
    var origin: CLLocationCoordinate2D?
    var groundAnchor: ARAnchor?
    var groundNode: SCNNode?
    var alignmentStartedAt: TimeInterval?
    var estimatedGround = false
    var arrows: [SCNNode] = []
    let pin = SCNNode()
    var lastEvent: TimeInterval = 0
    var arrowTemplate = SCNNode()
    var turnArrowTemplate = SCNNode()
    var pinMaterials: [(SCNMaterial, UIColor)] = []
    var observers: [NSObjectProtocol] = []
    var active = true

    init(frame: CGRect, id: Int64, messenger: FlutterBinaryMessenger, packet: [String: Any]) {
        scene = ARSCNView(frame: frame)
        channel = FlutterMethodChannel(name: "msutcto/campus_ar/\(id)", binaryMessenger: messenger)
        self.packet = packet
        super.init()
        scene.delegate = self
        scene.session.delegate = self
        scene.automaticallyUpdatesLighting = true
        scene.autoenablesDefaultLighting = true
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { result(nil); return }
            if call.method == "suspend" {
                self.active = false; self.scene.session.pause(); result(nil)
            } else if call.method == "update" {
                self.lock.lock(); self.packet = call.arguments as? [String: Any] ?? self.packet; self.lock.unlock()
                if self.scene.session.currentFrame == nil { self.start() }
                result(nil)
            } else if call.method == "recalibrate" {
                self.lock.lock()
                self.resetAlignment()
                self.lock.unlock(); result(nil)
            } else { result(FlutterMethodNotImplemented) }
        }
        arrowTemplate = makeModel(packet["arrowModel"])
        turnArrowTemplate = makeModel(packet["arrowModel"], turn: true)
        let destinationModel = makeModel(packet["pinModel"])
        pin.addChildNode(destinationModel)
        destinationModel.enumerateChildNodes { node, _ in
            for material in node.geometry?.materials ?? [] {
                self.pinMaterials.append((material, material.diffuse.contents as? UIColor ?? .white))
            }
        }
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.active = false; self?.scene.session.pause() })
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.active = true; self?.start() })
        start()
    }
    deinit {
        active = false
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        scene.session.pause(); channel.setMethodCallHandler(nil)
    }
    func view() -> UIView { scene }
    func start() {
        guard ARWorldTrackingConfiguration.isSupported else { emit(["status": "ARKit world tracking is not supported on this device", "error": true]); return }
        let config = ARWorldTrackingConfiguration()
        config.worldAlignment = .gravityAndHeading
        config.planeDetection = [.horizontal]
        scene.session.run(config)
    }
    func session(_ session: ARSession, didFailWithError error: Error) {
        emit(["status": "AR unavailable: \(error.localizedDescription)", "error": true])
    }
    func sessionWasInterrupted(_ session: ARSession) { emit(["status": "AR session interrupted", "tracking": false]) }
    func sessionInterruptionEnded(_ session: ARSession) {
        lock.lock(); resetAlignment(); lock.unlock()
        start()
    }
    func resetAlignment() {
        if let anchor = groundAnchor { scene.session.remove(anchor: anchor) }
        groundAnchor = nil; origin = nil; alignmentStartedAt = nil
        groundNode?.removeFromParentNode(); groundNode = nil; arrows.removeAll()
    }
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard active, let frame = scene.session.currentFrame else { return }
        lock.lock(); defer { lock.unlock() }
        let p = packet
        let fixAge = Date().timeIntervalSince1970 * 1000 - value(p, "timestamp")
        guard (-5000.0...15000.0).contains(fixAge), groundAnchor != nil || fixAge <= 5000 else { groundNode?.isHidden = true; alignmentStartedAt = nil; report(time, status: "Finding your current location", tracking: false); return }
        guard case .normal = frame.camera.trackingState else { groundNode?.isHidden = true; alignmentStartedAt = nil; report(time, status: "Move slowly to restore AR tracking", tracking: false); return }
        let accuracy = value(p, "accuracy")
        guard accuracy > 0, accuracy <= 15 else { groundNode?.isHidden = true; alignmentStartedAt = nil; report(time, status: "Improving GPS for walkway arrows. Try an open area.", tracking: false); return }
        let points = p["arrows"] as? [[String: Any]] ?? []
        guard !points.isEmpty || (p["showArrivalPin"] as? Bool) == true else {
            groundNode?.isHidden = true; alignmentStartedAt = nil
            report(time, status: "Move near the highlighted walkway to see AR arrows.", tracking: false); return
        }
        let camera = frame.camera.transform
        if groundAnchor == nil {
            let planes = frame.anchors.compactMap { $0 as? ARPlaneAnchor }.filter { plane in
                let delta = camera.columns.3.y - plane.transform.columns.3.y
                return plane.alignment == .horizontal && delta > 0.6 && delta < 2.6 && hypot(camera.columns.3.x - plane.transform.columns.3.x, camera.columns.3.z - plane.transform.columns.3.z) < 6
            }
            let floor = planes.min(by: {
                abs(camera.columns.3.y - $0.transform.columns.3.y - 1.5) < abs(camera.columns.3.y - $1.transform.columns.3.y - 1.5)
            })
            if alignmentStartedAt == nil { alignmentStartedAt = time }
            if floor == nil && time - (alignmentStartedAt ?? time) < 2 {
                report(time, status: "Aligning arrows with the walkway…", tracking: false); return
            }
            estimatedGround = floor == nil
            let floorY = floor?.transform.columns.3.y ?? (camera.columns.3.y - 1.5)
            var transform = matrix_identity_float4x4
            transform.columns.3 = SIMD4(camera.columns.3.x, floorY, camera.columns.3.z, 1)
            let anchor = ARAnchor(transform: transform)
            groundAnchor = anchor
            origin = CLLocationCoordinate2D(latitude: value(p,"lat"), longitude: value(p,"lng"))
            scene.session.add(anchor: anchor)
        }
        guard let anchor = groundAnchor, let anchorNode = scene.node(for: anchor) else { return }
        if groundNode == nil {
            let root = SCNNode(); anchorNode.addChildNode(root); groundNode = root; root.addChildNode(pin)
        }
        guard let root = groundNode else { return }
        root.isHidden = false
        while arrows.count < points.count {
            let arrow = SCNNode()
            arrow.addChildNode(arrowTemplate.clone())
            arrow.addChildNode(turnArrowTemplate.clone())
            root.addChildNode(arrow)
            arrows.append(arrow)
        }
        while arrows.count > points.count { arrows.removeLast().removeFromParentNode() }
        let bearing = value(p,"bearing")
        for (index, point) in points.enumerated() {
            arrows[index].opacity = CGFloat((point["opacity"] as? NSNumber)?.doubleValue ?? 1)
            let turn = value(point, "turn") > 0
            arrows[index].childNodes[0].isHidden = turn
            arrows[index].childNodes[1].isHidden = !turn
            arrows[index].simdPosition = world(value(point,"lat"), value(point,"lng"), 0.95)
            arrows[index].simdOrientation = simd_quatf(angle: -Float(value(point,"bearing") * .pi / 180), axis: SIMD3(0,1,0))
        }
        let dest = p["destination"] as? [String: Any] ?? [:]
        pin.isHidden = p["showArrivalPin"] as? Bool != true
        pin.simdPosition = world(value(dest,"lat"), value(dest,"lng"), 1.1)
        let forward = -SIMD3(camera.columns.2.x,camera.columns.2.y,camera.columns.2.z)
        let arrowVisible = arrows.contains { arrow in
            guard arrow.opacity > 0, !arrow.childNodes.isEmpty else { return false }
            let center = arrow.worldPosition
            let projected = scene.projectPoint(center)
            let delta = SIMD3(center.x-camera.columns.3.x,center.y-camera.columns.3.y,center.z-camera.columns.3.z)
            return simd_dot(delta,forward)>0 && projected.z>=0 && projected.z<=1 &&
                projected.x>=0 && Double(projected.x)<=Double(scene.bounds.width) &&
                projected.y>=0 && Double(projected.y)<=Double(scene.bounds.height)
        }
        let heading = (p["deviceHeading"] as? NSNumber)?.doubleValue
            ?? wrap(Double(atan2(forward.x,-forward.z)) * 180 / .pi)
        // ARKit remains north aligned for world anchors; use fused yaw for HUD guidance.
        pin.simdOrientation = simd_quatf(angle: Float(time.truncatingRemainder(dividingBy: 16) * 2 * .pi / 16), axis: SIMD3(0,1,0))
        let arrived = p["arrived"] as? Bool ?? false
        let pulse = Float(0.5 + 0.5 * sin(time * 3))
        pin.simdScale = SIMD3(repeating: arrived ? 1 + 0.04 * pulse : 1)
        let gold = UIColor(red: 1, green: 179.0/255.0, blue: 0, alpha: 1)
        for (material, baseColor) in pinMaterials {
            material.diffuse.contents = arrived ? gold : baseColor
            material.emission.contents = arrived ? gold.withAlphaComponent(CGFloat(0.45 + 0.55 * pulse)) : UIColor.black
            material.emission.intensity = arrived ? CGFloat(0.6 + 0.4 * pulse) : 0
        }
        scene.pointOfView?.camera?.wantsHDR = true
        scene.pointOfView?.camera?.bloomIntensity = arrived ? CGFloat(0.6 + 0.4 * pulse) : 0
        let label = pin.convertPosition(SCNVector3(0,1.15,0), to: nil)
        let projected = scene.projectPoint(label)
        let delta = SIMD3(label.x-camera.columns.3.x,label.y-camera.columns.3.y,label.z-camera.columns.3.z)
        let inFront = simd_dot(delta,forward)>0 && projected.z>=0 && projected.z<=1
        let screen: [Double]? = !pin.isHidden && inFront && scene.bounds.width>0 && scene.bounds.height>0 ? [Double(projected.x)/Double(scene.bounds.width),Double(projected.y)/Double(scene.bounds.height)] : nil
        let aligned = estimatedGround ? "Arrows anchored · walkway height estimated" : "Arrows anchored to the walkway"
        report(time, status: aligned, tracking: true, screen: screen, heading: heading, bearing: bearing, arrowVisible: arrowVisible)
    }
    func world(_ lat: Double, _ lng: Double, _ y: Float) -> SIMD3<Float> {
        guard let origin = origin else { return .zero }
        let north = (lat-origin.latitude) * .pi / 180 * 6371000
        let east = (lng-origin.longitude) * .pi / 180 * 6371000 * cos(origin.latitude * .pi / 180)
        // ARKit gravityAndHeading: +X east, -Z north, +Y up.
        return SIMD3(Float(east), y, -Float(north))
    }
    func makeModel(_ raw: Any?, turn: Bool = false) -> SCNNode {
        let root = SCNNode()
        for part in raw as? [[String: Any]] ?? [] {
            guard let positions = part["positions"] as? FlutterStandardTypedData,
                  let normals = part["normals"] as? FlutterStandardTypedData,
                  let color = part["color"] as? [NSNumber], color.count == 4 else { continue }
            let count = positions.data.count / 12
            let vertices = SCNGeometrySource(data: positions.data, semantic: .vertex, vectorCount: count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
            let normalSource = SCNGeometrySource(data: normals.data, semantic: .normal, vectorCount: count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
            let element = SCNGeometryElement(indices: (0..<count).map { Int32($0) }, primitiveType: .triangles)
            let geometry = SCNGeometry(sources: [vertices, normalSource], elements: [element])
            let material = SCNMaterial()
            material.diffuse.contents = turn
                ? UIColor(red: 1, green: 0.68, blue: 0.08, alpha: 1)
                : UIColor(red: CGFloat(color[0].doubleValue), green: CGFloat(color[1].doubleValue), blue: CGFloat(color[2].doubleValue), alpha: CGFloat(color[3].doubleValue))
            material.isDoubleSided = true
            geometry.materials = [material]
            root.addChildNode(SCNNode(geometry: geometry))
        }
        return root
    }
    func report(_ time: TimeInterval, status: String, tracking: Bool, screen: [Double]? = nil, heading: Double? = nil, bearing: Double = 0, arrowVisible: Bool = false) {
        guard time-lastEvent>=0.1 else { return }; lastEvent=time
        var data: [String: Any] = ["status":status,"tracking":tracking,"arrowVisible":arrowVisible]
        data["screen"] = screen.map { $0 as Any } ?? NSNull()
        if let heading = heading { data["deviceHeading"]=heading; data["relativeYaw"]=wrap(bearing-heading) }
        emit(data)
    }
    func emit(_ data: [String: Any]) { DispatchQueue.main.async { [weak self] in self?.channel.invokeMethod("frame", arguments: data) } }
    func value(_ p: [String: Any], _ name: String) -> Double { (p[name] as? NSNumber)?.doubleValue ?? 0 }
    func wrap(_ angle: Double) -> Double { (angle.truncatingRemainder(dividingBy:360)+360).truncatingRemainder(dividingBy:360) }
}
