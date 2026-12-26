// Stand-ins for the parts of AppKit that the app uses, so that tests/views.sh can check on Linux
// that the code of the interface fits together. They do nothing, and nothing here gets into the app.
@_exported import Foundation
@MainActor open class NSResponder: NSObject {}
@MainActor @preconcurrency public protocol NSApplicationDelegate: NSObjectProtocol {
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool
}
@MainActor open class NSApplication: NSResponder {
  public enum TerminateReply { case terminateNow, terminateCancel, terminateLater }
  public enum ActivationPolicy { case regular, accessory }
  public class var shared: NSApplication { fatalError() }
  @discardableResult public func setActivationPolicy(_ p: ActivationPolicy) -> Bool { true }
  public func run() {}
  public func activate() {}
}
@MainActor open class NSViewController: NSResponder {}
public class NSBitmapImageRep: NSObject {
  public enum FileType { case png, jpeg }
  public struct PropertyKey: Hashable { }
  public var pixelsWide: Int { 0 }
  public var pixelsHigh: Int { 0 }
  public func representation(using: FileType, properties: [PropertyKey: Any]) -> Data? { nil }
}
public class NSAppearance: NSObject {
  public struct Name: Hashable, Sendable { public static let aqua = Name(); public static let darkAqua = Name() }
  public init?(named: Name) {}
}
@MainActor public class NSScreen: NSObject {}
@MainActor open class NSWindow: NSResponder {
  public struct StyleMask: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static var fullSizeContentView: StyleMask { .init(rawValue: 1) }; public static var titled: StyleMask { .init(rawValue: 2) }; public static var closable: StyleMask { .init(rawValue: 4) }; public static var miniaturizable: StyleMask { .init(rawValue: 8) }; public static var resizable: StyleMask { .init(rawValue: 16) } }
  public enum BackingStoreType { case buffered }
  public init(contentRect: NSRect, styleMask: StyleMask, backing: BackingStoreType, defer: Bool) {}
  public var isReleasedWhenClosed = true
  public var contentViewController: NSViewController?
  open var isKeyWindow: Bool { false }
  open var isMainWindow: Bool { false }
  open func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
  public var backingScaleFactor: CGFloat { 1 }
  public convenience init(contentViewController: NSViewController) { self.init(contentRect: .zero, styleMask: [], backing: .buffered, defer: false) }
  public var styleMask: StyleMask = []
  public var title = ""
  public var appearance: NSAppearance?
  public func setContentSize(_ s: NSSize) {}
  public func center() {}
  public func makeKeyAndOrderFront(_ s: Any?) {}
  public func orderOut(_ s: Any?) {}
  /// Ours, from App/Sources/BaoEFIScreens/WindowPicture.swift, which only macOS can compile.
  public func picture() -> NSBitmapImageRep? { nil }
}
extension NSString { public var abbreviatingWithTildeInPath: String { "" } }
extension URL { public static var applicationSupportDirectory: URL { URL(filePath: "/") } }
