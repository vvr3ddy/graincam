import AVFoundation
import CoreMotion
import SwiftUI

struct Composition: View {
    let studio: Studio
    @AppStorage("grid") private var grid = true
    @AppStorage("level") private var level = false
    @State private var zoom: Double?
    @State private var focusTick = 0
    @State private var confirmTick = 0
    @State private var lockTick = 0
    @State private var interaction = 0
    @State private var point: CGPoint?
    @State private var draggingExposure = false
    @State private var angle = 0.0
    @State private var motion = CMMotionManager()
    static func sensorPoint(x: CGFloat, y: CGFloat, front: Bool, angle: CGFloat) -> CGPoint {
        let u = front ? 1 - x : x
        switch Int(angle.rounded()) {
        case 90: return CGPoint(x: y, y: 1 - u)
        case 180: return CGPoint(x: 1 - u, y: 1 - y)
        case 270: return CGPoint(x: 1 - y, y: u)
        default: return CGPoint(x: u, y: y)
        }
    }
    private func meter(_ location: CGPoint, _ width: Double, _ height: Double) {
        let v = studio.controls
        let l = studio.limits
        guard !v.locked, (l.focusPoint && !v.manualFocus) || (l.exposurePoint && !v.manual && !v.holdExposure)
        else { return }
        let native = CGSize(width: studio.nativeAspect, height: 1)
        let crop = studio.recipe.bounds(native)
        let x = min(1, max(0, (crop.minX + location.x / width * crop.width) / native.width))
        let y = min(1, max(0, crop.minY + location.y / height * crop.height))
        studio.focus(Self.sensorPoint(x: x, y: y, front: l.front, angle: studio.previewAngle))
        if v.focusMode == .continuous { FocusAudio.play(.tap, recording: studio.recording) }
        point = location
        focusTick += 1
        interaction += 1
    }
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let ratio = studio.recipe.aspect == 0 ? studio.nativeAspect : studio.recipe.aspect
            let width = min(size.width, size.height * ratio)
            let height = width / ratio
            ZStack {
                Viewfinder(studio: studio)
                ZStack {
                    if grid {
                        Path { path in
                            for index in 1...2 {
                                let unit = CGFloat(index) / 3
                                path.move(to: .init(x: width * unit, y: 0))
                                path.addLine(to: .init(x: width * unit, y: height))
                                path.move(to: .init(x: 0, y: height * unit))
                                path.addLine(to: .init(x: width, y: height * unit))
                            }
                        }.stroke(.white.opacity(0.34), lineWidth: 0.5)
                    }
                    if level && motion.isDeviceMotionAvailable {
                        Rectangle().fill(abs(angle) < 0.02 ? Color.signal : .white).frame(
                            width: 92, height: 1
                        )
                        .rotationEffect(.radians(angle))
                    }
                    if let point,
                        studio.controls.locked || !studio.controls.manualFocus || !studio.controls.manual
                    {
                        let singleLocked =
                            studio.controls.focusMode == .single && studio.readings.focusLocked
                            && !studio.readings.focusing
                        let isLocked = studio.controls.locked || singleLocked
                        FocusReticle(
                            locked: isLocked,
                            hardLock: studio.controls.locked,
                            focusing: !isLocked && !studio.controls.manualFocus && studio.readings.focusing
                        )
                        .id(focusTick)
                        .position(point)
                        .opacity(draggingExposure ? 0.45 : 1)
                        .allowsHitTesting(false)
                    }
                }.frame(width: width, height: height).contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture(count: 2).exclusively(before: SpatialTapGesture()).onEnded { tap in
                            switch tap {
                            case .first(let event):
                                if studio.limits.lock && !studio.controls.manual
                                    && !studio.controls.manualFocus
                                {
                                    studio.controls.holdExposure = false
                                    studio.controls.locked.toggle()
                                    if studio.controls.locked {
                                        FocusAudio.play(.lock, recording: studio.recording)
                                        point = event.location
                                        focusTick += 1
                                        lockTick += 1
                                    } else {
                                        withAnimation(.easeOut(duration: 0.16)) { point = nil }
                                    }
                                    interaction += 1
                                } else {
                                    meter(event.location, width, height)
                                }
                            case .second(let event): meter(event.location, width, height)
                            }
                        }
                    )
                    .overlay {
                        if let point, !studio.controls.manual, !studio.controls.locked,
                            !studio.controls.holdExposure, let range = studio.limits.bias
                        {
                            ExposureRail(
                                studio: studio, range: range, dragging: $draggingExposure
                            ) { interaction += 1 }
                            .position(
                                x: point.x > width - 88 ? point.x - 48 : point.x + 48,
                                y: min(height - 72, max(82, point.y)))
                            .transition(.opacity.combined(with: .scale(scale: 0.92)))
                        }
                    }
                    .overlay(alignment: .top) {
                        if studio.controls.locked {
                            Button {
                                studio.controls.locked = false
                                studio.focus(CGPoint(x: 0.5, y: 0.5))
                                withAnimation(.easeOut(duration: 0.16)) { point = nil }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "lock.fill").foregroundStyle(Color.signal)
                                    Text("AE/AF LOCK").tracking(0.4)
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background(.black.opacity(0.68), in: Capsule())
                            }
                            .padding(.top, 52)
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: studio.controls.locked)
                    .animation(.easeOut(duration: 0.18), value: draggingExposure)
                    .simultaneousGesture(
                        MagnifyGesture().onChanged { event in
                            if zoom == nil { zoom = studio.zoom }
                            let range = studio.limits.adjustmentRange
                            studio.zoom = min(
                                range.upperBound, max(range.lowerBound, (zoom ?? 1) * event.magnification))
                        }.onEnded { _ in zoom = nil }
                    )
                    .task(id: interaction) {
                        guard point != nil, !studio.controls.locked else { return }
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled && !studio.controls.locked && !draggingExposure {
                            withAnimation(.easeOut(duration: 0.22)) { point = nil }
                            // Keep AF-S focus locked where the user set it (focus-and-recompose).
                            if studio.controls.focusMode != .single {
                                studio.focus(CGPoint(x: 0.5, y: 0.5))
                            }
                        }
                    }
                    .onChange(of: studio.lens) {
                        point = nil
                        zoom = nil
                        draggingExposure = false
                    }
                    .onChange(of: studio.controls.locked) { _, held in
                        if !held {
                            withAnimation(.easeOut(duration: 0.16)) { point = nil }
                            studio.focus(CGPoint(x: 0.5, y: 0.5))
                        }
                    }
                    .onChange(of: studio.readings.focusLocked) { _, locked in
                        if locked, point != nil, !studio.controls.locked,
                            studio.controls.focusMode == .single
                        {
                            FocusAudio.play(.confirm, recording: studio.recording)
                            confirmTick += 1
                        }
                    }
            }.frame(width: size.width, height: size.height)
        }.background(.black)
            .cameraFeedback(.impact(flexibility: .soft, intensity: 0.55), trigger: focusTick)
            .cameraFeedback(.impact(flexibility: .rigid, intensity: 0.65), trigger: confirmTick)
            .cameraFeedback(.impact(flexibility: .rigid, intensity: 0.85), trigger: lockTick)
            .task(id: level && studio.ready) {
                guard level && studio.ready && motion.isDeviceMotionAvailable else { return }
                motion.deviceMotionUpdateInterval = 1.0 / 30
                motion.startDeviceMotionUpdates()
                defer { motion.stopDeviceMotionUpdates() }
                while !Task.isCancelled {
                    if let gravity = motion.deviceMotion?.gravity { angle = atan2(-gravity.y, -gravity.x) }
                    try? await Task.sleep(for: .milliseconds(33))
                }
            }
    }
}

