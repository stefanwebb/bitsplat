import Foundation
import simd

extension LowPoly {
    /// A trireme under oars on a rolling sea. The ship is a model file
    /// ("Trireme Warship" by Polyfork, CC BY 4.0; see Assets/CREDITS.md) read
    /// as a mesh, each of its named parts a bone: the hull rides the swell,
    /// the three banks of oars row, and the sail stirs. The sea is generated:
    /// a grid whose rows and columns each rise, fall and lean on a bone, so
    /// two swells cross near the ship and catch the light; foam marks the
    /// bow wave, the wake and each oar's splash. Beyond, still water runs
    /// out to a hazy horizon, and far-off clouds drift in a blue sky.
    static func trireme() -> DemoModel? {
        let size: Float = 0.16                              // the file's ship is 37 units long
        guard let url = Bundle.module.url(forResource: "trireme-warship", withExtension: "glb", subdirectory: "Assets"),
              let ship = try? GLBScene(contentsOf: url, scale: size) else { return nil }
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let waterline: Float = 0.95                         // in the file's units: where the oar blades reach down to
        let level = waterline * size

        // The sea around it. Bones: the ship's parts, then one that stays
        // put, then one for each row of the near sea's corners and one for
        // each of its diagonals, both ways. Each corner follows its row and
        // its two diagonals a third each, so three swells cross: one running
        // the length of the ship, two slanting across it. All die away
        // towards the edge of the near sea, where the far sea, which does
        // not move, takes over.
        var mesh = ship.mesh
        var dice = Dice(61)
        let half: Float = 4.5, cell: Float = 0.3, rows = Int((2 * half / cell).rounded())
        let still = ship.nodes.count, firstRow = still + 1, firstRising = firstRow + rows + 1, firstFalling = firstRising + 2 * rows + 1,
            firstFoam = firstFalling + 2 * rows + 1
        func lively(_ point: SIMD3<Float>) -> Float { simd_smoothstep(half, half - 1.5, max(abs(point.x), abs(point.z))) }
        let afloat: Skin = { point in
            let row = min(max(Int(((point.z + half) / cell).rounded()), 0), rows)
            let column = min(max(Int(((point.x + half) / cell).rounded()), 0), rows)
            let share = lively(point) / 3
            return (SIMD4(UInt32(firstRow + row), UInt32(firstRising + column + row), UInt32(firstFalling + column - row + rows), UInt32(still)),
                    SIMD4(share, share, share, 1 - 3 * share))
        }
        let sky = SIMD3<Float>(0.47, 0.70, 0.92)
        let deep = SIMD3<Float>(0.05, 0.34, 0.66), shallow = SIMD3<Float>(0.20, 0.50, 0.66), below = SIMD3<Float>(0, -100, 0)
        // One colour, so that the light on the waves is all there is to see;
        // far water pales towards the sky, so the sea has no hard edge. The
        // colour goes by where a corner is, not by which face it belongs
        // to, so it runs smoothly from face to face.
        func water(at point: SIMD3<Float>) -> SIMD3<Float> {
            let haze = 0.9 * simd_smoothstep(Float(7), Float(33), simd_length(point))
            return simd_mix(deep, simd_mix(sky, shallow, SIMD3(repeating: 0.2)), SIMD3(repeating: haze))
        }
        func lay(_ quad: [SIMD3<Float>], flip: Bool, skin: @escaping Skin) {
            for triangle in flip ? [[0, 1, 3], [1, 2, 3]] : [[0, 1, 2], [0, 2, 3]] {
                mesh.addFace(triangle.map { quad[$0] }, color: deep, awayFrom: below, skin: skin)
                for corner in (mesh.positions.count - 3)..<mesh.positions.count { mesh.colors[corner] = water(at: mesh.positions[corner]) }
            }
        }
        mesh.sheen = 1
        for j in 0..<rows {
            for i in 0..<rows {
                let corner = SIMD3(-half + Float(i) * cell, level, -half + Float(j) * cell)
                lay([corner, corner + x * cell, corner + x * cell + z * cell, corner + z * cell], flip: (i + j) % 2 == 1, skin: afloat)
            }
        }
        // The far sea: square rings, each twice the size of the one inside
        // it, with faces and splats that grow to match.
        var inner = half
        for ring in 0..<3 {
            let per = ring == 0 ? 6 : 3                     // faces along half the ring's inner side; finer next to the near sea
            let wide = inner / Float(per)
            mesh.grain = wide / 12 / 0.04
            for j in (-2 * per)..<(2 * per) {
                for i in (-2 * per)..<(2 * per) where max(i < 0 ? -i : i + 1, j < 0 ? -j : j + 1) > per {
                    let corner = SIMD3(Float(i) * wide, level, Float(j) * wide)
                    lay([corner, corner + x * wide, corner + x * wide + z * wide, corner + z * wide], flip: (i + j) % 2 != 0, skin: rigid(still))
                }
            }
            inner *= 2
        }
        mesh.sheen = 0
        mesh.grain = 1

        // Foam, lying just above the water: each bone carries a few ragged
        // white patches, which the pose moves about, swells and shrinks.
        // Astern, a wake; from the bow, a wave down each side; and a splash
        // for every oar, where its blade goes in.
        let lift = level + 0.03, bow: Float = 2.8, stern: Float = -2.75, headway: Float = 0.55
        var foamBones = 0
        func foam(at centre: SIMD3<Float>, radius: Float, patches: Int) -> Int {
            for patch in 0..<patches {
                let middle = centre + (patch == 0 ? .zero : SIMD3(dice.roll(), 0, dice.roll()) * radius * 0.9)
                let size = radius * (patch == 0 ? 1 : 0.45 + 0.2 * dice.roll()), turn = dice.roll() * 3
                let rim = (0..<7).map { corner -> SIMD3<Float> in
                    let angle = turn + Float(corner) / 7 * 2 * .pi, out = size * (0.85 + 0.15 * dice.roll())
                    return middle + SIMD3(cos(angle), 0, sin(angle)) * out
                }
                mesh.addFace(rim, color: SIMD3(0.95, 0.97, 1.0), awayFrom: below, skin: rigid(firstFoam + foamBones))
            }
            foamBones += 1
            return firstFoam + foamBones - 1
        }
        mesh.glow = 0.85
        // (bone, where it is modelled, where it starts out, which way it spreads, when in the cycle it is born)
        var wake: [(bone: Int, rest: SIMD3<Float>, from: SIMD3<Float>, spread: Float, born: Float)] = []
        for patch in 0..<30 {
            let rest = SIMD3(0, lift, stern - 1.5), side: Float = patch % 2 == 0 ? 1 : -1
            let from = SIMD3(side * (0.05 + 0.1 * abs(dice.roll())), lift, stern + 0.15 * dice.roll())
            wake.append((foam(at: rest, radius: 0.24 + 0.06 * dice.roll(), patches: 4), rest, from, side * (0.02 + 0.05 * abs(dice.roll())),
                         (Float(patch) + 0.3 * dice.roll()) / 30))
        }
        var bowWave: [(bone: Int, rest: SIMD3<Float>, from: SIMD3<Float>, spread: Float, born: Float)] = []
        for patch in 0..<24 {
            let rest = SIMD3(0, lift, bow - 1), side: Float = patch % 2 == 0 ? 1 : -1
            bowWave.append((foam(at: rest, radius: 0.16 + 0.03 * dice.roll(), patches: 3), rest, SIMD3(side * 0.06, lift, bow + 0.05 * dice.roll()),
                            side * (0.2 + 0.04 * dice.roll()), (Float(patch / 2) + 0.25 * dice.roll()) / 12))
        }

        // The oars: which side each is on, where it comes in the stroke, and
        // where the tip of its blade is, with a splash of foam to go there.
        var tips = [SIMD3<Float>](repeating: SIMD3(0, .infinity, 0), count: ship.nodes.count)
        for (vertex, position) in ship.mesh.positions.enumerated() {
            let node = Int(ship.mesh.bones[vertex].x)
            if position.y < tips[node].y { tips[node] = position }
        }
        var oars: [(node: Int, side: Float, lag: Float, tip: SIMD3<Float>, splash: Int)] = []
        for (index, node) in ship.nodes.enumerated() {
            let words = node.name.split(separator: "-")
            guard words.count == 4, words[0] == "oars", let place = Float(words[3]), tips[index].y.isFinite else { continue }
            let bank: Float = words[2] == "thranite" ? 0 : words[2] == "zygite" ? 0.45 : 0.9
            let tip = SIMD3(tips[index].x, lift, tips[index].z)
            oars.append((index, words[1] == "port" ? 1 : -1, bank + 0.07 * place, tips[index], foam(at: tip, radius: 0.1, patches: 2)))
        }

        // Foam that stays where the ship is: sheets of it, each corner on a
        // bone of its own, so the pose can lay them on the waves and work
        // their edges. A sheet's corners can differ in colour, which is how
        // foam thins out into the water.
        func sheet(_ corners: [(at: SIMD3<Float>, color: SIMD3<Float>, bone: Int)]) {
            let up = simd_cross(corners[1].at - corners[0].at, corners[2].at - corners[0].at).y > 0
            let indices = (up ? corners : corners.reversed()).map { mesh.addVertex($0.at, color: $0.color, bones: SIMD4(UInt32($0.bone), 0, 0, 0)) }
            for triangle in [SIMD3(indices[0], indices[1], indices[2]), SIMD3(indices[0], indices[2], indices[3])] {
                mesh.triangles.append(triangle)
                for (list, value, missing) in [(\SkinnedMesh.grains, mesh.grain, Float(1)), (\.glows, mesh.glow, 0), (\.sheens, mesh.sheen, 0)] {
                    mesh[keyPath: list].append(contentsOf: repeatElement(missing, count: max(mesh.triangles.count - 1 - mesh[keyPath: list].count, 0)))
                    mesh[keyPath: list].append(value)
                }
            }
        }
        let white = SIMD3<Float>(0.95, 0.97, 1.0), stations = 0.25 as Float
        // The wake: a band of churned water widening astern and thinning
        // out as it goes. Three bones to each station along it: its two
        // edges and its middle.
        var wakeBand: [(bone: Int, rest: SIMD3<Float>, astern: Float, side: Float)] = []
        var before: [(at: SIMD3<Float>, color: SIMD3<Float>, bone: Int)] = []
        (mesh.sheen, mesh.glow) = (1, 0)        // it is water still, so its far end can melt into the sea
        for station in 0...16 {
            let astern = Float(station) * stations, spent = Float(station) / 16
            let wide = (0.12 + 0.5 * (1 - exp(-astern / 1.6))) * (1 + 0.15 * dice.roll()) * min(1, 3.5 * (1 - spent))
            let across = (-1...1).map { side -> (at: SIMD3<Float>, color: SIMD3<Float>, bone: Int) in
                let at = SIMD3(Float(side) * wide, lift - 0.008, stern + 0.25 - astern)
                // The middle goes back to water sooner than the edges, which leaves the two arms of a V.
                let left = pow(1 - spent, side == 0 ? 2.2 : 1.1)
                wakeBand.append((firstFoam + foamBones, at, astern, Float(side)))
                foamBones += 1
                return (at, simd_mix(water(at: at), white, SIMD3(repeating: left)), firstFoam + foamBones - 1)
            }
            if !before.isEmpty {
                sheet([before[0], before[1], across[1], across[0]])
                sheet([before[1], before[2], across[2], across[1]])
            }
            before = across
        }
        (mesh.sheen, mesh.glow) = (0, 0.85)
        // Round the hull, a fringe of foam where it parts the water, widest
        // at the bow. Where the hull's side is at the waterline is read off
        // the ship itself: wherever one of its faces crosses that level.
        let hullParts = Set(ship.nodes.indices.filter { !ship.nodes[$0].name.hasPrefix("oars") && !ship.nodes[$0].name.hasPrefix("steer") })
        let first = Int((stern / stations).rounded(.down)) - 1, last = Int((bow / stations).rounded(.up)) + 1
        var beam = [Float](repeating: 0, count: last - first + 1)
        for triangle in ship.mesh.triangles where hullParts.contains(Int(ship.mesh.bones[Int(triangle.x)].x)) {
            let corners = [triangle.x, triangle.y, triangle.z].map { ship.mesh.positions[Int($0)] }
            for edge in 0..<3 {
                let a = corners[edge], b = corners[(edge + 1) % 3]
                guard (a.y - level) * (b.y - level) < 0 else { continue }
                let crossing = a + (b - a) * ((level - a.y) / (b.y - a.y))
                let station = Int((crossing.z / stations).rounded()) - first
                if beam.indices.contains(station) { beam[station] = max(beam[station], abs(crossing.x)) }
            }
        }
        var fringe: [(bone: Int, at: SIMD3<Float>, side: Float)] = []
        for side in [Float(-1), 1] {
            before = []
            for station in beam.indices where beam[station] > 0 {
                let z = Float(station + first) * stations, out = beam[station]
                let wide = 0.03 + 0.07 * exp(-max(bow - z, 0) / 0.8) + 0.03 * exp(-max(z - stern, 0) / 0.5) + 0.012 * dice.roll()
                let bone = firstFoam + foamBones
                foamBones += 1
                fringe.append((bone, SIMD3(side * out, lift, z), side))
                let across = [(at: SIMD3(side * out * 0.5, lift, z), color: white, bone: bone),
                              (at: SIMD3(side * (out + wide), lift, z), color: simd_mix(white, shallow, SIMD3(repeating: 0.25)), bone: bone)]
                if !before.isEmpty { sheet([before[0], before[1], across[1], across[0]]) }
                before = across
            }
        }
        mesh.glow = 0
        let firstCloud = firstFoam + foamBones

        // Clouds, far off and high: each a huddle of rounded puffs on a bone of its own.
        var clouds: [(SIMD3<Float>, Float)] = []
        for cloud in 0..<16 {
            let bearing = (Float(cloud) + 0.35 * dice.roll()) / 16 * 2 * .pi, far = 44 + 6 * dice.roll()
            clouds.append((SIMD3(sin(bearing) * far, 7 + 3.5 * dice.roll(), cos(bearing) * far), 6 + 2 * dice.roll()))
        }
        mesh.boneCount = firstCloud + clouds.count
        mesh.smoothing = 1.3
        mesh.grain = 8
        mesh.glow = 0.75                // hardly any dark side: clouds are lit through
        for (index, (at, big)) in clouds.enumerated() {
            let puffs = 4 + index % 2
            let across = simd_normalize(simd_cross(y, at))          // clouds lie side-on to the ship
            for puff in 0..<puffs {
                let along = (Float(puff) - Float(puffs - 1) / 2) * 0.42 * big
                let round = big * (0.42 - 0.07 * abs(Float(puff) - Float(puffs - 1) / 2) + 0.05 * dice.roll())
                let centre = at + across * along + y * round * 0.45 + simd_normalize(SIMD3(at.x, 0, at.z)) * 0.2 * big * dice.roll()
                mesh.addBlob(center: centre, radii: SIMD3(round, round * 0.6, round), color: simd_mix(SIMD3(0.97, 0.98, 1.0), sky, SIMD3(repeating: 0.3)),
                             jitter: 0.06, variation: 0.015, dice: &dice, skin: rigid(firstCloud + index))
            }
        }
        mesh.smoothing = 0
        mesh.grain = 1
        mesh.glow = 0

        let sail = ship.index(named: "sail"), root = ship.nodes.firstIndex { $0.parent == nil } ?? 0
        // The swells: each gives its height and slope at a distance along
        // its own direction. The first runs the length of the ship and meets
        // it head on, which with the foam sliding astern reads as headway;
        // the other two slant across, one from each bow.
        func swell(_ train: Int, _ at: Float, _ time: Float) -> (height: Float, slope: Float) {
            let waves: [(Float, Float, Float, Float)] = [           // height, radians per unit, radians per second, start
                [(0.07, 1.1, 1.5, 0), (0.022, 2.7, 2.6, 1), (0.007, 5.9, 4.3, 2)],
                [(0.03, 1.9, 1.7, 0.5), (0.014, 4.3, 3.1, 3), (0.006, 7.1, 4.7, 4)],
                [(0.026, 2.3, 1.9, 2.5), (0.012, 3.7, 2.9, 5), (0.006, 6.4, 4.4, 1.5)]][train]
            return waves.reduce((0, 0)) { sum, wave in
                let phase = wave.1 * at + wave.2 * time + wave.3
                return (sum.0 + wave.0 * sin(phase), sum.1 + wave.0 * wave.1 * cos(phase))
            }
        }
        // Where a point is along each swell's direction.
        func places(_ point: SIMD3<Float>) -> [Float] { [point.z, (point.x + point.z) / Float(2).squareRoot(), (point.z - point.x) / Float(2).squareRoot()] }
        let chop: Float = 1.8           // the light sees the waves this much steeper than they are

        var model = BoundModel(mesh: mesh, spacing: 0.04, reach: 1.02)
        model.framing = (SIMD3(0, 1.1, 0), 4.4)             // the ship, not the whole sea
        // The ship is one rigid thing on the swell, oars and all, and its
        // sail another that stirs on it. Both drift by less than an art
        // pixel a frame, so the renderer is told of them: it can move the
        // ship in whole pixels, and turn each in steps.
        let afloatBones = Array(0..<still), keel = SIMD3<Float>(0, level, 0)
        model.rigidParts = [.init(bones: afloatBones, frame: root, pivot: keel, radius: mesh.reach(of: afloatBones, from: keel))]
        if let sail {
            let cloth = ship.family(of: sail), yard = ship.origin(of: sail)
            model.rigidParts.append(.init(bones: cloth, frame: sail, pivot: yard, radius: mesh.reach(of: cloth, from: yard), within: 0))
        }
        var demo = DemoModel(name: "trireme", model: model, isAnimated: true) { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: firstCloud + clouds.count)
            guard let time else { return bones }
            func surface(_ point: SIMD3<Float>) -> Float {
                lively(point) * zip(0..<3, places(point)).reduce(0) { $0 + swell($1.0, $1.1, time).height }
            }
            // A corner takes a third of each of its three bones, so each
            // bone moves three times as far as its swell is high. It also leans as the
            // swell slopes, about the line its corners lie on: that moves
            // none of them, but turns their normals, so the light follows
            // the waves.
            func bone(_ train: Int, at: Float, axis: SIMD3<Float>, through: SIMD3<Float>) -> simd_float4x4 {
                let wave = swell(train, at, time)
                return .translation(y * 3 * wave.height) * .turn(atan(3 * chop * wave.slope), about: axis, through: through)
            }
            for row in 0...rows {
                let at = -half + Float(row) * cell
                bones[firstRow + row] = bone(0, at: at, axis: -x, through: SIMD3(0, level, at))
            }
            for diagonal in 0...(2 * rows) {
                let sum = -2 * half + Float(diagonal) * cell, difference = Float(diagonal - rows) * cell      // x + z, and x - z, along it
                bones[firstRising + diagonal] = bone(1, at: sum / Float(2).squareRoot(), axis: z - x, through: SIMD3(sum / 2, level, sum / 2))
                bones[firstFalling + diagonal] = bone(2, at: -difference / Float(2).squareRoot(), axis: -x - z, through: SIMD3(difference / 2, level, -difference / 2))
            }
            for cloud in clouds.indices {           // a slow drift to and fro, each at its own pace
                let drift = 2.5 * sin(time * (0.07 + 0.01 * Float(cloud)) + Float(cloud) * 1.7)
                bones[firstCloud + cloud] = .translation(x * drift)
            }

            // The ship rises with the water under it and tips along its slope, less than a cork would.
            var moved: [Int: simd_float4x4] = [:]
            let rise = surface(.zero)
            let slope = (swell(0, 1.2, time).height - swell(0, -1.2, time).height) / 2.4, pivot = SIMD3<Float>(0, waterline, 0)
            moved[root] = .translation(y * (0.6 * rise / size)) * .turn(-0.6 * slope, about: x, through: pivot)
                * .turn(0.035 * sin(time * 0.9), about: z, through: pivot) * ship.nodes[root].local
            for oar in oars {
                let stroke = time * 2.6 - oar.lag
                // Pulled back through the water, lifted clear on the way forward.
                let sweep = simd_quatf(angle: oar.side * 0.3 * sin(stroke), axis: y)
                let lift = simd_quatf(angle: oar.side * (0.05 - 0.1 * cos(stroke)), axis: z)
                moved[oar.node] = ship.nodes[oar.node].local * simd_float4x4(sweep * lift)
            }
            if let sail {
                moved[sail] = ship.nodes[sail].local * simd_float4x4(simd_quatf(angle: 0.04 * sin(time * 0.9), axis: x))
            }
            bones.replaceSubrange(0..<still, with: ship.bones(moved))

            // Foam rides the water where it is, at `size` times as big as it
            // was modelled; shrunk to nothing, it is put out of sight below.
            func ride(_ rest: SIMD3<Float>, to place: SIMD3<Float>, size: Float) -> simd_float4x4 {
                let size = max(size, 0.001), sunk = 0.3 * (1 - simd_smoothstep(Float(0), Float(0.08), size))
                return .translation(SIMD3(place.x, rest.y + surface(place) - sunk, place.z)) * .scale(SIMD3(repeating: size)) * .translation(-rest)
            }
            for (trail, life, grows) in [(wake, Float(6.5), Float(1.0)), (bowWave, Float(3.2), Float(0.6))] {
                for patch in trail {
                    let age = (time / life + patch.born).truncatingRemainder(dividingBy: 1)     // 0 when born, 1 when gone
                    let place = patch.from + SIMD3(patch.spread * age * life, 0, -headway * age * life)
                    bones[patch.bone] = ride(patch.rest, to: place, size: simd_smoothstep(Float(0), Float(0.1), age) * (0.7 + grows * age) * pow(1 - age, 1.3))
                }
            }
            // The wake's band lies on the water, and its edges weave as if carried astern.
            for corner in wakeBand {
                let weave = corner.side * 0.07 * min(corner.astern, 1) * sin(2.6 * corner.astern - 3.1 * time + corner.side)
                let place = corner.rest + x * weave
                bones[corner.bone] = .translation(SIMD3(weave, surface(place), 0))
            }
            // The fringe rides the water at the hull's side and pulses outwards, the pulses running aft.
            for station in fringe {
                let pulse = 1 + 0.45 * sin(5 * station.at.z + 6.5 * time + station.side)
                bones[station.bone] = .translation(y * surface(station.at)) * .translation(station.at) * .scale(SIMD3(pulse, 1, 1)) * .translation(-station.at)
            }
            for oar in oars {       // the splash is there while the blade is in the water
                let tip = bones[oar.node] * SIMD4(oar.tip, 1), place = SIMD3(tip.x, 0, tip.z)
                let dipped = simd_smoothstep(Float(0.03), Float(-0.03), tip.y - level - surface(place))
                bones[oar.splash] = ride(SIMD3(oar.tip.x, lift, oar.tip.z), to: place, size: dipped)
            }
            return bones
        }
        demo.sky = sky
        demo.horizon = 22
        return demo
    }
}
