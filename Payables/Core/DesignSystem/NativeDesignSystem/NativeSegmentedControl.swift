//
//  NativeSegmentedControl.swift
//  Payables
//
//  Custom Payables-native segmented control sized and styled to match the app's
//  typography, capsule geometry, adaptive accent color, and Standard / Translucent /
//  Liquid Glass surfaces across iOS, iPadOS, macOS, and visionOS.
//

import SwiftUI

struct NativeSegmentedOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var systemImage: String? = nil
    var accessibilityLabel: String? = nil

    var id: Value { value }
}

struct NativeSegmentedControl<Value: Hashable>: View {
    enum Size {
        case regular
        case compact
    }

    enum Placement {
        /// Nested inside a grouped List/Form row or surface card.
        case embedded
        /// Floating directly over the grouped canvas or Ambient Mesh backdrop.
        case standalone
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appAppearance) private var appearance

    @Namespace private var indicatorNamespace
    #if os(macOS)
    @State private var hoveredValue: Value? = nil
    #endif

    let accessibilityLabel: String
    @Binding var selection: Value
    let options: [NativeSegmentedOption<Value>]
    var size: Size = .regular
    var placement: Placement = .embedded
    var expandsToFill: Bool = true

    init(
        _ accessibilityLabel: String,
        selection: Binding<Value>,
        options: [NativeSegmentedOption<Value>],
        size: Size = .regular,
        placement: Placement = .embedded,
        expandsToFill: Bool = true
    ) {
        self.accessibilityLabel = accessibilityLabel
        self._selection = selection
        self.options = options
        self.size = size
        self.placement = placement
        self.expandsToFill = expandsToFill
    }

    init<Data: RandomAccessCollection>(
        _ accessibilityLabel: String,
        selection: Binding<Value>,
        items: Data,
        title: (Value) -> String,
        systemImage: ((Value) -> String?)? = nil,
        size: Size = .regular,
        placement: Placement = .embedded,
        expandsToFill: Bool = true
    ) where Data.Element == Value {
        self.accessibilityLabel = accessibilityLabel
        self._selection = selection
        self.options = items.map { item in
            NativeSegmentedOption(
                value: item,
                title: title(item),
                systemImage: systemImage?(item)
            )
        }
        self.size = size
        self.placement = placement
        self.expandsToFill = expandsToFill
    }

    // MARK: - Metrics

    private var trackInset: CGFloat {
        #if os(macOS)
        return size == .compact ? 2.5 : 3
        #else
        return size == .compact ? 3.5 : 4
        #endif
    }

    private var segmentMinHeight: CGFloat {
        #if os(macOS)
        return size == .compact ? 26 : 30
        #else
        return size == .compact ? 34 : 38
        #endif
    }

    private var segmentHorizontalPadding: CGFloat {
        #if os(macOS)
        if !expandsToFill { return size == .compact ? 11 : 13 }
        return options.count >= 4 ? 7 : 10
        #else
        if !expandsToFill { return size == .compact ? 12 : 16 }
        if size == .compact { return options.count >= 4 ? 5 : 8 }
        return options.count >= 4 ? 6 : 10
        #endif
    }

    private var segmentVerticalPadding: CGFloat {
        #if os(macOS)
        return size == .compact ? 4 : 5
        #else
        return size == .compact ? 7 : 8
        #endif
    }

    private var minimumScaleFactorValue: CGFloat {
        if size == .compact {
            return options.count >= 4 ? 0.70 : 0.78
        }
        return options.count >= 4 ? 0.76 : 0.80
    }

