import AppKit
let a = CommandLine.arguments, cols = Int(a[2])!, w = 640
let ims = a[3...].map { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: $0)))!.cgImage! }
let h = ims.map { $0.height * w / $0.width }.max()!, rows = (ims.count + cols - 1) / cols
let c = CGContext(data: nil, width: cols*w, height: rows*h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: cols*w, height: rows*h)); c.interpolationQuality = .high
for (k, i) in ims.enumerated() { c.draw(i, in: CGRect(x: k%cols*w, y: (rows-1-k/cols)*h, width: w, height: i.height*w/i.width)) }
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
