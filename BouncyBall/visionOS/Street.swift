#if os(visionOS)
import UIKit
import RealityKit
import RealityKitContent
import simd

typealias V = SIMD3<Float>
struct Venue: Decodable {
    struct View: Decodable {
        let id: String
        let eye, target: V
        let fov: Float
    }
    struct Box: Decodable {
        let id, phase: String
        let center, size, color: V
        let glow, roughness: Float
    }
    struct Light: Decodable {
        let center, color: V
        let intensity: Float
    }
    let boxes: [Box]
    let lights: [Light]
    let cameras: [View]
}

extension UIColor {
    convenience init(rgb c: V) {
        self.init(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
    }
}

// One mesh per material keeps the scene independent of the cost of thousands of entities.
private struct Surface: Hashable {
    let color: V
    let glow, roughness: Float
    let road, isEditable: Bool
    init(_ b: Venue.Box) {
        color = b.color
        glow = b.glow
        roughness = b.roughness
        road = b.id == "road"
        isEditable = b.id.hasPrefix("sign01-")
    }

    @MainActor func material(_ wet: TextureResource) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(rgb: color))
        m.roughness = .init(floatLiteral: roughness)
        if road {
            m.baseColor = .init(tint: .white, texture: .init(wet))
            m.clearcoat = 0.75
            m.clearcoatRoughness = 0.1
            m.emissiveColor = .init(color: .white, texture: .init(wet))
            m.emissiveIntensity = 0.5
        } else if glow > 0 {
            m.emissiveColor = .init(color: UIColor(rgb: color))
            m.emissiveIntensity = glow
        }
        return m
    }
}

private struct Batch {
    var vertices: [V] = [], normals: [V] = []
    var indices: [UInt32] = []
    var uv: [SIMD2<Float>] = []
    mutating func add(_ b: Venue.Box) {
        for axis in 0..<3 {
            for side: Float in [-1, 1] {
                var n = V.zero, u = V.zero, v = V.zero
                n[axis] = side
                u[(axis + 1) % 3] = side
                v[(axis + 2) % 3] = 1
                let i = UInt32(vertices.count)
                for corner in [n-u-v,n+u-v,n+u+v,n-u+v] {
                    let p = b.center + corner * b.size * 0.5
                    vertices.append(p)
                    normals.append(n)
                    uv.append([p.x / 20 + 0.5, 0.5 - p.z / 9])
                }
                indices += [i,i+1,i+2,i,i+2,i+3]
            }
        }
    }
    @MainActor func model(_ material: PhysicallyBasedMaterial) throws -> ModelEntity {
        var mesh = MeshDescriptor()
        mesh.positions = MeshBuffer(vertices)
        mesh.normals = MeshBuffer(normals)
        mesh.textureCoordinates = MeshBuffer(uv)
        mesh.primitives = .triangles(indices)
        return ModelEntity(mesh: try .generate(from: [mesh]), materials: [material])
    }
}

private enum StreetError: Error {
    case corruptedMesh, missingCourt, textureCreation
}

@MainActor private func bakedBlock(_ path: URL, _ id: Int) async throws -> ModelEntity {
    let data = try Data(contentsOf: path.appendingPathComponent("city\(id).bin"), options: .mappedIfSafe)
    let nativeUV = ProcessInfo.processInfo.environment["RALLY_UV_NATIVE"] == "1"
    var mesh = MeshDescriptor()
    try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
        guard bytes.count >= 8 else { throw StreetError.corruptedMesh }
        func word(_ i: Int) -> UInt32 {
            UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self))
        }
        func value(_ i: Int) -> Float { Float(bitPattern: word(i)) }
        let n = Int(word(0)), m = Int(word(1))
        guard n >= 3, m >= 3, m % 3 == 0, bytes.count == (2 + 5 * n + m) * 4 else {
            throw StreetError.corruptedMesh
        }
        var positions: [V] = [], uv: [SIMD2<Float>] = []
        positions.reserveCapacity(n)
        uv.reserveCapacity(n)
        for i in 0..<n {
            let k = 2 + 5 * i
            let p = V(value(k), value(k+1), value(k+2))
            let u = value(k+3), v = value(k+4)
            guard p.x.isFinite, p.y.isFinite, p.z.isFinite, u.isFinite, v.isFinite else {
                throw StreetError.corruptedMesh
            }
            positions.append(p)
            // Atlas coordinates start at the upper left. Mesh UVs start at the lower left.
            uv.append([u, nativeUV ? v : 1-v])
        }
        let indices = (0..<m).map { word(2 + n * 5 + $0) }
        guard indices.allSatisfy({ $0 < n }) else { throw StreetError.corruptedMesh }
        mesh.positions = MeshBuffer(positions)
        mesh.textureCoordinates = MeshBuffer(uv)
        mesh.primitives = .triangles(indices)
        print("city\(id) vertices=\(n) triangles=\(m/3) nativeUV=\(nativeUV)")
    }
    let atlas = try await TextureResource(contentsOf: path.appendingPathComponent("atlas\(id).jpg"),
                                          options: .init(semantic: .color))
    var m = UnlitMaterial(applyPostProcessToneMap: false)
    m.color = .init(tint: .white, texture: .init(atlas))
    m.faceCulling = .none
    return ModelEntity(mesh: try .generate(from: [mesh]), materials: [m])
}

