#if canImport(UIKit)
import MetalKit
import simd

/// Draws solids with Metal, all of one mesh at once. The words of the shader are those of `starters/web/src/scene.ts`.
@MainActor final class Ink {
    static let shared = Ink()
    static var works: Bool { shared != nil }

    /// What stays as it is while somebody only looks around: how far everything reaches, and what the shader is told of each solid.
    struct Built { let low: At?, high: At?, dense: [(mesh: Mesh, all: MTLBuffer, many: Int)], spots: (all: MTLBuffer, many: Int)?, clear: [(mesh: Mesh, at: At, all: MTLBuffer)] }
    private struct One { var a, b, c, ink: SIMD4<Float> }

    let device: MTLDevice, queue: MTLCommandQueue
    private let solid: MTLRenderPipelineState, spot: MTLRenderPipelineState, writes: MTLDepthStencilState, looks: MTLDepthStencilState
    private static var known: [Mesh: [Mesh.Corner]] = [:]
    private var meshes: [Mesh: MTLBuffer] = [:]

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        func pipeline(_ of: String) -> MTLRenderPipelineState? {
            let how = MTLRenderPipelineDescriptor()
            how.vertexFunction = library.makeFunction(name: "place"); how.fragmentFunction = library.makeFunction(name: of); how.rasterSampleCount = 4; how.depthAttachmentPixelFormat = .depth32Float
            let to = how.colorAttachments[0]!; to.pixelFormat = .bgra8Unorm; to.isBlendingEnabled = true
            (to.sourceRGBBlendFactor, to.sourceAlphaBlendFactor, to.destinationRGBBlendFactor, to.destinationAlphaBlendFactor) = (.one, .one, .oneMinusSourceAlpha, .oneMinusSourceAlpha)
            return try? device.makeRenderPipelineState(descriptor: how)
        }
        func depth(_ writes: Bool) -> MTLDepthStencilState? { let how = MTLDepthStencilDescriptor(); how.depthCompareFunction = .less; how.isDepthWriteEnabled = writes; return device.makeDepthStencilState(descriptor: how) }
        guard let solid = pipeline("lit"), let spot = pipeline("soft"), let writes = depth(true), let looks = depth(false) else { return nil }
        (self.device, self.queue, self.solid, self.spot, self.writes, self.looks) = (device, queue, solid, spot, writes, looks)
    }

    static func corners(of mesh: Mesh) -> [Mesh.Corner] { if let one = known[mesh] { return one }; let one = mesh.corners(); known[mesh] = one; return one }
    private func buffer(_ all: [One]) -> MTLBuffer { device.makeBuffer(bytes: all, length: all.count * MemoryLayout<One>.stride)! }

    func build(_ solids: [Solid], places: [At]) -> Built {
        struct Known { let solid: Solid, sides: (At, At, At), low: At, high: At, one: One }
        func vector(_ v: At, _ w: Double) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), Float(w)) }
        let all = solids.map { solid in
            let (a, b, c) = solid.sides, half = (abs(a) + abs(b) + abs(c)) / 2
            return Known(solid: solid, sides: (a, b, c), low: solid.at - half, high: solid.at + half, one: One(a: vector(a, solid.at.x), b: vector(b, solid.at.y), c: vector(c, solid.at.z), ink: SIMD4<Float>(solid.ink)))
        }
        let stand = all.filter { $0.solid.ink.w >= 1 }
        // (What something stands on is looked for among the widest only, or a thousand things would each ask a thousand.)
        func wide(_ one: Known) -> Double { (one.high.x - one.low.x) * (one.high.z - one.low.z) }
        let grounds = stand.sorted { wide($0) > wide($1) }.prefix(50)
        var spots: [One] = []
        for one in stand {
            let (at, size) = (one.solid.at, one.high - one.low)
            let ground = grounds.filter { $0.high.y <= one.low.y + 0.02 && $0.low.x <= at.x && $0.high.x >= at.x && $0.low.z <= at.z && $0.high.z >= at.z }.map(\.high.y).max() ?? -.infinity
            let fades = min(size.y, max(size.x, size.z)) * 0.35, dark = 0.25 * (1 - (one.low.y - ground) / size.y)
            guard dark > 0.01 else { continue }
            func wider(_ side: At) -> At { side * (1 + 2 * fades / simd_length(side)) }
            let upright = hypot(one.sides.1.x, one.sides.1.z) < 1e-6, u = wider(upright ? one.sides.0 : At(size.x, 0, 0)), v = wider(upright ? one.sides.2 : At(0, 0, size.z)), round = one.solid.mesh == .sphere || one.solid.mesh == .cylinder
            spots.append(One(a: vector(u, at.x), b: SIMD4(0, 0.002, 0, Float(ground)), c: vector(v, at.z), ink: SIMD4(Float(fades), Float(round ? min(simd_length(u), simd_length(v)) / 2 : fades), 0, Float(dark))))
        }
        let ends = all.map(\.low) + all.map(\.high) + places
        return Built(low: ends.first.map { ends.reduce($0, simd_min) }, high: ends.first.map { ends.reduce($0, simd_max) },
                     dense: Dictionary(grouping: stand, by: \.solid.mesh).map { ($0, buffer($1.map(\.one)), $1.count) }, spots: spots.isEmpty ? nil : (buffer(spots), spots.count),
                     clear: all.filter { $0.solid.ink.w < 1 }.map { ($0.solid.mesh, $0.solid.at, buffer([$0.one])) })
    }

    /// The solids; then the soft spots under them; then what one looks through, from the back to the front.
    func draw(_ built: Built?, _ see: float4x4, back: At, into pass: MTLRenderPassDescriptor, _ buffer: MTLCommandBuffer) {
        guard let to = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { to.endEncoding() }
        guard let built else { return }
        var see = see; to.setVertexBytes(&see, length: MemoryLayout<float4x4>.stride, index: 2)
        func puts(_ mesh: Mesh, _ all: MTLBuffer, _ many: Int, from: Int = 0, count: Int? = nil) {
            let corners = Self.corners(of: mesh)
            if meshes[mesh] == nil { meshes[mesh] = device.makeBuffer(bytes: corners, length: corners.count * MemoryLayout<Mesh.Corner>.stride) }
            to.setVertexBuffer(meshes[mesh], offset: 0, index: 0); to.setVertexBuffer(all, offset: 0, index: 1)
            to.drawPrimitives(type: .triangle, vertexStart: from, vertexCount: count ?? corners.count, instanceCount: many)
        }
        to.setRenderPipelineState(solid); to.setDepthStencilState(writes)
        for (mesh, all, many) in built.dense { puts(mesh, all, many) }
        to.setDepthStencilState(looks)
        // (The upper end of a box: the first triangles after its four sides.)
        if let spots = built.spots { to.setRenderPipelineState(spot); to.setDepthBias(-2, slopeScale: -2, clamp: 0); puts(.box, spots.all, spots.many, from: 24, count: 6); to.setDepthBias(0, slopeScale: 0, clamp: 0); to.setRenderPipelineState(solid) }
        for (mesh, _, all) in built.clear.sorted(by: { dot(back, $0.at) < dot(back, $1.at) }) { puts(mesh, all, 1) }
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Corner { float3 p, n; };
    struct One { float4 a, b, c, ink; };
    struct Seen { float4 at [[position]]; float3 up; float4 ink; float2 on, wide; };
    vertex Seen place(uint v [[vertex_id]], uint i [[instance_id]], const device Corner* corners [[buffer(0)]], const device One* all [[buffer(1)]], constant float4x4& see [[buffer(2)]]) {
        One o = all[i]; float3 p = corners[v].p, n = corners[v].n, s = float3(dot(o.a.xyz, o.a.xyz), dot(o.b.xyz, o.b.xyz), dot(o.c.xyz, o.c.xyz)); float3x3 m(o.a.xyz, o.b.xyz, o.c.xyz);
        Seen to; to.at = see * float4(m * p + float3(o.a.w, o.b.w, o.c.w), 1); to.up = m * (n / s); to.ink = o.ink; to.wide = sqrt(s.xz); to.on = p.xz * to.wide; return to;
    }
    fragment float4 lit(Seen in [[stage_in]]) {
        float3 n = normalize(in.up); float light = .68 + .14 * n.y + .22 * max(0., dot(n, float3(.37, .8, .47))); return float4(min(in.ink.rgb * light, 1.) * in.ink.a, in.ink.a);
    }
    fragment float4 soft(Seen in [[stage_in]]) {
        return float4(0, 0, 0, in.ink.a * clamp((in.ink.g - length(max(abs(in.on) - in.wide / 2. + in.ink.g, 0.))) / in.ink.r, 0., 1.));
    }
    """
}
#endif
