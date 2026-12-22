//
//  WatchDeepLink.swift
//  PayablesWatchShared
//
//  Deep link routing for tapping Apple Watch complications and Smart Stack widgets.
//

import Foundation

public nonisolated enum WatchDeepLink: Equatable, Hashable, Sendable {
    case dashboard
    case scope(WatchScope)
    case payable(id: UUID)

    public var url: URL {
        switch self {
        case .dashboard:
            return URL(string: "\(WatchSyncConstants.urlScheme)://dashboard")!
        case .scope(let scope):
            return URL(string: "\(WatchSyncConstants.urlScheme)://scope/\(scope.rawValue)")!
        case .payable(let id):
            return URL(string: "\(WatchSyncConstants.urlScheme)://payable/\(id.uuidString)")!
        }
    }

    public static func parse(_ url: URL) -> WatchDeepLink? {
        guard url.scheme?.lowercased() == WatchSyncConstants.urlScheme else { return nil }
        let host = url.host()?.lowercased() ?? ""
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }

        switch host {
        case "dashboard":
            return .dashboard
        case "scope":
            if let raw = segments.first?.lowercased(), let scope = WatchScope(rawValue: raw) {
                return .scope(scope)
            }
            return .dashboard
        case "payable":
            if let first = segments.first, let uuid = UUID(uuidString: first) {
                return .payable(id: uuid)
            }
            return .dashboard
        default:
            return nil
        }
    }
}
