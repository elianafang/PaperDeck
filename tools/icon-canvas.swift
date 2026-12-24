import AppKit
let art = NSImage(contentsOfFile: CommandLine.arguments[1])!
let output = URL(fileURLWithPath:CommandLine.arguments[2])
let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:1024,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
NSGraphicsContext.current?.imageInterpolation = .high
// A standard 824 pt tile on a 1024 pt canvas lets macOS recognize the
// icon bounds. Bleed beneath the corner mask keeps the edges opaque.
NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:185,yRadius:185).addClip()
art.draw(in:NSRect(x:90,y:90,width:844,height:844))
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using:.png,properties:[:])!.write(to:output)
