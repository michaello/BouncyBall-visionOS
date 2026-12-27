import AppKit
import ImageIO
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

extension NSColor {
    convenience init(rgb c: V) {
        self.init(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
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
        m.baseColor = .init(tint: NSColor(rgb: color))
        m.roughness = .init(floatLiteral: roughness)
        if road {
            m.baseColor = .init(tint: .white, texture: .init(wet))
            m.clearcoat = 0.75
            m.clearcoatRoughness = 0.1
            m.emissiveColor = .init(color: .white, texture: .init(wet))
            m.emissiveIntensity = 0.5
        } else if glow > 0 {
            m.emissiveColor = .init(color: NSColor(rgb: color))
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
    var reflection = MeshDescriptor()
    let maskPath = path.appendingPathComponent("puddles.png")
    let reflective = FileManager.default.fileExists(atPath: maskPath.path)
        && ProcessInfo.processInfo.environment["RALLY_DRY"] != "1"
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
        if id == 1 && reflective {
            // Reflect each illuminated sign about y=0. Each eye projects the
            // mirrored geometry independently. Ripples break up the silhouette.
            guard n % 4 == 0 else { throw StreetError.corruptedMesh }
            var p: [V] = [], tex: [SIMD2<Float>] = [], tris: [UInt32] = []
            for k in stride(from: 0, to: n, by: 4) {
                let center = (positions[k] + positions[k+2]) / 2
                guard abs(center.x) < 19, center.y > 1.9 else { continue }
                let steps = max(6, Int(simd_distance(positions[k],positions[k+3]) * 43))
                for j in 0...steps {
                    let t = Float(j) / Float(steps)
                    let offset = UInt32(p.count)
                    for side in 0...1 {
                        let a = k + side, b = k + 3 - side
                        var q = positions[a] + (positions[b] - positions[a]) * t
                        q.y = -q.y
                        q.z += 0.019 * sin(q.y * 38 + center.x) + 0.012 * sin(q.y * 141)
                        q.x += 0.016 * cos(88 * q.y - center.z * 6)
                        p.append(q)
                        tex.append(uv[a] + (uv[b] - uv[a]) * t)
                    }
                    if j > 0 { tris += [offset-2,offset-1,offset,offset,offset-1,offset+1] }
                }
            }
            guard !tris.isEmpty else { throw StreetError.corruptedMesh }
            reflection.positions = MeshBuffer(p)
            reflection.textureCoordinates = MeshBuffer(tex)
            reflection.primitives = .triangles(tris)
        }
        print("city\(id) vertices=\(n) triangles=\(m/3) nativeUV=\(nativeUV)")
    }
    let atlas = try await TextureResource(contentsOf: path.appendingPathComponent("atlas\(id).jpg"),
                                          options: .init(semantic: .color))
    var m = UnlitMaterial(applyPostProcessToneMap: false)
    m.color = .init(tint: .white, texture: .init(atlas))
    m.faceCulling = .none
    if id == 2 && reflective {
        let wet = try await TextureResource(contentsOf: maskPath, options: .init(semantic: .raw))
        m.blending = .transparent(opacity: .init(scale: 1, texture: .init(wet)))
        m.writesDepth = true
    }
    let block = ModelEntity(mesh: try .generate(from: [mesh]), materials: [m])
    if id == 1 && reflective {
        let mirror = ModelEntity(mesh: try .generate(from: [reflection]), materials: [m])
        mirror.name = "Puddle sign reflections"
        block.addChild(mirror)
    }
    return block
}

@MainActor final class Street {
    let isBaked: Bool
    let market: Bool
    private let assetDirectory: URL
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
            m.color = .init(tint: NSColor(rgb: b.center.z < 0 ? [0.66,0.85,1] : [1,0.75,0.84]))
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
    private var sillLights: [(Entity, Float)] = []
    private var brakeLights: [(Entity, Float)] = []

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
        m.color = .init(tint: NSColor(rgb: tint))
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
            (4.94,-1,3.52,2.7,[1,0.19,0.04]),
            (4.19,1,3.47,2.74,[0.04,1,0.86]),
            (7.53,-1,6.58,4.15,[1,0.14,0.3]),
            (11.5,-1,3.99,2.89,[0.2,0.79,1]),
            (11.27,1,4.5,2.4,[1,0.18,0.33])
        ]
        for (x,side,y,h,tint) in signs {
            let e = ModelEntity(mesh: vertical, materials: [veil(pool,tint,0.21)])
            e.position = [x-0.21,y,side*(2.34+0.22*sin(x))]
            e.scale = [4.1,h*1.95,1]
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
        // Street lights scatter in mist at different depths, away from the playing surface.
        let pools: [(V, V, V, Float)] = [
            ([3.23,1.74,-3.07],[2.5,2.6,1],[1.0,0.47,0.09],0.24),
            ([6.20,0.70,-2.54],[1.25,0.75,1],[1,0.025,0.005],0.36),
            ([6.20,0.70,-1.46],[1.25,0.75,1],[1,0.025,0.005],0.36),
            ([8.43,1.60,-2],[1.32,0.72,1],[1,0.78,0.39],0.22),
            ([11.82,3.17,2.04],[7,8,1],[0.025,0.63,0.75],0.24),
            ([17.52,2.4,-2.4],[9.1,7.8,1],[0.87,0.38,0.08],0.23),
            ([18.67,4.0,0],[19,15,1],[0.21,0.46,0.49],0.48)
        ]
        for (position, size, tint, alpha) in pools {
            let glow = ModelEntity(mesh: vertical, materials: [veil(pool,tint,alpha)])
            glow.position = position
            glow.scale = size
            glow.orientation = simd_quatf(angle: -.pi/2, axis: [0,1,0])
            root.addChild(glow)
        }
        // A passing light crosses the rear junction. Keep it outside the ball corridor.
        for side: Float in [-1,1] {
            let beam = ModelEntity(mesh: vertical, materials: [veil(pool,[1,0.75,0.39],0.79)])
            beam.orientation = simd_quatf(angle: -.pi/2, axis: [0,1,0])
            beam.scale = [1.6,1.25,1]
            motion.addChild(beam)
            sillLights.append((beam,side))
            let glint = ModelEntity(mesh: .generatePlane(width: 2.23,depth: 0.75),
                                    materials: [veil(pool,[1,0.11,0.018],0.36)])
            glint.position = [5.97,0.009,-2+side*0.56]
            motion.addChild(glint)
            brakeLights.append((glint,side))
        }
        let plume = try mask { u,v in
            let dx = u + 0.19*sin(5*v+1.8*u) + 0.06*cos(10*v)
            let r = dx*dx*1.65 + v*v
            let turbulence = 0.73 + 0.14*cos(8*dx+3*v) + 0.13*sin(14*dx-4*v)
            return max(0,1-r) * max(0,1-r) * turbulence
        }
        let haze = veil(plume,[1,0.83,0.67],0.25)
        for origin: V in [[-0.64,1.18,-3.97],[3.31,1.24,-3.39],[7.43,1.18,3.96]] {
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
        let crossing = (t + 0.64).truncatingRemainder(dividingBy: 9)
        for (light,side) in sillLights {
            let z = 6.7 - crossing * 2.18 + side * 0.57
            light.position = [19.17,0.59,z]
            light.isEnabled = abs(z) < 5.1
            light.components.set(OpacityComponent(opacity: max(0,min(1,5.1-abs(z)))))
        }
        for (e,side) in brakeLights {
            let angle = t*1.84 + 0.08*side
            e.components.set(OpacityComponent(opacity: 0.42 + 0.31*cos(angle) + 0.15*sin(angle*3)))
        }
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
            layer.position = [0,(0.0335-0.029)*ratio,side*0.00578*ratio]
            player.addChild(layer)
        }
    }

    /// Both engines use the center of the hitting face as the tracked pivot.
    static func installBlade(on player: Entity) async throws -> Entity {
        let blade = try await Entity(named: "AuthoredPaddle", in: realityKitContentBundle)
        blade.name = "AB Blade"
        player.children.removeAll()
        player.addChild(blade)
        blade.scale *= 0.16 / blade.visualBounds(relativeTo: player).extents.x
        blade.position.y -= 0.029 * 0.16 / 0.15
        return blade
    }

    func dressCourt(_ court: Entity) async throws {
        guard isBaked else { return }
        guard let player = court.findEntity(named: "Left Paddle"),
              let key = court.findEntity(named: "Presentation Key Light"),
              let fill = court.findEntity(named: "Presentation Fill Light") else {
            throw StreetError.missingCourt
        }
        if player.findEntity(named: "AB Blade") == nil {
            _ = try await Self.installBlade(on:player)
        }
        let imageURL = assetDirectory.appendingPathComponent("street-probe.png")
        guard let src = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
              let probeImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw StreetError.textureCreation
        }
        let probe: EnvironmentResource
        if #available(macOS 27, visionOS 27, *) {
            probe = try await EnvironmentResource(equirectangular: probeImage, options: .init())
        } else {
            probe = try await EnvironmentResource(equirectangular: probeImage, withName: nil)
        }
        let light = Entity()
        var ibl = ImageBasedLightComponent(source: .single(probe))
        ibl.intensityExponent = 1.45
        ibl.inheritsRotation = true
        light.components.set(ibl)
        court.addChild(light)
        court.components.set(ImageBasedLightReceiverComponent(imageBasedLight: light))
        key.components[SpotLightComponent.self]?.intensity = 7400
        fill.components[DirectionalLightComponent.self]?.intensity = 560

