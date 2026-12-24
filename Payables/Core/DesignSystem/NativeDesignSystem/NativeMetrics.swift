//
//  NativeMetrics.swift
//  Payables
//

import SwiftUI

enum NativeMetrics {
    static let rowIconSize: CGFloat = 29
    static let rowIconCornerRadius: CGFloat = 7
    static let rowIconSymbolSize: CGFloat = 15
    static let macSidebarIconSize: CGFloat = 24
    static let macSidebarIconCornerRadius: CGFloat = 6
    static let macSidebarIconSymbolSize: CGFloat = 12
    static let macSidebarIconToLabelSpacing: CGFloat = 10
    static let payableRowIconSize: CGFloat = 38
    static let payableRowIconCornerRadius: CGFloat = 9.5
    static let featureRowIconSize: CGFloat = 40
    static let featureRowIconCornerRadius: CGFloat = 10
    static let featureRowIconSymbolSize: CGFloat = 19
    static let heroIconSize: CGFloat = 60
    static let heroIconCornerRadius: CGFloat = 14
    static let iconToLabelSpacing: CGFloat = 12
    static let featureRowIconToLabelSpacing: CGFloat = 14
    static let labelVerticalSpacing: CGFloat = 2
    static let featureRowLabelVerticalSpacing: CGFloat = 3

    #if os(iOS)
    static let cardCornerRadius: CGFloat = 26
    static let listRowHorizontalInset: CGFloat = 20
    static let listRowVerticalInsetComfortable: CGFloat = 12
    static let listRowVerticalInsetCompact: CGFloat = 7
    #else
    static let cardCornerRadius: CGFloat = 16
    static let listRowHorizontalInset: CGFloat = 16
    static let listRowVerticalInsetComfortable: CGFloat = 10
    static let listRowVerticalInsetCompact: CGFloat = 6
    #endif
}
