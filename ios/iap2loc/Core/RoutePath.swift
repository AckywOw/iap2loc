import Foundation

/// A route vertex plus the GPX timestamp it was recorded at, in seconds.
struct RouteVertex: Equatable {
    var point: GeoPoint
    var timeSeconds: Double?

    init(_ point: GeoPoint, _ timeSeconds: Double? = nil) {
        self.point = point
        self.timeSeconds = timeSeconds
    }
}

struct RouteSample: Equatable {
    var point: GeoPoint
    var bearing: Double
    var speedMetersPerSecond: Double
    var distanceMeters: Double
}

/// A polyline followed either at a constant ground speed or along the timestamps of an imported GPX.
/// Positions are a pure function of time, so several sessions sharing one target stay in sync no
/// matter when each of them asks for the next fix.
final class RoutePath {
    private let points: [GeoPoint]
    private let cumulative: [Double]
    private let times: [Double]?
    private let duration: Double
    private var turns: [(distance: Double, scale: Double)] = []
    let lengthMeters: Double
    let signature: Int64

    var count: Int { points.count }

    /// True when every vertex carries a usable timestamp, so playback follows the GPX timing.
    var hasTimeline: Bool { times != nil }

    var durationSeconds: Double { duration }

    /// True when the polyline can actually be followed; a single point cannot.
    var isUsable: Bool { points.count >= 2 && lengthMeters > 0.5 }

    init(_ vertices: [RouteVertex]) {
        points = vertices.map(\.point)

        var running: [Double] = []
        running.reserveCapacity(points.count)
        var total = 0.0
        for index in points.indices {
            if index > 0 {
                total += Geo.distance(points[index - 1], points[index])
            }
            running.append(total)
        }
        cumulative = running
        lengthMeters = running.last ?? 0

        let timeline = RoutePath.buildTimeline(vertices)
        times = timeline?.times
        duration = timeline?.duration ?? 0
        signature = RoutePath.computeSignature(vertices)
        buildTurns()
    }

    /// Samples the polyline at a distance from the start, clamped to the ends.
    func at(_ travelledMeters: Double) -> RouteSample {
        guard !points.isEmpty else {
            return RouteSample(point: GeoPoint(0, 0), bearing: 0, speedMetersPerSecond: 0, distanceMeters: 0)
        }
        guard points.count > 1, lengthMeters > 0 else {
            return RouteSample(point: points[points.count - 1], bearing: 0, speedMetersPerSecond: 0, distanceMeters: 0)
        }

        let distance = min(lengthMeters, max(0, travelledMeters))
        let index = floorIndex(cumulative, distance)

        if index >= points.count - 1 {
            let last = points[points.count - 1]
            return RouteSample(point: last,
                               bearing: Geo.bearing(points[points.count - 2], last),
                               speedMetersPerSecond: 0,
                               distanceMeters: lengthMeters)
        }

        let start = points[index]
        let end = points[index + 1]
        let span = cumulative[index + 1] - cumulative[index]
        let ratio = span <= 0 ? 0 : (distance - cumulative[index]) / span

        let latitude = start.latitude + (end.latitude - start.latitude) * ratio
        let longitude = start.longitude + (end.longitude - start.longitude) * ratio
        var altitude: Double?
        if let startAltitude = start.altitude, let endAltitude = end.altitude {
            altitude = startAltitude + (endAltitude - startAltitude) * ratio
        } else {
            altitude = start.altitude ?? end.altitude
        }

        return RouteSample(point: GeoPoint(latitude, longitude, altitude),
                           bearing: Geo.bearing(start, end),
                           speedMetersPerSecond: 0,
                           distanceMeters: distance)
    }

    /// Samples the polyline at an elapsed time using the GPX timestamps, so fast and slow sections
    /// keep their own pace. Wraps when looping, stops at the end otherwise.
    func atTime(_ elapsedSeconds: Double, loop: Bool) -> RouteSample {
        guard let timeline = times, isUsable, timeline.count >= 2, duration > 0 else { return at(0) }

        let seconds: Double
        if loop {
            seconds = ((elapsedSeconds.truncatingRemainder(dividingBy: duration)) + duration)
                .truncatingRemainder(dividingBy: duration)
        } else {
            seconds = min(duration, max(0, elapsedSeconds))
        }

        let index = floorIndex(timeline, seconds)

        if index >= points.count - 1 {
            let last = points[points.count - 1]
            return RouteSample(point: last,
                               bearing: Geo.bearing(points[points.count - 2], last),
                               speedMetersPerSecond: speedAt(points.count - 2),
                               distanceMeters: lengthMeters)
        }

        let span = timeline[index + 1] - timeline[index]
        let ratio = span <= 0 ? 0 : (seconds - timeline[index]) / span
        let distance = cumulative[index] + (cumulative[index + 1] - cumulative[index]) * ratio

        var sample = at(distance)
        sample.speedMetersPerSecond = speedAt(index)
        return sample
    }

