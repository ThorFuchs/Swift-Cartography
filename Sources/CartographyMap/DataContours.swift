// SPDX-License-Identifier: Apache-2.0
import CartographyProjection
import Foundation

/// Samples of a scalar on a regular grid of the map plane, and the filled regions above a level.
///
/// Regions come from marching squares: linear between samples, and followed exactly to the
/// edge of the domain (the Earth's outline, the data's extent) by bisection; the outer nodes
/// lie on the frame itself.
/// A region narrower than a cell can be missed; the cells are a few frame units wide.
struct PlanarField {
    let stepX: Double, stepY: Double
    let columns: Int, rows: Int
    /// Row by row; NaN outside the domain.
    let values: [Double]
    let inDomain: (Double, Double) -> Bool

    /// Samples `value` over the frame about every `step`, with one ring of nodes outside it, so every region closes.
    init(width: Double, height: Double, step: Double, inDomain: @escaping (Double, Double) -> Bool, value: (Double, Double) -> Double) {
        let domain = { (x: Double, y: Double) in x >= 0 && y >= 0 && x <= width && y <= height && inDomain(x, y) }
        let across = max(1, (width / step).rounded(.up)), down = max(1, (height / step).rounded(.up))
        // A hair narrower than the frame, so rounding never puts the last node outside.
        stepX = width / across * (1 - 1e-12)
        stepY = height / down * (1 - 1e-12)
        self.inDomain = domain
        columns = Int(across) + 3
        rows = Int(down) + 3
        var out: [Double] = []
        out.reserveCapacity(columns * rows)
        for j in 0..<rows {
            for i in 0..<columns {
                let x = Double(i - 1) * stepX, y = Double(j - 1) * stepY
                out.append(domain(x, y) ? value(x, y) : .nan)
            }
        }
        values = out
    }

    /// The area where the value is at least `level`, and its boundary without the domain's edge.
    func region(atLeast level: Double) -> (area: PlanarGeometry, lines: [[PlanarPoint]]) {
        // An edge between two nodes: 2 × node for the one to the right, + 1 for the one below.
        var next: [Int: Int] = [:]
        var crossings: [Int: (point: PlanarPoint, onEdge: Bool)] = [:]
        func inside(_ i: Int, _ j: Int) -> Bool { values[j * columns + i] >= level }
        func cross(_ edge: Int) {
            guard crossings[edge] == nil else { return }
            let node = edge / 2, i = node % columns, j = node / columns
            let other = edge % 2 == 0 ? node + 1 : node + columns
            let ax = Double(i - 1) * stepX, ay = Double(j - 1) * stepY
            let bx = edge % 2 == 0 ? ax + stepX : ax, by = edge % 2 == 0 ? ay : ay + stepY
            let a = values[node], b = values[other]
            var t: Double, onEdge = false
            if a.isNaN || b.isNaN {
                // From the node inside the domain towards the one outside.
                var valid = a.isNaN ? 1.0 : 0.0, invalid = 1 - valid
                for _ in 0..<30 {
                    let m = (valid + invalid) / 2
                    if inDomain(ax + (bx - ax) * m, ay + (by - ay) * m) { valid = m } else { invalid = m }
                }
                t = valid
                onEdge = true
            } else {
                t = level.isFinite ? (level - a) / (b - a) : 0.5
            }
            t = min(1, max(0, t))
            crossings[edge] = (PlanarPoint(x: ax + (bx - ax) * t, y: ay + (by - ay) * t), onEdge)
        }
        for j in 0..<(rows - 1) {
            for i in 0..<(columns - 1) {
                let node = j * columns + i
                // Clockwise from the top left corner, with the edge that follows each corner.
                let corners = [inside(i, j), inside(i + 1, j), inside(i + 1, j + 1), inside(i, j + 1)]
                if corners.allSatisfy({ $0 }) || !corners.contains(true) { continue }
                let edges = [2 * node, 2 * (node + 1) + 1, 2 * (node + columns), 2 * node + 1]
                var exits: [Int] = [], entries: [Int] = []
                for k in 0..<4 where corners[k] != corners[(k + 1) % 4] {
                    cross(edges[k])
                    if corners[k] { exits.append(k) } else { entries.append(k) }
                }
                if exits.count == 1 {
                    next[edges[exits[0]]] = edges[entries[0]]
                } else {
                    // Two opposite corners are inside: joined when the middle is inside too.
                    let sum = values[node] + values[node + 1] + values[node + columns] + values[node + columns + 1]
                    let joined = !sum.isNaN && sum / 4 >= level
                    for e in exits { next[edges[e]] = edges[joined ? (e + 1) % 4 : (e + 3) % 4] }
                }
            }
        }
        var outers: [(ring: [PlanarPoint], area: Double)] = [], holes: [[PlanarPoint]] = [], lines: [[PlanarPoint]] = []
        for start in next.keys.sorted() {
            guard next[start] != nil else { continue }
            var ring: [(point: PlanarPoint, onEdge: Bool)] = []
            var edge = start
            while let n = next.removeValue(forKey: edge) {
                ring.append(crossings[edge]!)
                edge = n
            }
            guard ring.count >= 3 else { continue }
            let points = ring.map(\.point)
            let area = Self.signedArea(points)
            if area > 0 { outers.append((points, area)) } else if area < 0 { holes.append(points) }
            lines += Self.openLines(ring)
        }
        outers.sort { $0.area < $1.area }
        var polygons = outers.map { [$0.ring] }
        for hole in holes {
            if let i = outers.firstIndex(where: { Self.contains($0.ring, hole[0]) }) { polygons[i].append(hole) }
        }
        return (PlanarGeometry(polygons: polygons.reversed()), lines)
    }

