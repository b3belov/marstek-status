import MarstekCore
import SwiftUI

struct PowerHistoryChartView: View {
    let model: AppViewModel
    @ViewState private var visible: Set<Series> = Set(Series.allCases)
    @ViewState private var inspected: ChartSample?

    private enum Series: String, CaseIterable, Identifiable {
        case charging = "Charging"
        case discharging = "Discharging"
        case backup = "Backup"
        case soc = "SOC"

        var id: Self { self }
        var color: Color {
            switch self {
            case .charging: Color(red: 45 / 255, green: 212 / 255, blue: 191 / 255)
            case .discharging: Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255)
            case .backup: Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
            case .soc: Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255)
            }
        }

        func powerKW(_ sample: TelemetrySample) -> Double {
            switch self {
            case .charging: -sample.chargingW / 1000
            case .discharging: sample.gridDischargingW / 1000
            case .backup: sample.backupLoadW / 1000
            case .soc: 0
            }
        }
    }

    private struct ChartSample {
        let reading: TelemetrySample
        let dayFraction: Double
    }

    private struct Scale {
        let plot: CGRect
        let maxKW: Double

        init(size: CGSize, samples: [ChartSample]) {
            plot = CGRect(x: 39, y: 18, width: max(1, size.width - 76), height: max(1, size.height - 39))
            let peakW = samples.reduce(0.0) { result, sample in
                max(result, sample.reading.chargingW, sample.reading.gridDischargingW, sample.reading.backupLoadW)
            }
            maxKW = peakW <= 2200 ? 2.2 : (peakW / 500).rounded(.up) / 2
        }

        func x(_ fraction: Double) -> CGFloat { plot.minX + plot.width * fraction }
        func powerY(_ kW: Double) -> CGFloat { plot.midY - plot.height / 2 * kW / maxKW }
        func socY(_ percent: Double) -> CGFloat { plot.midY - plot.height / 2 * min(100, max(0, percent)) / 100 }

        func point(_ series: Series, _ sample: ChartSample) -> CGPoint {
            let y = series == .soc ? socY(sample.reading.soc) : powerY(series.powerKW(sample.reading))
            return CGPoint(x: x(sample.dayFraction), y: y)
        }
    }

    var body: some View {
        VStack(spacing: 7) {
            dateSelector
            chart
            legend
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.40), in: RoundedRectangle(cornerRadius: 10))
        .onChange(of: model.selectedDate) { inspected = nil }
        .onChange(of: model.settings.demoModeEnabled) { inspected = nil }
    }

    private var dateSelector: some View {
        HStack(spacing: 10) {
            Button { model.stepDay(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(!model.canStepBack)
                .accessibilityLabel("Previous Day")
                .help("Previous Day")
            Button {
                model.resetToToday()
            } label: {
                Label(HistoryStore.dayKey(for: model.selectedDate), systemImage: "calendar")
                    .font(.caption.monospacedDigit())
            }
            .help("Return to Today")
            .accessibilityHint("Returns to today")
            Button { model.stepDay(1) } label: { Image(systemName: "chevron.right") }
                .disabled(!model.canStepForward)
                .accessibilityLabel("Next Day")
                .help("Next Day")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func makeChartSamples() -> [ChartSample] {
        let calendar = Calendar.autoupdatingCurrent
        return model.selectedDaySamples.map { sample in
            let time = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: sample.timestamp)
            let hourSeconds = Double(time.hour ?? 0) * 3600.0
            let minuteSeconds = Double(time.minute ?? 0) * 60.0
            let wholeSeconds = Double(time.second ?? 0)
            let subSeconds = Double(time.nanosecond ?? 0) / 1_000_000_000.0
            let dayFraction = (hourSeconds + minuteSeconds + wholeSeconds + subSeconds) / 86_400.0
            return ChartSample(reading: sample, dayFraction: dayFraction)
        }
    }

    private func updateInspection(for phase: HoverPhase, samples: [ChartSample], scale: Scale) {
        switch phase {
        case let .active(point):
            guard scale.plot.contains(point) else {
                inspected = nil
                return
            }
            let nearest = samples.min { abs(scale.x($0.dayFraction) - point.x) < abs(scale.x($1.dayFraction) - point.x) }
            if let nearest, abs(scale.x(nearest.dayFraction) - point.x) <= 14 {
                if inspected?.reading.id != nearest.reading.id {
                    inspected = nearest
                }
            } else {
                inspected = nil
            }
        case .ended:
            inspected = nil
        }
    }

    private var chart: some View {
        let samples = makeChartSamples()
        return GeometryReader { geometry in
            let scale = Scale(size: geometry.size, samples: samples)
            ZStack {
                Canvas { context, _ in
                    drawAxes(context, scale: scale)
                    drawSeries(context, scale: scale, samples: samples)
                    strokeLine(context, from: CGPoint(x: scale.plot.minX, y: scale.plot.midY),
                               to: CGPoint(x: scale.plot.maxX, y: scale.plot.midY), opacity: 0.62)
                }
                if samples.isEmpty {
                    Text("No samples for this day")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(5)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                        .position(x: scale.plot.midX, y: scale.plot.midY - 14)
                }
                if let inspected {
                    inspector(inspected, scale: scale)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                updateInspection(for: phase, samples: samples, scale: scale)
            }
        }
        .frame(height: 193)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power and battery state of charge history")
        .accessibilityValue(samples.isEmpty ? "No samples for this day" : "\(samples.count) readings")
    }

    private func drawAxes(_ context: GraphicsContext, scale: Scale) {
        let plot = scale.plot
        let dashed = StrokeStyle(lineWidth: 0.65, dash: [3, 3])
        label("kW", context, at: CGPoint(x: plot.minX - 5, y: 6), anchor: .trailing)
        label("SOC", context, at: CGPoint(x: plot.maxX + 5, y: 6), anchor: .leading)
        for hour in stride(from: 0, through: 24, by: 4) {
            let x = scale.x(Double(hour) / 24)
            strokeLine(context, from: CGPoint(x: x, y: plot.minY), to: CGPoint(x: x, y: plot.maxY),
                       opacity: 0.30, style: dashed)
            label(String(format: "%02d:00", hour), context, at: CGPoint(x: x, y: plot.maxY + 12))
        }
        for tick in -2...2 {
            let value = scale.maxKW * Double(tick) / 2
            let y = scale.powerY(value)
            if tick != 0 {
                strokeLine(context, from: CGPoint(x: plot.minX, y: y), to: CGPoint(x: plot.maxX, y: y),
                           opacity: 0.38, style: dashed)
            }
            let precision = abs(value * 10 - (value * 10).rounded()) < 0.001 ? "%.1f" : "%.2f"
            label(String(format: precision, value), context, at: CGPoint(x: plot.minX - 5, y: y), anchor: .trailing)
        }
        for tick in stride(from: 0, through: 100, by: 20) {
            let y = scale.socY(Double(tick))
            label("\(tick)%", context, at: CGPoint(x: plot.maxX + 5, y: y), anchor: .leading)
            if tick > 0, tick < 100 {
                strokeLine(context, from: CGPoint(x: plot.minX, y: y), to: CGPoint(x: plot.maxX, y: y),
                           opacity: 0.15, style: dashed)
            }
        }
    }

    private func drawSeries(_ context: GraphicsContext, scale: Scale, samples: [ChartSample]) {
        guard let first = samples.first else { return }
        var clipped = context
        clipped.clip(to: Path(scale.plot.insetBy(dx: -1, dy: -1)))
        var segment = [first]
        for sample in samples.dropFirst() {
            if let previous = segment.last,
               sample.reading.timestamp.timeIntervalSince(previous.reading.timestamp) > 600 || sample.dayFraction < previous.dayFraction {
                drawSegment(segment, in: clipped, scale: scale)
                segment = []
            }
            segment.append(sample)
        }
        drawSegment(segment, in: clipped, scale: scale)
    }

    private func drawSegment(_ samples: [ChartSample], in context: GraphicsContext, scale: Scale) {
        for series in Series.allCases where visible.contains(series) {
            let points = samples.map { scale.point(series, $0) }
            guard let first = points.first, let last = points.last else { continue }
            if series != .soc, points.allSatisfy({ $0.y == scale.plot.midY }) { continue }
            if points.count == 1 {
                context.fill(Path(ellipseIn: CGRect(x: first.x - 2, y: first.y - 2, width: 4, height: 4)),
                             with: .color(series.color))
                continue
            }
            var path = Path()
            path.addLines(points)
            if series != .soc {
                var area = path
                let baseline = scale.plot.midY
                area.addLine(to: CGPoint(x: last.x, y: baseline))
                area.addLine(to: CGPoint(x: first.x, y: baseline))
                area.closeSubpath()
                context.fill(area, with: .linearGradient(
                    Gradient(colors: [series.color.opacity(series == .backup ? 0.02 : 0.06),
                                      series.color.opacity(series == .backup ? 0.14 : 0.34)]),
                    startPoint: CGPoint(x: 0, y: baseline),
                    endPoint: CGPoint(x: 0, y: series == .charging ? scale.plot.maxY : scale.plot.minY)
                ))
            }
            context.stroke(path, with: .color(series.color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }

    private func inspector(_ sample: ChartSample, scale: Scale) -> some View {
        let x = scale.x(sample.dayFraction)
        let width = min(128, scale.plot.width)
        let preferredX = x + width + 9 <= scale.plot.maxX ? x + 9 + width / 2 : x - 9 - width / 2
        let centerX = min(scale.plot.maxX - width / 2, max(scale.plot.minX + width / 2, preferredX))
        let reading = sample.reading
        return ZStack {
            Canvas { context, _ in
                strokeLine(context, from: CGPoint(x: x, y: scale.plot.minY),
                           to: CGPoint(x: x, y: scale.plot.maxY), opacity: 0.85)
                for series in Series.allCases where visible.contains(series) {
                    let point = scale.point(series, sample)
                    let dot = Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
                    context.fill(dot, with: .color(series.color))
                    context.stroke(dot, with: .color(Color(nsColor: .controlBackgroundColor)), lineWidth: 1)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(reading.timestamp.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
                    .locale(Locale(identifier: "en_GB"))))
                    .fontWeight(.semibold)
                inspectorValue("SOC", "\(Int(reading.soc.rounded()))%", color: Series.soc.color)
                inspectorValue("Charge", watts(reading.chargingW), color: Series.charging.color)
                inspectorValue("Discharge", watts(reading.gridDischargingW), color: Series.discharging.color)
                inspectorValue("Backup", watts(reading.backupLoadW), color: Series.backup.color)
            }
            .font(.caption2.monospacedDigit())
            .padding(7)
            .frame(width: width)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.secondary.opacity(0.25)) }
            .position(x: centerX, y: scale.plot.minY + 49)
        }
    }

    private func inspectorValue(_ title: String, _ value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 1)
            Text(value)
        }
    }

    private func watts(_ value: Double) -> String { String(format: "%.0f W", value) }

    private var legend: some View {
        HStack(spacing: 5) {
            ForEach(Series.allCases) { series in
                let enabled = visible.contains(series)
                Button {
                    if enabled { visible.remove(series) } else { visible.insert(series) }
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(series.color).frame(width: 6, height: 6)
                        Text(series.rawValue).fixedSize()
                    }
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(enabled ? series.color.opacity(0.17) : Color.clear, in: Capsule())
                    .overlay { Capsule().strokeBorder(.secondary.opacity(0.25)) }
                    .opacity(enabled ? 1 : 0.55)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(enabled ? .isSelected : [])
                .help(enabled ? "Hide \(series.rawValue)" : "Show \(series.rawValue)")
            }
        }
    }

    private func label(_ title: String, _ context: GraphicsContext, at point: CGPoint, anchor: UnitPoint = .center) {
        context.draw(Text(title).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary), at: point, anchor: anchor)
    }

    private func strokeLine(_ context: GraphicsContext, from start: CGPoint, to end: CGPoint, opacity: Double,
                            style: StrokeStyle = StrokeStyle(lineWidth: 1)) {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        context.stroke(path, with: .color(.secondary.opacity(opacity)), style: style)
    }
}
