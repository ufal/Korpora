import CoreGraphics
import Foundation
import ImageIO
import KorporaEngine

// help-shots import NAME FILE...   imports a corpus as Korpora does (UD metadata included), into the corpora folder
//                                  named by $KORPORA_DEFAULT_CORPORA_DIRECTORY
// help-shots windows OWNER         lists the on-screen windows of an app, front to back: id, width x height, title
// help-shots collocation ATTRIBUTE [ANCHOR]
//                                  prints a collocation form (CollocationSpec) as JSON, as a document saves it
// help-shots shoot OWNER TITLE OUT.png
//                                  captures the front window whose title contains TITLE, with the app's windows in
//                                  front of it that overlap it (a sheet, a popover, a menu), as one PNG
// Used by scripts/help-screenshots.sh (docs/help.md, step 4).

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("help-shots: \(message)\n".utf8))
    exit(1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "import":
    guard arguments.count >= 3 else { fail("import NAME FILE...") }
    let name = arguments[1]
    let inputs = arguments.dropFirst(2).map { URL(fileURLWithPath: $0) }
    let done = DispatchSemaphore(value: 0)
    Task {
        do {
            let url = try await CorpusImporter.importCorpus(name: name, inputs: inputs)
            print("imported \(name): \(url.path)")
        } catch {
            FileHandle.standardError.write(Data("help-shots: \(error)\n".utf8))
            exit(1)
        }
        done.signal()
    }
    done.wait()
case "windows":
    guard arguments.count == 2 else { fail("windows OWNER") }
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    for window in list where window[kCGWindowOwnerName as String] as? String == arguments[1]
        && window[kCGWindowLayer as String] as? Int == 0 {
        let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
        let width = bounds["Width"] as? Int ?? 0, height = bounds["Height"] as? Int ?? 0
        print("\(window[kCGWindowNumber as String]!)\t\(width)x\(height)\t\(window[kCGWindowName as String] as? String ?? "")")
    }
case "collocation":
    // The JSON of a collocation form as Korpora saves it (CollocationSpec), for a document's analysis window:
    // collocation ATTRIBUTE [ANCHOR]
    guard arguments.count >= 2 else { fail("collocation ATTRIBUTE [ANCHOR]") }
    let spec = CollocationSpec(attribute: arguments[1], anchor: arguments.count > 2 ? arguments[2] : nil)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    print(String(decoding: try! encoder.encode(spec), as: UTF8.self))
case "shoot":
    guard arguments.count == 4 else { fail("shoot OWNER TITLE OUT.png") }
    shoot(owner: arguments[1], title: arguments[2], to: URL(fileURLWithPath: arguments[3]))
default:
    fail("import NAME FILE... | windows OWNER | shoot OWNER TITLE OUT.png")
}

struct ShotWindow {
    var id: Int
    var bounds: CGRect
    var title: String
}

func windows(of owner: String) -> [ShotWindow] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { window in
        guard window[kCGWindowOwnerName as String] as? String == owner,
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary), rect.width > 1, rect.height > 1
        else { return nil }
        return ShotWindow(id: window[kCGWindowNumber as String] as! Int, bounds: rect,
                          title: window[kCGWindowName as String] as? String ?? "")
    }
}

func shoot(owner: String, title: String, to output: URL) {
    let all = windows(of: owner) // front to back
    guard let mainIndex = all.firstIndex(where: { $0.title.contains(title) && $0.bounds.width > 100 }) else {
        fail("no \(owner) window titled like \"\(title)\": \(all.map(\.title))")
    }
    let main = all[mainIndex]
    // The main window and what is in front of it over it, drawn back to front.
    let parts = ([main] + all[..<mainIndex].filter { $0.bounds.intersects(main.bounds) }.reversed())
    let union = parts.dropFirst().reduce(main.bounds) { $0.union($1.bounds) }
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("help-shots-\(getpid())")
    try? FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temporary) }
    var images: [(CGImage, CGRect)] = []
    for (index, part) in parts.enumerated() {
        let file = temporary.appendingPathComponent("\(part.id).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // The window itself (its own rounded corners, no desktop); what is in front of it (a sheet, a popover, both
        // translucent) as the screen shows it there.
        let r = part.bounds
        process.arguments = index == 0 ? ["-o", "-x", "-l", String(part.id), file.path]
            : ["-x", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", file.path]
        try? process.run()
        process.waitUntilExit()
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("couldn't capture window \(part.id)") }
        images.append((image, part.bounds))
    }
    let scale = CGFloat(images[0].0.width) / main.bounds.width // 2 on a Retina screen
    let width = Int(union.width * scale), height = Int(union.height * scale)
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("no context") }
    for (image, bounds) in images {
        // Window bounds are top-left based; the context is bottom-left based.
        let x = (bounds.minX - union.minX) * scale
        let y = (union.maxY - bounds.maxY) * scale
        context.draw(image, in: CGRect(x: x, y: y, width: bounds.width * scale, height: bounds.height * scale))
    }
    guard let result = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil) else { fail("no image") }
    CGImageDestinationAddImage(destination, result, nil)
    guard CGImageDestinationFinalize(destination) else { fail("couldn't write \(output.path)") }
    print("\(output.lastPathComponent): \(width)x\(height)")
}
