// Renders 60 views of a textured box and cylinder into <dir> as a stand-in for a real
// capture, so the reconstruction pipeline can be checked without an iPhone.
// usage: swiftc -O -o /tmp/render scripts/render-test-scan.swift && /tmp/render <dir>
import AppKit
import SceneKit

guard CommandLine.arguments.count == 2 else {
    print("usage: render-test-scan <output-dir>")
    exit(1)
}
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
// Noise texture so the photogrammetry has features to match.
func noise(_ seed: UInt64) -> NSImage {
    let size = 512
    var rng = seed
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let px = rep.bitmapData!, bpr = rep.bytesPerRow
    for y in 0..<size/8 { for x in 0..<size/8 {
        rng = rng &* 6364136223846793005 &+ 1442695040888963407
        let rgb = [UInt8(rng >> 56 & 255), UInt8(rng >> 48 & 255), UInt8(rng >> 40 & 255)]
        for dy in 0..<8 { for dx in 0..<8 { for ch in 0..<3 { px[(y*8+dy)*bpr + (x*8+dx)*3 + ch] = rgb[ch] } } }
    }}
    let img = NSImage(size: NSSize(width: size, height: size)); img.addRepresentation(rep); return img
}
let scene = SCNScene()
scene.background.contents = NSColor(white: 0.85, alpha: 1)
// 8 x 4 x 6 cm object (in metres) on a textured floor
let box = SCNBox(width: 0.08, height: 0.04, length: 0.06, chamferRadius: 0.005)
box.firstMaterial?.diffuse.contents = noise(1)
let node = SCNNode(geometry: box); node.position = SCNVector3(0, 0.02, 0); scene.rootNode.addChildNode(node)
let cyl = SCNCylinder(radius: 0.012, height: 0.04); cyl.firstMaterial?.diffuse.contents = noise(2)
let c = SCNNode(geometry: cyl); c.position = SCNVector3(0.02, 0.06, 0); scene.rootNode.addChildNode(c)
let floor = SCNPlane(width: 0.6, height: 0.6); floor.firstMaterial?.diffuse.contents = noise(3)
let f = SCNNode(geometry: floor); f.eulerAngles.x = -.pi/2; scene.rootNode.addChildNode(f)
let light = SCNNode(); light.light = SCNLight(); light.light!.type = .ambient; light.light!.intensity = 900; scene.rootNode.addChildNode(light)
let cam = SCNNode(); cam.camera = SCNCamera(); cam.camera!.fieldOfView = 50; cam.camera!.zNear = 0.01; scene.rootNode.addChildNode(cam)
let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil); r.scene = scene; r.pointOfView = cam
var i = 0
for (elev, n) in [(Float(20), 24), (Float(40), 20), (Float(60), 16)] {
    for k in 0..<n {
        let az = Float(k) / Float(n) * 2 * .pi, e = elev * .pi / 180, d: Float = 0.25
        cam.position = SCNVector3(d * cos(e) * sin(az), 0.03 + d * sin(e), d * cos(e) * cos(az))
        cam.look(at: SCNVector3(0, 0.03, 0))
        let img = r.snapshot(atTime: 0, with: CGSize(width: 1600, height: 1200), antialiasingMode: .multisampling4X)
        let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
        try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])!.write(to: out.appendingPathComponent(String(format: "IMG_%03d.jpg", i)))
        i += 1
    }
}
print("rendered \(i)")
