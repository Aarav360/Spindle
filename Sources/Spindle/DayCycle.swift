import AppKit
import IOSurface
import Metal
import QuartzCore
import SpindleCore

/// What a scene with a moving day is drawn from: five pictures of the room, each lit by one thing
/// alone (art/scene/day_cycle.py), kept compressed in graphics memory, and the program that adds
/// them up and paints the sky.
@MainActor
final class DayRoom {
    fileprivate let device: any MTLDevice
    fileprivate let queue: any MTLCommandQueue
    fileprivate let pipeline: any MTLComputePipelineState
    fileprivate let gains: SIMD4<Float>
    private let files: [URL]

    /// The five pictures in graphics memory: 19 MB, so they are there only while a display is
    /// drawing with them. Reading them again takes a few thousandths of a second.
    fileprivate final class Pictures {
        let textures: [any MTLTexture]
        init(_ textures: [any MTLTexture]) { self.textures = textures }
    }
    private weak var held: Pictures?

    static let layers = ["lamps", "left", "right", "dome", "window"]

    init?(_ day: SceneLayout.Day, base: URL) {
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsFamily(.apple2),
              let queue = device.makeCommandQueue() else {
            log.error("moving day: no graphics chip that can draw it")
            return nil
        }
        do {
            let library = try device.makeLibrary(source: Self.program, options: nil)
            guard let function = library.makeFunction(name: "day") else { throw CocoaError(.featureUnsupported) }
            pipeline = try device.makeComputePipelineState(function: function)
            files = try Self.layers.map { name in
                guard let layer = day.layers[name] else { throw CocoaError(.fileNoSuchFile) }
                return base.appending(path: layer.file)
            }
        } catch {
            log.error("moving day: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        func gain(_ name: String) -> Float { Float(day.layers[name]?.gain ?? 1) }
        gains = SIMD4(gain("lamps"), gain("left"), gain("right"), gain("dome"))
        self.device = device
        self.queue = queue
    }

    /// The pictures, shared by every display that is drawing and let go with the last one.
    fileprivate func pictures() -> Pictures? {
        if let held { return held }
        do {
            let pictures = Pictures(try files.map { try Self.texture($0, device: device) })
            held = pictures
            return pictures
        } catch {
            log.error("moving day: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Reads a picture in ASTC, which the graphics chip keeps compressed.
    private static func texture(_ url: URL, device: any MTLDevice) throws -> any MTLTexture {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        let formats: [UInt8: MTLPixelFormat] = [4: .astc_4x4_ldr, 5: .astc_5x5_ldr, 6: .astc_6x6_ldr]
        guard data.count > 16, data[0] == 0x13, data[1] == 0xAB, data[2] == 0xA1, data[3] == 0x5C,
              data[4] == data[5], let format = formats[data[4]] else { throw CocoaError(.fileReadCorruptFile) }
        let block = Int(data[4])
        func size(_ i: Int) -> Int { Int(data[i]) | Int(data[i + 1]) << 8 | Int(data[i + 2]) << 16 }
        let width = size(7), height = size(10)
        let row = (width + block - 1) / block * 16, rows = (height + block - 1) / block
        guard width > 0, height > 0, width <= 16384, height <= 16384, data.count >= 16 + row * rows else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        d.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: d) else { throw CocoaError(.fileReadUnknown) }
        data.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                            withBytes: bytes.baseAddress! + 16, bytesPerRow: row)
        }
        return texture
    }
}

/// Draws a scene at the hour it is there, straight into the plate's layer. Nothing runs while the
/// scene is hidden.
///
///   cycle   a day in ten minutes, drawn ten times a second (the fastest thing in it, the moon,
///           moves about a pixel each time) while the music plays; it eases to a stop on pause
///   clock   the Mac's own time, drawn every 20 seconds, playing or not
///   fixed   drawn once
///
/// Whenever no new picture is due for a while (a still sky, the music paused, the scene hidden,
/// between two pictures by the clock) everything but the picture on screen is let go: 43 MB on a
/// MacBook Pro's display.
@MainActor
final class DayCycle {
    private let room: DayRoom
    /// The room's pictures, held while this display draws; `nil` while it rests.
    private var pictures: DayRoom.Pictures?
    private let layer: CALayer
    /// Called with the light whenever a new picture is drawn.
    var onLight: ((DayLight) -> Void)?
    /// Called with where the ten-minute day has got to.
    var onMove: ((Double) -> Void)?
    var lowPower = false {
        didSet { if lowPower != oldValue { restart() } }
    }

    private var time: SkyTime
    /// Seconds of the ten-minute day gone by. It runs on past the end of the loop, so clouds and
    /// stars never jump back.
    private var second: Double
    /// How fast that day goes, 0 to 1: it eases to a stop when the music pauses.
    private var speed = 0.0
    private var playing = false
    private var frozen = false
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var letGo: Timer?

    private typealias Picture = (surface: IOSurface, texture: any MTLTexture)
    private var size = (width: 0, height: 0)
    /// The picture on screen, and the one the next is drawn in.
    private var front: Picture?
    private var back: Picture?
    private var drawing = false
    /// The time was changed while a picture was being drawn: draw another.
    private var outdated = false

    private static let easing = 2.0   // seconds to stop or get going

    /// `second` is where the ten-minute day was before, if it has been showing. `nil` if the
    /// room's pictures can't be read.
    init?(room: DayRoom, layer: CALayer, time: SkyTime, second: Double?) {
        guard let pictures = room.pictures() else { return nil }
        self.room = room
        self.pictures = pictures
        self.layer = layer
        self.time = time
        self.second = second ?? DayClock.start
        if case .cycle(let hour?) = time, second == nil { self.second = DayClock.second(atHour: hour) }
    }

    func setTime(_ new: SkyTime) {
        guard new != time else { return }
        if case .cycle = new { second = DayClock.second(atHour: hour) }   // carries on from the sky as it is
        time = new
        speed = isCycle && playing ? 1 : 0
        restart()
        draw()
    }

    func setPlaying(_ playing: Bool, animated: Bool) {
        self.playing = playing
        if !animated { speed = playing ? 1 : 0 }
        update()
    }

    func setFrozen(_ frozen: Bool) {
        guard frozen != self.frozen else { return }
        self.frozen = frozen
        if frozen { speed = playing ? 1 : 0 }   // nobody sees it ease
        update()
        if !frozen, time == .clock { draw() }   // it may have been hidden for hours
    }

    /// The size to draw at, in pixels.
    func setSize(width: Int, height: Int) {
        guard width > 0, height > 0, size != (width, height) else { return }
        size = (width, height)
        back = nil
        draw(wait: true)
    }

    // MARK: - Time

    private var isCycle: Bool { if case .cycle = time { return true } else { return false } }

    /// The hour it is outside now.
    private var hour: Double {
        switch time {
        case .cycle: return DayClock.hour(at: second)
        case .clock: return SkyTime.hour(of: Date())
        case .fixed(let hour): return hour
        }
    }

    /// How far clouds and stars have drifted, in seconds of the ten-minute day. By the clock they
    /// drift as much slower as the day is longer; the days are counted by the month, since
    /// a number too large would make the drift uneven.
    private var drift: Double {
        guard time == .clock else { return second }
        let day = Calendar.autoupdatingCurrent.component(.day, from: Date())
        return (Double(day) + SkyTime.hour(of: Date()) / 24) * DayClock.loop
    }

    private func update() {
        let interval: Double?
        switch time {
        case .cycle: interval = playing || speed > 0 ? (lowPower ? 0.2 : 0.1) : nil
        case .clock: interval = 20
        case .fixed: interval = nil
        }
        guard let interval, !frozen else {
            timer?.invalidate()
            timer = nil
            letGoSoon()
            return
        }
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = interval / 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func restart() {
        timer?.invalidate()
        timer = nil
        update()
    }

    private func tick() {
        if isCycle {
            let now = CACurrentMediaTime()
            let dt = min(now - lastTick, 0.5)   // the day doesn't leap after a stall
            lastTick = now
            let step = dt / Self.easing
            speed = playing ? min(1, speed + step) : max(0, speed - step)
            second += dt * speed * speed * (3 - 2 * speed)
            onMove?(second)
            if speed == 0 { update() }
        }
        draw()
    }

    // MARK: - Drawing

    private func makePicture(_ device: any MTLDevice) -> Picture? {
        let row = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, size.width * 4)
        guard let surface = IOSurface(properties: [.width: size.width, .height: size.height, .bytesPerElement: 4,
                                                   .bytesPerRow: row, .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
        if let space = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() {
            IOSurfaceSetValue(surface, kIOSurfaceColorSpace, space)
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size.width, height: size.height, mipmapped: false)
        d.usage = .shaderWrite
        d.storageMode = .shared
        return device.makeTexture(descriptor: d, iosurface: surface, plane: 0).map { (surface, $0) }
    }

    /// Matches `Hour` in the program below.
    private struct Hour {
        var top, mid, low, sunColour, skyColour, gains, amounts: SIMD4<Float>
        var sun, moon: SIMD2<Float>
        var hour, day, look, second: Float
    }

    private func draw(wait: Bool = false) {
        guard size.width > 0 else { return }
        if drawing, !wait {
            outdated = true
            return
        }
        outdated = false
        letGo?.invalidate()
        letGo = nil
        guard let pictures = pictures ?? room.pictures() else { return }
        self.pictures = pictures
        if back == nil || drawing { back = makePicture(room.device) }
        guard let picture = back else { return log.error("moving day: no memory for its picture") }

        let light = DayLight(hour: hour)
        func f(_ v: SIMD3<Double>) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), 0) }
        var hour = Hour(top: f(light.top), mid: f(light.mid), low: f(light.low),
                        sunColour: f(light.sunColour), skyColour: f(light.skyColour), gains: room.gains,
                        amounts: SIMD4(Float(light.lamps), Float(light.left), Float(light.right), Float(light.dome)),
                        sun: SIMD2(Float(light.sun.x), Float(light.sun.y)), moon: SIMD2(Float(light.moon.x), Float(light.moon.y)),
                        hour: Float(light.hour), day: Float(light.day), look: Float(light.look), second: Float(drift))
        // A compute pass: drawing it as a triangle would take 30 MB more, for the chip's own buffers.
        guard let buffer = room.queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(room.pipeline)
        encoder.setTextures(pictures.textures + [picture.texture], range: 0..<pictures.textures.count + 1)
        encoder.setBytes(&hour, length: MemoryLayout<Hour>.stride, index: 0)
        encoder.dispatchThreads(MTLSize(width: picture.texture.width, height: picture.texture.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 32, height: 16, depth: 1))
        encoder.endEncoding()
        if wait {
            buffer.commit()
            buffer.waitUntilCompleted()
            show(picture, light)
        } else {
            drawing = true
            let surface = picture.surface
            buffer.addCompletedHandler { [weak self] _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.drawing = false
                        // Unless it was resized meanwhile, and drawn again for that.
                        if let drawn = self.back, drawn.surface === surface { self.show(drawn, light) }
                        if self.outdated { self.draw() }
                    }
                }
            }
            buffer.commit()
        }
    }

    private func show(_ picture: Picture, _ light: DayLight) {
        back = front.flatMap { $0.texture.width == size.width && $0.texture.height == size.height ? $0 : nil }
        front = picture
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = picture.surface
        onLight?(light)
        CATransaction.commit()
        if timer == nil || time == .clock { letGoSoon() }
    }

    /// With no new picture due for a while, only the one on screen is needed. Not at once: the
    /// time may still be changing, or the music about to play again.
    private func letGoSoon() {
        guard letGo == nil, pictures != nil || back != nil else { return }
        letGo = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.letGo = nil
                guard !self.drawing else { return }   // that picture will see to it
                self.pictures = nil
                self.back = nil
            }
        }
    }
}

