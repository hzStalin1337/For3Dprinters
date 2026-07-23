import SceneKit
import SwiftUI

struct ModelPreview: View {
    let file: ModelFile
    @State private var mesh: MeshData?
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(nsColor: .controlBackgroundColor))

            if let mesh {
                ScenePreview(mesh: mesh)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else if let errorMessage {
                ContentUnavailableView(
                    "Önizleme açılamadı",
                    systemImage: "cube.transparent",
                    description: Text(errorMessage)
                )
            } else if isLoading {
                ProgressView("3B model hazırlanıyor…")
            }
        }
        .task(id: file.id) {
            mesh = nil
            errorMessage = nil
            isLoading = true
            do {
                mesh = try await MeshLoader.load(file.url)
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}

private struct ScenePreview: NSViewRepresentable {
    let mesh: MeshData

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = NSColor.windowBackgroundColor
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.antialiasingMode = .multisampling4X
        view.scene = makeScene(mesh)
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        view.scene = makeScene(mesh)
    }

    private func makeScene(_ mesh: MeshData) -> SCNScene {
        let scene = SCNScene()
        let source = SCNGeometrySource(vertices: mesh.vertices.map {
            SCNVector3($0.x, $0.y, $0.z)
        })
        let indexData = mesh.triangles.withUnsafeBytes { Data($0) }
        let element = SCNGeometryElement(
            data: indexData,
            primitiveType: .triangles,
            primitiveCount: mesh.triangleCount,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
        let geometry = SCNGeometry(sources: [source], elements: [element])
        geometry.firstMaterial?.diffuse.contents = NSColor.systemTeal
        geometry.firstMaterial?.metalness.contents = 0.12
        geometry.firstMaterial?.roughness.contents = 0.72
        geometry.firstMaterial?.isDoubleSided = true

        let modelNode = SCNNode(geometry: geometry)
        centerAndNormalize(modelNode)
        scene.rootNode.addChildNode(modelNode)

        let camera = SCNCamera()
        camera.zNear = 0.01
        camera.zFar = 100
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(2.4, 1.8, 2.8)
        cameraNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(cameraNode)

        let floor = SCNFloor()
        floor.reflectivity = 0.05
        floor.firstMaterial?.diffuse.contents = NSColor.gridColor.withAlphaComponent(0.18)
        let floorNode = SCNNode(geometry: floor)
        floorNode.position.y = -0.62
        scene.rootNode.addChildNode(floorNode)
        return scene
    }

    private func centerAndNormalize(_ node: SCNNode) {
        let (min, max) = node.boundingBox
        let center = SCNVector3(
            (min.x + max.x) / 2,
            (min.y + max.y) / 2,
            (min.z + max.z) / 2
        )
        let largest = Swift.max(max.x - min.x, max.y - min.y, max.z - min.z)
        let scale: CGFloat = largest > 0 ? 1.2 / largest : 1
        node.pivot = SCNMatrix4MakeTranslation(center.x, center.y, center.z)
        node.scale = SCNVector3(scale, scale, scale)
    }
}
