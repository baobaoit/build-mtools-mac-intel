// Stand-ins for the parts of SwiftUI that the app uses, so that tests/views.sh can check on Linux
// that the code of the interface fits together. They do nothing, and nothing here gets into the app.
@_exported import Foundation
@_exported import AppKit
import UniformTypeIdentifiers
@_exported import Observation

@MainActor @preconcurrency public protocol View { associatedtype Body: View; @ViewBuilder @MainActor @preconcurrency var body: Body { get } }
extension Never: View { public var body: Never { fatalError() } }
public protocol Prim: View where Body == Never {}
extension Prim { public var body: Never { fatalError() } }
public struct EmptyView: Prim, Sendable { public nonisolated init() {} }
public struct TupleView<T>: Prim {}
public struct _Cond<A, B> {}
extension _Cond: View where A: View, B: View { public var body: Never { fatalError() } }
extension Optional: View where Wrapped: View { public var body: Never { fatalError() } }
public struct Mod: Prim {}
@resultBuilder public struct ViewBuilder {
  public static func buildExpression<C: View>(_ c: C) -> C { c }
  public static func buildBlock() -> EmptyView { EmptyView() }
  public static func buildBlock<C: View>(_ c: C) -> C { c }
  public static func buildBlock<each C: View>(_ c: repeat each C) -> TupleView<(repeat each C)> { TupleView() }
  public static func buildIf<C: View>(_ c: C?) -> C? { c }
  public static func buildEither<A: View, B: View>(first: A) -> _Cond<A, B> { _Cond() }
  public static func buildEither<A: View, B: View>(second: B) -> _Cond<A, B> { _Cond() }
}
// Styles
public protocol ShapeStyle: Sendable {}
public struct HierarchicalShapeStyle: ShapeStyle { public init() {} }
public struct SeparatorShapeStyle: ShapeStyle {}
public struct BackgroundStyle: ShapeStyle {}
extension Color: View { public var body: Never { fatalError() } }
public struct Color: ShapeStyle, Hashable {
  public static let red = Color(), green = Color(), blue = Color(), orange = Color(), white = Color(), primary = Color(), secondary = Color(), accentColor = Color()
  public func opacity(_ o: Double) -> Color { self } }
extension ShapeStyle where Self == HierarchicalShapeStyle { public static var primary: HierarchicalShapeStyle { .init() }; public static var secondary: HierarchicalShapeStyle { .init() }; public static var tertiary: HierarchicalShapeStyle { .init() }; public static var quaternary: HierarchicalShapeStyle { .init() } }
extension ShapeStyle where Self == SeparatorShapeStyle { public static var separator: SeparatorShapeStyle { .init() } }
extension ShapeStyle where Self == BackgroundStyle { public static var background: BackgroundStyle { .init() } }
extension ShapeStyle where Self == Color { public static var red: Color { Color() }; public static var green: Color { Color() }; public static var blue: Color { Color() }; public static var orange: Color { Color() } }
public protocol Shape: Sendable, View {}
public struct Rectangle: Shape { public init() {}; public var body: Never { fatalError() } }
public struct Circle: Shape { public init() {}; public var body: Never { fatalError() } }
public struct RoundedRectangle: Shape { public init(cornerRadius: CGFloat) {}; public var body: Never { fatalError() } }
extension Shape { public nonisolated func fill<S: ShapeStyle>(_ s: S = HierarchicalShapeStyle()) -> some View { EmptyView() }
  public nonisolated func strokeBorder<S: ShapeStyle>(_ s: S, lineWidth: CGFloat = 1) -> some View { EmptyView() } }
