//
//  MinimalZipWriter.swift
//  Payables
//
//  Zero-dependency pure-Swift PKZIP archive writer powered by Apple's Compression framework
//  (raw RFC 1951 DEFLATE with automatic STORE fallback) and IEEE 802.3 CRC-32.
//  Used to package standards-compliant OOXML Excel (.xlsx) workbooks on iOS and macOS.
//

import Compression
import Foundation

public nonisolated struct ZipArchiveEntry: Sendable {
    public let path: String
    public let data: Data

    public init(path: String, data: Data) {
        self.path = path
        self.data = data
    }

    public init(path: String, utf8String: String) {
        self.path = path
        self.data = Data(utf8String.utf8)
    }
}

public nonisolated enum MinimalZipWriter {
    private static let localFileHeaderSignature: UInt32 = 0x0403_4B50
    private static let centralDirectorySignature: UInt32 = 0x0201_4B50
    private static let endOfCentralDirectorySignature: UInt32 = 0x0605_4B50

    private static let versionMadeBy: UInt16 = 20 // 2.0
    private static let versionNeeded: UInt16 = 20 // 2.0
    private static let utf8FilenameFlag: UInt16 = 0x0800
    private static let methodStore: UInt16 = 0
    private static let methodDeflate: UInt16 = 8

    private struct CentralDirectoryRecord {
        let pathData: Data
        let compressionMethod: UInt16
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let localHeaderOffset: UInt32
        let modTime: UInt16
        let modDate: UInt16
    }

    /// Packages `entries` into a valid PKZIP archive (`Data`).
    public static func buildArchive(entries: [ZipArchiveEntry], timestamp: Date = Date()) -> Data {
        let (dosTime, dosDate) = encodeMSDOSTimestamp(timestamp)
        var archive = Data()
        archive.reserveCapacity(entries.reduce(1024) { $0 + $1.data.count / 2 + 128 })

        var records: [CentralDirectoryRecord] = []
        records.reserveCapacity(entries.count)

        for entry in entries {
            let pathData = Data(entry.path.utf8)
            let uncompressedData = entry.data
            let crc = computeCRC32(uncompressedData)

            let payload: Data
            let method: UInt16
            if !uncompressedData.isEmpty,
               let deflated = rawDeflate(uncompressedData),
               deflated.count < uncompressedData.count {
                payload = deflated
                method = methodDeflate
            } else {
                payload = uncompressedData
                method = methodStore
            }

            let localHeaderOffset = UInt32(archive.count)
            let compressedSize = UInt32(payload.count)
            let uncompressedSize = UInt32(uncompressedData.count)

            // Local File Header (30 bytes + filename)
            archive.appendLE(localFileHeaderSignature)
            archive.appendLE(versionNeeded)
            archive.appendLE(utf8FilenameFlag)
            archive.appendLE(method)
            archive.appendLE(dosTime)
            archive.appendLE(dosDate)
            archive.appendLE(crc)
            archive.appendLE(compressedSize)
            archive.appendLE(uncompressedSize)
            archive.appendLE(UInt16(pathData.count))
            archive.appendLE(UInt16(0)) // Extra field length
            archive.append(pathData)
            archive.append(payload)

            records.append(
                CentralDirectoryRecord(
                    pathData: pathData,
                    compressionMethod: method,
                    crc32: crc,
                    compressedSize: compressedSize,
                    uncompressedSize: uncompressedSize,
                    localHeaderOffset: localHeaderOffset,
                    modTime: dosTime,
                    modDate: dosDate
                )
            )
        }

        let centralDirectoryStart = UInt32(archive.count)

        for record in records {
            // Central Directory File Header (46 bytes + filename)
            archive.appendLE(centralDirectorySignature)
            archive.appendLE(versionMadeBy)
            archive.appendLE(versionNeeded)
            archive.appendLE(utf8FilenameFlag)
            archive.appendLE(record.compressionMethod)
            archive.appendLE(record.modTime)
            archive.appendLE(record.modDate)
            archive.appendLE(record.crc32)
            archive.appendLE(record.compressedSize)
            archive.appendLE(record.uncompressedSize)
            archive.appendLE(UInt16(record.pathData.count))
            archive.appendLE(UInt16(0)) // Extra field length
            archive.appendLE(UInt16(0)) // File comment length
            archive.appendLE(UInt16(0)) // Disk number start
            archive.appendLE(UInt16(0)) // Internal file attributes
            archive.appendLE(UInt32(0)) // External file attributes
            archive.appendLE(record.localHeaderOffset)
            archive.append(record.pathData)
        }

        let centralDirectorySize = UInt32(archive.count) - centralDirectoryStart
        let entryCount = UInt16(records.count)

        // End of Central Directory Record (22 bytes)
        archive.appendLE(endOfCentralDirectorySignature)
        archive.appendLE(UInt16(0)) // Number of this disk
        archive.appendLE(UInt16(0)) // Disk where central directory starts
        archive.appendLE(entryCount)
        archive.appendLE(entryCount)
        archive.appendLE(centralDirectorySize)
        archive.appendLE(centralDirectoryStart)
        archive.appendLE(UInt16(0)) // Archive comment length

        return archive
    }

    // MARK: - Raw RFC 1951 DEFLATE via Apple Compression

    /// Apple's `COMPRESSION_ZLIB` encodes raw RFC 1951 DEFLATE (no zlib header or Adler-32 footer),
    /// matching ZIP compression method 8 directly.
    public static func rawDeflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        let dstCapacity = max(data.count + 128, 512)
        var dstBuffer = [UInt8](repeating: 0, count: dstCapacity)

        let compressedSize: Int = data.withUnsafeBytes { rawSrc in
            guard let srcPtr = rawSrc.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return dstBuffer.withUnsafeMutableBufferPointer { dstPtr in
                guard let base = dstPtr.baseAddress else { return 0 }
                return compression_encode_buffer(
                    base,
                    dstCapacity,
                    srcPtr,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }

        guard compressedSize > 0 else { return nil }
        return Data(dstBuffer.prefix(compressedSize))
    }

    // MARK: - IEEE 802.3 CRC-32

    private static let crc32Table: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                if (c & 1) != 0 {
                    c = 0xEDB8_8320 ^ (c >> 1)
                } else {
                    c >>= 1
                }
            }
            table[i] = c
        }
        return table
    }()

    public static func computeCRC32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crc32Table[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }

    // MARK: - MS-DOS Timestamp

    private static func encodeMSDOSTimestamp(_ date: Date) -> (time: UInt16, date: UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)

        let year = max(1980, min(2107, c.year ?? 2026))
        let month = max(1, min(12, c.month ?? 1))
        let day = max(1, min(31, c.day ?? 1))
        let hour = max(0, min(23, c.hour ?? 0))
        let minute = max(0, min(59, c.minute ?? 0))
        let second = max(0, min(59, c.second ?? 0))

        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    nonisolated mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    nonisolated mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
