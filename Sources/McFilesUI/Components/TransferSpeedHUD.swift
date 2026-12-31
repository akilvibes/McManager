// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import McFilesTransfers
import SwiftUI

/// Floating elevated Transfer Speed HUD matching `ux_ref_2_details_transfer_preview.png`:
/// item count + total size, `From → To`, blue progress bar + `%`, live green SwiftUI `Canvas`
/// throughput graph, ETA, and `Pause`/`Resume` + `Cancel` controls.
public struct TransferSpeedHUD: View {
    @Bindable var store: ExplorerStore
    public let job: TransferJobSnapshot

    @Environment(\.colorScheme) private var colorScheme

    public init(store: ExplorerStore, job: TransferJobSnapshot) {
        self.store = store
        self.job = job
    }

    private var hudInfo: TransferHUDInfo? {
        store.transferHUDInfoByID[job.id]
    }

    private var headerTitle: String {
        let verb = job.operation == .move ? "Moving" : "Copying"
        if job.itemsTotal > 1 {
            return "\(verb) \(job.itemsTotal) items (\(ExplorerFormatting.byteCount(job.bytesTotal)))"
        }
        return "\(job.title) (\(ExplorerFormatting.byteCount(job.bytesTotal)))"
    }

    private var percentText: String {
        "\(Int((job.fractionCompleted * 100).rounded()))%"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            // Header row
            HStack(alignment: .top, spacing: ExplorerTokens.spaceSM) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(headerTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        Text("From: \(hudInfo?.sourceLabel ?? "Source")")
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .semibold))
                        Text("To: \(hudInfo?.destinationLabel ?? "Destination")")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text(percentText)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))

                Button {
                    store.isTransferHUDDismissed = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("Hide transfer card (continues in background)")
                .accessibilityLabel("Hide transfer card")
            }

            // Blue linear progress bar
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(job.state == .paused ? ExplorerTokens.warning : store.accentColor)
                        .frame(width: max(4, proxy.size.width * job.fractionCompleted))
                }
            }
            .frame(height: 6)
            .accessibilityElement()
            .accessibilityLabel("Transfer progress")
            .accessibilityValue(percentText)

            // Live green SwiftUI Canvas speed area/line graph
            speedGraphCanvas(samples: hudInfo?.speedSamples ?? [])
                .frame(height: 66)
                .clipShape(RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                        .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
                )

            // ETA + Controls row
            HStack(spacing: ExplorerTokens.spaceSM) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(job.state == .paused ? "Paused" : ExplorerFormatting.etaString(hudInfo?.estimatedSecondsRemaining))
                        .font(.system(size: 11))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    Text("\(job.itemsCompleted)/\(job.itemsTotal) items · \(ExplorerFormatting.byteCount(job.bytesCompleted))")
                        .font(.system(size: 10, design: .monospaced).monospacedDigit())
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.85))
                }

                Spacer()

                if job.state == .running || job.state == .verifying {
                    Button("Pause") {
                        store.pauseTransfer(id: job.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else if job.state == .paused {
                    Button("Resume") {
                        store.resumeTransfer(id: job.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button("Cancel", role: .destructive) {
                    store.cancelTransfer(id: job.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(ExplorerTokens.spaceLG)
        .frame(width: 340)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .fill(ExplorerTokens.elevatedSurface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.14), radius: 18, x: 0, y: 8)
    }

    private func speedGraphCanvas(samples: [Double]) -> some View {
        let green = ExplorerTokens.success
        let gridColor = ExplorerTokens.divider(for: colorScheme).opacity(0.85)
        let currentSpeed = job.speedBytesPerSecond > 0 ? job.speedBytesPerSecond : (samples.last ?? 0)
        let displaySamples = samples

        return ZStack(alignment: .topTrailing) {
            ExplorerTokens.surface(for: colorScheme)

            Canvas { context, size in
                let rows = 3
                let cols = 6
                // Subtle gridlines
                for r in 1..<rows {
                    let y = size.height * CGFloat(r) / CGFloat(rows)
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(path, with: .color(gridColor), lineWidth: 0.6)
                }
                for c in 1..<cols {
                    let x = size.width * CGFloat(c) / CGFloat(cols)
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(path, with: .color(gridColor), lineWidth: 0.6)
                }

                guard !displaySamples.isEmpty else { return }
                let maxVal = max(displaySamples.max() ?? 1, 1) * 1.18
                let stepX: CGFloat = displaySamples.count > 1
                    ? size.width / CGFloat(displaySamples.count - 1)
                    : size.width

                var linePath = Path()
                var areaPath = Path()
                var lastPoint = CGPoint(x: 0, y: size.height)

                for (idx, sample) in displaySamples.enumerated() {
                    let x = displaySamples.count == 1 ? size.width * 0.5 : CGFloat(idx) * stepX
                    let normalized = min(1.0, max(0.05, sample / maxVal))
                    let y = size.height - CGFloat(normalized) * (size.height - 10) - 4
                    let pt = CGPoint(x: x, y: y)
                    if idx == 0 {
                        linePath.move(to: pt)
                        areaPath.move(to: CGPoint(x: pt.x, y: size.height))
                        areaPath.addLine(to: pt)
                    } else {
                        linePath.addLine(to: pt)
                        areaPath.addLine(to: pt)
                    }
                    lastPoint = pt
                }
                areaPath.addLine(to: CGPoint(x: lastPoint.x, y: size.height))
                areaPath.closeSubpath()

                // Area gradient fill
                context.fill(
                    areaPath,
                    with: .linearGradient(
                        Gradient(colors: [green.opacity(0.32), green.opacity(0.08)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )

                // Dashed reference line at current speed
                var refLine = Path()
                refLine.move(to: CGPoint(x: 0, y: lastPoint.y))
                refLine.addLine(to: CGPoint(x: size.width, y: lastPoint.y))
                context.stroke(
                    refLine,
                    with: .color(green.opacity(0.55)),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )

                // Main throughput curve
                context.stroke(linePath, with: .color(green), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                // Current point dot
                let dotRect = CGRect(x: lastPoint.x - 3.5, y: lastPoint.y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: dotRect), with: .color(green))
            }

            // Live speed pill (real bytes/sec only, never fabricated)
            Text(ExplorerFormatting.speed(currentSpeed))
                .font(.system(size: 11, weight: .semibold, design: .monospaced).monospacedDigit())
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(ExplorerTokens.elevatedSurface(for: colorScheme).opacity(0.92))
                )
                .padding(6)
        }
    }
}
#endif