/// Synthesized camera-style focus tones, built once off the hot path and played
/// on a serial background queue so AVAudioPlayer never blocks the main thread.
private final class FocusAudio: @unchecked Sendable {
    enum Kind { case tap, confirm, lock }
    private static let shared = FocusAudio()
    private let queue = DispatchQueue(label: "grain.focus-beep", qos: .userInitiated)
    private static let sampleRate = 44100.0
    private var ready = false
    private var active: AVAudioPlayer?
    private let tapData = makeWAV([(1320, 0.016, 0.0, 0.14)])
    private let lockData = makeWAV([(1568, 0.022, 0.0, 0.16)])
    private let confirmData = makeWAV([
        (1976, 0.018, 0.0, 0.16),
        (2637, 0.024, 0.036, 0.18),
    ])

    static func play(_ kind: Kind, recording: Bool) {
        guard !recording else { return }
        shared.enqueue(kind)
    }

    private func enqueue(_ kind: Kind) {
        let data: Data
        switch kind {
        case .tap: data = tapData
        case .confirm: data = confirmData
        case .lock: data = lockData
        }
        queue.async { [self] in
            if !ready {
                ready = true
                // Playback category keeps subtle AF cues audible even with mute on.
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try? AVAudioSession.sharedInstance().setActive(true)
            }
            guard let player = try? AVAudioPlayer(data: data) else { return }
            player.volume = 0.75
            active = player
            player.play()
        }
    }