@MainActor final class Street {
    let isBaked: Bool
    // Streaks are tapered at both ends. Two crossed faces preserve the profile in stereo.
    private func addRain(_ boxes: [Venue.Box]) throws {
        var d = MeshDescriptor()
        let points: [V] = [[0,0.5,0],[-0.5,-0.21,0],[0,-0.5,0],[0.5,-0.21,0],
                           [0,0.5,0],[0,-0.21,-0.5],[0,-0.5,0],[0,-0.21,0.5]]
        d.positions = MeshBuffer(points)
        d.primitives = .triangles([0,1,2,0,2,3,4,5,6,4,6,7])
        let drop = try MeshResource.generate(from: [d])
        for (i,b) in boxes.enumerated() where b.phase == "C" && b.id.hasPrefix("rain") {
            let u = Float((i * 73) % 97) / 97
            var m = UnlitMaterial(applyPostProcessToneMap: false)
            m.color = .init(tint: UIColor(rgb: b.center.z < 0 ? [0.66,0.85,1] : [1,0.75,0.84]))
            m.blending = .transparent(opacity: .init(floatLiteral: 0.12 + u*0.25))
            m.faceCulling = .none
            m.writesDepth = false
            let e = ModelEntity(mesh: drop, materials: [m])
            e.scale = [0.002 + 0.002*u, 0.053 + u*0.076, 0.002 + 0.002*u]
            e.orientation = simd_quatf(angle: 0.13 + 0.07*u, axis: [0.8,0,0.6])
            motion.addChild(e)
            movers.append((b,e))
        }
    }

    private var wisps: [(Entity, V, Float)] = []
    private var ripples: [(Entity, Float)] = []

    // Raw scalar maps avoid applying an sRGB curve to the coverage values.
    private func mask(size: Int = 128, _ coverage: (Float, Float) -> Float) throws -> TextureResource {
        guard let bitmap = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = bitmap.data?.assumingMemoryBound(to: UInt8.self) else {
            throw StreetError.textureCreation
        }
        for y in 0..<size {
            for x in 0..<size {
                let u = (2 * Float(x) + 1) / Float(size) - 1
                let v = (2 * Float(y) + 1) / Float(size) - 1
                let a = UInt8(clamping: Int(coverage(u,v) * 255))
                let i = (y * size + x) * 4
                data[i] = a
                data[i+1] = a
                data[i+2] = a
                data[i+3] = 255
            }
        }
        guard let image = bitmap.makeImage() else { throw StreetError.textureCreation }
        return try TextureResource(image: image, options: .init(semantic: .raw))
    }

