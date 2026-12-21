import AppKit
// icon <file> <png>: the icon Finder and the Dock show for a file or an app
let a = CommandLine.arguments
let img = NSWorkspace.shared.icon(forFile: a[1])
img.size = NSSize(width: 256, height: 256)
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
print("icon written: \(a[2]), representations: \(img.representations.count)")
