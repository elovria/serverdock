import SwiftUI

enum BWFormat {
    static let percentage: FloatingPointFormatStyle<Double>.Percent = .percent.precision(.fractionLength(0))
    static let compactDate: Date.FormatStyle = .dateTime.month(.abbreviated).day().hour().minute()

    static func duration(_ interval: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = interval >= 86_400 ? [.day, .hour] : [.hour, .minute]
        formatter.maximumUnitCount = 2
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: interval)
            ?? String(format: NSLocalizedString("%lld minutes", comment: "Duration fallback"), Int64(interval / 60))
    }
}

extension View {
    func monitorPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return self
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.08), lineWidth: 1))
    }
}

struct UsageBar: View {
    let value: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(tint.opacity(0.14))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: proxy.size.width * min(max(value, 0), 1))
                }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

struct GaugeMetric: View {
    let title: LocalizedStringKey
    let value: Double
    let detail: LocalizedStringKey
    let tint: Color
    var symbol: String = "cpu"

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
                Text(title).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                Text(value, format: BWFormat.percentage)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
            }
            UsageBar(value: value, tint: tint)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.83)
                .help(Text(detail))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

struct EmptySelectionView: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "server.rack")
        } description: {
            Text(message)
        } actions: {
            Button("Add Server", action: action)
                .buttonStyle(.borderedProminent)
        }
    }
}

/// Offers a new version in the sidebar and the menu bar window.
struct UpdateReminder: View {
    @EnvironmentObject private var updater: SoftwareUpdater
    let release: ReleaseInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("Update Available")
                    .font(.callout.weight(.semibold))
                Spacer(minLength: 0)
                if !updater.status.isBusy {
                    Button {
                        updater.dismissReminder()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Later")
                }
            }
            HStack(spacing: 4) {
                Text(verbatim: release.version)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Link("Release Notes", destination: release.pageURL)
            }
            .font(.caption)
            switch updater.status {
            case .downloading:
                progress("Downloading…")
            case .installing:
                progress("Installing…")
            default:
                Button {
                    updater.install()
                } label: {
                    Text("Update Now")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
            }
            if let message = updater.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
                    .help(message)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func progress(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(title).font(.caption)
        }
    }
}

struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .textSelection(.enabled)
            Spacer()
            Button("Dismiss", action: dismiss)
                .buttonStyle(.plain)
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
