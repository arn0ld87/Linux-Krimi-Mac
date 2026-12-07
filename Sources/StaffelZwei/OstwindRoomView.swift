import RealityKit
import SwiftUI
import StaffelCore

/// The server room is the hub of a case: every rack leads to one page.
struct ZentraleView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var rotation = 12.0
    @State private var dragStart: Double?
    @State private var sway = 0.0
    @State private var showingPhoto = false

    private struct Station: Identifiable {
        let page: AppPage
        let title: String
        let symbol: String
        /// Centre of the tappable volume and its size.
        let position: SIMD3<Float>
        let size: SIMD3<Float>
        var id: String { page.rawValue }
    }

    private var stations: [Station] {
        [
            Station(page: .briefing, title: "Einsatz", symbol: "doc.text.magnifyingglass",
                    position: [-1.24, 1.13, -0.65], size: [1.05, 2.3, 1.0]),
            Station(page: .terminal, title: "Terminal", symbol: "terminal",
                    position: [0, 1.13, -0.36], size: [1.05, 2.3, 1.0]),
            Station(page: .aktenwand, title: "Akten", symbol: "rectangle.stack",
                    position: [1.24, 1.13, -0.65], size: [1.05, 2.3, 1.0]),
            Station(page: .vorwurf, title: model.episode.id == 7 ? "Übergabe" : "Vorwurf", symbol: "flag",
                    position: [2.05, 0.55, 0.95], size: [0.7, 1.1, 0.6]),
        ]
    }

    private var roomKey: String {
        "\(model.episode.id)-\(model.state.solved)-\(model.state.completedTracks)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Zentrale").font(.title2.bold())
                    Text("Fall \(model.episode.id) · \(model.episode.caseTitle)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            // Read here so the view updates the scene when they change.
            let angle = rotation + (dragStart == nil ? sway : 0)
            let key = roomKey
            // An upright phone shows a narrow slice: step back so the desk stays in view.
            let distance: Float = horizontalSizeClass == .compact && verticalSizeClass != .compact ? 8.0 : 6.0
            RealityView { content in
                content.camera = .virtual
                let camera = PerspectiveCamera()
                camera.name = "StaffelZwei-Kamera"
                content.add(camera)
                orient(camera, angle, distance)
            } update: { content in
                if content.entities.first(where: { $0.name == key }) == nil {
                    content.entities.filter { $0.name != "StaffelZwei-Kamera" }.forEach { content.remove($0) }
                    content.add(makeHub())
                }
                if let camera = content.entities.first(where: { $0.name == "StaffelZwei-Kamera" }) {
                    orient(camera, angle, distance)
                }
            }
            .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                var entity: Entity? = value.entity
                while let current = entity {
                    if let station = stations.first(where: { "ziel-" + $0.id == current.name }) {
                        open(station.page)
                        return
                    }
                    entity = current.parent
                }
            })
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { value in
                let start = dragStart ?? rotation
                dragStart = start
                rotation = min(55, max(-55, start - value.translation.width * 0.25))
            }.onEnded { _ in dragStart = nil })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.035, green: 0.070, blue: 0.10))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel("Serverraum. Die Racks führen zu Einsatz, Terminal, Akten und \(stations[3].title).")
            .accessibilityHint("Die Ziele stehen darunter als Tasten.")

            AdaptiveRow {
                ForEach(stations) { station in
                    Button {
                        open(station.page)
                    } label: {
                        Label(station.title, systemImage: station.symbol)
                    }
                    .buttonStyle(.bordered)
                }
                if model.episode.id == 2 {
                    Button("Wartungsfoto") { showingPhoto = true }
                }
            }
            ProgressSummaryView(
                completedTracks: model.state.completedTracks,
                trackCount: model.episode.tracks.count,
                evidenceCount: model.state.evidences.count,
                validatedCount: model.state.evidences.filter(\.validated).count,
                repaired: model.state.repaired,
                solved: model.state.solved,
                layout: .vertical, caseID: model.episode.id
            )
        }
        .padding(Space.lg)
        .background(Color(red: 0.05, green: 0.07, blue: 0.09).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .tint(Palette.copper)
        .sheet(isPresented: $showingPhoto) { MaintenancePhotoView() }
        .onAppear { GameSound.shared.setAmbience(true) }
        .onDisappear { GameSound.shared.setAmbience(false) }
        .task {
            guard !reduceMotion else { return }
            let start = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                let elapsed = ContinuousClock.now - start
                sway = sin(Double(elapsed.components.seconds) * 0.35
                           + Double(elapsed.components.attoseconds) * 0.35e-18) * 2.5
            }
        }
    }

    private func open(_ page: AppPage) {
        GameSound.shared.play(.tap)
        model.page = page
        dismiss()
    }

    private func orient(_ camera: Entity, _ degrees: Double, _ distance: Float) {
        let angle = Float(degrees * .pi / 180)
        let position = SIMD3<Float>(sin(angle) * distance, 2.35, cos(angle) * distance)
        camera.look(at: [0.4, 1.0, 0], from: position, relativeTo: nil)
    }

    /// The room plus what makes it a hub: tap volumes, signs, and lamps for the case's progress.
    private func makeHub() -> Entity {
        let root = Entity()
        root.name = roomKey
        root.addChild(OstwindRoom.make(episodeID: model.episode.id, solved: model.state.solved))

        let steel = PlatformColor(srgbRed: 0.26, green: 0.34, blue: 0.40, alpha: 1)
        let copper = PlatformColor(srgbRed: 0.85, green: 0.45, blue: 0.22, alpha: 1)
        let green = PlatformColor(srgbRed: 0.33, green: 0.95, blue: 0.55, alpha: 1)
        // The desk where the case is closed.
        root.addChild(OstwindRoom.box([0.62, 0.95, 0.5], at: [2.05, 0.48, 0.95], color: steel))
        root.addChild(OstwindRoom.box([0.5, 0.03, 0.34], at: [2.05, 0.97, 0.97],
                                      color: model.state.solved ? green : copper, lit: false))

        for station in stations {
            let target = Entity()
            target.name = "ziel-" + station.id
            target.position = station.position
            target.components.set(InputTargetComponent())
            target.components.set(CollisionComponent(shapes: [.generateBox(size: station.size)]))
            root.addChild(target)

            let sign = Entity()
            sign.position = [station.position.x, station.position.y + station.size.y / 2 + 0.22, station.position.z + 0.3]
            sign.components.set(BillboardComponent())
            let mesh = MeshResource.generateText(station.title, extrusionDepth: 0.004,
                                                 font: .systemFont(ofSize: 0.17, weight: .semibold))
            let text = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: .white)])
            let bounds = mesh.bounds
            text.position = [-(bounds.min.x + bounds.max.x) / 2, 0, 0]
            sign.addChild(text)
            root.addChild(sign)
        }

        // One lamp per track on the terminal rack: lit once the track is done.
        let trackCount = model.episode.tracks.count
        for index in 0..<trackCount {
            let x = (Float(index) - Float(trackCount - 1) / 2) * 0.16
            let done = index < model.state.completedTracks
            root.addChild(OstwindRoom.box([0.11, 0.11, 0.03], at: [x, 2.12, 0.10],
                                          color: done ? green : steel, lit: false))
        }
        return root
    }
}

