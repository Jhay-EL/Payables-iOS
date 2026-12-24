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
#endif