    private func veil(_ map: TextureResource, _ tint: V, _ amount: Float) -> UnlitMaterial {
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: UIColor(rgb: tint))
        m.blending = .transparent(opacity: .init(scale: amount, texture: .init(map)))
        m.faceCulling = .none
        m.writesDepth = false
        return m
    }

    private func addAtmosphere() throws {
        let pool = try mask { u,v in
            let r = u*u + v*v
            return max(0,1-r) * (0.33*exp(-3*r) + 0.67*exp(-21*r))
        }
        let vertical = MeshResource.generatePlane(width: 1, height: 1)
        // Coordinates match the projecting blades and cable-mounted fixtures in district.py.
        // Offset toward the lane so the rear wall and occluding brackets still cut the glow.
        let signs: [(Float,Float,Float,Float,V)] = [
            (-0.41,-1,4.9,3.85,[0.13,0.97,0.72]),
            (1.16,1,5.01,4.02,[1,0.15,0.37]),
            (2.7,-1,4.17,3.41,[1,0.21,0.08]),
            (4.32,1,4.61,3.86,[0.24,0.88,1]),
            (6.25,-1,5.87,5.15,[1,0.14,0.3]),
            (9.64,-1,4.55,3.37,[0.2,0.79,1]),
            (11.27,1,3.92,2.54,[1,0.18,0.33])
        ]
        for (x,side,y,h,tint) in signs {
            let e = ModelEntity(mesh: vertical, materials: [veil(pool,tint,0.12)])
            e.position = [x-0.21,y,side*(2.34+0.22*sin(x))]
            e.scale = [3.7,h*1.85,1]
            e.orientation = simd_quatf(angle: -.pi/2, axis: [0,1,0])
            root.addChild(e)
        }
        for x: Float in [-7.9,6.1,16.1] {
            let e = ModelEntity(mesh: vertical, materials: [veil(pool,[0.71,0.91,1],0.16)])
            e.position = [x-0.12,4.37,0]
            e.scale = [1.85,1.64,1]
            e.orientation = simd_quatf(angle: -.pi/2, axis: [0,1,0])
            root.addChild(e)
        }
        let plume = try mask { u,v in
            let dx = u + 0.19*sin(5*v+1.8*u) + 0.06*cos(10*v)
            let r = dx*dx*1.65 + v*v
            let turbulence = 0.73 + 0.14*cos(8*dx+3*v) + 0.13*sin(14*dx-4*v)
            return max(0,1-r) * max(0,1-r) * turbulence
        }
        let haze = veil(plume,[1,0.91,0.82],0.15)
        for origin: V in [[-0.64,1.18,-3.97],[3.21,1.18,-3.96],[7.43,1.18,3.96]] {
            for i in 0..<6 {
                let e = ModelEntity(mesh: vertical, materials: [haze])
                motion.addChild(e)
                wisps.append((e,origin,Float(i)/6))
            }
        }
        let wave = try mask { u,v in
            let r = sqrt(u*u + v*v)
            let outer = (r-0.83)*28
            let inner = (r-0.57)*29
            return exp(-outer*outer) + 0.38*exp(-inner*inner)
        }
        let ground = MeshResource.generatePlane(width: 1, depth: 1)
        for i in 0..<48 {
            let side: Float = i % 2 == 0 ? -1 : 1
            let x = Float((i * 67) % 127) * 0.075 - 3.8
            let z = side * (2.22 + Float((i * 29) % 89) * 0.007)
            let tint: V = (i%3 == 0) ? [1,0.65,0.49] : [0.46,0.78,0.95]
            let e = ModelEntity(mesh: ground, materials: [veil(wave,tint,0.44)])
            e.position = [x,0.002,z]
            motion.addChild(e)
            ripples.append((e,Float(i) * 0.618))
        }
    }

    private func animateAtmosphere(_ t: Float) {
        for (e,p,seed) in wisps {
            let age = (t * 0.43 + seed + abs(p.x)).truncatingRemainder(dividingBy: 1)
            let drift = 0.09 * sin(7*age + p.x + seed) + 0.13*age
            e.position = p + [drift,age*1.04,0.07*cos(4*age+seed)]
            e.scale = [0.16+0.36*age,0.31+0.58*age,1]
            e.orientation = simd_quatf(angle: -0.24*abs(p.x), axis: [0,1,0])
                * simd_quatf(angle: drift, axis: [0,0,1])
            e.components.set(OpacityComponent(opacity: sin(.pi*age)))
        }
        for (e,seed) in ripples {
            let age = (t * (0.68+0.22*sin(seed)) + seed).truncatingRemainder(dividingBy: 1)
            let d = 0.042 + 0.22 * sqrt(age)
            e.scale = [d,1,d]
            e.components.set(OpacityComponent(opacity: (1-age)*(1-age)))
        }
    }

    private func finishRubber(_ player: Entity) throws {
        // Authored rubber meshes have no UVs. Decals sit just above their 144 x 145 mm faces,
        // scaled by the same ratio as the 150 mm blade in the asset.
        let texture = try mask(size: 512) { u,v in
            let r = sqrt(u*u + v*v)
            if r > 0.99 { return 0 }
            let freckles = cos(197*u)*cos(197*v)
            let emboss: Float = r > 0.935 && r < 0.956 ? 0.57 : 0
            let sweep = 0.14 + 0.08*sin(4*u-3*v) + 0.03*cos(13*u+7*v)
            return sweep + emboss + max(0,freckles)*0.39
        }
        let stipple = veil(texture,[0.23,0.006,0.036],0.63)
        let ratio: Float = 0.16/0.15
        let mesh = MeshResource.generatePlane(width: 0.144*ratio, height: 0.145*ratio)
        for side: Float in [-1,1] {
            let layer = ModelEntity(mesh: mesh, materials: [stipple])
            layer.position = [0,0.0335*ratio,side*0.00578*ratio]
            player.addChild(layer)
        }
    }

    func dressCourt(_ court: Entity) async throws {
        guard isBaked else { return }
        guard let player = court.findEntity(named: "Left Paddle"),
              let key = court.findEntity(named: "Presentation Key Light"),
              let fill = court.findEntity(named: "Presentation Fill Light") else {
            throw StreetError.missingCourt
        }
        if player.findEntity(named: "AB Blade") == nil {
            let blade = try await Entity(named: "AuthoredPaddle", in: realityKitContentBundle)
            blade.name = "AB Blade"
            player.children.removeAll()
            player.addChild(blade)
            blade.scale *= 0.16 / blade.visualBounds(relativeTo: player).extents.x
        }

        // The headless renderer has no room probe. Keep highlights attached to the venue.
        guard let ctx = CGContext(data: nil, width: 512, height: 256, bitsPerComponent: 8, bytesPerRow: 2048,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw StreetError.textureCreation
        }
        func strip(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rgb: V) {
            ctx.setFillColor(UIColor(rgb: rgb).cgColor)
            ctx.fill(CGRect(x: x, y: y, width: w, height: h))
        }
        strip(0,0,512,256,[0.18,0.17,0.23])
        strip(0,112,512,144,[0.33,0.40,0.54])
        strip(35,97,61,83,[0.98,0.26,0.48])
        strip(304,106,74,68,[0.11,0.82,1])
        strip(155,128,79,25,[1,0.81,0.55])
        strip(0,204,512,26,[0.93,0.97,1])
        guard let probeImage = ctx.makeImage() else { throw StreetError.textureCreation }
        let probe: EnvironmentResource
        if #available(macOS 27, visionOS 27, *) {
            probe = try await EnvironmentResource(equirectangular: probeImage, options: .init())
        } else {
            probe = try await EnvironmentResource(equirectangular: probeImage, withName: nil)
        }
        let light = Entity()
        var ibl = ImageBasedLightComponent(source: .single(probe))
        ibl.intensityExponent = 0.6
        ibl.inheritsRotation = true
        light.components.set(ibl)
        court.addChild(light)
        court.components.set(ImageBasedLightReceiverComponent(imageBasedLight: light))
        key.components[SpotLightComponent.self]?.intensity = 8100
        fill.components[DirectionalLightComponent.self]?.intensity = 780

        func pigment(_ color: V, _ rough: Float, _ metal: Float, _ bounce: Float) -> PhysicallyBasedMaterial {
            var m = PhysicallyBasedMaterial()
            m.baseColor = .init(tint: UIColor(rgb: color))
            m.roughness = .init(floatLiteral: rough)
            m.metallic = .init(floatLiteral: metal)
            m.specular = 0.24
            m.emissiveColor = .init(color: UIColor(rgb: color))
            m.emissiveIntensity = bounce
            return m
        }
        let cherry = pigment([0.94,0.045,0.14],0.72,0,0.24)
        let wood = pigment([0.87,0.53,0.25],0.53,0,0.095)
        let sponge = pigment([1,0.52,0.17],0.63,0,0.085)
        let steel = pigment([0.59,0.68,0.77],0.32,0.56,0.05)
        let graphite = pigment([0.11,0.18,0.26],0.41,0.32,0.14)
        let white = pigment([1,0.96,0.85],0.65,0,0.42)
        var rubberFaces = 0
        func refine(_ node: Entity, _ inherited: PhysicallyBasedMaterial? = nil) {
            let label = node.name.lowercased()
            var coating = inherited
            if label.contains("rubber") && !label.contains("mark") { coating = cherry }
            if label.contains("sponge") { coating = sponge }
            if label.contains("handle_scale") || label.contains("_ply") { coating = wood }
            if label.hasPrefix("frame_leg") || label.hasPrefix("frame_lift") { coating = steel }
            if label.contains("apron") || label.hasPrefix("band_") { coating = graphite }
            if label == "ball" { coating = white }
            if var model = node.components[ModelComponent.self] {
                if label == "satin playing surface",
                   var surface = model.materials.first as? PhysicallyBasedMaterial {
                    // Preserve authored line work, grain, and the occlusion band under the net.
                    surface.emissiveColor = .init(color: UIColor(rgb: [0.58,0.88,1]),
                                                  texture: surface.baseColor.texture)
                    surface.baseColor.tint = UIColor(rgb: [0.63,0.76,0.92])
                    surface.emissiveIntensity = 0.13
                    surface.roughness = 0.48
                    surface.specular = 0.20
                    coating = surface
                }
                if let coating {
                    if label.contains("rubber") { rubberFaces += 1 }
                    model.materials = Array(repeating: coating, count: max(1, model.materials.count))
                    node.components.set(model)
                }
            }
            for child in node.children { refine(child, coating) }
        }
        refine(court)
        try finishRubber(player)
        print("court finish rubber meshes=\(rubberFaces)")
        // A narrow reflected strip on the metal return lip of either long rail.
        for side: Float in [-1,1] {
            let tint: V = side < 0 ? [0.09,0.81,1] : [1,0.21,0.44]
            let rim = ModelEntity(mesh: .generateBox(size: [2.702,0.0035,0.002], cornerRadius: 0.0008),
                                  materials: [pigment(tint,0.37,0.38,0.62)])
            rim.position = [0,-0.019,side*0.764]
            court.addChild(rim)
        }
        // Broaden the existing eight wheel contact shadows to cover the wet pavement.
        if let shade = court.findEntity(named: "Table shade") {
            shade.scale = [3.83,1,2.35]
            shade.position.y = -0.753
            shade.components.set(OpacityComponent(opacity: 0.85))
        }
    }


    let root = Entity(), motion = Entity(), source = Entity()
    var movers: [(Venue.Box, Entity)] = []
    var lamps: [Entity] = []
    let storefront = Entity()
    var audio: AudioPlaybackController?

    init(_ scene: Venue, _ path: URL) async throws {
        root.addChild(motion)
        root.addChild(storefront)
        let files = (0..<3).flatMap { ["city\($0).bin","atlas\($0).jpg"] }
        isBaked = files.contains { FileManager.default.fileExists(atPath: path.appendingPathComponent($0).path) }
        if isBaked {
            for i in 0..<3 {
                let block = try await bakedBlock(path, i)
                root.addChild(block)
            }
            try addRain(scene.boxes)
            try addAtmosphere()
        } else {
            let wet = try await TextureResource(contentsOf: path.appendingPathComponent("wet.png"))
            let groups = Dictionary(grouping: scene.boxes.filter { $0.phase == "B" }, by: Surface.init)
            for (surface, group) in groups.sorted(by: { $0.value[0].id < $1.value[0].id }) {
                var batch = Batch()
                for b in group { batch.add(b) }
                let model = try batch.model(surface.material(wet))
                (surface.isEditable ? storefront : root).addChild(model)
            }
            for b in scene.boxes where b.phase == "C" {
                var m = Surface(b).material(wet)
                if b.id.hasPrefix("steam") { m.blending = .transparent(opacity: 0.22) }
                let entity = ModelEntity(mesh: .generateBox(size: b.size), materials: [m])
                motion.addChild(entity)
                movers.append((b,entity))
            }
        }
        for light in scene.lights.prefix(5) {
            let e = Entity()
            e.position = light.center
            e.components.set(PointLightComponent(color: UIColor(rgb: light.color),
                intensity: light.intensity, attenuationRadius: 8))
            root.addChild(e)
            lamps.append(e)
        }
        source.position = [2,2,-3]
        source.components.set(SpatialAudioComponent())
        motion.addChild(source)
        let sample = try await AudioFileResource(contentsOf: path.appendingPathComponent("ambience.wav"),
                                                configuration: .init(shouldLoop: true))
        audio = source.prepareAudio(sample)
        print("street baked=\(isBaked) dynamic=\(movers.count) lights=\(lamps.count)")
    }

    func apply(_ t: Float) {
        if isBaked { animateAtmosphere(t) }
        for (b,e) in movers {
            var p = b.center
            if b.id.hasPrefix("rain") {
                p.y = 0.1 + (p.y - 0.1 + 1000 - 7.6*t).truncatingRemainder(dividingBy: 5)
                if isBaked { p.z += (b.center.y - p.y) * 0.11 }
            } else if b.id.hasPrefix("steam") {
                p.y += 0.32 * sin(t + p.x)
            } else if b.id.hasPrefix("taxi") {
                p.z += 6 * sin(t * 0.42)
            }
            e.position = p
        }
    }
}
#endif
