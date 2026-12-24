//
//  VerticalBarSupport.swift
//  Payables
//
//  iOS 27.1+ iPhone Duo vertical side bar detection and toolbar placement helpers.
//

import SwiftUI
#if os(iOS)
import UIKit

@MainActor
enum PadInterfaceHelper {
    static var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }
}
#endif

extension EnvironmentValues {
    /// True when the system presents a vertical side bar along the leading or trailing edge
    /// (e.g. iPhone Duo folded and unfolded).
    @Entry var hasVerticalSideBar: Bool = false

    /// Which horizontal edge hosts the iPhone Duo vertical side bar (`.leading` or `.trailing`),
    /// or `nil` when no vertical side bar is present.
    @Entry var verticalSideBarEdge: HorizontalEdge? = nil

    /// True inside the left navigation panel of `LockedDualPaneView` (iPhone Duo & iPad)
    /// where the top navigation bar is hidden in favor of an inline scrollable header.
    @Entry var isLockedLeftPane: Bool = false
}

#if os(iOS)
@available(iOS 27.1, *)
private struct VerticalSideBarObserverModifier: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var toolbarVerticalEdge

    func body(content: Content) -> some View {
        content
            .environment(\.hasVerticalSideBar, toolbarVerticalEdge != nil)
            .environment(\.verticalSideBarEdge, toolbarVerticalEdge)
    }
}

/// Computes a balanced, fixed left-pane width for unfolded foldables and iPads so neither
/// the sidebar nor the detail pane is cramped or clipped in landscape or portrait.
enum SplitLayoutMetrics {
    static func lockedSidebarWidth(for containerWidth: CGFloat) -> CGFloat {
        guard containerWidth > 0 else { return 420 }
        let proportional = (containerWidth * 0.46).rounded()
        return min(440, max(310, proportional))
    }
}

/// Locked, non-resizable, non-collapsible 2-pane layout for unfolded iPhone Duo and iPad.
/// Gives exact control over the left pane width (no `UISplitViewController` sidebar width cap
/// or clipping) while keeping the right pane's toolbar wired into the iPhone Duo vertical side bar.
struct LockedDualPaneView<Sidebar: View, Detail: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let detail: () -> Detail

    @State private var containerWidth: CGFloat = 0
    @State private var brandBackdrop = DualPaneBrandBackdropState()

    private var leftPaneWidth: CGFloat {
        SplitLayoutMetrics.lockedSidebarWidth(for: containerWidth)
    }

    var body: some View {
        ZStack {
            // Single unified full-screen backdrop covering both panes, top navigation bars,
            // and the iPhone Duo vertical side bar edge-to-edge with zero seams or gaps.
            AppCanvasBackdropView()
                .ignoresSafeArea()
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { fullFrame in
                    if abs(fullFrame.width - brandBackdrop.canvasFrame.width) > 0.5 ||
                        abs(fullFrame.height - brandBackdrop.canvasFrame.height) > 0.5 ||
                        abs(fullFrame.minX - brandBackdrop.canvasFrame.minX) > 0.5 ||
                        abs(fullFrame.minY - brandBackdrop.canvasFrame.minY) > 0.5 {
                        brandBackdrop.canvasFrame = fullFrame
                    }
                }

            if let displayed = brandBackdrop.displayedBackdrop {
                let progress = brandBackdrop.bleedProgress
                let bloomScale = reduceMotion ? 1.0 : (1.0 + (0.08 * (1.0 - progress)))
                let anchor = UnitPoint(x: brandBackdrop.detailHeroCenterXFraction, y: 0.24)

                PayableBrandBackdropView(
                    primaryColor: Color(hex: displayed.primaryColorHex),
                    companionHexes: displayed.companionHexes,
                    scrollState: brandBackdrop.activeScrollState,
                    heroCenterXFraction: brandBackdrop.detailHeroCenterXFraction,
                    includesBaseCanvas: false
                )
                .scaleEffect(bloomScale, anchor: anchor)
                .opacity(progress)
                .ignoresSafeArea()
            }

            HStack(spacing: 0) {
                NavigationStack {
                    sidebar()
                        .toolbar(.hidden, for: .navigationBar)
                }
                .environment(\.isLockedLeftPane, true)
                .applyLocalToolbarContainerBehavior()
                .frame(width: leftPaneWidth)

                detail()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.dualPaneBrandBackdrop, brandBackdrop)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(newWidth - containerWidth) > 0.5 {
                containerWidth = newWidth
                brandBackdrop.safeContainerWidth = newWidth
                brandBackdrop.leftPaneWidth = SplitLayoutMetrics.lockedSidebarWidth(for: newWidth)
            }
        }
    }
}
#endif