    private static func makeWAV(_ notes: [(freq: Double, duration: Double, start: Double, gain: Double)])
        -> Data
    {
        let totalTime = notes.map { $0.start + $0.duration }.max() ?? 0.02
        let frames = Int(totalTime * sampleRate)
        var data = Data(capacity: 44 + frames * 2)
        func tag(_ value: String) { data.append(contentsOf: value.utf8) }
        func u32(_ value: UInt32) {
            var little = value.littleEndian
            data.append(Data(bytes: &little, count: 4))
        }
        func u16(_ value: UInt16) {
            var little = value.littleEndian
            data.append(Data(bytes: &little, count: 2))
        }
        tag("RIFF")
        u32(UInt32(36 + frames * 2))
        tag("WAVEfmt ")
        u32(16)
        u16(1)
        u16(1)
        u32(UInt32(sampleRate))
        u32(UInt32(sampleRate) * 2)
        u16(2)
        u16(16)
        tag("data")
        u32(UInt32(frames * 2))
        for index in 0..<frames {
            let t = Double(index) / sampleRate
            var value = 0.0
            for note in notes {
                let local = t - note.start
                guard local >= 0 && local < note.duration else { continue }
                let window = sin(Double.pi * local / note.duration)
                value += note.gain * window * sin(2 * Double.pi * note.freq * local)
            }
            let clamped = max(-1, min(1, value))
            u16(UInt16(bitPattern: Int16(clamped * 32767)))
        }
        return data
    }
}

