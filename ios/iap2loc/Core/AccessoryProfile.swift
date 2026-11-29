import Foundation

struct AccessoryIdentity: Equatable {
    var name: String
    var model: String
    var manufacturer: String
    var serial: String
    var firmware: String
    var hardware: String
}

/// Everything iOS sees as "which accessory is this": the identification strings plus, optionally,
/// the Bluetooth address reported in transport component 17.
struct AccessoryProfile: Equatable {
    var name: String = "iAP2 Loc"
    var model: String = "Loc1,1"
    var manufacturer: String = "carplay-loc"
    var serial: String = "LOC000000001"
    var firmware: String = "0.1.0"
    var hardware: String = "1.0"
    /// Overrides the adapter address in component 17. nil keeps the real one.
    var adapterAddress: String?

    static let standard = AccessoryProfile()

    static func randomAdapterAddress(_ localAdapter: Bytes?) -> String {
        var bytes = Bytes(repeating: 0, count: 6)
        var generator = SystemRandomNumberGenerator()
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255, using: &generator) }
        if let localAdapter, localAdapter.count == 6 {
            for index in 0..<3 { bytes[index] = localAdapter[index] }
        }
        return bytes.hex(separator: ":")
    }

    /// Six bytes from "AA:BB:CC:DD:EE:FF", or nil when unset or malformed.
    static func parseAddress(_ text: String?) -> Bytes? {
        guard let text, !text.isEmpty else { return nil }
        let parts = text.split(whereSeparator: { $0 == ":" || $0 == "-" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard parts.count == 6 else { return nil }
        var bytes = Bytes()
        for part in parts {
            guard let value = UInt8(part, radix: 16) else { return nil }
            bytes.append(value)
        }
        return bytes
    }

    func toIdentity() -> AccessoryIdentity {
        AccessoryIdentity(name: name, model: model, manufacturer: manufacturer,
                          serial: serial, firmware: firmware, hardware: hardware)
    }

    func adapterOverride() -> Bytes? { AccessoryProfile.parseAddress(adapterAddress) }

    func rotate() -> AccessoryProfile {
        var bytes = Bytes(repeating: 0, count: 6)
        var generator = SystemRandomNumberGenerator()
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255, using: &generator) }
        let serial = "LC" + bytes.hex
        var next = self
        next.serial = serial
        next.name = "iAP2 Loc " + String(serial.suffix(4))
        return next
    }

    func sanitized() -> AccessoryProfile {
        var next = self
        next.name = AccessoryProfile.clean(name, AccessoryProfile.standard.name)
        next.model = AccessoryProfile.clean(model, AccessoryProfile.standard.model)
        next.manufacturer = AccessoryProfile.clean(manufacturer, AccessoryProfile.standard.manufacturer)
        next.serial = AccessoryProfile.clean(serial, AccessoryProfile.standard.serial)
        next.firmware = AccessoryProfile.clean(firmware, AccessoryProfile.standard.firmware)
        next.hardware = AccessoryProfile.clean(hardware, AccessoryProfile.standard.hardware)
        return next
    }

    private static func clean(_ value: String, _ fallback: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}

/// Builds the IdentificationInformation (0x1D01) payload of a plain MFi GPS accessory.
///
/// The two lists that matter:
///   parameter 6  messages this accessory sends    -> must contain 0xFFFB LocationInformation
///   parameter 7  messages this accessory receives -> must contain 0xFFFA / 0xFFFC
///   group 22     the Location component declaration, without it iOS never subscribes
/// Which transport component the identification declares. iOS rejects the whole identification
/// (0x1D03) when neither is present, so one of them is mandatory even on a virtual endpoint.
///
/// The iOS app only ever uses `.usb`: it keeps a single virtual endpoint and has no Bluetooth or USB
/// link code. `.bluetooth` stays for byte-parity with the desktop and Android builds, which the
/// golden-vector tests compare against Protocol/Identification.cs.
enum AccessoryTransportComponent: Equatable {
    case bluetooth(Bytes)
    case usb

    var label: String {
        switch self {
        case .bluetooth: return "17 bluetooth"
        case .usb: return "16 usb"
        }
    }
}

enum Identification {
    static let coreSent = [
        0xAA01, // AuthenticationCertificate
        0xAA03, // AuthenticationResponse
        0xFFFB, // LocationInformation
    ]

    static let coreReceived = [
        0xAA00, // RequestAuthenticationCertificate
        0xAA02, // RequestAuthenticationChallengeResponse
        0xAA04, // AuthenticationFailed
        0xAA05, // AuthenticationSucceeded
        0xFFFA, // StartLocationInformation
        0xFFFC, // StopLocationInformation
    ]

    /// Bluetooth component 17, the shape the desktop and Android builds send.
    static func build(_ identity: AccessoryIdentity, bluetoothAdapter: Bytes?) -> Bytes {
        build(identity, component: bluetoothAdapter.map { .bluetooth($0) })
    }

    /// The virtual endpoint's identification, exactly as ios-iap2-virtual-endpoint.md §8 builds it:
    /// only the location messages are declared, parameter 9 is 0, and both mandatory components are
    /// present. Kept apart from `build` so the byte-for-byte parity with Protocol/Identification.cs
    /// (and its golden vectors) stays untouched.
    static func buildVirtual(_ identity: AccessoryIdentity) -> Bytes {
        let parameters = CsmParams()
            .str(0, identity.name)
            .str(1, identity.model)
            .str(2, identity.manufacturer)
            .str(3, identity.serial)
            .str(4, identity.firmware)
            .str(5, identity.hardware)
            .u16List(6, [0xFFFB])              // sends LocationInformation only
            .u16List(7, [0xFFFA, 0xFFFC])      // receives start/stop subscription
            .u8(8, 0)                          // no power source
            .u16(9, 0)                         // draws no current
            .str(12, "en")
            .str(13, "en")

        parameters.group(16) { group in
            _ = group.u16(0, 0)
                .str(1, "Location Transport")
                .void(2)
        }

        parameters.group(22) { group in
            _ = group.u16(0, 0)
                .str(1, "GPS")
                .void(17)   // GGA
                .void(18)   // RMC
        }

        return parameters.bytes()
    }

    static func build(_ identity: AccessoryIdentity, component: AccessoryTransportComponent?) -> Bytes {
        let parameters = CsmParams()
            .str(0, identity.name)
            .str(1, identity.model)
            .str(2, identity.manufacturer)
            .str(3, identity.serial)
            .str(4, identity.firmware)
            .str(5, identity.hardware)
            .u16List(6, coreSent)
            .u16List(7, coreReceived)
            .u8(8, 0) // no USB power source
            .u16(9, 20) // carried over from the working implementations, semantics undocumented
            .str(12, "en")
            .str(13, "en")

        // A transport component is mandatory: omitting it makes iOS reject the whole
        // identification with 0x1D03 (offending: 16 or 17).
        if let component {
            switch component {
            case let .bluetooth(adapter):
                if adapter.count == 6 {
                    parameters.group(17) { group in
                        _ = group.u16(0, 0) // component id
                            .str(1, "blue") // component name
                            .void(2)
                            .param(3, adapter) // local adapter address, raw 6 bytes
                            .str(4, "blue") // transport type
                            .void(5)
                    }
                }

            case .usb:
                parameters.group(16) { group in
                    _ = group.u16(0, 0) // component id
                        .str(1, "usb") // component name
                        .void(2)
                }
            }
        }

        parameters.group(22) { group in
            _ = group.u16(0, 0)
                .str(1, identity.name)
                .void(17)
                .void(18)
        }

        return parameters.bytes()
    }
}
