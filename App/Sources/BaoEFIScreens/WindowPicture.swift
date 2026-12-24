import AppKit

extension NSWindow {
    /// The window as it is on screen, or as it draws itself if the screen cannot be read.
    func picture() -> NSBitmapImageRep? {
        // The replacement, ScreenCaptureKit, needs a permission that nobody can give on a build server.
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> UnsafeRawPointer?
        let onlyThisWindow: UInt32 = 1 << 3, withoutShadow: UInt32 = 1 << 0, bestResolution: UInt32 = 1 << 3
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
           let address = unsafeBitCast(symbol, to: CreateImage.self)(.null, onlyThisWindow, UInt32(windowNumber), withoutShadow | bestResolution) {
            let image = Unmanaged<CGImage>.fromOpaque(address).takeRetainedValue()
            if image.width > 100 { return NSBitmapImageRep(cgImage: image) }
        }
        print("The screen cannot be read, so the window draws itself.")
        guard let view = contentView?.superview ?? contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture
    }
}
