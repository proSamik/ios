import Foundation

/// The cloud render price list, computed on the phone: a Swift port of the desktop's
/// Ai-video-editor/src/shared/cloud-render-quote.ts (itself a port of the render service's POST /admin/quote with the
/// deployed Worker's settings, checked against the service by tests/cloud-render-quote.test.ts).
/// Display only and instant; subclip-web quotes and reserves again when the job is created. When the desktop file
/// changes, change this too.
enum CloudQuote {
    enum Cls: Int, CaseIterable { case light, gl, heavy }
    struct Rate { let fps, firstFrameSeconds, cpuPerFrame, startupCpu, perInstance: Double }
    struct TierSpec { let share, floor, min, max: Double }
    struct Tier { let tier: String; let readySeconds: Double; let credits: Double; let reserve: Double }

    static let tierOrder = ["saver", "economy", "standard", "fast"]
    static let tiers: [String: TierSpec] = [
        "saver": .init(share: 0.25, floor: 300, min: 20, max: 60),
        "economy": .init(share: 0.12, floor: 180, min: 10, max: 30),
        "standard": .init(share: 0.06, floor: 120, min: 6, max: 10),
        "fast": .init(share: 0.04, floor: 90, min: 4, max: 4),
    ]
    static let cpuPerVcpuSecond = 0.000020, memoryPerGiBSecond = 0.0000025, diskPerGBSecond = 0.00000007
    static let r2ClassAPerMillion = 4.5, r2ClassBPerMillion = 0.36, usdPerCredit = 0.0088
    static let rates: [Cls: Rate] = [
        .light: .init(fps: 5.8, firstFrameSeconds: 5.1, cpuPerFrame: 0.24, startupCpu: 8.5, perInstance: 2),
        .gl: .init(fps: 3.9, firstFrameSeconds: 7, cpuPerFrame: 0.48, startupCpu: 14, perInstance: 2),
        .heavy: .init(fps: 1.5, firstFrameSeconds: 9.8, cpuPerFrame: 2.25, startupCpu: 32, perInstance: 1),
    ]
    static let maxInstances = 64.0, egressUsdPerGB = 0.025, egressBillableShare = 1.0, warmMax = 0.0, warmTtlSeconds = 240.0, warmIdleShare = 1.0
    static let defaultReserveMargin = 0.5
    static let shortSide: [String: Double] = ["480p": 480, "720p": 720, "1080p": 1080, "1440p": 1440, "2160p": 2160]

    static func bitrateFor(_ w: Double, _ h: Double) -> Double {
        let short = min(w, h)
        for (side, b) in [(360.0, 1_000_000.0), (480, 2_500_000), (720, 5_000_000), (1080, 10_000_000), (1440, 16_000_000), (2160, 35_000_000)] where short <= side * 1.02 { return b }
        return 35_000_000
    }
    static func even(_ v: Double) -> Double { max(2, (v / 2).rounded() * 2) }
    static func outputDimensions(_ w: Double, _ h: Double, _ quality: String) -> (Double, Double) {
        guard w > 0, h > 0, let short = shortSide[quality] else { return (even(w > 0 ? w : 1920), even(h > 0 ? h : 1080)) }
        if abs(short / min(w, h) - 1) < 0.01 { return (even(w), even(h)) }
        let long = even(max(w, h) * short / min(w, h))
        return w >= h ? (long, short) : (short, long)
    }

    // RESOLUTION_FACTORS (measured, interpolated on log(pixels)): pixels, then (fps, cpu) for light, gl, heavy.
    static let factorRows: [(Double, [(Double, Double)])] = [
        (0.111, [(1.43, 0.654), (1.494, 0.755), (1.158, 0.907)]),
        (0.198, [(1.282, 0.737), (1.434, 0.777), (1.136, 0.913)]),
        (0.444, [(1.108, 0.907), (1.178, 0.93), (1.018, 0.97)]),
        (1, [(1, 1), (1, 1), (1, 1)]),
        (1.778, [(0.697, 1.561), (0.753, 1.314), (0.925, 1.057)]),
        (4, [(0.431, 2.405), (0.476, 1.843), (0.732, 1.232)]),
    ]
    static func ratesFor(_ w: Double, _ h: Double) -> [Cls: Rate] {
        let ratio = max(0.01, w * h / (1920 * 1080))
        guard w > 0, h > 0, abs(ratio - 1) >= 0.01 else { return rates }
        let f: [(Double, Double)]
        if ratio <= factorRows[0].0 { f = factorRows[0].1 }
        else if ratio >= factorRows.last!.0 { f = factorRows.last!.1 }
        else {
            let u = factorRows.firstIndex { $0.0 >= ratio }!
            let a = factorRows[u - 1], b = factorRows[u]
            let t = (log(ratio) - log(a.0)) / (log(b.0) - log(a.0))
            func mix(_ x: Double, _ y: Double) -> Double { exp(log(x) + t * (log(y) - log(x))) }
            f = (0..<3).map { (mix(a.1[$0].0, b.1[$0].0), mix(a.1[$0].1, b.1[$0].1)) }
        }
        var out = rates
        for c in Cls.allCases { let r = rates[c]!; out[c] = Rate(fps: r.fps * f[c.rawValue].0, firstFrameSeconds: r.firstFrameSeconds, cpuPerFrame: r.cpuPerFrame * f[c.rawValue].1, startupCpu: r.startupCpu, perInstance: r.perInstance) }
        return out
    }