extension Shape where Self == Rectangle { public static var rect: Rectangle { .init() } }
extension Shape where Self == Circle { public static var circle: Circle { .init() } }
extension Shape where Self == RoundedRectangle { public static func rect(cornerRadius: CGFloat) -> RoundedRectangle { .init(cornerRadius: cornerRadius) } }
// Layout
public struct HorizontalAlignment: Sendable { public static let leading = Self(), center = Self(), trailing = Self() }
public struct VerticalAlignment: Sendable { public static let top = Self(), center = Self(), firstTextBaseline = Self() }
public struct Alignment: Sendable { public static let leading = Self(), center = Self(), trailing = Self() }
public struct Edge { public struct Set: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let horizontal = Set(rawValue: 1), vertical = Set(rawValue: 2), top = Set(rawValue: 4), bottom = Set(rawValue: 8), leading = Set(rawValue: 16), trailing = Set(rawValue: 32), all = Set(rawValue: 15) } }
public enum VerticalEdge { case top, bottom }
public enum Axis { public struct Set: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let horizontal = Set(rawValue: 1), vertical = Set(rawValue: 2) } }
public struct VStack<C: View>: Prim { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct HStack<C: View>: Prim { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct ScrollView<C: View>: Prim { public init(@ViewBuilder content: () -> C) {} }
public struct ViewThatFits<C: View>: Prim { public init(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> C) {} }
public struct Group<C: View>: Prim { public init(@ViewBuilder content: () -> C) {} }
public struct Section<C: View>: Prim { public init(_ t: LocalizedStringKey, @ViewBuilder content: () -> C) {}; public init<H: View>(@ViewBuilder content: () -> C, @ViewBuilder header: () -> H) {} }
public struct ZStack<C: View>: Prim { public init(@ViewBuilder content: () -> C) {} }
public struct Spacer: Prim { public init() {} }
public struct Divider: Prim { public init() {} }
public struct ForEach<D: RandomAccessCollection, ID: Hashable, C: View>: Prim { public init(_ d: D, id: KeyPath<D.Element, ID>, @ViewBuilder content: @escaping (D.Element) -> C) {} }
extension ForEach where D.Element: Identifiable, ID == D.Element.ID { public init(_ d: D, @ViewBuilder content: @escaping (D.Element) -> C) {} }
public struct List<Sel: Hashable, C: View>: Prim { public init(selection: Binding<Sel?>?, @ViewBuilder content: () -> C) {} }
public struct NavigationSplitView<A: View, B: View>: Prim { public init(@ViewBuilder sidebar: () -> A, @ViewBuilder detail: () -> B) {} }
// Text
public struct LocalizedStringKey: ExpressibleByStringInterpolation, Equatable { public init(stringLiteral: String) {} }
public struct Font: Sendable, Hashable { public static let title2 = Font(), caption = Font(), headline = Font(), callout = Font(); public static func system(size: CGFloat) -> Font { Font() }; public func bold() -> Font { self }; public func monospaced() -> Font { self }
  public struct Weight: Sendable, Hashable { public static let regular = Weight(), semibold = Weight(), bold = Weight() } }
public struct Text: Prim, Equatable, Sendable { public init(_ k: LocalizedStringKey) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S) {}
  public enum TruncationMode: Sendable { case head, tail, middle }
  public func fontWeight(_ w: Font.Weight?) -> Text { self }
  public func foregroundStyle<S: ShapeStyle>(_ s: S) -> Text { self } }
public struct Image: Prim, Equatable, Sendable { public init(systemName: String) {} }
public struct Label<T: View, I: View>: Prim { public init(@ViewBuilder title: () -> T, @ViewBuilder icon: () -> I) {} }
extension Label where T == Text, I == Image { public init(_ k: LocalizedStringKey, systemImage: String) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, systemImage: String) {} }
public struct LabeledContent<L: View, C: View>: Prim {}
extension LabeledContent where L == Text { public init(_ k: LocalizedStringKey, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, @ViewBuilder content: () -> C) {} }
public struct ProgressView<L: View>: Prim {}
extension ProgressView where L == EmptyView { public init() {} }
extension ProgressView where L == Text { public init(_ k: LocalizedStringKey) {} }
public struct ContentUnavailableView<L: View, D: View, A: View>: Prim { public init(@ViewBuilder label: () -> L, @ViewBuilder description: () -> D = { EmptyView() }, @ViewBuilder actions: () -> A = { EmptyView() }) {} }
extension ContentUnavailableView where L == Label<Text, Image>, D == Text?, A == EmptyView { public init(_ t: LocalizedStringKey, systemImage: String, description: Text? = nil) {} }
// Controls
public struct ButtonRole: Equatable, Sendable { public static let destructive = ButtonRole(), cancel = ButtonRole() }
public struct Button<L: View>: Prim { public init(action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> L) {} }
extension Button where L == Text { public init(_ k: LocalizedStringKey, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, action: @escaping @MainActor () -> Void) {}
  public init(_ k: LocalizedStringKey, role: ButtonRole?, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, role: ButtonRole?, action: @escaping @MainActor () -> Void) {} }
