import AppKit
import MetalKit

private struct GPUCamera {
    var viewport: SIMD4<Float>
    var weather: SIMD4<Float>
}

private struct GPUInstance {
    var rect: SIMD4<Float>
    var style: SIMD4<Float>
}

private struct GPUDrift {
    var position: SIMD4<Float>
    var indices: SIMD4<UInt32>
}

private final class UploadBuffer {
    private var buffer: MTLBuffer?

    func reserve(_ bytes: Int, device: MTLDevice) -> MTLBuffer? {
        guard bytes > 0 else { return nil }
        if let buffer, buffer.length >= bytes { return buffer }
        let capacity = max(4096, bytes + bytes / 2)
        buffer = device.makeBuffer(length: capacity, options: .storageModeShared)
        return buffer
    }
}

// A busy display can drop a presentation without overwriting another display's in-flight upload.
private final class FrameSlot {
    let available = DispatchSemaphore(value: 1)
    let windows = UploadBuffer()
    let sprites = UploadBuffer()
    let heights = UploadBuffer()
}

#if FROSTLINE_PROBE
private final class GPUClock: @unchecked Sendable {
    private let lock = NSLock()
    private var milliseconds = 0.0
    private var totalMilliseconds = 0.0

    var lastSample: Double { lock.withLock { milliseconds } }
    var total: Double { lock.withLock { totalMilliseconds } }

    func record(_ buffer: MTLCommandBuffer) {
        let elapsed = buffer.gpuEndTime - buffer.gpuStartTime
        guard buffer.status == .completed, elapsed > 0 else { return }
        lock.withLock {
            milliseconds = elapsed * 1000
            totalMilliseconds += milliseconds
        }
    }
}
#endif

@MainActor
final class SnowRenderer {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let windowPipeline: MTLRenderPipelineState
    private let driftPipeline: MTLRenderPipelineState
    private let spritePipeline: MTLRenderPipelineState
    private let frostPipeline: MTLRenderPipelineState
    private let writeDepth: MTLDepthStencilState
    private let testDepth: MTLDepthStencilState
    private let slots = (0..<6).map { _ in FrameSlot() }
    private var nextSlot = 0
    private var driftOrder: [Int] = []
    #if FROSTLINE_PROBE
    private let gpuClock = GPUClock()
    var recentGPUTimeMS: Double { gpuClock.lastSample }
    var totalGPUTimeMS: Double { gpuClock.total }
    #endif

    init(device: MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else {
            throw Self.error("Metal command queue unavailable")
        }
        self.queue = queue
        queue.label = "Frostline snow"
        guard let shaderURL = Bundle.main.url(forResource: "SnowShaders.metal", withExtension: "txt") else {
            throw Self.error("SnowShaders.metal.txt missing from app resources")
        }
        let library = try device.makeLibrary(source: String(contentsOf: shaderURL, encoding: .utf8), options: nil)
        func pipeline(_ vertex: String, _ fragment: String?) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = vertex
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.depthAttachmentPixelFormat = .depth32Float
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            if let fragment {
                descriptor.fragmentFunction = library.makeFunction(name: fragment)
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .one
                color.sourceAlphaBlendFactor = .one
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            } else {
                color.writeMask = []
            }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        windowPipeline = try pipeline("windowVertex", nil)
        driftPipeline = try pipeline("driftVertex", "driftFragment")
        spritePipeline = try pipeline("spriteVertex", "spriteFragment")
        frostPipeline = try pipeline("frostVertex", "frostFragment")
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true
        guard let write = device.makeDepthStencilState(descriptor: depth) else {
            throw Self.error("Metal depth state unavailable")
        }
        writeDepth = write
        depth.isDepthWriteEnabled = false
        guard let test = device.makeDepthStencilState(descriptor: depth) else {
            throw Self.error("Metal depth state unavailable")
        }
        testDepth = test
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "Frostline.Metal", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    func configure(_ view: MTKView) {
        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        // Only the current render pass needs the window occlusion mask.
        view.depthStencilStorageMode = .memoryless
        view.depthStencilPixelFormat = .depth32Float
        view.clearDepth = 1
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
    }

    @discardableResult
    func draw(frame: SnowFrame, viewport: SIMD4<Float>, in view: MTKView) -> Bool {
        guard viewport.z > 0, viewport.w > 0, let slot = acquireSlot() else { return false }
        guard let descriptor = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else {
            slot.available.signal()
            return false
        }
        var camera = GPUCamera(viewport: viewport, weather: SIMD4(frame.time, frame.frost, 0, 0))
        encoder.setVertexBytes(&camera, length: MemoryLayout<GPUCamera>.stride, index: 0)
        encoder.setFragmentBytes(&camera, length: MemoryLayout<GPUCamera>.stride, index: 0)
        encoder.setDepthStencilState(writeDepth)
        drawWindows(frame.windows, viewport: viewport, slot: slot, encoder: encoder)
        encoder.setDepthStencilState(testDepth)
        let spriteBatches = uploadSprites(frame.sprites, viewport: viewport, slot: slot)
        if let batches = spriteBatches {
            drawSprites(batches.buffer, start: 0, count: batches.distantCount, encoder: encoder)
        }
        drawDrifts(frame.drifts, viewport: viewport, slot: slot, encoder: encoder)
        if let batches = spriteBatches {
            drawSprites(batches.buffer, start: batches.frontStart, count: batches.frontCount, encoder: encoder)
        }
        if frame.frost > 0.002 {
            encoder.setRenderPipelineState(frostPipeline)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 4)
        }
        encoder.endEncoding()
        command.present(drawable)
        #if FROSTLINE_PROBE
        let clock = gpuClock
        #endif
        command.addCompletedHandler { [available = slot.available] finished in
            #if FROSTLINE_PROBE
            clock.record(finished)
            #endif
            available.signal()
        }
        command.commit()
        return true
    }

