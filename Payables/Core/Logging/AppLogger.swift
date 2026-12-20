//
//  AppLogger.swift
//  Payables
//
//  Centralized, privacy-safe OSLog categories for Xcode Console and Console.app debugging.
//  Filter in Xcode Console or Console.app using subsystem `jhay.el.Payables`.
//  Always redact user financial titles, amounts, notes, emails, and credentials with `privacy: .private`.
//

import OSLog

public nonisolated enum AppLogger {
    public static let subsystem = "jhay.el.Payables"

    public static let app = Logger(subsystem: subsystem, category: "app")
    public static let sync = Logger(subsystem: subsystem, category: "sync")
    public static let currency = Logger(subsystem: subsystem, category: "currency")
    public static let emailScanner = Logger(subsystem: subsystem, category: "emailScanner")
    public static let notifications = Logger(subsystem: subsystem, category: "notifications")
    public static let calendar = Logger(subsystem: subsystem, category: "calendar")
    public static let backup = Logger(subsystem: subsystem, category: "backup")
    public static let branding = Logger(subsystem: subsystem, category: "branding")
    public static let ai = Logger(subsystem: subsystem, category: "ai")
    public static let widgets = Logger(subsystem: subsystem, category: "widgets")
    public static let security = Logger(subsystem: subsystem, category: "security")
}