extension Button where L == Label<Text, Image> { public init(_ k: LocalizedStringKey, systemImage: String, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, systemImage: String, action: @escaping @MainActor () -> Void) {} }
public struct Toggle<L: View>: Prim {}
extension Toggle where L == Text { public init(_ k: LocalizedStringKey, isOn: Binding<Bool>) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, isOn: Binding<Bool>) {} }
public struct Menu<L: View, C: View>: Prim { public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L) {} }
extension Menu where L == Label<Text, Image> { public init(_ k: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, systemImage: String, @ViewBuilder content: () -> C) {} }
public protocol PrimitiveButtonStyle {}; public struct BP: PrimitiveButtonStyle {}; public struct PL: PrimitiveButtonStyle {}; public struct BL: PrimitiveButtonStyle {}
extension PrimitiveButtonStyle where Self == BP { public static var borderedProminent: BP { .init() } }
public struct LK: PrimitiveButtonStyle {}
extension PrimitiveButtonStyle where Self == LK { public static var link: LK { .init() } }
extension PrimitiveButtonStyle where Self == PL { public static var plain: PL { .init() } }
extension PrimitiveButtonStyle where Self == BL { public static var borderless: BL { .init() } }
public protocol MenuStyle {}; public struct BMS: MenuStyle {}; extension MenuStyle where Self == BMS { public static var button: BMS { .init() } }
public protocol LabelStyle {}; public struct IOL: LabelStyle {}; extension LabelStyle where Self == IOL { public static var iconOnly: IOL { .init() } }
public protocol TextSelectability {}; public struct ETS: TextSelectability {}; extension TextSelectability where Self == ETS { public static var enabled: ETS { .init() } }
public enum ControlSize { case mini, small, regular, large }
public struct KeyEquivalent: Sendable, ExpressibleByExtendedGraphemeClusterLiteral { public init(extendedGraphemeClusterLiteral: Character) {} }
public struct EventModifiers: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let command = EventModifiers(rawValue: 1) }
public struct KeyboardShortcut: Sendable { public static let defaultAction = KeyboardShortcut(), cancelAction = KeyboardShortcut() }
public enum Visibility { case automatic, visible, hidden }
public enum TextAlignment { case leading, center, trailing }
public struct AccessibilityTraits: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let isHeader = AccessibilityTraits(rawValue: 1) }
public struct AccessibilityChildBehavior: Sendable { public static let combine = Self(), ignore = Self(), contain = Self() }
public struct WindowInteractionBehavior: Sendable { public static let automatic = Self(), enabled = Self(), disabled = Self() }
public struct Angle: Sendable { public static func degrees(_ d: Double) -> Angle { Angle() } }
extension View {
  public nonisolated func frame(width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center) -> some View { Mod() }
  public nonisolated func frame(minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil, minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, alignment: Alignment = .center) -> some View { Mod() }
  public nonisolated func padding(_ e: Edge.Set = .all, _ l: CGFloat? = nil) -> some View { Mod() }
  public nonisolated func padding(_ l: CGFloat) -> some View { Mod() }
  public nonisolated func safeAreaInset<V: View>(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> V) -> some View { Mod() }
  public nonisolated func background<S: ShapeStyle>(_ s: S, ignoresSafeAreaEdges: Edge.Set = .all) -> some View { Mod() }
  public nonisolated func background<S: ShapeStyle, T: Shape>(_ s: S, in: T) -> some View { Mod() }
  public nonisolated func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { Mod() }
  public nonisolated func controlSize(_ c: ControlSize) -> some View { Mod() }
  public nonisolated func font(_ f: Font?) -> some View { Mod() }
  public nonisolated func fontWeight(_ f: Font.Weight?) -> some View { Mod() }
  public nonisolated func foregroundStyle<S: ShapeStyle>(_ s: S) -> some View { Mod() }
  public nonisolated func accessibilityHidden(_ b: Bool) -> some View { Mod() }
  public nonisolated func accessibilityLabel(_ k: LocalizedStringKey) -> some View { Mod() }
  @_disfavoredOverload public nonisolated func accessibilityLabel<S: StringProtocol>(_ k: S) -> some View { Mod() }
  public nonisolated func accessibilityValue(_ k: LocalizedStringKey) -> some View { Mod() }
  @_disfavoredOverload public nonisolated func accessibilityValue<S: StringProtocol>(_ k: S) -> some View { Mod() }
  public nonisolated func accessibilityAddTraits(_ t: AccessibilityTraits) -> some View { Mod() }
  public nonisolated func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View { Mod() }
  public nonisolated func multilineTextAlignment(_ t: TextAlignment) -> some View { Mod() }
  public nonisolated func textSelection<S: TextSelectability>(_ s: S) -> some View { Mod() }
  public nonisolated func navigationSplitViewColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View { Mod() }
  public nonisolated func navigationTitle(_ k: LocalizedStringKey) -> some View { Mod() }
  public nonisolated func windowDismissBehavior(_ b: WindowInteractionBehavior) -> some View { Mod() }
  public nonisolated func alert<A: View>(_ k: LocalizedStringKey, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { Mod() }
  @_disfavoredOverload public nonisolated func alert<S: StringProtocol, A: View>(_ k: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { Mod() }
  public nonisolated func task(priority: TaskPriority = .userInitiated, @_inheritActorContext _ a: sending @escaping @isolated(any) () async -> Void) -> some View { Mod() }
  public nonisolated func task<T: Equatable>(id: T, priority: TaskPriority = .userInitiated, @_inheritActorContext _ a: sending @escaping @isolated(any) () async -> Void) -> some View { Mod() }
  public nonisolated func tag<V: Hashable>(_ v: V, includeOptional: Bool = true) -> some View { Mod() }
  public nonisolated func selectionDisabled(_ b: Bool = true) -> some View { Mod() }
  public nonisolated func lineLimit(_ n: Int?) -> some View { Mod() }
  public nonisolated func truncationMode(_ n: Text.TruncationMode) -> some View { Mod() }
  public nonisolated func fixedSize() -> some View { Mod() }
  public nonisolated func fixedSize(horizontal: Bool, vertical: Bool) -> some View { Mod() }
  public nonisolated func contentShape<S: Shape>(_ s: S) -> some View { Mod() }
  public nonisolated func clipShape<S: Shape>(_ s: S) -> some View { Mod() }
  public nonisolated func buttonStyle<S: PrimitiveButtonStyle>(_ s: S) -> some View { Mod() }
  public nonisolated func menuStyle<S: MenuStyle>(_ s: S) -> some View { Mod() }
  public nonisolated func menuIndicator(_ s: Visibility) -> some View { Mod() }
  public nonisolated func labelStyle<S: LabelStyle>(_ s: S) -> some View { Mod() }
  public nonisolated func disabled(_ b: Bool) -> some View { Mod() }
  public nonisolated func opacity(_ b: Double) -> some View { Mod() }
  public nonisolated func help(_ k: LocalizedStringKey) -> some View { Mod() }
  @_disfavoredOverload public nonisolated func help<S: StringProtocol>(_ k: S) -> some View { Mod() }
  public nonisolated func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> some View { Mod() }
  public nonisolated func confirmationDialog<A: View, M: View>(_ k: LocalizedStringKey, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View { Mod() }
  public nonisolated func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], onCompletion: @escaping (Result<URL, any Error>) -> Void) -> some View { Mod() }
  public nonisolated func fileDialogConfirmationLabel(_ k: LocalizedStringKey) -> some View { Mod() }
  public nonisolated func fileDialogMessage(_ k: LocalizedStringKey) -> some View { Mod() }
  public nonisolated func keyboardShortcut(_ k: KeyboardShortcut) -> some View { Mod() }
  public nonisolated func keyboardShortcut(_ k: KeyEquivalent, modifiers: EventModifiers = .command) -> some View { Mod() }
  public nonisolated func rotationEffect(_ a: Angle) -> some View { Mod() }
  public nonisolated func sheet<I: Identifiable, C: View>(item: Binding<I?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (I) -> C) -> some View { Mod() }
}
// State
@propertyWrapper @dynamicMemberLookup public struct Binding<V> { public init(get: @escaping @isolated(any) @Sendable () -> V, set: @escaping @isolated(any) @Sendable (V) -> Void) {}; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding<V> { self }
  public subscript<S>(dynamicMember k: WritableKeyPath<V, S>) -> Binding<S> { fatalError() } }
@propertyWrapper public struct State<V> { public init(wrappedValue: V) {}; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding<V> { fatalError() } }
extension State where V: ExpressibleByNilLiteral { public init() {} }
@MainActor public struct DismissAction { public func callAsFunction() {} }
public struct EnvironmentValues { @MainActor public var dismiss: DismissAction { DismissAction() } }
@propertyWrapper public struct Environment<V> { public init(_ k: KeyPath<EnvironmentValues, V>) {}; public var wrappedValue: V { fatalError() } }
// App
@MainActor @preconcurrency public protocol Scene { associatedtype Body: Scene; @SceneBuilder @MainActor var body: Body { get } }
extension Never: Scene {}
@resultBuilder public struct SceneBuilder { public static func buildBlock<C: Scene>(_ c: C) -> C { c } }
public struct Window<C: View>: Scene { public init(_ k: LocalizedStringKey, id: String, @ViewBuilder content: () -> C) {}; public var body: Never { fatalError() } }
public struct WindowResizability: Sendable { public static let contentMinSize = Self() }
extension Scene { public func defaultSize(width: CGFloat, height: CGFloat) -> some Scene { self }; public func windowResizability(_ r: WindowResizability) -> some Scene { self } }
@MainActor @preconcurrency public protocol App { associatedtype Body: Scene; @SceneBuilder @MainActor var body: Body { get }; init() }
extension App { public static func main() {} }
@MainActor @propertyWrapper public struct NSApplicationDelegateAdaptor<D: NSObject & NSApplicationDelegate> { public init(_ t: D.Type = D.self) {}; public var wrappedValue: D { fatalError() } }
@MainActor open class NSHostingController<C: View>: NSViewController { public init(rootView: C) { super.init() } }
@propertyWrapper @dynamicMemberLookup public struct Bindable<V> { public var wrappedValue: V; init(raw: V) { wrappedValue = raw }; public var projectedValue: Bindable<V> { self }; public init(wrappedValue: V) { self.wrappedValue = wrappedValue } }
extension Bindable where V: AnyObject, V: Observable { public init(_ v: V) { self.init(raw: v) }
  public subscript<S>(dynamicMember k: ReferenceWritableKeyPath<V, S>) -> Binding<S> { fatalError() } }
