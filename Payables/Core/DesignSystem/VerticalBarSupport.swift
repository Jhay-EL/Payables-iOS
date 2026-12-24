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

/// Custom Liquid Glass vertical navigation pill for iPhone Duo that aligns dead-center in the
/// system vertical side bar rail (matching the `+` / `...` toolbar pill) with generous spacing
/// between tab icons.
struct DuoVerticalTabBar<Value: Hashable>: View {
    @Environment(\.appAppearance) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSideBarEdge) private var verticalSideBarEdge

    let items: [DuoVerticalTabBarItem<Value>]
    let selection: Value
    let onSelect: (Value) -> Void

    @Namespace private var selectionNamespace

    private let pillWidth: CGFloat = 48
    private let itemWidth: CGFloat = 40
    private let itemHeight: CGFloat = 48
    private let itemSpacing: CGFloat = 14
    private let verticalPadding: CGFloat = 4
    private let edgeInset: CGFloat = 24
    private let bottomInset: CGFloat = 24

    private var isLeadingEdge: Bool {
        verticalSideBarEdge == .leading
    }

    var body: some View {
        let pill = GlassEffectContainer(spacing: 0) {
            VStack(spacing: itemSpacing) {
                ForEach(items) { item in
                    let isSelected = (item.value == selection)
                    Button {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                            onSelect(item.value)
                        }
                    } label: {
                        ZStack {
                            if isSelected {
                                Capsule()
                                    .fill(
                                        colorScheme == .dark
                                            ? Color.black.opacity(0.34)
                                            : Color.primary.opacity(0.10)
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                Color.white.opacity(colorScheme == .dark ? 0.08 : 0.35),
                                                lineWidth: 0.5
                                            )
                                    )
                                    .matchedGeometryEffect(id: "duoSelectedTabLens", in: selectionNamespace)
                            }

                            Image(systemName: item.systemImage)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(isSelected ? appearance.effectiveAccentColor : Color.primary)
                        }
                        .frame(width: itemWidth, height: itemHeight)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, verticalPadding)
            .frame(width: pillWidth)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .gesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .local)
                .onChanged { value in
                    guard !items.isEmpty else { return }
                    let stride = itemHeight + itemSpacing
                    let adjustedY = value.location.y - verticalPadding
                    let rawIndex = Int((adjustedY / stride).rounded(.down))
                    let clampedIndex = min(max(0, rawIndex), items.count - 1)
                    let target = items[clampedIndex].value
                    if target != selection {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                            onSelect(target)
                        }
                    }
                }
        )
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
