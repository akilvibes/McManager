// SPDX-License-Identifier: MIT
#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation

/// Supported integrity checksum algorithms for transfers and manual verification.
public enum ChecksumAlgorithm: String, Sendable, Codable, Equatable, CaseIterable {
    case crc32 = "CRC-32"
    case md5 = "MD5"
    case sha1 = "SHA-1"
    case sha256 = "SHA-256"
}

/// Errors thrown during streaming checksum computation.
public enum ChecksumError: LocalizedError, Sendable, Equatable {
    case unavailableAlgorithm(ChecksumAlgorithm)
    case fileNotFound(URL)
    case readFailed(URL, String)

    public var errorDescription: String? {
        switch self {
        case .unavailableAlgorithm(let algorithm):
            return "\(algorithm.rawValue) is unavailable on this platform without CryptoKit"
        case .fileNotFound(let url):
            return "File not found for checksum: \(url.path)"
        case .readFailed(let url, let message):
            return "Failed reading \(url.lastPathComponent) for checksum: \(message)"
        }
    }
}

/// Pure-Swift IEEE 802.3 CRC-32 streaming hasher (zero external dependencies, works everywhere).
public struct CRC32Hasher: Sendable {
    private static let lookupTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for index in 0..<256 {
            var value = UInt32(index)
            for _ in 0..<8 {
                if (value & 1) != 0 {
                    value = 0xEDB8_8320 ^ (value >> 1)
                } else {
                    value >>= 1
                }
            }
            table[index] = value
        }
        return table
    }()

    private var state: UInt32 = 0xFFFF_FFFF

    public init() {}

    public mutating func update(with data: Data) {
        data.withUnsafeBytes { buffer in
            update(with: buffer)
        }
    }

    public mutating func update(with bytes: UnsafeRawBufferPointer) {
        var crc = state
        for byte in bytes {
            let tableIndex = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = Self.lookupTable[tableIndex] ^ (crc >> 8)
        }
        state = crc
    }

    public func finalize() -> UInt32 {
        state ^ 0xFFFF_FFFF
    }

    public func finalizeHex() -> String {
        let value = finalize()
        let bytes: [UInt8] = [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ]
        return HexEncoder.encode(bytes)
    }
}

/// Incremental streaming hasher shared by `ChecksumService` and `TransferEngine`.
public struct StreamingHasher: Sendable {
    private enum Storage: Sendable {
        case crc32(CRC32Hasher)
        #if canImport(CryptoKit)
        case md5(Insecure.MD5)
        case sha1(Insecure.SHA1)
        case sha256(SHA256)
        #endif
    }

    public let algorithm: ChecksumAlgorithm
    private var storage: Storage

    public init(algorithm: ChecksumAlgorithm) throws {
        self.algorithm = algorithm
        switch algorithm {
        case .crc32:
            self.storage = .crc32(CRC32Hasher())
        case .md5:
            #if canImport(CryptoKit)
            self.storage = .md5(Insecure.MD5())
            #else
            throw ChecksumError.unavailableAlgorithm(.md5)
            #endif
        case .sha1:
            #if canImport(CryptoKit)
            self.storage = .sha1(Insecure.SHA1())
            #else
            throw ChecksumError.unavailableAlgorithm(.sha1)
            #endif
        case .sha256:
            #if canImport(CryptoKit)
            self.storage = .sha256(SHA256())
            #else
            throw ChecksumError.unavailableAlgorithm(.sha256)
            #endif
        }
    }

    public mutating func update(with data: Data) {
        switch storage {
        case .crc32(var hasher):
            hasher.update(with: data)
            storage = .crc32(hasher)
        #if canImport(CryptoKit)
        case .md5(var hasher):
            hasher.update(data: data)
            storage = .md5(hasher)
        case .sha1(var hasher):
            hasher.update(data: data)
            storage = .sha1(hasher)
        case .sha256(var hasher):
            hasher.update(data: data)
            storage = .sha256(hasher)
        #endif
        }
    }

    public func finalizeHex() -> String {
        switch storage {
        case .crc32(let hasher):
            return hasher.finalizeHex()
        #if canImport(CryptoKit)
        case .md5(let hasher):
            return HexEncoder.encode(hasher.finalize())
        case .sha1(let hasher):
            return HexEncoder.encode(hasher.finalize())
        case .sha256(let hasher):
            return HexEncoder.encode(hasher.finalize())
        #endif
        }
    }
}

/// Async streaming file checksum service supporting IEEE CRC-32 everywhere plus CryptoKit digests.
public enum ChecksumService {
    public static let defaultChunkSize = 1_048_576

    /// Computes a lowercase hexadecimal digest for an in-memory `Data` value.
    public static func digest(of data: Data, algorithm: ChecksumAlgorithm) throws -> String {
        var hasher = try StreamingHasher(algorithm: algorithm)
        hasher.update(with: data)
        return hasher.finalizeHex()
    }

    /// Streams a file from disk in fixed-size chunks and returns its lowercase hexadecimal digest.
    public static func digest(
        ofFileAt url: URL,
        algorithm: ChecksumAlgorithm,
        chunkSize: Int = defaultChunkSize,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> String {
        let fileManager = FileManager()
        guard fileManager.fileExists(atPath: url.path) else {
            throw ChecksumError.fileNotFound(url)
        }
        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        let totalBytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let effectiveChunkSize = max(4_096, chunkSize)

        var hasher = try StreamingHasher(algorithm: algorithm)
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw ChecksumError.readFailed(url, error.localizedDescription)
        }
        defer { try? handle.close() }

        var bytesRead: Int64 = 0
        while true {
            try Task.checkCancellation()
            let chunk: Data?
            do {
                chunk = try handle.read(upToCount: effectiveChunkSize)
            } catch {
                throw ChecksumError.readFailed(url, error.localizedDescription)
            }
            guard let data = chunk, !data.isEmpty else {
                break
            }
            hasher.update(with: data)
            bytesRead += Int64(data.count)
            progress?(bytesRead, totalBytes)
        }
        return hasher.finalizeHex()
    }

    /// Returns `true` when the file's computed digest matches `expectedDigest` (case-insensitive).
    public static func verify(
        fileAt url: URL,
        matches expectedDigest: String,
        algorithm: ChecksumAlgorithm,
        chunkSize: Int = defaultChunkSize
    ) async throws -> Bool {
        let actual = try await digest(ofFileAt: url, algorithm: algorithm, chunkSize: chunkSize)
        let expected = expectedDigest.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return actual == expected
    }

    /// Returns `true` when two files produce identical digests for the specified algorithm.
    public static func filesMatch(
        sourceURL: URL,
        destinationURL: URL,
        algorithm: ChecksumAlgorithm = .sha256,
        chunkSize: Int = defaultChunkSize
    ) async throws -> Bool {
        let sourceDigest = try await digest(ofFileAt: sourceURL, algorithm: algorithm, chunkSize: chunkSize)
        let destDigest = try await digest(ofFileAt: destinationURL, algorithm: algorithm, chunkSize: chunkSize)
        return sourceDigest == destDigest
    }
}

private enum HexEncoder {
    private static let digits: [UInt8] = Array("0123456789abcdef".utf8)

    static func encode<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        var output: [UInt8] = []
        for byte in bytes {
            output.append(digits[Int(byte >> 4)])
            output.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: output, as: UTF8.self)
    }
}