extension View {
    /// Publishes whether the current device/scene provides a vertical side bar into the environment.
    @ViewBuilder
    func observeVerticalSideBar() -> some View {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            modifier(VerticalSideBarObserverModifier())
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Configures a view hosting vertical side bar navigation so tabs stay prioritized on the side.
    @ViewBuilder
    func configureVerticalSideBarNavigation() -> some View {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            self
                .toolbarVerticalBehavior(.automatic)
                .toolbarVerticalCompressionBehavior(.prefersTabBar)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Applies `.navigationSubtitle(_:)` on iPadOS only (leaving iPhone untouched).
    @ViewBuilder
    func padNavigationSubtitle(_ subtitle: String) -> some View {
        #if os(iOS)
        if PadInterfaceHelper.isPad && !subtitle.isEmpty {
            self.navigationSubtitle(subtitle)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Keeps a secondary `NavigationStack`'s navigation bar local so it does not compete
    /// with the detail pane for the iPhone Duo vertical side bar.
    @ViewBuilder
    func applyLocalToolbarContainerBehavior() -> some View {
        #if os(iOS)
        if #available(iOS 27.3, *) {
            self.toolbarContainerBehavior(.local)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

extension ToolbarContent {
    /// Prefers placing this toolbar item in the system vertical side bar when both horizontal
    /// and vertical bars are present (e.g. iPhone Duo unfolded).
    @ToolbarContentBuilder
    func preferVerticalBarAxis() -> some ToolbarContent {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            self.axisBehavior(.verticalPreferred)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// Reusable Add (`+`) control that shows a Menu when category creation is also available,
/// or a direct button otherwise, preferring the iPhone Duo vertical side bar.
struct SideBarAddControl: View {
    var onAddPayable: () -> Void
    var onAddCategory: (() -> Void)? = nil

    var body: some View {
        if let onAddCategory {
            Menu {
                Button {
                    onAddPayable()
                } label: {
                    Label("Add Payable", systemImage: "plus.circle")
                }
                .keyboardShortcut("n", modifiers: .command)

                Button {
                    onAddCategory()
                } label: {
                    Label("Add Category", systemImage: "folder.badge.plus")
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            } label: {
                Label("Add", systemImage: "plus")
            }
            .accessibilityLabel("Add")
        } else {
            Button {
                onAddPayable()
            } label: {
                Label("Add Payable", systemImage: "plus")
            }
            .keyboardShortcut("n", modifiers: .command)
            .accessibilityLabel("Add Payable")
        }
    }
}

/// Tab item descriptor for the custom Liquid Glass vertical tab pill on iPhone Duo.
struct DuoVerticalTabBarItem<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let systemImage: String

    var id: Value { value }
}

/// Custom Liquid Glass vertical navigation pill for iPhone Duo that adopts Apple's native
/// iOS 27 Liquid Glass design language (48pt regular glass pill, 44x56 concentric 2pt selection
/// platter, 22.5pt monochrome SF Symbols, lifted refractive clear-glass loupe on press/drag)
/// while providing generous vertical spacing between icons.
struct DuoVerticalTabBar<Value: Hashable>: View {
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSideBarEdge) private var verticalSideBarEdge

    let items: [DuoVerticalTabBarItem<Value>]
    let selection: Value
    let onSelect: (Value) -> Void

    @State private var isInteracting = false
    @State private var dragCenterY: CGFloat? = nil
    @State private var selectionPulse = 0

    private let pillWidth: CGFloat = 48
    private let itemWidth: CGFloat = 44
    private let itemHeight: CGFloat = 56
    private let itemSpacing: CGFloat = 10
    private let verticalPadding: CGFloat = 2
    private let edgeInset: CGFloat = 24
    private let bottomInset: CGFloat = 24

    private var isLeadingEdge: Bool {
        verticalSideBarEdge == .leading
    }

    private var slotStride: CGFloat {
        itemHeight + itemSpacing
    }

    private var pillHeight: CGFloat {
        guard !items.isEmpty else { return itemHeight + verticalPadding * 2 }
        return verticalPadding * 2
            + CGFloat(items.count) * itemHeight
            + CGFloat(max(0, items.count - 1)) * itemSpacing
    }

    private var selectedIndex: Int {
        items.firstIndex(where: { $0.value == selection }) ?? 0
    }

    private var activeLensTopY: CGFloat {
        if let dragCenterY {
            let minTop = verticalPadding
            let maxTop = max(minTop, pillHeight - verticalPadding - itemHeight)
            let rawTop = dragCenterY - (itemHeight / 2)
            if rawTop < minTop {
                return minTop - (minTop - rawTop) * 0.22
            } else if rawTop > maxTop {
                return maxTop + (rawTop - maxTop) * 0.22
            }
            return rawTop
        }
        return verticalPadding + CGFloat(selectedIndex) * slotStride
    }

    private func itemIndex(for locationY: CGFloat) -> Int {
        guard !items.isEmpty else { return 0 }
        let firstCenter = verticalPadding + (itemHeight / 2)
        let rawIndex = Int(((locationY - firstCenter) / slotStride).rounded())
        return min(max(0, rawIndex), items.count - 1)
    }

    private func triggerSelection(_ value: Value) {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
            onSelect(value)
        }
        selectionPulse += 1
    }

    var body: some View {
        let pill = GlassEffectContainer(spacing: 0) {
            ZStack(alignment: .top) {
                // 1. Resting selection platter (concentric 2pt inset, matches native vertical TabBar)
                if !isInteracting {
                    Capsule()
                        .fill(
                            colorScheme == .dark
                                ? Color.black.opacity(0.68)
                                : Color.white.opacity(0.88)
                        )
                        .frame(width: itemWidth, height: itemHeight)
                        .offset(y: activeLensTopY)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // 2. Crisp monochrome SF Symbols matching native iPhone Duo vertical TabBar sizing
                VStack(spacing: itemSpacing) {
                    ForEach(items) { item in
                        let isSelected = (item.value == selection)
                        Image(systemName: item.systemImage)
                            .font(.system(size: 22.5, weight: .medium))
                            .symbolRenderingMode(.monochrome)
                            .symbolEffect(.bounce.up.byLayer, value: isSelected ? selectionPulse : 0)
                            .foregroundStyle(isSelected ? appearance.effectiveAccentColor : Color.primary)
                            .frame(width: itemWidth, height: itemHeight)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(item.title)
                            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction {
                                triggerSelection(item.value)
                            }
                    }
                }
                .padding(.vertical, verticalPadding)
            }
            .frame(width: pillWidth, height: pillHeight)
            .glassEffect(.regular, in: .capsule)
            .overlay(alignment: .top) {
                // 3. Lifted refractive Liquid Glass loupe lens during press & drag scrubbing
                if isInteracting {
                    Capsule()
                        .fill(.clear)
                        .frame(width: itemWidth, height: itemHeight)
                        .glassEffect(.clear.interactive(), in: .capsule)
                        .scaleEffect(x: 1.18, y: 1.12)
                        .offset(y: activeLensTopY)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard !items.isEmpty else { return }
                        if !isInteracting {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                                isInteracting = true
                            }
                        }

                        let movedEnoughToScrub = abs(value.translation.height) > 4
                        let targetIndex = itemIndex(for: value.location.y)
                        let targetValue = items[targetIndex].value

                        if movedEnoughToScrub {
                            withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.85)) {
                                dragCenterY = value.location.y
                            }
                            if targetValue != selection {
                                triggerSelection(targetValue)
                            }
                        } else {
                            let snappedCenter = verticalPadding + CGFloat(targetIndex) * slotStride + (itemHeight / 2)
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                                dragCenterY = snappedCenter
                            }
                        }
                    }
                    .onEnded { value in
                        guard !items.isEmpty else { return }
                        let targetIndex = itemIndex(for: value.location.y)
                        let targetValue = items[targetIndex].value
                        let wasTap = abs(value.translation.height) <= 4

                        if wasTap || targetValue != selection {
                            triggerSelection(targetValue)
                        }

                        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                            dragCenterY = nil
                            isInteracting = false
                        }
                    }
            )
        }
        .sensoryFeedback(.selection, trigger: selection)

        VStack {
            Spacer(minLength: 0)
            HStack {
                if !isLeadingEdge {
                    Spacer(minLength: 0)
                }
                pill
                    .padding(isLeadingEdge ? .leading : .trailing, edgeInset)
                    .padding(.bottom, bottomInset)
                if isLeadingEdge {
                    Spacer(minLength: 0)
                }
            }
        }
        .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        .ignoresSafeArea(.keyboard)
    }
}
#endif