/// Geometry of the Ostwind server room; the evidence racks follow the episode.
enum OstwindRoom {
    static func make(episodeID: Int, solved: Bool) -> Entity {
        let root = Entity()
        let dark = PlatformColor(srgbRed: 0.10, green: 0.16, blue: 0.22, alpha: 1)
        let steel = PlatformColor(srgbRed: 0.26, green: 0.34, blue: 0.40, alpha: 1)
        let amber = PlatformColor(srgbRed: 1.0, green: 0.59, blue: 0.20, alpha: 1)
        let turquoise = PlatformColor(srgbRed: 0.22, green: 0.88, blue: 0.81, alpha: 1)
        let violet = PlatformColor(srgbRed: 0.59, green: 0.50, blue: 1, alpha: 1)
        let green = PlatformColor(srgbRed: 0.33, green: 0.95, blue: 0.55, alpha: 1)
        let accent: PlatformColor
        switch episodeID {
        case 1, 4: accent = amber
        case 2, 6: accent = turquoise
        case 7: accent = solved ? green : amber
        case _ where solved: accent = green
        default: accent = violet
        }

        root.addChild(box([7, 0.12, 7], at: [0, -0.08, 0], color: dark))
        for stripe in -4...4 {
            root.addChild(box([0.016, 0.016, 6.6], at: [Float(stripe) * 0.62, 0, 0], color: steel))
        }
        for rack in -1...1 {
            let x = Float(rack) * 1.24
            let z: Float = rack == 0 ? -0.36 : -0.65
            let rackColor = rack == 0 ? accent : steel
            root.addChild(box([1.02, 2.25, 0.87], at: [x, 1.13, z], color: dark))
            for flank in [-1, 1] {
                root.addChild(box([0.07, 2.20, 0.08],
                                  at: [x + Float(flank) * 0.46, 1.13, z + 0.47], color: rackColor))
            }
            for unit in 0..<9 {
                let y = Float(unit) * 0.21 + 0.30
                root.addChild(box([0.83, 0.16, 0.09], at: [x, y, z + 0.44], color: steel))
                root.addChild(box([0.38, 0.045, 0.10], at: [x - 0.12, y, z + 0.46], color: dark))
                for led in 0..<3 {
                    let color = unit % 4 == 0 ? amber : turquoise
                    root.addChild(box([0.025, 0.023, 0.025],
                                      at: [x + 0.21 + Float(led) * 0.06, y, z + 0.51],
                                      color: color, lit: false))
                }
            }
        }

        if episodeID == 2 || episodeID == 4 {
            let paper = PlatformColor(srgbRed: 0.90, green: 0.83, blue: 0.50, alpha: 1)
            root.addChild(box([0.37, 0.29, 0.023], at: [0.35, 1.57, 0.24], color: paper, lit: false))
            for line in 0..<3 {
                root.addChild(box([0.25, 0.013, 0.015], at: [0.35, 1.62 - Float(line) * 0.05, 0.26],
                                  color: dark, lit: false))
            }
        } else if episodeID == 6 {
            root.addChild(box([1.75, 0.10, 0.62], at: [0, 0.84, 0.92], color: steel))
            for x: Float in [-0.45, 0.45] {
                root.addChild(box([0.54, 0.35, 0.18], at: [x, 1.07, 0.98], color: dark))
                root.addChild(box([0.43, 0.24, 0.02], at: [x, 1.07, 1.08],
                                  color: x < 0 ? amber : turquoise, lit: false))
            }
        } else {
            let x: Float = episodeID == 1 ? 0 : 0.76
            root.addChild(box([0.71, 0.41, 0.07], at: [x, 1.13, 0.48], color: dark))
            root.addChild(box([0.63, 0.33, 0.025], at: [x, 1.13, 0.53], color: accent, lit: false))
            for row in 0..<4 {
                root.addChild(box([0.48 - Float(row % 2) * 0.16, 0.023, 0.02],
                                  at: [x - 0.035, 1.23 - Float(row) * 0.065, 0.55], color: dark, lit: false))
            }
            if episodeID == 5 || episodeID == 7 {
                root.addChild(box([0.62, 0.07, 0.40], at: [x, 0.65, 0.72], color: steel))
                root.addChild(box([0.08, 0.05, 0.04], at: [x + 0.25, 0.68, 0.93], color: accent, lit: false))
            }
        }
        let key = PointLight()
        key.position = [1.5, 3.25, 2.5]
        key.light.intensity = 1750
        key.light.attenuationRadius = 9
        root.addChild(key)
        let fill = PointLight()
        fill.position = [-2.2, 1.75, 0.8]
        fill.light.color = accent
        fill.light.intensity = 800
        fill.light.attenuationRadius = 7
        root.addChild(fill)
        return root
    }

    static func box(_ size: SIMD3<Float>, at position: SIMD3<Float>, color: PlatformColor, lit: Bool = true) -> ModelEntity {
        let mesh = MeshResource.generateBox(size: size)
        let material: any RealityKit.Material = lit
            ? SimpleMaterial(color: color, roughness: 0.56, isMetallic: true)
            : UnlitMaterial(color: color)
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        return entity
    }
}
