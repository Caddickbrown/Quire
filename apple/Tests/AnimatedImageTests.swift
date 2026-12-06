//
//  AnimatedImageTests.swift
//  QuireTests
//
//  Animated GIFs and ink-only images (Models/AnimatedImage.swift): telling
//  them apart, frame timing, decoding within a memory budget, which clipboard
//  type a paste keeps, and that storing one never changes its bytes. Fixtures
//  are drawn here with ImageIO; nothing is read from a real journal.
//

import XCTest
import ImageIO
import UniformTypeIdentifiers

enum ImageFixtures {
    /// `count` frames of a `side`-pixel square, each a different shade, so frames differ.
    static func frames(_ count: Int, side: Int, transparentPaper: Bool = false) -> [CGImage] {
        (0..<count).map { i in
            let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            if !transparentPaper {
                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            }
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            let w = side / max(1, count)
            ctx.fill(CGRect(x: i * w, y: 0, width: max(1, w), height: side))
            return ctx.makeImage()!
        }
    }

    /// A GIF; `loop` nil leaves the NETSCAPE loop block out.
    static func gif(frames: [CGImage], delay: Double = 0.1, loop: Int? = 0) -> Data {
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.gif.identifier as CFString, frames.count, nil)!
        if let loop {
            CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: loop]] as CFDictionary)
        }
        for f in frames {
            CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    static func png(_ image: CGImage) -> Data {
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    /// A `tEXt` chunk (keyword, NUL, value, CRC) put in before IEND.
    static func withTextChunk(_ png: Data, keyword: String = "quire-ink", value: String = "1") -> Data {
        var body = Data("tEXt".utf8)
        body += Data(keyword.utf8) + Data([0]) + Data(value.utf8)
        var chunk = Data()
        let len = UInt32(body.count - 4).bigEndian
        withUnsafeBytes(of: len) { chunk += Data($0) }
        chunk += body
        let crc = crc32(body).bigEndian
        withUnsafeBytes(of: crc) { chunk += Data($0) }
        var out = png
        out.insert(contentsOf: chunk, at: png.count - 12)   // IEND is the last 12 bytes
        return out
    }

    /// A comment extension (0x21 0xFE, sub-blocks, 0) before the trailer.
    static func withComment(_ gif: Data, _ text: String = "quire-ink=1") -> Data {
        var block = Data([0x21, 0xFE])
        let bytes = Array(text.utf8)
        var i = 0
        while i < bytes.count {
            let n = min(255, bytes.count - i)
            block.append(UInt8(n)); block += bytes[i..<(i + n)]; i += n
        }
        block.append(0)
        var out = gif
        out.insert(contentsOf: block, at: gif.count - 1)   // before 0x3B
        return out
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in data {
            c ^= UInt32(b)
            for _ in 0..<8 { c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB8_8320 : c >> 1 }
        }
        return c ^ 0xFFFF_FFFF
    }
}

final class AnimatedImageTests: XCTestCase {
    private typealias F = ImageFixtures

    // MARK: Telling an animation from a still

    func testGIFSignature() {
        XCTAssertTrue(AnimatedImage.isGIF(F.gif(frames: F.frames(2, side: 8))))
        XCTAssertFalse(AnimatedImage.isGIF(F.png(F.frames(1, side: 8)[0])))
        XCTAssertFalse(AnimatedImage.isGIF(Data("GIF".utf8)))
    }

    func testOnlyManyFramesAnimate() {
        XCTAssertTrue(AnimatedImage.isAnimated(data: F.gif(frames: F.frames(3, side: 8))))
        XCTAssertFalse(AnimatedImage.isAnimated(data: F.gif(frames: F.frames(1, side: 8))), "a one-frame GIF is a still")
        XCTAssertFalse(AnimatedImage.isAnimated(data: F.png(F.frames(1, side: 8)[0])))
        XCTAssertFalse(AnimatedImage.isAnimated(data: Data("not an image".utf8)))
    }

    // MARK: Decoding

    func testDecodeKeepsEveryFrameDelayAndLoop() throws {
        let frames = try XCTUnwrap(AnimatedImage.decode(data: F.gif(frames: F.frames(4, side: 16), delay: 0.25, loop: 3), maxPixel: 100))
        XCTAssertEqual(frames.frames.count, 4)
        XCTAssertEqual(frames.delays.count, 4)
        for d in frames.delays { XCTAssertEqual(d, 0.25, accuracy: 0.001) }
        XCTAssertEqual(frames.loopCount, 3)
        XCTAssertEqual(frames.duration, 1.0, accuracy: 0.001)
        XCTAssertEqual(frames.frames[0].width, 16, "never decoded larger than the image")
    }

    func testDecodeShrinksToThePage() throws {
        let frames = try XCTUnwrap(AnimatedImage.decode(data: F.gif(frames: F.frames(2, side: 200)), maxPixel: 50))
        XCTAssertEqual(max(frames.frames[0].width, frames.frames[0].height), 50)
    }

    func testDecodeStaysInsideTheMemoryBudget() throws {
        // 10 frames of 200² at 4 bytes = 1.6 MB; a 400 KB budget halves the edge.
        let frames = try XCTUnwrap(AnimatedImage.decode(data: F.gif(frames: F.frames(10, side: 200)),
                                                        maxPixel: 1000, byteBudget: 400_000))
        let bytes = frames.frames.reduce(0) { $0 + $1.width * $1.height * 4 }
        XCTAssertLessThanOrEqual(bytes, 400_000)
        XCTAssertGreaterThan(frames.frames[0].width, 80)
    }

    func testDecodeEdge() {
        XCTAssertEqual(AnimatedImage.decodeEdge(width: 400, height: 200, frameCount: 1, maxPixel: 1000), 400)
        XCTAssertEqual(AnimatedImage.decodeEdge(width: 400, height: 200, frameCount: 1, maxPixel: 100), 100)
        // 100 frames of 1000×1000 at 4 bytes = 400 MB against 4 MB: a tenth of the edge.
        XCTAssertEqual(AnimatedImage.decodeEdge(width: 1000, height: 1000, frameCount: 100, maxPixel: 4000,
                                                byteBudget: 4_000_000), 100)
        XCTAssertEqual(AnimatedImage.decodeEdge(width: 0, height: 0, frameCount: 3, maxPixel: 100), 0)
    }

    func testAStillDecodesToNothing() {
        XCTAssertNil(AnimatedImage.decode(data: F.png(F.frames(1, side: 8)[0]), maxPixel: 100))
    }

    // MARK: Timing

    func testTooShortDelaysBecomeATenth() {
        func props(_ d: Double) -> [CFString: Any] {
            [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: d]]
        }
        XCTAssertEqual(AnimatedImage.delay(frameProperties: props(0)), 0.1)
        XCTAssertEqual(AnimatedImage.delay(frameProperties: props(0.01)), 0.1)
        XCTAssertEqual(AnimatedImage.delay(frameProperties: props(0.05)), 0.05)
        XCTAssertEqual(AnimatedImage.delay(frameProperties: [:]), 0.1)
        XCTAssertEqual(AnimatedImage.delay(frameProperties:
            [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: 0.2]]), 0.2, "an animated PNG's delay")
    }

    func testLoopCounts() {
        XCTAssertEqual(AnimatedImage.loopCount(sourceProperties: [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]), 0)
        XCTAssertEqual(AnimatedImage.loopCount(sourceProperties: [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 2]]), 2)
        XCTAssertEqual(AnimatedImage.loopCount(sourceProperties: [kCGImagePropertyGIFDictionary: [String: Any]()]), 1,
                       "no loop block: plays once, as browsers do")
    }

    func testFrameAtATime() {
        let f = AnimatedFrames(frames: F.frames(3, side: 4), delays: [0.1, 0.2, 0.3], loopCount: 0)
        XCTAssertEqual(f.frameIndex(at: 0), 0)
        XCTAssertEqual(f.frameIndex(at: 0.05), 0)
        XCTAssertEqual(f.frameIndex(at: 0.15), 1)
        XCTAssertEqual(f.frameIndex(at: 0.35), 2)
        XCTAssertEqual(f.frameIndex(at: 0.65), 0, "loops round")
        XCTAssertEqual(f.frameIndex(at: 6.15), 1)
        XCTAssertFalse(f.isFinished(at: 1000))
        XCTAssertEqual(f.shortestDelay, 0.1)
    }

    func testAFiniteAnimationRestsOnItsLastFrame() {
        let f = AnimatedFrames(frames: F.frames(3, side: 4), delays: [0.1, 0.1, 0.1], loopCount: 2)
        XCTAssertEqual(f.frameIndex(at: 0.35), 0, "second time round")
        XCTAssertFalse(f.isFinished(at: 0.59))
        XCTAssertTrue(f.isFinished(at: 0.61))
        XCTAssertEqual(f.frameIndex(at: 5), 2)
    }

    // MARK: Paste

    func testPasteKeepsTheGIF() {
        // A Looks export copied with a still beside it: the GIF is kept.
        XCTAssertEqual(PastedImageType.best(of: ["public.png", "com.compuserve.gif"]), .gif)
        XCTAssertEqual(PastedImageType.best(of: ["com.compuserve.gif"]), .gif)
    }

    func testPasteKeepsTheDeclaredType() {
        XCTAssertEqual(PastedImageType.best(of: ["public.png", "public.jpeg"]), .png)
        XCTAssertEqual(PastedImageType.best(of: ["public.heic", "public.jpeg", "public.png"]), .heic)
        XCTAssertEqual(PastedImageType.best(of: ["public.utf8-plain-text"]), nil)
        XCTAssertEqual(PastedImageType.best(of: []), nil)
    }

    // MARK: Ink only

    func testInkMarkInAPNGTextChunk() {
        let plain = F.png(F.frames(1, side: 8, transparentPaper: true)[0])
        XCTAssertFalse(InkImage.pngHasMarker(plain))
        XCTAssertTrue(InkImage.pngHasMarker(F.withTextChunk(plain)))
        XCTAssertTrue(InkImage.isInkOnly(data: F.withTextChunk(plain)))
        XCTAssertFalse(InkImage.pngHasMarker(F.withTextChunk(plain, value: "0")))
        XCTAssertFalse(InkImage.pngHasMarker(F.withTextChunk(plain, keyword: "Comment")))
        // The chunk is a real one: ImageIO still reads the file.
        XCTAssertNotNil(CGImageSourceCreateWithData(F.withTextChunk(plain) as CFData, nil).flatMap {
            CGImageSourceCreateImageAtIndex($0, 0, nil) })
    }

    func testInkMarkInAGIFComment() {
        let gif = F.gif(frames: F.frames(3, side: 8, transparentPaper: true))
        XCTAssertFalse(InkImage.gifHasMarker(gif))
        let marked = F.withComment(gif)
        XCTAssertTrue(InkImage.gifHasMarker(marked))
        XCTAssertTrue(InkImage.isInkOnly(data: marked))
        XCTAssertFalse(InkImage.gifHasMarker(F.withComment(gif, "made with love")))
        XCTAssertTrue(InkImage.gifHasMarker(F.withComment(gif, "BestShot Looks; quire-ink=1")))
        // Still plays: every frame is still there.
        XCTAssertEqual(AnimatedImage.decode(data: marked, maxPixel: 100)?.frames.count, 3)
    }

    func testInkMarkInTheName() {
        XCTAssertTrue(InkImage.hasInkSuffix("Look.ink.png"))
        XCTAssertTrue(InkImage.hasInkSuffix("/tmp/a/LOOK.INK.GIF"))
        XCTAssertFalse(InkImage.hasInkSuffix("ink.png"))
        XCTAssertFalse(InkImage.hasInkSuffix("Look.ink.jpg"))
        let plain = F.png(F.frames(1, side: 8)[0])
        XCTAssertTrue(InkImage.isInkOnly(data: plain, name: "x.ink.png"))
        XCTAssertFalse(InkImage.isInkOnly(data: plain, name: "x.png"))
    }

    func testTraitsOfAFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let gif = dir.appendingPathComponent("a.gif"), png = dir.appendingPathComponent("b.png")
        try F.withComment(F.gif(frames: F.frames(2, side: 8, transparentPaper: true))).write(to: gif)
        try F.png(F.frames(1, side: 8)[0]).write(to: png)
        XCTAssertEqual(MediaTraits.of(gif), .init(animated: true, ink: true))
        XCTAssertEqual(MediaTraits.of(png), .init(animated: false, ink: false))
    }

    // MARK: Storing keeps the bytes

    func testStoringAGIFKeepsItsBytesWithDataSaverOn() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let gif = F.gif(frames: F.frames(6, side: 300))
        let stored = try XCTUnwrap(JournalStore.storeAsset(gif, ext: "gif", into: dir, dataSaver: true))
        XCTAssertEqual(stored.url.pathExtension, "gif")
        XCTAssertEqual(try Data(contentsOf: stored.url), gif, "byte for byte: every frame kept")
    }

    func testStoringAnInkImageKeepsItsBytesAndItsMark() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        // Big enough that Data Saver would otherwise re-encode it.
        let png = F.withTextChunk(F.png(F.frames(1, side: 3000, transparentPaper: true)[0]))
        let stored = try XCTUnwrap(JournalStore.storeAsset(png, ext: "png", into: dir, dataSaver: true))
        XCTAssertEqual(try Data(contentsOf: stored.url), png)
        XCTAssertTrue(stored.url.lastPathComponent.hasSuffix(".ink.png"))
        XCTAssertEqual(stored.saved, 0)

        // Marked only by its name: the name carries over.
        let plain = F.png(F.frames(1, side: 8, transparentPaper: true)[0])
        let named = try XCTUnwrap(JournalStore.storeAsset(plain, ext: "png", name: "Look.ink.png", into: dir, dataSaver: true))
        XCTAssertTrue(named.url.lastPathComponent.hasSuffix(".ink.png"))
        XCTAssertTrue(InkImage.isInkOnly(url: named.url))
        XCTAssertEqual(MediaKind(path: named.url.lastPathComponent), .image)
    }

    func testCompressingExistingMediaLeavesAnInkImageAlone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = F.withTextChunk(F.png(F.frames(1, side: 3000, transparentPaper: true)[0]))
        let url = dir.appendingPathComponent("a.png")
        try png.write(to: url)
        let outcome = JournalStore.compressImage(at: url, recovery: dir.appendingPathComponent("recovery/a.png"))
        if case .noGain = outcome {} else { XCTFail("expected no change, got \(outcome)") }
        XCTAssertEqual(try Data(contentsOf: url), png)
    }
}
