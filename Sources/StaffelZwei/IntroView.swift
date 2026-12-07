import RealityKit
import SwiftUI

/// The cold open on launch. The full sequence plays once; later launches show the title card only.
struct IntroView: View {
    let onFinish: () -> Void
    @AppStorage("introSeen") private var seen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = Stage.clock
    @State private var clock = ""
    @State private var showPlace = false
    @State private var printedLines = 0
    @State private var approach = 0.0
    @State private var finished = false

    private enum Stage {
        case clock, receipt, room, title
    }

    private static let receipt = [
        "RECHENWERK OSTWIND",
        "KAFFEEKASSE · BON",
        "--------------------",
        "03:12 UHR",
        "1 x KAFFEE      1,00",
        "BUCHUNG GEÄNDERT",
        "--------------------",
    ]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Group {
                switch stage {
                case .clock: clockCard
                case .receipt: receiptCard
                case .room: roomCard
                case .title: titleCard
                }
            }
            .transition(.opacity)
        }
        .overlay(alignment: .bottom) {
            if stage != .title {
                Button("Überspringen") { finish() }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .padding(Space.xl)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Intro")
        .accessibilityAction(named: "Überspringen") { finish() }
        .task { await play() }
    }

    private var clockCard: some View {
        VStack(spacing: Space.md) {
            Text(clock.isEmpty ? " " : clock)
                .font(.system(size: 64, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.copper)
            Text("Rechenwerk Ostwind · Nachtschicht")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.7))
                .opacity(showPlace ? 1 : 0)
        }
    }

    private var receiptCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(Array(Self.receipt.prefix(printedLines).enumerated()), id: \.offset) { _, line in
                Text(line)
            }
        }
        .font(.system(.callout, design: .monospaced))
        .foregroundStyle(.black)
        .padding(Space.lg)
        .frame(width: 240, alignment: .leading)
        .background(Color(red: 0.95, green: 0.93, blue: 0.86))
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, Space.xl)
        .accessibilityElement(children: .combine)
    }

    private var roomCard: some View {
        // Read here so the camera moves when the value changes.
        let progress = approach
        return RealityView { content in
            content.camera = .virtual
            content.add(OstwindRoom.make(episodeID: 0, solved: false))
            let camera = PerspectiveCamera()
            camera.name = "Intro-Kamera"
            content.add(camera)
            Self.place(camera, progress)
        } update: { content in
            if let camera = content.entities.first(where: { $0.name == "Intro-Kamera" }) {
                Self.place(camera, progress)
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottomLeading) {
            Text("Jemand war heute Nacht im System.")
                .font(.system(.title3, design: .monospaced))
                .foregroundStyle(.white)
                .padding(Space.xl)
                .padding(.bottom, 64)
        }
        .accessibilityLabel("Kamerafahrt durch den Serverraum")
    }

    private var titleCard: some View {
        VStack(spacing: Space.md) {
            Text("NACHTDIFF")
                .font(.system(size: 48, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text("Staffel Zwei")
                .font(.title3)
                .foregroundStyle(Palette.copper)
        }
        .padding(Space.xl)
        .accessibilityElement(children: .combine)
    }

    private static func place(_ camera: Entity, _ progress: Double) {
        let eased = Float(progress * progress * (3 - 2 * progress))
        let position = SIMD3<Float>(2.6 - eased * 1.8, 1.1 + eased * 1.0, 10.5 - eased * 5.2)
        camera.look(at: [0, 1.12, 0], from: position, relativeTo: nil)
    }

    private func play() async {
        let sound = GameSound.shared
        if !seen && !reduceMotion {
            guard await pause(0.5) else { return }
            for character in "03:12" {
                clock.append(character)
                sound.play(.tap)
                guard await pause(0.22) else { return }
            }
            withAnimation(.easeIn(duration: 0.6)) { showPlace = true }
            guard await pause(1.6) else { return }

            withAnimation(.easeInOut(duration: 0.4)) { stage = .receipt }
            for _ in Self.receipt {
                guard await pause(0.42) else { return }
                printedLines += 1
                sound.play(.printer)
            }
            guard await pause(1.3) else { return }

            withAnimation(.easeInOut(duration: 0.6)) { stage = .room }
            sound.setAmbience(true)
            let frames = 150
            for frame in 1...frames {
                guard await pause(1.0 / 30) else { return }
                approach = Double(frame) / Double(frames)
            }
            guard await pause(0.4) else { return }
            sound.setAmbience(false)
        }
        withAnimation(.easeInOut(duration: 0.5)) { stage = .title }
        sound.play(.title)
        guard await pause(seen || reduceMotion ? 1.6 : 2.6) else { return }
        finish()
    }

    /// Waits; false once the intro was skipped.
    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled && !finished
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        seen = true
        GameSound.shared.setAmbience(false)
        onFinish()
    }
}
