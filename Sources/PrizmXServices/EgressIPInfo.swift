import Foundation

/// On-demand external IP and geolocation snapshot (shared across macOS, iOS, and Premium UI).
public struct EgressIPInfo: Equatable, Sendable {
    public var address: String
    public var city: String?
    public var region: String?
    public var country: String?
    public var countryCode: String?
    public var org: String?
    public var latitude: Double?
    public var longitude: Double?
    public var fetchedAt: Date

    public init(
        address: String,
        city: String? = nil,
        region: String? = nil,
        country: String? = nil,
        countryCode: String? = nil,
        org: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        fetchedAt: Date = Date()
    ) {
        self.address = address
        self.city = city
        self.region = region
        self.country = country
        self.countryCode = countryCode
        self.org = org
        self.latitude = latitude
        self.longitude = longitude
        self.fetchedAt = fetchedAt
    }

    /// Regional-indicator pair for `countryCode` (`US` → 🇺🇸). Nil if unknown.
    public var flagEmoji: String? { CountryFlag.emoji(for: countryCode) }

    public var shortLocation: String {
        let cityTrimmed = city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let codeTrimmed = countryCode?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        let countryTrimmed = country?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts: [String]
        if !cityTrimmed.isEmpty, !codeTrimmed.isEmpty,
           cityTrimmed.caseInsensitiveCompare(countryTrimmed) != .orderedSame
        {
            parts = [cityTrimmed, codeTrimmed]
        } else if !cityTrimmed.isEmpty {
            parts = [cityTrimmed]
        } else if !countryTrimmed.isEmpty {
            parts = [countryTrimmed]
        } else {
            parts = []
        }
        let text = parts.joined(separator: ", ")
        if let flag = flagEmoji, !text.isEmpty {
            return "\(flag) \(text)"
        }
        return text.isEmpty ? "Unknown" : text
    }

    public var locationSummary: String {
        let parts = [city, region, country]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var deduped: [String] = []
        for part in parts where !deduped.contains(part) {
            deduped.append(part)
        }
        return deduped.isEmpty ? "Unknown Location" : deduped.joined(separator: ", ")
    }
}

public enum CountryFlag {
    public static func emoji(for code: String?) -> String? {
        guard let code else { return nil }
        let letters = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard letters.count == 2,
              letters.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.uppercaseLetters.contains($0) })
        else { return nil }
        let regionalA: UInt32 = 0x1F1E6
        var flag = ""
        for scalar in letters.unicodeScalars {
            guard let tile = Unicode.Scalar(regionalA + (scalar.value - 65)) else { return nil }
            flag.unicodeScalars.append(tile)
        }
        return flag
    }
}