extension DayRoom {
    /// The sky, then the room: each light layer times how much of it the hour has, developed with
    /// (nearly) Blender's film look. The hour's colours and amounts come from `DayLight`.
    fileprivate static let program = """
    #include <metal_stdlib>
    using namespace metal;

    struct Hour {
        float4 top, mid, low, sunColour, skyColour, gains, amounts;
        float2 sun, moon;
        float hour, day, look, second;
    };

    static float hash(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }
    static float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3 - 2 * f);
        return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
    }
    static float cloudy(float2 p) {
        float a = .5, s = 0;
        for (int i = 0; i < 5; i++) { s += a * noise(p); p = p * 2.03 + 7.1; a *= .5; }
        return s;
    }

    static float3 film(float3 v) {   // AgX
        v = float3x3(float3(.842479, .0423282, .0423757), float3(.0784336, .878469, .0784336), float3(.0792237, .0791661, .879143)) * max(v, 1e-6);
        v = (clamp(log2(v), -12.47393, 4.026069) + 12.47393) / 16.5;
        float3 a = v * v, b = a * a;
        v = 15.5 * b * a - 40.14 * b * v + 31.96 * b - 6.868 * a * v + .4298 * a + .1191 * v - .00232;
        return float3x3(float3(1.196879, -.0528969, -.0529716), float3(-.0980209, 1.151903, -.0980435), float3(-.0990297, -.0989612, 1.151074)) * v;
    }

    static float3 sky(float2 u, constant Hour &t) {
        const float horizon = .475, wide = 1.54;
        float3 top = t.top.rgb, mid = t.mid.rgb, low = t.low.rgb, sunlight = t.sunColour.rgb;
        float day = t.day, up = clamp((horizon - u.y) / horizon, 0., 1.);
        float3 fogged = mix(low, mid, .45) * (.28 + .42 * day);   // the glass below the ledge
        if (u.y > .525) return fogged;
        // What can't show at a pixel isn't worked out there: it halves the work.
        float2 d = float2((u.x - .5) * wide, horizon + .12 - u.y);
        float3 s = up < .52 ? mix(low, mid, smoothstep(.12, 1., up / .52)) : mix(mid, top, smoothstep(0., 1., (up - .52) / .48));
        s *= mix(1.15, .80, day);

        // Stars, turning slowly about a point in the sky.
        float dark = (1 - smoothstep(4., 5.6, t.hour) + smoothstep(19., 20.6, t.hour)) * step(.05, 1 - day) * smoothstep(.05, .4, up);
        if (dark > 0) {
            float angle = t.second * .0035;
            float2 st = float2x2(float2(cos(angle), -sin(angle)), float2(sin(angle), cos(angle))) * (d - float2(0, .35)) * 48;
            float2 cell = floor(st);
            float which = hash(cell);
            float2 spot = float2(hash(cell + 3), hash(cell + 9)) * .6 + .2;
            float star = step(.86, which) * (1 - smoothstep(0., .055, length(fract(st) - spot))) * (.4 + .9 * hash(cell + 5));
            s += star * dark;
        }

        float2 m = float2((u.x - t.moon.x) * wide, u.y - t.moon.y);
        float far = length(m), night = 1 - day * .75;
        float disc = 1 - smoothstep(.0255, .0275, far);
        if (disc > 0) {
            float3 moon = float3(.95, .93, .82) * (.82 + .25 * cloudy(m * 70 + 4));
            s = mix(s, moon * 1.5 * night, disc * (.35 + .65 * night));
        }
        s += float3(.35, .42, .6) * exp(-far * 13) * .16 * night;

        float r = length(float2((u.x - t.sun.x) * wide, u.y - t.sun.y));
        s += sunlight * (exp(-r * 4.5) * .30 + exp(-r * 17));
        s = mix(s, sunlight * 9 + .8, 1 - smoothstep(.029, .034, r));

        float cloud = smoothstep(.03, .25, up);
        if (cloud > 0) cloud *= smoothstep(.50, .80, cloudy(float2(u.x * 2.6 + t.second * .0045, u.y * 9 + t.second * .0006)));
        float3 lit = mix(mix(low, mid, .35) * 1.3 + sunlight * .12, float3(1.15),
                         day * smoothstep(8., 10., t.hour) * (1 - smoothstep(15., 17., t.hour)));
        lit += sunlight * exp(-r * 4) * .6;
        s = mix(s, lit, cloud * mix(.38, .62, day));
        s = max(mix(float3(dot(s, float3(.2126, .7152, .0722))), s, 1.55), 0.);

        // Three lines of trees, nearer ones darker. None reaches higher than this.
        if (u.y < horizon - .070) return s;
        float3 haze = mix(low, mid, .5), land = mix(float3(.02, .028, .045), float3(.05, .12, .045), day);
        float x = u.x * wide;
        float a = horizon - .030 - .035 * cloudy(float2(x * 6, 2));
        float b = horizon - .004 - .038 * cloudy(float2(x * 11, 7));
        float c = horizon + .022 - .036 * cloudy(float2(x * 19, 12));
        s = mix(s, mix(haze * .62, land, .15), smoothstep(-.002, .003, u.y - a));
        s = mix(s, mix(haze * .32, land, .4), smoothstep(-.002, .003, u.y - b));
        s = mix(s, mix(haze * .12, land, .75), smoothstep(-.002, .003, u.y - c));
        // Below that is the fogged glass.
        return mix(s, fogged, smoothstep(.505, .525, u.y));
    }

    kernel void day(uint2 pixel [[thread_position_in_grid]], constant Hour &t [[buffer(0)]],
                    array<texture2d<float>, 5> layers [[texture(0)]], texture2d<float, access::write> picture [[texture(5)]]) {
        float2 place = float2(pixel) + .5, at = place / float2(picture.get_width(), picture.get_height());   // origin top left
        constexpr sampler smooth(filter::linear, address::clamp_to_edge);
        float3 got[5];
        for (int i = 0; i < 5; i++) {
            float3 y = layers[i].sample(smooth, at, level(0)).rgb;
            y *= y;
            got[i] = y / (max(1 - y, .004) * (i < 4 ? t.gains[i] : 1));   // undoes export_day's squeeze
        }
        float3 light = got[0] * t.amounts.x + got[1] * t.sunColour.rgb * t.amounts.y
                     + got[2] * t.sunColour.rgb * t.amounts.z + got[3] * t.skyColour.rgb * t.amounts.w;
        if (max3(got[4].r, got[4].g, got[4].b) > .0005) light += got[4] * sky(at, t);
        float3 c = film(light * .933);
        float3 crisp = clamp(mix(float3(dot(c, float3(.2126, .7152, .0722))), c, 1.22), 0., 1.);
        crisp = mix(crisp, crisp * crisp * (3 - 2 * crisp), .62);
        c = mix(c, crisp, t.look);
        // Grain far too fine to see, the same in every picture: it keeps the sky free of bands.
        picture.write(float4(c + (hash(place * .7123) - .5) / 255, 1), pixel);
    }
    """
}
