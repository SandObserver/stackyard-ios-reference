import Foundation

/// The web's world-map.js: a 100 by 39 dot grid of land, each dot owned by a
/// country, plus weighted towns per country for placing region dots.
nonisolated final class WorldMap: Sendable {
    struct Cell: Hashable, Sendable {
        let col: Int
        let row: Int
        var key: String { "\(col),\(row)" }
    }

    struct Town: Sendable {
        let g: (Double, Double)
        let p: Double
    }

    struct Area: Sendable {
        let g: (Double, Double)
        let p: Double
        let towns: [Town]
    }

    struct Share: Sendable {
        let cc: String
        let users: Double
        let n: Int
        let over: Bool
    }

    static let shared = WorldMap()

    let cols: Int
    let rows: Int
    let minLat: Double
    let maxLat: Double
    let all: [Cell]
    private let own: [String: [Cell]]
    private let at: [String: Cell]
    private let rawAreas: [String: [[Double]]]

    private struct Raw: Decodable {
        let cols: Int
        let rows: Int
        let minLat: Double
        let maxLat: Double
        let countries: [String]
        let dots: [Int]
        let areas: [String: [[Double]]]
    }

    private init() {
        let url = Bundle.main.url(forResource: "WorldMap", withExtension: "json")!
        let raw = try! JSONDecoder().decode(Raw.self, from: Data(contentsOf: url))
        cols = raw.cols
        rows = raw.rows
        minLat = raw.minLat
        maxLat = raw.maxLat
        var all: [Cell] = []
        var own: [String: [Cell]] = [:]
        for k in stride(from: 0, to: raw.dots.count, by: 3) {
            let cell = Cell(col: raw.dots[k], row: raw.dots[k + 1])
            all.append(cell)
            own[raw.countries[raw.dots[k + 2]], default: []].append(cell)
        }
        self.all = all
        self.own = own
        at = Dictionary(all.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        rawAreas = raw.areas
    }

    func cells(of cc: String) -> [Cell] { own[cc] ?? [] }

    /// Columns wrap at the date line.
    private func dist(_ a: Cell, _ g: (Double, Double)) -> Double {
        var dx = abs(Double(a.col) - g.0)
        if dx > Double(cols) / 2 { dx = Double(cols) - dx }
        return hypot(dx, Double(a.row) - g.1)
    }

    func toGrid(lon: Double, lat: Double) -> (Double, Double) {
        ((lon + 180) / 360 * Double(cols) - 0.5, (maxLat - lat) / (maxLat - minLat) * Double(rows) - 0.5)
    }

    func capacity(_ cc: String) -> Int {
        if let list = own[cc] { return list.count }
        return rawAreas[cc] != nil ? 1 : 0
    }

    private func areas(of cc: String) -> [Area] {
        var out = (rawAreas[cc] ?? []).map { a -> Area in
            var towns: [Town] = []
            for i in stride(from: 0, to: a.count, by: 3) { towns.append(Town(g: (a[i] / 10, a[i + 1] / 10), p: a[i + 2])) }
            return Area(g: towns[0].g, p: towns.reduce(0) { $0 + $1.p }, towns: towns)
        }
        if out.isEmpty, let list = own[cc] {
            let n = Double(list.count)
            let g = (list.reduce(0) { $0 + Double($1.col) } / n, list.reduce(0) { $0 + Double($1.row) } / n)
            out.append(Area(g: g, p: 1, towns: [Town(g: g, p: 1)]))
        }
        return out
    }

    /// The web's allocate: dots per country by square-root weight, within a budget.
    func allocate(_ regions: [String: Double]) -> [Share] {
        let cc = regions.keys.filter { c in
            let v = regions[c]!
            return c.count == 2 && c.allSatisfy { $0.isASCII && $0.isUppercase } && capacity(c) > 0 && v.isFinite && v > 0
        }.sorted()
        let n = cc.count
        guard n > 0 else { return [] }
        let users = cc.map { regions[$0]! }
        let cap = users.map { max(1, Int(floor($0))) }
        let w = users.map { $0.squareRoot() }
        let total = cap.reduce(0, +)
        let budget = max(n, min(total, max(40, Int((1.5 * Double(n)).rounded(.up)))))
        var d = Array(repeating: 1, count: n)
        var s = n
        while s < budget {
            var bi = -1
            var bv = -1.0
            for i in 0..<n where d[i] < cap[i] {
                let v = w[i] / (Double(d[i]) * Double(d[i] + 1)).squareRoot()
                if v > bv { bv = v; bi = i }
            }
            if bi < 0 { break }
            d[bi] += 1
            s += 1
        }
        return cc.indices.map { i in Share(cc: cc[i], users: users[i], n: min(d[i], capacity(cc[i])), over: d[i] > capacity(cc[i])) }
    }

    private struct Seeded {
        var h: UInt32
        init(_ s: String) {
            h = 2166136261
            for u in s.utf16 { h = (h ^ UInt32(u)) &* 16777619 }
        }
        mutating func next() -> Double {
            h = (h ^ (h >> 15)) &* 2246822507
            return Double(h) / 4294967296
        }
    }

    /// The web's place: n dots for a country, around its main towns first.
    func place(_ cc: String, _ n: Int, taken: inout Set<String>) -> [Cell] {
        let cells = own[cc] ?? all
        let owned = own[cc] != nil
        let A = areas(of: cc)
        var out: [Cell] = []
        guard !A.isEmpty, n > 0 else { return out }
        let hubCount = owned ? max(1, min(5, Int((Double(cells.count).squareRoot() / 2.2).rounded()))) : 1
        let hubs = Array(A.prefix(hubCount))
        let extra = n >= 5 ? n / 5 : 0
        var k = Array(repeating: 0, count: hubs.count)
        for _ in 0..<(n - extra) {
            var bi = 0
            var bv = -1.0
            for (j, h) in hubs.enumerated() {
                let v = h.p / Double(2 * k[j] + 1)
                if v > bv { bv = v; bi = j }
            }
            k[bi] += 1
        }
        func nearest(_ list: [Cell], _ g: (Double, Double), _ m: Int) -> [Cell] {
            var free: [(Double, Cell, Int)] = []
            for (i, x) in list.enumerated() where !taken.contains(x.key) { free.append((dist(x, g), x, i)) }
            free.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.2 < $1.2 }
            return free.prefix(m).map(\.1)
        }
        func nearestLand(_ g: (Double, Double), _ m: Int) -> [Cell] {
            let gc = Int((g.0 + 0.5).rounded(.down))
            let gr = Int((g.1 + 0.5).rounded(.down))
            var found: [(Double, Cell, Int)] = []
            var order = 0
            for R in 0...8 {
                for r in (gr - R)...(gr + R) {
                    if r < 0 || r >= rows { continue }
                    let step = abs(r - gr) == R ? 1 : 2 * R
                    var c = gc - R
                    while c <= gc + R {
                        let wrapped = ((c % cols) + cols) % cols
                        if let d = at["\(wrapped),\(r)"], !taken.contains(d.key) {
                            found.append((dist(d, g), d, order))
                            order += 1
                        }
                        c += step == 0 ? 1 : step
                    }
                }
                if found.count >= m {
                    found.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.2 < $1.2 }
                    if found[m - 1].0 <= Double(R) { return found.prefix(m).map(\.1) }
                }
            }
            return nearest(all, g, m)
        }
        func take(_ g: (Double, Double), _ m: Int) {
            if m <= 0 || taken.count >= all.count { return }
            var got = owned ? nearest(cells, g, m) : nearestLand(g, m)
            for x in got { taken.insert(x.key) }
            if got.count < m { got += nearestLand(g, m - got.count) }
            for x in got {
                taken.insert(x.key)
                out.append(x)
            }
        }
        for (j, h) in hubs.enumerated() { take(h.g, k[j]) }
        var pool = A.dropFirst(hubs.count).flatMap(\.towns)
        var rnd = Seeded(cc)
        var e = 0
        while e < extra && !pool.isEmpty {
            var r = rnd.next() * pool.reduce(0) { $0 + $1.p.squareRoot() }
            var i = 0
            while i < pool.count - 1 {
                r -= pool[i].p.squareRoot()
                if r <= 0 { break }
                i += 1
            }
            take(pool[i].g, 1)
            pool.remove(at: i)
            e += 1
        }
        if out.count < n { take(hubs[0].g, n - out.count) }
        return out
    }

    func pointCell(lat: Double, lng: Double) -> Cell? {
        let g = toGrid(lon: lng, lat: lat)
        var best: Cell?
        var bd = Double.infinity
        for d in all {
            let v = dist(d, g)
            if v < bd { bd = v; best = d }
        }
        return best
    }
}