    /// Positive for rings that run clockwise on a page whose y grows downwards.
    static func signedArea(_ ring: [PlanarPoint]) -> Double {
        var sum = 0.0
        var p = ring[ring.count - 1]
        for q in ring {
            sum += p.x * q.y - q.x * p.y
            p = q
        }
        return sum / 2
    }

    static func contains(_ ring: [PlanarPoint], _ p: PlanarPoint) -> Bool {
        var inside = false
        var b = ring[ring.count - 1]
        for a in ring {
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            b = a
        }
        return inside
    }

    /// A ring without the stretches along the domain's edge.
    private static func openLines(_ ring: [(point: PlanarPoint, onEdge: Bool)]) -> [[PlanarPoint]] {
        guard let first = ring.firstIndex(where: \.onEdge) else {
            let points = ring.map(\.point)
            return [points + [points[0]]]
        }
        var out: [[PlanarPoint]] = [], run: [PlanarPoint] = []
        for k in 1...ring.count {
            let v = ring[(first + k) % ring.count]
            if !v.onEdge { run.append(v.point); continue }
            if run.count >= 2 { out.append(run) }
            run = []
        }
        return out
    }
}

/// A Gaussian kernel density on the map plane, as a share of its peak in the view.
struct PlanarDensity {
    let origin: Double, cell: Double
    let columns: Int, rows: Int
    private(set) var values: [Double]