    private func acquireSlot() -> FrameSlot? {
        for _ in slots.indices {
            let slot = slots[nextSlot]
            nextSlot = (nextSlot + 1) % slots.count
            if slot.available.wait(timeout: .now()) == .success { return slot }
        }
        return nil
    }

    private func drawWindows(_ windows: [SnowWindow], viewport: SIMD4<Float>, slot: FrameSlot,
                             encoder: MTLRenderCommandEncoder) {
        guard let buffer = slot.windows.reserve(windows.count * MemoryLayout<GPUInstance>.stride, device: device) else { return }
        let values = buffer.contents().assumingMemoryBound(to: GPUInstance.self)
        var visible = 0
        for window in windows {
            let r = window.rect
            if r.x + r.z <= viewport.x || r.y + r.w <= viewport.y ||
                r.x >= viewport.x + viewport.z || r.y >= viewport.y + viewport.w { continue }
            values[visible] = GPUInstance(rect: r, style: SIMD4(window.depth, 0, 0, 0))
            visible += 1
        }
        guard visible > 0 else { return }
        encoder.setRenderPipelineState(windowPipeline)
        encoder.setVertexBuffer(buffer, offset: 0, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 60, instanceCount: visible)
    }

    private func drawDrifts(_ drifts: [SnowDrift], viewport: SIMD4<Float>, slot: FrameSlot,
                            encoder: MTLRenderCommandEncoder) {
        driftOrder.removeAll(keepingCapacity: true)
        var heightCount = 0
        for index in drifts.indices {
            let drift = drifts[index]
            let count = drift.heights.count
            if count < 2 || drift.spacing <= 0 || drift.y + 20 < viewport.y ||
                drift.x + Float(count-1) * drift.spacing < viewport.x || drift.x > viewport.x + viewport.z { continue }
            driftOrder.append(index)
            heightCount += count
        }
        guard let buffer = slot.heights.reserve(heightCount * MemoryLayout<Float>.stride, device: device) else { return }
        // Snow and shadow share translucent edge pixels, so blend the piles from back to front.
        driftOrder.sort { drifts[$0].depth > drifts[$1].depth }
        encoder.setRenderPipelineState(driftPipeline)
        encoder.setVertexBuffer(buffer, offset: 0, index: 1)
        let heights = buffer.contents().assumingMemoryBound(to: Float.self)
        var offset = 0
        for index in driftOrder {
            let d = drifts[index]
            let n = d.heights.count
            let first = max(0, Int(floor((viewport.x - d.x) / d.spacing)) - 1)
            let last = min(n-1, Int(ceil((viewport.x + viewport.z - d.x) / d.spacing)) + 1)
            d.heights.withUnsafeBufferPointer { source in
                heights.advanced(by: offset).update(from: source.baseAddress!, count: n)
            }
            var info = GPUDrift(position: SIMD4(d.x, d.y, d.spacing, d.depth),
                                indices: SIMD4(UInt32(offset), UInt32(n), d.isGround ? 1 : 0, UInt32(first)))
            encoder.setVertexBytes(&info, length: MemoryLayout<GPUDrift>.stride, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (last-first+1)*2)
            offset += n
        }
    }

    private func uploadSprites(_ sprites: [SnowSprite], viewport: SIMD4<Float>,
                               slot: FrameSlot) -> (buffer: MTLBuffer, distantCount: Int, frontStart: Int, frontCount: Int)? {
        // Partition in place from opposite ends. Two draw calls place background flakes behind even the ground drift.
        let stride = MemoryLayout<GPUInstance>.stride
        guard let buffer = slot.sprites.reserve(sprites.count * stride, device: device) else { return nil }
        let values = buffer.contents().assumingMemoryBound(to: GPUInstance.self)
        var back = 0
        var front = sprites.count
        for sprite in sprites {
            let extent = max(sprite.size.x, sprite.size.y)
            let center = sprite.center
            if center.x + extent < viewport.x || center.x - extent > viewport.x + viewport.z ||
                center.y + extent < viewport.y || center.y - extent > viewport.y + viewport.w { continue }
            let destination: Int
            if sprite.depth > 0.9 {
                destination = back
                back += 1
            } else {
                front -= 1
                destination = front
            }
            values[destination] = GPUInstance(
                rect: SIMD4(center.x, center.y, sprite.size.x * sprite.facing, sprite.size.y),
                style: SIMD4(sprite.depth, sprite.opacity, sprite.angle, Float(sprite.kind.rawValue)))
        }
        return (buffer, back, front, sprites.count - front)
    }

    private func drawSprites(_ buffer: MTLBuffer, start: Int, count: Int, encoder: MTLRenderCommandEncoder) {
        guard count > 0 else { return }
        encoder.setRenderPipelineState(spritePipeline)
        encoder.setVertexBuffer(buffer, offset: start * MemoryLayout<GPUInstance>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
    }
}
