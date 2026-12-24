//
//  LiquidGlassSearchBar.swift
//  Payables
//
//  Reusable iOS 26 Liquid Glass search bar with specular capsule glass,
//  animated clear/dismiss controls, optional prominent glass action button,
//  and a fluid, zero-clipping pull-to-search modifier for scrollable lists.
//

import SwiftUI

struct LiquidGlassSearchBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    @Binding var text: String
    var prompt: String
    var actionTitle: String? = nil
    var actionDisabled: Bool = false
    var isPresented: Bool = true
    var autoFocusOnAppear: Bool = false
    var onClear: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil
    var onSubmit: (() -> Void)? = nil

    @FocusState private var isFocused: Bool

    private var showsDismissControl: Bool {
        actionTitle == nil && (onCancel != nil || isFocused || !text.isEmpty)
    }

    var body: some View {
        Group {
            #if os(macOS)
            macOSSearchRowContent
            #elseif os(visionOS)
            searchRowContent
            #else
            if actionTitle != nil {
                // Static search bar + prominent action button: render without GlassEffectContainer
                // so sheet presentation transitions never trigger glass-morph layout clipping.
                searchRowContent
            } else {
                GlassEffectContainer(spacing: 10) {
                    searchRowContent
                }
            }
            #endif
        }
        .onChange(of: isPresented) { _, presented in
            handlePresentationChange(presented)
        }
        .onAppear {
            if isPresented && autoFocusOnAppear {
                handlePresentationChange(true)
            }
        }
    }

    #if os(macOS)
    private var macOSSearchRowContent: some View {
        let focusColor = appearance.effectiveAccentColor

        return HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField(prompt, text: $text)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .autocorrectionDisabled()
                    .onSubmit {
                        onSubmit?()
                    }

                if !text.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            text = ""
                            onClear?()
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                Capsule(style: .continuous).fill(
                    Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.055)
                )
            )
            .overlay(
                Capsule(style: .continuous).strokeBorder(
                    isFocused
                        ? focusColor.opacity(0.85)
                        : Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.14),
                    lineWidth: isFocused ? 1.5 : 0.75
                )
            )
            .animation(.easeInOut(duration: 0.14), value: isFocused)

            if let actionTitle {
                Button(actionTitle) {
                    isFocused = false
                    onSubmit?()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(actionDisabled)
            }
        }
        .frame(maxWidth: .infinity)
    }
    #endif

    private func handlePresentationChange(_ presented: Bool) {
        if presented {
            guard autoFocusOnAppear else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                if isPresented {
                    isFocused = true
                }
            }
        } else {
            isFocused = false
        }
    }

    private var searchRowContent: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                TextField(prompt, text: $text)
                    .focused($isFocused)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    #endif
                    .autocorrectionDisabled()
                    .onSubmit {
                        onSubmit?()
                    }

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        text = ""
                        onClear?()
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .opacity(text.isEmpty ? 0 : 1)
                .scaleEffect(text.isEmpty ? 0.75 : 1)
                .allowsHitTesting(!text.isEmpty)
                .accessibilityHidden(text.isEmpty)
                .animation(.easeInOut(duration: 0.18), value: text.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .modifier(LiquidGlassCapsuleModifier())

            if let actionTitle {
                Button {
                    isFocused = false
                    onSubmit?()
                } label: {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                #if os(visionOS)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                #else
                .buttonStyle(.glassProminent)
                #endif
                .fixedSize(horizontal: true, vertical: false)
                .disabled(actionDisabled)
            } else if showsDismissControl {
                Button {
                    isFocused = false
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                        text = ""
                        onClear?()
                        onCancel?()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .rotationEffect(.degrees(isPresented ? 0 : -90))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .modifier(LiquidGlassCircleModifier())
                .accessibilityLabel("Cancel search")
                .transition(.scale(scale: 0.72).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(actionTitle == nil ? .spring(response: 0.34, dampingFraction: 0.84) : nil, value: showsDismissControl)
    }
}

// MARK: - Pull-to-Search Modifier (Fluid, Zero-Clipping Liquid Glass Overlay)

private struct LiquidGlassPullToSearchModifier: ViewModifier {
    @Binding var text: String
    let prompt: String
    let collapsedTopMargin: CGFloat

    @State private var isSearchPresented = false
    @State private var isUserDragging = false

    private let fluidSpring = Animation.spring(response: 0.42, dampingFraction: 0.84)

    private var isVisible: Bool {
        isSearchPresented || !text.isEmpty
    }

    func body(content: Content) -> some View {
        content
            .contentMargins(.top, isVisible ? collapsedTopMargin + 56 : collapsedTopMargin, for: .scrollContent)
            .onScrollPhaseChange { _, newPhase in
                isUserDragging = (newPhase == .interacting)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                guard isUserDragging else { return }
                if !isVisible && offset < -40 {
                    withAnimation(fluidSpring) {
                        isSearchPresented = true
                    }
                } else if isSearchPresented && text.isEmpty && offset > 48 {
                    withAnimation(fluidSpring) {
                        isSearchPresented = false
                    }
                }
            }
            .overlay(alignment: .top) {
                LiquidGlassSearchBar(
                    text: $text,
                    prompt: prompt,
                    isPresented: isVisible,
                    autoFocusOnAppear: true,
                    onCancel: {
                        isSearchPresented = false
                    }
                )
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .scaleEffect(isVisible ? 1 : 0.88, anchor: .top)
                .offset(y: isVisible ? 0 : -18)
                .blur(radius: isVisible ? 0 : 4)
                .opacity(isVisible ? 1 : 0)
                .allowsHitTesting(isVisible)
                .accessibilityHidden(!isVisible)
                .zIndex(1)
            }
            .animation(fluidSpring, value: isVisible)
    }
}

extension View {
    func liquidGlassPullToSearch(
        text: Binding<String>,
        prompt: String,
        collapsedTopMargin: CGFloat = 16
    ) -> some View {
        modifier(
            LiquidGlassPullToSearchModifier(
                text: text,
                prompt: prompt,
                collapsedTopMargin: collapsedTopMargin
            )
        )
    }

    @ViewBuilder
    func adaptiveSearchable(
        text: Binding<String>,
        prompt: String,
        collapsedTopMargin: CGFloat = 16
    ) -> some View {
        #if os(macOS)
        self.searchable(text: text, placement: .toolbar, prompt: prompt)
        #elseif os(iOS)
        if PadInterfaceHelper.isPad {
            self.searchable(text: text, placement: .toolbar, prompt: prompt)
        } else {
            self.liquidGlassPullToSearch(
                text: text,
                prompt: prompt,
                collapsedTopMargin: collapsedTopMargin
            )
        }
        #else
        self.liquidGlassPullToSearch(
            text: text,
            prompt: prompt,
            collapsedTopMargin: collapsedTopMargin
        )
        #endif
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(visionOS)
        content
            .glassBackgroundEffect(in: .capsule)
        #else
        content
            .glassEffect(.regular.interactive(), in: .capsule)
        #endif
    }
}

private struct LiquidGlassCircleModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(visionOS)
        content
            .glassBackgroundEffect(in: .circle)
        #else
        content
            .glassEffect(.regular.interactive(), in: .circle)
        #endif
    }
}