    /// Convert distance progress back to recorded time for non-uniform GPX timelines.
    func time(atDistance distance: Double) -> Double {
        guard let times, lengthMeters > 0 else { return 0 }
        let position = min(lengthMeters, max(0, distance))
        let index = floorIndex(cumulative, position)
        guard index < points.count - 1 else { return duration }
        let span = cumulative[index + 1] - cumulative[index]
        let ratio = span > 0 ? (position - cumulative[index]) / span : 0
        return times[index] + (times[index + 1] - times[index]) * ratio
    }

    /// Reduce speed before a sharp turn, then recover smoothly after it. No routing service needed.
    func turnSpeedScale(at distance: Double, speed: Double) -> Double {
        let approach = max(6, min(200, speed * 3))
        let recovery = max(4, min(50, speed * 1.5))
        var scale = 1.0
        for turn in turns {
            let delta = turn.distance - distance
            if delta < -recovery { continue }
            if delta > approach { break }
            let blend = min(1, abs(delta) / (delta >= 0 ? approach : recovery))
            scale = min(scale, turn.scale + (1 - turn.scale) * blend)
        }
        return scale
    }

    private func buildTurns() {
        guard points.count >= 3, lengthMeters > 1 else { return }
        func append(at distance: Double, incoming: GeoPoint, pivot: GeoPoint, outgoing: GeoPoint) {
            let raw = abs(Geo.bearing(incoming, pivot) - Geo.bearing(pivot, outgoing))
            let angle = min(raw, 360 - raw)
            if angle >= 45 { turns.append((distance, max(0.18, 1 - angle / 150))) }
        }
        for index in 1..<(points.count - 1) {
            let distance = cumulative[index]
            guard distance > 1, lengthMeters - distance > 1 else { continue }
            append(at: distance, incoming: at(max(0, distance - 8)).point,
                   pivot: points[index], outgoing: at(min(lengthMeters, distance + 8)).point)
        }
        if let first = points.first, let last = points.last, Geo.distance(first, last) < 1 {
            append(at: 0, incoming: at(max(0, lengthMeters - 8)).point, pivot: first, outgoing: at(8).point)
            append(at: lengthMeters, incoming: at(max(0, lengthMeters - 8)).point, pivot: last, outgoing: at(8).point)
        }
        turns.sort { $0.distance < $1.distance }
    }

    private func speedAt(_ index: Int) -> Double {
        guard let timeline = times, index >= 0, index < points.count - 1 else {
            return duration > 0 ? lengthMeters / duration : 0
        }
        let span = timeline[index + 1] - timeline[index]
        if span > 0 { return (cumulative[index + 1] - cumulative[index]) / span }
        return duration > 0 ? lengthMeters / duration : 0
    }

    /// Lower bound: the exact index, or the element just below the insertion point.
    private func floorIndex(_ values: [Double], _ key: Double) -> Int {
        var low = 0
        var high = values.count
        while low < high {
            let middle = (low + high) / 2
            if values[middle] < key {
                low = middle + 1
            } else {
                high = middle
            }
        }
        var index = low
        if index >= values.count || values[index] != key {
            index -= 1
        }
        return min(max(0, index), points.count - 1)
    }

    private struct Timeline {
        var times: [Double]
        var duration: Double
    }

    private static func buildTimeline(_ vertices: [RouteVertex]) -> Timeline? {
        guard vertices.count >= 2, let start = vertices.first?.timeSeconds else { return nil }

        var times: [Double] = []
        times.reserveCapacity(vertices.count)
        var previous = 0.0
        for vertex in vertices {
            guard let time = vertex.timeSeconds else { return nil }
            let offset = time - start
            if offset.isNaN || offset < previous { return nil }
            times.append(offset)
            previous = offset
        }

        guard let duration = times.last, duration > 0.5 else { return nil }
        return Timeline(times: times, duration: duration)
    }

    /// FNV-1a over the rounded coordinates and timestamps: stable across identical payloads,
    /// different for edits.
    private static func computeSignature(_ vertices: [RouteVertex]) -> Int64 {
        var hash = Int64(bitPattern: 14_695_981_039_346_656_037)
        hash = mix(hash, Int64(vertices.count))

        for vertex in vertices {
            hash = mix(hash, rounded(vertex.point.latitude, 1e7))
            hash = mix(hash, rounded(vertex.point.longitude, 1e7))
            hash = mix(hash, vertex.point.altitude.map { rounded($0, 10.0) } ?? -1)
            hash = mix(hash, vertex.timeSeconds.map { rounded($0, 10.0) } ?? -1)
        }

        return hash
    }

    private static func rounded(_ value: Double, _ scale: Double) -> Int64 {
        let scaled = (value * scale).rounded() / scale
        return Int64(bitPattern: scaled.bitPattern)
    }

    private static func mix(_ start: Int64, _ value: Int64) -> Int64 {
        var hash = start
        let unsigned = UInt64(bitPattern: value)
        for byteIndex in 0..<8 {
            hash ^= Int64((unsigned >> UInt64(byteIndex * 8)) & 0xFF)
            hash = hash &* 1_099_511_628_211
        }
        return hash
    }
}
