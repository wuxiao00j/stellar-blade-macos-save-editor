import SwiftUI

struct HeaderView: View {
    let eyebrow: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eyebrow)
                .font(.caption.weight(.black))
                .tracking(1.8)
                .foregroundStyle(.cyan)
            Text(title)
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

struct StatusPill: View {
    let isRunning: Bool

    var body: some View {
        Label(isRunning ? "游戏运行中" : "游戏已退出", systemImage: isRunning ? "record.circle" : "checkmark.circle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(isRunning ? .orange : .green)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background((isRunning ? Color.orange : Color.green).opacity(0.12), in: Capsule())
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title3.bold().monospacedDigit())
            }
            Spacer()
        }
        .padding(16)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.06)))
    }
}

struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .lineLimit(2)
        }
    }
}

struct TrainerItemRow: View {
    let item: EditableTrainerItem
    @Binding var isSelected: Bool
    @Binding var targetValue: String

    var body: some View {
        HStack(spacing: 14) {
            Toggle("", isOn: $isSelected)
                .labelsHidden()
                .disabled(item.currentValue == nil)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(item.definition.title).font(.headline)
                    if item.currentValue == nil {
                        Text("当前存档未持有")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.orange.opacity(0.12), in: Capsule())
                    }
                }
                Text(item.definition.subtitle)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.definition.field.isIncrementing ? "累计" : "当前")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(item.currentValue.map(String.init) ?? "—")
                    .font(.body.bold().monospacedDigit())
            }
            .frame(width: 92, alignment: .trailing)
            Image(systemName: item.definition.field.isIncrementing ? "plus" : "arrow.right")
                .foregroundStyle(.tertiary)
            TextField(item.definition.field.isIncrementing ? "追加" : "目标", text: $targetValue)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospacedDigit())
                .frame(width: 120)
                .disabled(item.currentValue == nil)
                .accessibilityLabel("\(item.definition.title)\(item.definition.field.isIncrementing ? "追加值" : "目标值")")
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

struct WarningBanner: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ErrorBanner: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "xmark.octagon.fill")
            .font(.callout)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct BusyOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.34).ignoresSafeArea()
            ProgressView("正在处理存档…")
                .padding(20)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
