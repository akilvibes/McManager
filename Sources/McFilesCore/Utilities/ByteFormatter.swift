// SPDX-License-Identifier: MIT
import Foundation

/// Unit base used when formatting byte counts and transfer speeds.
public enum ByteUnitStyle: String, Sendable, Codable, Equatable, CaseIterable {
    /// Base-1000 SI units (B, KB, MB, GB, TB, PB) matching macOS Finder defaults.
    case decimal
    /// Base-1024 IEC units (B, KiB, MiB, GiB, TiB, PiB).
    case binary

    var base: Double {
        switch self {
        case .decimal:
            return 1_000
        case .binary:
            return 1_024
        }
    }

    var units: [String] {
        switch self {
        case .decimal:
            return ["B", "KB", "MB", "GB", "TB", "PB", "EB"]
        case .binary:
            return ["B", "KiB", "MiB", "GiB", "TiB", "PiB", "EiB"]
        }
    }
}

/// Locale-consistent formatter for file sizes, transfer speeds, and ETAs.
public enum ByteFormatter {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let maxDisplayableETASeconds: Double = 365 * 86_400

    /// Formats a byte count into a human-readable string (e.g. `"1.5 MB"` or `"1.5 MiB"`).
    public static func format(_ bytes: Int64, style: ByteUnitStyle = .decimal) -> String {
        let sign = bytes < 0 ? "-" : ""
        let magnitude = Double(bytes.magnitude)
        return sign + formatMagnitude(magnitude, style: style)
    }

    /// Formats a transfer throughput in bytes per second (e.g. `"42.5 MB/s"`).
    public static func formatSpeed(_ bytesPerSecond: Double, style: ByteUnitStyle = .decimal) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0 else {
            return "0 B/s"
        }
        if bytesPerSecond < 1 {
            return "< 1 B/s"
        }
        return "\(formatMagnitude(bytesPerSecond, style: style))/s"
    }

    /// Formats estimated remaining transfer time given remaining bytes and bytes/second speed.
    public static func formatETA(remainingBytes: Int64, speed: Double) -> String {
        guard remainingBytes > 0 else { return "0s" }
        guard speed.isFinite, speed > 0 else { return "Calculating…" }

        let seconds = Double(remainingBytes) / speed
        guard seconds.isFinite else { return "Calculating…" }
        if seconds < 1 {
            return "< 1s"
        }
        if seconds > maxDisplayableETASeconds {
            return "> 1y"
        }

        let totalSeconds = Int64(seconds.rounded(.up))
        if totalSeconds < 60 {
            return "\(totalSeconds)s"
        }
        if totalSeconds < 3_600 {
            let minutes = totalSeconds / 60
            let secs = totalSeconds % 60
            return secs > 0 ? "\(minutes)m \(secs)s" : "\(minutes)m"
        }
        if totalSeconds < 86_400 {
            let hours = totalSeconds / 3_600
            let minutes = (totalSeconds % 3_600) / 60
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        let days = totalSeconds / 86_400
        let hours = (totalSeconds % 86_400) / 3_600
        return hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
    }

    private static func formatMagnitude(_ bytes: Double, style: ByteUnitStyle) -> String {
        let base = style.base
        let units = style.units
        guard bytes >= base else {
            return "\(Int64(bytes.rounded())) B"
        }

        var value = bytes
        var unitIndex = 0
        while value >= base && unitIndex < units.count - 1 {
            value /= base
            unitIndex += 1
        }

        var precision = unitIndex >= 3 ? 2 : 1
        var rounded = roundToPlaces(value, places: precision)
        if rounded >= base && unitIndex < units.count - 1 {
            value = rounded / base
            unitIndex += 1
            precision = unitIndex >= 3 ? 2 : 1
            rounded = roundToPlaces(value, places: precision)
        }

        let formatted = String(format: "%.\(precision)f", locale: posixLocale, rounded)
        return "\(stripTrailingZeros(formatted)) \(units[unitIndex])"
    }

    private static func roundToPlaces(_ value: Double, places: Int) -> Double {
        var factor = 1.0
        for _ in 0..<places {
            factor *= 10.0
        }
        return (value * factor).rounded() / factor
    }

    private static func stripTrailingZeros(_ number: String) -> String {
        guard number.contains(".") else { return number }
        var trimmed = number
        while trimmed.hasSuffix("0") {
            trimmed.removeLast()
        }
        if trimmed.hasSuffix(".") {
            trimmed.removeLast()
        }
        return trimmed
    }
}
