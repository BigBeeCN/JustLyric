import Testing
import AppKit
@testable import LyricsUI

/// Synthetic-image helpers: solid rects composited into one NSImage.
private func image(_ rects: [(NSColor, NSRect)],
                   size: NSSize = NSSize(width: 64, height: 64))
    -> NSImage {
    let img = NSImage(size: size)
    img.lockFocus()
    NSColor.black.setFill()
    NSRect(origin: .zero, size: size).fill()
    for (c, r) in rects { c.setFill(); r.fill() }
    img.unlockFocus()
    return img
}

struct PaletteTests {

    @Test func twoColorImageYieldsBothHues() {
        let img = image([
            (.red, NSRect(x: 0, y: 0, width: 32, height: 64)),
            (.blue, NSRect(x: 32, y: 0, width: 32, height: 64))])
        let pal = PaletteExtractor.colors(from: img)
        #expect(pal.count == 4)
        #expect(pal.contains { $0.r > $0.b && $0.r > $0.g })   // red-ish
        #expect(pal.contains { $0.b > $0.r && $0.b > $0.g })   // blue-ish
    }

    @Test func allBlackFallsBack() {
        let img = image([])   // solid black
        #expect(PaletteExtractor.colors(from: img)
                == PaletteExtractor.fallback)
    }

    @Test func nilImageFallsBack() {
        #expect(PaletteExtractor.colors(from: nil)
                == PaletteExtractor.fallback)
    }

    @Test func deterministic() {
        let img = image([
            (.systemGreen, NSRect(x: 0, y: 0, width: 64, height: 32)),
            (.systemPurple, NSRect(x: 0, y: 32, width: 64, height: 32))])
        #expect(PaletteExtractor.colors(from: img)
                == PaletteExtractor.colors(from: img))
    }

    @Test func brightnessClamped() {
        // Very dark navy → every returned color sits in 0.25…0.65 luma.
        let img = image([(
            NSColor(red: 0.02, green: 0.02, blue: 0.10, alpha: 1),
            NSRect(x: 0, y: 0, width: 64, height: 64))])
        for c in PaletteExtractor.colors(from: img) {
            #expect(c.brightness >= 0.20 && c.brightness <= 0.70)
        }
    }

    @Test func singleColorDominates() {
        let img = image([(
            NSColor.orange, NSRect(x: 0, y: 0, width: 64, height: 64))])
        let pal = PaletteExtractor.colors(from: img)
        #expect(pal.count == 4)
        // First (most populous) cluster is orange-ish.
        #expect(pal[0].r > pal[0].b)
        #expect(pal[0].r > 0.5)
    }
}
