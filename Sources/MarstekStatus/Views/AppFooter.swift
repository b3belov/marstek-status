import AppKit
import SwiftUI

struct AppFooter: View {
    let updates: ReleaseUpdates

    var body: some View {
        HStack(spacing: 12) {
            Text(updates.installedVersion.map { "v\($0)" } ?? "Dev")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Link(destination: ReleaseUpdates.repositoryURL) {
                HStack(spacing: 4) {
                    GitHubIcon()
                        .frame(width: 13, height: 13)
                        .accessibilityHidden(true)
                    Text("GitHub").font(.caption)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Open b3belov/marstek-status on GitHub")
            Spacer()
            if let release = updates.availableRelease {
                Link(destination: ReleaseUpdates.pageURL(for: release.tag)) {
                    Label("v\(release.version) available", systemImage: "arrow.up.circle")
                        .font(.caption.weight(.medium))
                }
                .help("Open the release on GitHub")
            }
            Button("Quit", role: .destructive) { NSApp.terminate(nil) }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
    }
}

// GitHub Octicons mark-github-16, Copyright (c) 2026 GitHub Inc., MIT.
// https://github.com/primer/octicons/blob/main/LICENSE
private struct GitHubIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let scale = size / 16
        let origin = CGPoint(x: rect.midX - size / 2, y: rect.midY - size / 2)
        var path = Path()

        func point(_ coordinates: (CGFloat, CGFloat)) -> CGPoint {
            CGPoint(x: origin.x + coordinates.0 * scale, y: origin.y + coordinates.1 * scale)
        }

        func curve(to end: (CGFloat, CGFloat), control1: (CGFloat, CGFloat), control2: (CGFloat, CGFloat)) {
            path.addCurve(to: point(end), control1: point(control1), control2: point(control2))
        }

        path.move(to: point((6.766, 11.328)))
        curve(to: (3.25, 7.672), control1: (4.703, 11.078), control2: (3.25, 9.594))
        curve(to: (4, 5.484), control1: (3.25, 6.891), control2: (3.531, 6.047))
        curve(to: (4.063, 3.422), control1: (3.797, 4.969), control2: (3.828, 3.875))
        curve(to: (6.031, 4.125), control1: (4.688, 3.344), control2: (5.531, 3.672))
        curve(to: (8.016, 3.844), control1: (6.625, 3.938), control2: (7.25, 3.844))
        curve(to: (9.969, 4.109), control1: (8.781, 3.844), control2: (9.406, 3.938))
        curve(to: (11.938, 3.422), control1: (10.453, 3.672), control2: (11.313, 3.344))
        curve(to: (11.984, 5.469), control1: (12.156, 3.844), control2: (12.188, 4.937))
        curve(to: (12.75, 7.672), control1: (12.484, 6.062), control2: (12.75, 6.859))
        curve(to: (9.203, 11.312), control1: (12.75, 9.594), control2: (11.297, 11.047))
        curve(to: (10.093, 13.266), control1: (9.734, 11.656), control2: (10.093, 12.406))
        path.addLine(to: point((10.093, 14.891)))
        curve(to: (10.953, 15.438), control1: (10.093, 15.359), control2: (10.484, 15.625))
        curve(to: (16, 8.03), control1: (13.781, 14.359), control2: (16, 11.53))
        curve(to: (7.984, 0), control1: (16, 3.61), control2: (12.406, 0))
        curve(to: (0, 8.031), control1: (3.563, 0), control2: (0, 3.61))
        curve(to: (5.172, 15.453), control1: (-0.009, 11.347), control2: (2.058, 14.314))
        curve(to: (6, 14.906), control1: (5.594, 15.609), control2: (6, 15.328))
        path.addLine(to: point((6, 13.656)))
        curve(to: (5.25, 13.812), control1: (5.781, 13.75), control2: (5.5, 13.812))
        curve(to: (3.172, 12.203), control1: (4.219, 13.812), control2: (3.61, 13.25))
        curve(to: (2.453, 11.484), control1: (3, 11.781), control2: (2.812, 11.531))
        curve(to: (2.203, 11.297), control1: (2.266, 11.469), control2: (2.203, 11.391))
        curve(to: (2.828, 10.969), control1: (2.203, 11.109), control2: (2.516, 10.969))
        curve(to: (4.078, 11.829), control1: (3.281, 10.969), control2: (3.672, 11.25))
        curve(to: (5.109, 12.484), control1: (4.391, 12.281), control2: (4.718, 12.484))
        curve(to: (6.109, 11.984), control1: (5.5, 12.484), control2: (5.75, 12.344))
        curve(to: (6.766, 11.328), control1: (6.375, 11.719), control2: (6.579, 11.484))
        path.closeSubpath()
        return path
    }
}