    /// The density of `points`; those outside the frame count too, as far as the kernel reaches.
    init(_ points: [PlanarPoint], bandwidth: Double, width: Double, height: Double) {
        let reach = 4 * bandwidth
        let cell = max(bandwidth / 5, max(width, height) / 1500)
        self.cell = cell
        origin = -reach
        let columns = Int(((width + 2 * reach) / cell).rounded(.up)) + 1, rows = Int(((height + 2 * reach) / cell).rounded(.up)) + 1
        self.columns = columns
        self.rows = rows
        var grid = [Double](repeating: 0, count: columns * rows)
        for p in points {
            let x = (p.x + reach) / cell, y = (p.y + reach) / cell
            guard x >= 0, y >= 0, x < Double(columns - 1), y < Double(rows - 1) else { continue }
            let i = Int(x), j = Int(y), fx = x - Double(i), fy = y - Double(j)
            grid[j * columns + i] += (1 - fx) * (1 - fy)
            grid[j * columns + i + 1] += fx * (1 - fy)
            grid[(j + 1) * columns + i] += (1 - fx) * fy
            grid[(j + 1) * columns + i + 1] += fx * fy
        }
        let radius = Int((reach / cell).rounded(.up))
        let kernel = (-radius...radius).map { exp(-0.5 * pow(Double($0) * cell / bandwidth, 2)) }
        // The Gaussian separates into rows, then columns.
        for (count, lines, stride, lineStride) in [(columns, rows, 1, columns), (rows, columns, columns, 1)] {
            var line = [Double](repeating: 0, count: count)
            for l in 0..<lines {
                for i in 0..<count { line[i] = grid[l * lineStride + i * stride] }
                guard line.contains(where: { $0 != 0 }) else { continue }
                for i in 0..<count {
                    var sum = 0.0
                    for k in max(0, i - radius)...min(count - 1, i + radius) where line[k] != 0 { sum += line[k] * kernel[k - i + radius] }
                    grid[l * lineStride + i * stride] = sum
                }
            }
        }
        values = grid
        var peak = 0.0
        for j in 0..<rows {
            for i in 0..<columns {
                let x = origin + Double(i) * cell, y = origin + Double(j) * cell
                if x >= 0, y >= 0, x <= width, y <= height { peak = max(peak, grid[j * columns + i]) }
            }
        }
        if peak > 0 { for i in values.indices { values[i] /= peak } }
    }

    func value(_ x: Double, _ y: Double) -> Double {
        let u = (x - origin) / cell, v = (y - origin) / cell
        let i = min(max(Int(u), 0), columns - 2), j = min(max(Int(v), 0), rows - 2)
        let fx = u - Double(i), fy = v - Double(j)
        let top = values[j * columns + i] * (1 - fx) + values[j * columns + i + 1] * fx
        let bottom = values[(j + 1) * columns + i] * (1 - fx) + values[(j + 1) * columns + i + 1] * fx
        return top * (1 - fy) + bottom * fy
    }
}

extension GeoGrid {
    /// Bilinear value at a position; the outermost half cells keep the edge samples' value,
    /// and a grid around the whole Earth joins at its seam. `nil` outside the bounds.
    func value(longitude: Double, latitude: Double) -> Double? {
        guard latitude >= bounds.south - 1e-9, latitude <= bounds.north + 1e-9 else { return nil }
        var east = (longitude - bounds.west).truncatingRemainder(dividingBy: 360)
        if east < 0 { east += 360 }
        let span = bounds.longitudeSpan
        if east > span + 1e-9 {
            guard east > 360 - 1e-9 else { return nil }
            east = 0
        }
        let v = min(max((bounds.north - latitude) / (bounds.north - bounds.south) * Double(rows) - 0.5, 0), Double(rows - 1))
        let j = min(Int(v), max(0, rows - 2)), fy = v - Double(j)
        var u = east / span * Double(columns) - 0.5
        let i0: Int, i1: Int, fx: Double
        if span == 360 {
            if u < 0 { u += Double(columns) }
            i0 = Int(u) % columns
            i1 = (i0 + 1) % columns
            fx = u - u.rounded(.down)
        } else {
            u = min(max(u, 0), Double(columns - 1))
            i0 = min(Int(u), max(0, columns - 2))
            i1 = min(i0 + 1, columns - 1)
            fx = u - Double(i0)
        }
        func row(_ j: Int) -> Double { values[j * columns + i0] * (1 - fx) + values[j * columns + i1] * fx }
        return row(j) * (1 - fy) + row(min(j + 1, rows - 1)) * fy
    }
}
