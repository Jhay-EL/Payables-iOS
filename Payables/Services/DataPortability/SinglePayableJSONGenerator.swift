//
//  SinglePayableJSONGenerator.swift
//  Payables
//
//  Encodes a SinglePayableExportSnapshot into pretty-printed UTF-8 JSON Data.
//

import Foundation

public nonisolated enum SinglePayableJSONGenerator {
    public static func generateJSONData(from snapshot: SinglePayableExportSnapshot) throws -> Data {
        try generateJSONData(from: snapshot.payload)
    }

    public static func generateJSONData(from payload: SinglePayableExportPayload) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(payload)
    }

    public static func generateJSONString(from snapshot: SinglePayableExportSnapshot) throws -> String {
        let data = try generateJSONData(from: snapshot)
        return String(decoding: data, as: UTF8.self)
    }
}