    /// The four tiers for a project: ready time, expected credits and the reserve held while rendering.
    static func estimate(durationSeconds: Double, fps rawFps: Double, width: Double, height: Double, quality: String, heavySeconds: Double, margin: Double = defaultReserveMargin) -> [Tier] {
        guard durationSeconds > 0, shortSide[quality] != nil else { return [] }
        let fps = rawFps > 0 && rawFps <= 240 ? rawFps : 30
        let (ow, oh) = outputDimensions(width > 0 ? width : 1920, height > 0 ? height : 1080, quality)
        let totalFrames = max(1, ceil(durationSeconds * fps))
        let heavy = min(totalFrames, max(0, (heavySeconds * fps).rounded()))
        let r = ratesFor(ow, oh)
        let bitrate = bitrateFor(ow, oh), bytesShare = bitrate / 10_000_000
        let (memGiB, diskGB) = (shortSide[quality] ?? 1080) <= 1080 ? (8.0, 20.0) : (12.0, 20.0)
        return tierOrder.map { name in
            let tier = tiers[name]!
            // planJob, whole project
            let perSecond = max(1, fps.rounded())
            let duration = totalFrames / fps
            let target = max(tier.floor, duration * tier.share)
            let hasHeavy = heavy > 0
            let lightMin = ceil(r[.light]!.fps * r[.light]!.firstFrameSeconds / 0.15 / perSecond) * perSecond
            let heavyMax = max(3 * perSecond, floor((target - r[.heavy]!.firstFrameSeconds) * r[.heavy]!.fps / perSecond) * perSecond)
            var fpc = hasHeavy ? min(lightMin, heavyMax) : lightMin
            fpc = min(tier.max * perSecond, max(tier.min * perSecond, fpc))
            fpc = max(perSecond, min(fpc, ceil(totalFrames / perSecond) * perSecond))
            var counts: [Cls: Double] = [.light: 0, .gl: 0, .heavy: 0], frames = counts
            var chunks = 0.0, start = 0.0
            while start < totalFrames {
                let end = min(totalFrames, start + fpc)
                let cls: Cls = (heavy > start && 0 < end) ? .heavy : .light
                counts[cls]! += 1; frames[cls]! += end - start; chunks += 1; start += fpc
            }
            func chunkSeconds(_ c: Cls) -> Double { r[c]!.firstFrameSeconds + fpc / r[c]!.fps }
            var wanted = 0.0
            for c in Cls.allCases where counts[c]! > 0 {
                let processes = min(counts[c]!, max(1, ceil(counts[c]! * chunkSeconds(c) / target)))
                wanted += ceil(processes / r[c]!.perInstance)
            }
            let instances = max(1, min(max(1, wanted), floor(maxInstances)))
            // cost
            var work = 0.0, longest = 0.0, vcpu = 0.0
            for c in Cls.allCases where counts[c]! > 0 {
                let s = chunkSeconds(c)
                work += counts[c]! * s / r[c]!.perInstance
                longest = max(longest, s)
                vcpu += counts[c]! * r[c]!.startupCpu + frames[c]! * r[c]!.cpuPerFrame
            }
            let renderSeconds = max(longest, work / instances)
            let stitchSeconds = 3 + duration * (0.002 + 0.016 * bytesShare)
            let memPerSec = memGiB * memoryPerGiBSecond, diskPerSec = diskGB * diskPerGBSecond
            let instanceSeconds = 1.25 * work + stitchSeconds
            let classA = chunks + ceil(duration * 1.05 * bytesShare / 64) + 4, classB = chunks * 4
            let egressBytes = (duration * (bitrate / 8) * (1 + 1.03)).rounded()
            let total = 0.82 * vcpu * cpuPerVcpuSecond + instanceSeconds * (memPerSec + diskPerSec)
                + (classA * r2ClassAPerMillion + classB * r2ClassBPerMillion) / 1e6
                + egressBytes / 1e9 * egressUsdPerGB * min(1, egressBillableShare)
                + min(warmMax, instances) * warmTtlSeconds * min(1, warmIdleShare) * (memPerSec + diskPerSec)
            let cost = (total * 10000).rounded() / 10000
            let credits = max(1, cost > 0 ? ceil(cost / usdPerCredit - 1e-9) : 0)
            let reserve = ceil(credits * (1 + max(0, margin)) - 1e-9) + 2
            return Tier(tier: name, readySeconds: (renderSeconds + stitchSeconds).rounded(), credits: credits, reserve: reserve)
        }
    }
}