    private var selectionAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.16)
            : .spring(response: 0.34, dampingFraction: 0.82)
    }

    private func segmentFont(isSelected: Bool) -> Font {
        #if os(macOS)
        let pointSize: CGFloat = size == .compact ? 12.5 : 13.5
        return .system(size: pointSize, weight: isSelected ? .semibold : .medium)
        #else
        switch size {
        case .regular:
            return .callout.weight(isSelected ? .semibold : .medium)
        case .compact:
            return .subheadline.weight(isSelected ? .semibold : .medium)
        }
        #endif
    }

    // MARK: - Body

    var body: some View {
        #if os(macOS)
        Picker(accessibilityLabel, selection: $selection) {
            ForEach(options) { option in
                if let systemImage = option.systemImage, !systemImage.isEmpty {
                    Label(option.title, systemImage: systemImage)
                        .tag(option.value)
                } else {
                    Text(option.title)
                        .tag(option.value)
                }
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(size == .compact ? .small : .regular)
        .frame(maxWidth: expandsToFill ? .infinity : nil)
        .accessibilityLabel(accessibilityLabel)
        #else
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let isSelected = (selection == option.value)
                let nextSelected = (index + 1 < options.count) && (selection == options[index + 1].value)
                let showTrailingDivider = (index < options.count - 1) && !isSelected && !nextSelected

                segmentButton(for: option, isSelected: isSelected)
                    .overlay(alignment: .trailing) {
                        if showTrailingDivider {
                            Capsule()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.10))
                                .frame(width: 1, height: size == .compact ? 14 : 18)
                                .transition(.opacity)
                        }
                    }
            }
        }
        .padding(trackInset)
        .frame(maxWidth: expandsToFill ? .infinity : nil)
        .modifier(SegmentedTrackSurfaceModifier(placement: placement))
        .animation(selectionAnimation, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
        #endif
    }

    // MARK: - Segment Button

    private func segmentButton(for option: NativeSegmentedOption<Value>, isSelected: Bool) -> some View {
        let accent = appearance.effectiveAccentColor

        return Button {
            guard selection != option.value else { return }
            withAnimation(selectionAnimation) {
                selection = option.value
            }
        } label: {
            HStack(spacing: 5) {
                if let systemImage = option.systemImage {
                    Image(systemName: systemImage)
                        .font(segmentFont(isSelected: isSelected))
                }
                Text(option.title)
                    .font(segmentFont(isSelected: isSelected))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(minimumScaleFactorValue)
                    .allowsTightening(true)
            }
            .foregroundStyle(
                isSelected
                    ? accent.contrastingForegroundColor
                    : Color.primary.opacity(colorScheme == .dark ? 0.72 : 0.65)
            )
            .padding(.horizontal, segmentHorizontalPadding)
            .padding(.vertical, segmentVerticalPadding)
            .frame(maxWidth: expandsToFill ? .infinity : nil, minHeight: segmentMinHeight)
            .background {
                if isSelected {
                    activeIndicatorPill(accent: accent)
                        .matchedGeometryEffect(id: "activeSegmentIndicator", in: indicatorNamespace)
                } else {
                    #if os(macOS)
                    if hoveredValue == option.value {
                        Capsule()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.045))
                    }
                    #endif
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                hoveredValue = hovering ? option.value : (hoveredValue == option.value ? nil : hoveredValue)
            }
        }
        #endif
        .accessibilityLabel(option.accessibilityLabel ?? option.title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Active Pill Indicator

    private func activeIndicatorPill(accent: Color) -> some View {
        let isLiquidGlass = !reduceTransparency && appearance.surfaceStyle == .liquidGlass

        return ZStack {
            Capsule()
                .fill(accent.gradient)

            if isLiquidGlass {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.24 : 0.30),
                                Color.white.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
            }
        }
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(
                                isLiquidGlass
                                    ? (colorScheme == .dark ? 0.38 : 0.55)
                                    : (colorScheme == .dark ? 0.26 : 0.38)
                            ),
                            Color.white.opacity(colorScheme == .dark ? 0.06 : 0.08)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: isLiquidGlass ? 0.9 : 0.75
                )
        )
        .shadow(
            color: accent.opacity(colorScheme == .dark ? 0.28 : 0.20),
            radius: 4,
            x: 0,
            y: 1.5
        )
    }
}

// MARK: - Track Surface Styling

private struct SegmentedTrackSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.appAppearance) private var appearance

    let placement: NativeSegmentedControl<Int>.Placement

    init<V: Hashable>(placement: NativeSegmentedControl<V>.Placement) {
        switch placement {
        case .embedded: self.placement = .embedded
        case .standalone: self.placement = .standalone
        }
    }

    func body(content: Content) -> some View {
        switch placement {
        case .standalone:
            standaloneTrack(content)
        case .embedded:
            embeddedTrack(content)
        }
    }

    @ViewBuilder
    private func standaloneTrack(_ content: Content) -> some View {
        if reduceTransparency || appearance.surfaceStyle == .standard {
            content
                .background(
                    Capsule()
                        .fill(Color(nsColorOrUIColor: .secondarySystemGroupedBackground))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08),
                            lineWidth: 0.75
                        )
                )
        } else if appearance.surfaceStyle == .translucentGlass {
            content
                .background(
                    ZStack {
                        Capsule().fill(.regularMaterial)
                        Capsule()
                            .fill(
                                colorScheme == .dark
                                    ? Color.white.opacity(0.03)
                                    : Color.white.opacity(0.32)
                            )
                            .opacity(appearance.useMeshBackdrop ? 0 : 1)
                    }
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            Color.white.opacity(colorScheme == .dark ? 0.15 : 0.58),
                            lineWidth: 0.75
                        )
                )
        } else {
            let tintOverlay = appearance.effectiveAccentColor.opacity(colorScheme == .dark ? 0.12 : 0.07)
            #if os(visionOS)
            content
                .background(Capsule().fill(tintOverlay))
                .glassBackgroundEffect(in: .capsule)
            #else
            content
                .glassEffect(.regular.tint(tintOverlay), in: .capsule)
            #endif
        }
    }

    @ViewBuilder
    private func embeddedTrack(_ content: Content) -> some View {
        let isGlass = !reduceTransparency && appearance.surfaceStyle != .standard
        let fillColor: Color = {
            if colorScheme == .dark {
                return isGlass ? Color.black.opacity(0.24) : Color.black.opacity(0.28)
            } else {
                return isGlass ? Color.black.opacity(0.055) : Color.black.opacity(0.055)
            }
        }()

        let strokeColor: Color = {
            if isGlass {
                return colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55)
            } else {
                return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
            }
        }()

        content
            .background(
                Capsule()
                    .fill(fillColor)
            )
            .overlay(
                Capsule()
                    .strokeBorder(strokeColor, lineWidth: 0.75)
            )
    }
}

