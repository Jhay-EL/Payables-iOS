//
//  DesktopComponents.swift
//  Payables
//

import SwiftUI

// MARK: - macOS Desktop Hover & KPI Components

#if os(macOS)
private struct DesktopHoverHighlightModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape.fill(
                    isHovered
                        ? Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.04)
                        : Color.clear
                )
            )
            .overlay(
                shape.strokeBorder(
                    isHovered
                        ? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
                        : Color.clear,
                    lineWidth: 0.75
                )
            )
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.14)) {
                    isHovered = hovering
                }
            }
    }
}

struct DesktopKPICard: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    let iconName: String
    let tint: Color
    var useAppAccent: Bool = false
    var valueColor: Color = .primary
    var action: (() -> Void)? = nil

    var body: some View {
        Group {
            if let action {
                Button(action: action) {
                    cardBody
                }
                .buttonStyle(.plain)
            } else {
                cardBody
            }
        }
    }

    private var cardBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                NativeIconBadge(
                    systemName: iconName,
                    tint: tint,
                    size: 26,
                    cornerRadius: 6.5,
                    symbolSize: 13,
                    useAppAccent: useAppAccent
                )

                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .appAmountFont(.title2, weight: .bold)
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius, interactive: action != nil)
        .desktopHoverCard(cornerRadius: NativeMetrics.cardCornerRadius)
        .contentShape(RoundedRectangle(cornerRadius: NativeMetrics.cardCornerRadius, style: .continuous))
    }
}

struct DesktopSectionHeader: View {
    let title: String
    var count: Int? = nil
    var trailingActionTitle: String? = nil
    var trailingAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)

            if let count {
                Text("\(count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
            }

            Spacer(minLength: 8)

            if let trailingActionTitle, let trailingAction {
                Button(trailingActionTitle, action: trailingAction)
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderless)
            }
        }
    }
}
#endif

extension View {
    @ViewBuilder
    func desktopHoverCard(cornerRadius: CGFloat = 12) -> some View {
        #if os(macOS)
        modifier(DesktopHoverHighlightModifier(cornerRadius: cornerRadius))
        #else
        self
        #endif
    }
}
