// Stand-ins for the parts of UniformTypeIdentifiers that the app uses, so that tests/views.sh can check on Linux
// that the code of the interface fits together. They do nothing, and nothing here gets into the app.
public struct UTType: Sendable { public static var folder: UTType { UTType() } }