        func pigment(_ color: V, _ rough: Float, _ metal: Float, _ bounce: Float) -> PhysicallyBasedMaterial {
            var m = PhysicallyBasedMaterial()
            m.baseColor = .init(tint: NSColor(rgb: color))
            m.roughness = .init(floatLiteral: rough)
            m.metallic = .init(floatLiteral: metal)
            m.specular = 0.24
            m.emissiveColor = .init(color: NSColor(rgb: color))
            m.emissiveIntensity = bounce
            return m
        }
        let cherry = pigment([0.93,0.026,0.073],0.6,0,0.32)
        let wood = pigment([0.87,0.53,0.25],0.53,0,0.095)
        let sponge = pigment([1,0.52,0.17],0.63,0,0.085)
        let steel = pigment([0.59,0.68,0.77],0.32,0.56,0.05)
        let graphite = pigment([0.11,0.18,0.26],0.41,0.32,0.14)
        let white = pigment([1,0.96,0.85],0.65,0,market ? 1.32 : 0.59)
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
                    surface.emissiveColor = .init(color: NSColor(rgb: [0.58,0.88,1]),
                                                  texture: surface.baseColor.texture)
                    surface.baseColor.tint = NSColor(rgb: [0.41,0.68,0.97])
                    surface.emissiveIntensity = 0.1
                    if market {
                        surface.baseColor.tint = NSColor(rgb:[0.16,0.51,0.94])
                        surface.emissiveColor = .init(color:NSColor(rgb:[0.25,0.56,1]),texture:surface.baseColor.texture)
                        surface.emissiveIntensity = 0.11
                    }
                    surface.roughness = market ? 0.45 : 0.33
                    surface.specular = market ? 0.18 : 0.27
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
        // The asphalt already has the table footprint. Stacking transparent
        // shadow quads on the reflective plane creates depth-order holes.
        if let shadows = court.findEntity(named: "Court Shadows") {
            for layer in shadows.children where ["Table shade", "Foot contact", "Stand shade", "Court mat"].contains(layer.name) {
                layer.isEnabled = false
            }
        }
    }


    let root = Entity(), motion = Entity(), source = Entity()
    var movers: [(Venue.Box, Entity)] = []
    var lamps: [Entity] = []
    let storefront = Entity()
    var audio: AudioPlaybackController?

    init(_ scene: Venue, _ path: URL, market: Bool = false) async throws {
        self.market = market
        assetDirectory = path
        root.addChild(motion)
        root.addChild(storefront)
        let files = (0..<3).flatMap { ["city\($0).bin","atlas\($0).jpg"] }
        isBaked = files.contains { FileManager.default.fileExists(atPath: path.appendingPathComponent($0).path) }
        if market {
            try addRain(scene.boxes)
        } else if isBaked {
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
        let sources: [Venue.Light] = isBaked ? [
            .init(center: [3.02,1.87,-2.31], color: [1,0.33,0.07], intensity: 1220),
            .init(center: [3.25,2.65,2.42], color: [0.02,0.92,0.85], intensity: 1150),
            .init(center: [-1.48,2.31,-2.92], color: [1,0.42,0.19], intensity: 420),
            .init(center: [-0.55,2.28,2.96], color: [0.05,0.65,1], intensity: 580),
            .init(center: [0.15,4.67,0], color: [0.78,0.85,1], intensity: 360)
        ] : Array(scene.lights.prefix(5))
        for light in sources {
            let e = Entity()
            e.position = light.center
            e.components.set(PointLightComponent(color: NSColor(rgb: light.color),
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
        if isBaked && !market { animateAtmosphere(t) }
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
