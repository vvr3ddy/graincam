import SwiftUI

struct ProPanel: View {
    @Bindable var studio: Studio
    private func readout(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(GrainTheme.textTertiary)
            Text(value.isEmpty ? "—" : value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(GrainTheme.textPrimary)
                .lineLimit(1)
        }
    }
    var body: some View {
        let l = studio.limits
        let v = studio.controls
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Live exposure meter bar + compact histogram
                HStack(spacing: 14) {
                    readout("ISO", studio.readings.iso.replacingOccurrences(of: "ISO ", with: ""))
                    readout("SHUTTER", studio.readings.shutter)
                    readout("EV", studio.readings.bias)
                    if !studio.readings.balance.isEmpty {
                        readout("WB", studio.readings.balance)
                    }
                    Spacer(minLength: 8)
                    Histogram(bins: studio.bins)
                        .frame(width: 92, height: 28)
                        .padding(4)
                        .background(GrainTheme.control, in: RoundedRectangle(cornerRadius: 6))
                }

                GrainDivider()

                // Quick mode/assist pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if l.iso != nil && l.time != nil && !v.holdExposure && !v.locked {
                            GrainChip(title: "Manual", active: v.manual, style: .accent) {
                                studio.setManualExposure(!v.manual)
                            }
                        }
                        if l.balance && !v.locked {
                            GrainChip(title: "Manual WB", active: v.balanced, style: .accent) {
                                studio.controls.balanced.toggle()
                            }
                        }
                        if l.lock && !v.manual && !v.manualFocus && !v.holdExposure {
                            GrainChip(title: "AE/AF Lock", active: v.locked, style: .accent) {
                                studio.controls.locked.toggle()
                            }
                        }
                        if Engine.guides != nil {
                            GrainChip(title: "Zebra", active: studio.zebra, style: .accent) {
                                studio.zebra.toggle()
                            }
                            GrainChip(title: "Peaking", active: studio.peaking, style: .accent) {
                                studio.peaking.toggle()
                            }
                        }
                    }
                }

                if !v.locked {
                    if let iso = l.iso, let time = l.time, v.manual, !v.holdExposure {
                        GrainDial("ISO", $studio.controls.iso, iso, display: String(format: "%.0f", v.iso))
                        GrainDial(
                            "Shutter",
                            Binding(get: { log2(v.time) }, set: { studio.controls.time = exp2($0) }),
                            log2(time.lowerBound)...log2(time.upperBound),
                            display: Readings.duration(v.time))
                    } else if let bias = l.bias, !v.manual, !v.holdExposure {
                        GrainDial("EV", $studio.controls.bias, bias, display: String(format: "%+.1f EV", v.bias))
                    }
                    if l.canFocus {
                        HStack(spacing: 8) {
                            Text("Focus")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(width: 64, alignment: .leading)
                            Picker(
                                "Focus",
                                selection: Binding(
                                    get: { studio.controls.focusMode },
                                    set: { mode in
                                        if mode == .manual, studio.readings.focus > 0 {
                                            studio.controls.focus = studio.readings.focus
                                        }
                                        studio.controls.focusMode = mode
                                    })
                            ) {
                                Text("AF-S").tag(AFMode.single).disabled(!l.singleFocus)
                                Text("AF-C").tag(AFMode.continuous)
                                Text("MF").tag(AFMode.manual).disabled(!l.manualFocus)
                            }.pickerStyle(.segmented)
                        }
                        if v.focusMode == .manual {
                            GrainDial("Position", $studio.controls.focus, 0...1)
                        }
                    }
                }
                if l.balance && v.balanced {
                    GrainDial("Temp", $studio.controls.kelvin, 2500...9000, display: String(format: "%.0f K", v.kelvin))
                    GrainDial("Tint", $studio.controls.tint, -100...100, display: String(format: "%+.0f", v.tint))
                }
                if l.adjustmentRange.upperBound > l.adjustmentRange.lowerBound {
                    GrainDial(
                        l.usesCrop ? "Crop" : "Zoom",
                        Binding(get: { studio.zoom }, set: { studio.zoom = $0 }),
                        l.adjustmentRange,
                        display: l.label(studio.zoom))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .font(.caption)
        .tint(GrainTheme.accent)
    }
}
