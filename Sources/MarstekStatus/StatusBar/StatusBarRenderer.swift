import AppKit
import MarstekCore

@MainActor
enum StatusBarRenderer {
    private static let barHeight: CGFloat = 22
    private static let batterySize = NSSize(width: 35, height: 15)
    private static let iconMetricSpacing: CGFloat = 7
    private static let metricSpacing: CGFloat = 9
    private static let labelFont = NSFont.systemFont(ofSize: 7, weight: .medium)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)

    static func update(_ button: NSStatusBarButton, sample: TelemetrySample?, settings: AppSettings, isConfigured: Bool) {
        let configuredSample = isConfigured ? sample : nil
        let presentation = StatusBarPresentation.build(sample: configuredSample, settings: settings, isConfigured: isConfigured)

        if !presentation.metrics.isEmpty {
            button.image = compositeImage(sample: configuredSample, showsBatteryIcon: presentation.showsBatteryIcon,
                                          metrics: presentation.metrics)
            button.imagePosition = .imageOnly
            button.attributedTitle = NSAttributedString(string: "")
        } else {
            if presentation.showsBatteryIcon {
                button.image = batteryImage(configuredSample)
            } else if presentation.usesFallbackIcon {
                button.image = fallbackSymbolImage() ?? batteryImage(configuredSample)
            } else {
                button.image = nil
            }

            let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            if button.image != nil && !presentation.text.isEmpty {
                button.imagePosition = .imageLeading
                button.attributedTitle = NSAttributedString(string: " \(presentation.text)", attributes: [.font: font])
            } else if button.image != nil {
                button.imagePosition = .imageOnly
                button.attributedTitle = NSAttributedString(string: "")
            } else {
                button.imagePosition = .noImage
                button.attributedTitle = NSAttributedString(string: presentation.text, attributes: [.font: font])
            }
        }
        button.setAccessibilityLabel(presentation.accessibilityLabel)
    }

    private static func fallbackSymbolImage() -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let image = NSImage(systemSymbolName: "bolt.batteryblock", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = true
        return image
    }

    private static func compositeImage(sample: TelemetrySample?, showsBatteryIcon: Bool,
                                       metrics: [StatusBarMetric]) -> NSImage {
        let labelAttrsMeasure: [NSAttributedString.Key: Any] = [.font: labelFont]
        let valueAttrsMeasure: [NSAttributedString.Key: Any] = [.font: valueFont]

        let columns: [(metric: StatusBarMetric, width: CGFloat, labelWidth: CGFloat, valueWidth: CGFloat)] = metrics.map { metric in
            let labelWidth = ceil((metric.label as NSString).size(withAttributes: labelAttrsMeasure).width)
            let valueWidth = ceil((metric.value as NSString).size(withAttributes: valueAttrsMeasure).width)
            return (metric, max(labelWidth, valueWidth), labelWidth, valueWidth)
        }

        var totalWidth: CGFloat = 0
        if showsBatteryIcon {
            totalWidth += batterySize.width + iconMetricSpacing
        }
        totalWidth += columns.reduce(0) { $0 + $1.width }
        if columns.count > 1 {
            totalWidth += CGFloat(columns.count - 1) * metricSpacing
        }

        let image = NSImage(size: NSSize(width: ceil(totalWidth), height: barHeight), flipped: false) { _ in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let foreground: NSColor = dark ? .white : .black
            let labelColor = foreground.withAlphaComponent(0.85)
            let labelAttrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: labelColor]
            let valueAttrs: [NSAttributedString.Key: Any] = [.font: valueFont, .foregroundColor: foreground]

            var x: CGFloat = 0
            if showsBatteryIcon {
                let batteryOrigin = NSPoint(x: x, y: (barHeight - batterySize.height) / 2)
                drawBattery(sample, at: batteryOrigin, dark: dark, foreground: foreground)
                x += batterySize.width + iconMetricSpacing
            }

            let labelY: CGFloat = 12.5
            let valueY: CGFloat = 0.5
            for (index, column) in columns.enumerated() {
                let labelX = x + (column.width - column.labelWidth) / 2
                let valueX = x + (column.width - column.valueWidth) / 2
                (column.metric.label as NSString).draw(at: NSPoint(x: labelX, y: labelY), withAttributes: labelAttrs)
                (column.metric.value as NSString).draw(at: NSPoint(x: valueX, y: valueY), withAttributes: valueAttrs)
                x += column.width
                if index < columns.count - 1 { x += metricSpacing }
            }
            return true
        }
        image.isTemplate = false
        image.cacheMode = .never
        return image
    }

    private static func batteryImage(_ sample: TelemetrySample?) -> NSImage {
        let image = NSImage(size: batterySize, flipped: false) { _ in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let foreground: NSColor = dark ? .white : .black
            drawBattery(sample, at: .zero, dark: dark, foreground: foreground)
            return true
        }
        image.isTemplate = false
        image.cacheMode = .never
        return image
    }

    private static func drawBattery(_ sample: TelemetrySample?, at origin: NSPoint, dark: Bool, foreground: NSColor) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = NSAffineTransform()
        transform.translateX(by: origin.x, yBy: origin.y)
        transform.concat()

        let body = NSRect(x: 0.6, y: 0.5, width: 30, height: 14)
        let outline = NSBezierPath(roundedRect: body, xRadius: 3.5, yRadius: 3.5)
        outline.lineWidth = 1
        foreground.setStroke()
        outline.stroke()
        foreground.setFill()
        NSBezierPath(roundedRect: NSRect(x: 32, y: 5, width: 2.2, height: 5), xRadius: 1, yRadius: 1).fill()

        let soc = min(100, max(0, sample?.soc ?? 0))
        let interior = body.insetBy(dx: 1.75, dy: 1.75)
        let fill = NSRect(x: interior.minX, y: interior.minY, width: interior.width * soc / 100, height: interior.height)
        let fillColor: NSColor
        let fillInk: NSColor
        if sample?.flowState == .charging {
            fillColor = NSColor(srgbRed: 48 / 255, green: 209 / 255, blue: 88 / 255, alpha: 1)
            fillInk = .black
        } else if soc <= 15 {
            fillColor = NSColor(srgbRed: 1, green: 69 / 255, blue: 58 / 255, alpha: 1)
            fillInk = .white
        } else if soc <= 25 {
            fillColor = NSColor(srgbRed: 1, green: 159 / 255, blue: 10 / 255, alpha: 1)
            fillInk = .black
        } else {
            fillColor = foreground
            fillInk = dark ? .black : .white
        }
        let interiorShape = NSBezierPath(roundedRect: interior, xRadius: 2, yRadius: 2)
        if fill.width > 0 {
            NSGraphicsContext.saveGraphicsState()
            interiorShape.addClip()
            fillColor.setFill()
            fill.fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        let value = sample == nil ? "--" : "\(Int(soc.rounded()))"
        let font = NSFont.monospacedDigitSystemFont(ofSize: soc.rounded() >= 100 ? 8.5 : 9.5, weight: .bold)
        let label = NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: foreground])
        let size = label.size()
        let position = NSPoint(x: body.midX - size.width / 2, y: body.midY - size.height / 2)
        label.draw(at: position)
        if fill.width > 0 {
            NSGraphicsContext.saveGraphicsState()
            interiorShape.addClip()
            NSBezierPath(rect: fill).addClip()
            NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: fillInk]).draw(at: position)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}