/// Hairline camera corner brackets with crisp shrink-in settle, subtle dark
/// shadow for bright-scene legibility, and color transition on focus lock.
private struct FocusReticle: View {
    let locked: Bool
    let hardLock: Bool
    let focusing: Bool
    @State private var appeared = false
    @State private var pulsing = false
    var body: some View {
        let size: CGFloat = 58
        let inset: CGFloat = 1
        let far = size - inset
        let tick: CGFloat = 12
        let colour = locked ? Color.signal : Color.white.opacity(0.95)
        ZStack {
            Path { path in
                path.move(to: .init(x: inset + tick, y: inset))
                path.addLine(to: .init(x: inset, y: inset))
                path.addLine(to: .init(x: inset, y: inset + tick))
                path.move(to: .init(x: far - tick, y: inset))
                path.addLine(to: .init(x: far, y: inset))
                path.addLine(to: .init(x: far, y: inset + tick))
                path.move(to: .init(x: far, y: far - tick))
                path.addLine(to: .init(x: far, y: far))
                path.addLine(to: .init(x: far - tick, y: far))
                path.move(to: .init(x: inset + tick, y: far))
                path.addLine(to: .init(x: inset, y: far))
                path.addLine(to: .init(x: inset, y: far - tick))
            }
            .stroke(colour, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if hardLock {
                RoundedRectangle(cornerRadius: 4)
                    .stroke(colour.opacity(0.55), lineWidth: 1)
                    .frame(width: 24, height: 24)
            }
            Circle().fill(colour).frame(width: 3, height: 3)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.5), radius: 1.5, y: 0.5)
        .scaleEffect(appeared ? (pulsing ? 0.94 : 1.0) : 1.32)
        .opacity(appeared ? 1 : 0)
        .animation(.easeOut(duration: 0.16), value: locked)
        .onAppear {
            withAnimation(.spring(duration: 0.24, bounce: 0.14)) { appeared = true }
            if focusing {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            }
        }
        .onChange(of: focusing) { _, active in
            if active {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.15)) { pulsing = false }
            }
        }
    }
}

/// Minimal floating EV track beside the reticle. Shows the numeric readout only
/// while dragging or offset from 0 EV; double-tap to reset to 0 EV.
private struct ExposureRail: View {
    let studio: Studio
    let range: ClosedRange<Double>
    @Binding var dragging: Bool
    let touched: () -> Void
    @State private var initial: Double?
    @State private var zeroTick = 0
    private let trackHeight: CGFloat = 86
    var body: some View {
        let value = studio.controls.bias
        let offset = abs(value) > 0.05
        let fraction = (value - range.lowerBound) / max(0.001, range.upperBound - range.lowerBound)
        VStack(spacing: 4) {
            Text(String(format: "%+.1f", value))
                .font(.caption2.monospacedDigit().weight(.medium))
                .foregroundStyle(offset ? Color.signal : .white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.55), in: Capsule())
                .opacity(dragging || offset ? 1 : 0)
            ZStack {
                Capsule()
                    .fill(.white.opacity(dragging ? 0.72 : 0.45))
                    .frame(width: 1.5, height: trackHeight)
                    .shadow(color: .black.opacity(0.55), radius: 1.5)
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(offset || dragging ? Color.signal : .white)
                    .shadow(color: .black.opacity(0.65), radius: 2)
                    .offset(y: trackHeight / 2 - trackHeight * fraction)
            }
            .frame(width: 44, height: trackHeight + 22)
            .contentShape(Rectangle())
            .gesture(
                TapGesture(count: 2).onEnded {
                    studio.controls.bias = 0
                    zeroTick += 1
                    touched()
                }
            )
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    if initial == nil {
                        initial = value
                        dragging = true
                    }
                    let previous = studio.controls.bias
                    let raw = (initial ?? value) - drag.translation.height / 32
                    let snapped = abs(raw) < 0.07 ? 0 : raw
                    let clamped = min(range.upperBound, max(range.lowerBound, snapped))
                    studio.controls.bias = clamped
                    if (previous != 0 && clamped == 0) || (previous * clamped < 0) {
                        zeroTick += 1
                    }
                    touched()
                }.onEnded { _ in
                    initial = nil
                    dragging = false
                    touched()
                }
            )
            .accessibilityElement()
            .accessibilityLabel("Exposure compensation")
            .accessibilityValue(String(format: "%+.1f EV", value))
            .accessibilityAdjustableAction { direction in
                studio.controls.bias = min(
                    range.upperBound,
                    max(range.lowerBound, value + (direction == .increment ? 0.33 : -0.33)))
                touched()
            }
        }
        .opacity(dragging ? 1 : 0.85)
        .animation(.easeOut(duration: 0.14), value: dragging)
        .cameraFeedback(.selection, trigger: zeroTick)
        .fixedSize()
    }
}
