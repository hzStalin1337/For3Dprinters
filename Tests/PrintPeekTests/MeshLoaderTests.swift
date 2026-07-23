import Foundation
import Testing
@testable import PrintPeek

@Test func loadsASCIISTL() async throws {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PrintPeek-test-\(UUID().uuidString).stl")
    defer { try? FileManager.default.removeItem(at: url) }

    let stl = """
    solid sample
      facet normal 0 0 1
        outer loop
          vertex 0 0 0
          vertex 10 0 0
          vertex 0 10 0
        endloop
      endfacet
    endsolid sample
    """
    try Data(stl.utf8).write(to: url)

    let mesh = try await MeshLoader.load(url)
    #expect(mesh.vertices.count == 3)
    #expect(mesh.triangleCount == 1)
}

@Test func loadsThreeMFMesh() async throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appendingPathComponent("PrintPeek-test-\(UUID().uuidString)")
    let source = root.appendingPathComponent("source")
    let modelFolder = source.appendingPathComponent("3D")
    let objectFolder = modelFolder.appendingPathComponent("Objects")
    let archive = root.appendingPathComponent("sample.3mf")
    try manager.createDirectory(at: objectFolder, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: root) }

    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <model xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" unit="millimeter">
      <resources>
        <object id="2" type="model">
          <components><component objectid="1" /></components>
        </object>
      </resources>
      <build><item objectid="2" /></build>
    </model>
    """
    let externalObject = """
    <?xml version="1.0" encoding="UTF-8"?>
    <model xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" unit="millimeter">
      <resources>
        <object id="1" type="model">
          <mesh>
            <vertices>
              <vertex x="0" y="0" z="0" />
              <vertex x="10" y="0" z="0" />
              <vertex x="0" y="10" z="0" />
            </vertices>
            <triangles><triangle v1="0" v2="1" v3="2" /></triangles>
          </mesh>
        </object>
      </resources>
    </model>
    """
    try Data(xml.utf8).write(to: modelFolder.appendingPathComponent("3dmodel.model"))
    try Data(externalObject.utf8).write(to: objectFolder.appendingPathComponent("object_1.model"))

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    process.currentDirectoryURL = source
    process.arguments = ["-c", "-k", "--norsrc", ".", archive.path]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)

    let mesh = try await MeshLoader.load(archive)
    #expect(mesh.vertices.count == 3)
    #expect(mesh.triangleCount == 1)
}

@Test func loadsUserProvidedThreeMFWhenConfigured() async throws {
    guard let path = ProcessInfo.processInfo.environment["PRINTPEEK_TEST_3MF"] else { return }
    let mesh = try await MeshLoader.load(URL(fileURLWithPath: path))
    #expect(!mesh.vertices.isEmpty)
    #expect(mesh.triangleCount > 0)
}
