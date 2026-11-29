import Foundation
import Security

struct CertificateInfo {
    var summary: String
    var subject: String
    var issuer: String
    var notBefore: Date?
    var notAfter: Date?
    var serial: String

    func isValid(at date: Date = Date()) -> Bool {
        if let notBefore, date < notBefore { return false }
        if let notAfter, date > notAfter { return false }
        return true
    }
}

struct IdentityReport {
    var keyBits: Int
    var certificates: [CertificateInfo]
    /// nil when no certificate carried an EC public key to test against.
    var keyMatchesCertificate: Bool?
}

/// The inspect-identity command, as a library: what the key is, which certificates the chain
/// holds and whether the private key belongs to one of them.
enum IdentityInspector {
    static func isPrivateKey(_ bytes: Bytes) -> Bool {
        (try? MfiSigner.importKey(bytes)) != nil
    }

    /// Every certificate in a PKCS#7 container, in the order the container lists them.
    static func parseCertificates(_ bytes: Bytes) -> [SecCertificate] {
        let der = pemBody(bytes) ?? bytes
        var raws: [Bytes] = []
        collectCertificates(der, depth: 0, into: &raws)
        return raws.compactMap { SecCertificateCreateWithData(nil, Data($0) as CFData) }
    }

    static func inspect(pk8: Bytes, p7b: Bytes) throws -> IdentityReport {
        let signer = try MfiSigner.fromMaterial(pk8: pk8, certificate: p7b)
        let certificates = parseCertificates(p7b)
        if certificates.isEmpty {
            throw MfiError.importFailed("certificate.p7b 中没有可解析的证书")
        }

        var probe = Bytes(repeating: 0, count: 32)
        var generator = SystemRandomNumberGenerator()
        for index in probe.indices { probe[index] = UInt8.random(in: 0...255, using: &generator) }
        let signature = try signer.signDigestDER(probe)

        var tested = false
        var matched = false
        for certificate in certificates {
            guard let publicKey = SecCertificateCopyKey(certificate) else { continue }
            guard SecKeyGetBlockSize(publicKey) == 32 else { continue }
            tested = true
            var error: Unmanaged<CFError>?
            let valid = SecKeyVerifySignature(
                publicKey,
                .ecdsaSignatureDigestX962SHA256,
                Data(probe) as CFData,
                Data(signature) as CFData,
                &error
            )
            if valid {
                matched = true
                break
            }
        }

        let infos = certificates.map { certificate -> CertificateInfo in
            let summary = subjectSummary(certificate)
            return CertificateInfo(
                summary: summary,
                subject: name(certificate, kSecOIDX509V1SubjectName) ?? summary,
                issuer: name(certificate, kSecOIDX509V1IssuerName) ?? "",
                notBefore: date(certificate, kSecOIDX509V1ValidityNotBefore),
                notAfter: date(certificate, kSecOIDX509V1ValidityNotAfter),
                serial: text(certificate, kSecOIDX509V1SerialNumber) ?? ""
            )
        }

        return IdentityReport(keyBits: signer.keyBits, certificates: infos,
                              keyMatchesCertificate: tested ? matched : nil)
    }

    private static func subjectSummary(_ certificate: SecCertificate) -> String {
        guard let summary = SecCertificateCopySubjectSummary(certificate) else { return "certificate" }
        return summary as String
    }

    // MARK: - PKCS#7 walking

    /// A certs-only PKCS#7 is ContentInfo → [0] → SignedData → [0] certificates. Rather than
    /// hard-coding that path, walk every constructed value and keep the SEQUENCEs the Security
    /// framework accepts as certificates.
    private static func collectCertificates(_ bytes: Bytes, depth: Int, into found: inout [Bytes]) {
        guard depth < 8, found.count < 32 else { return }
        var offset = 0
        while offset < bytes.count {
            guard let tlv = try? Der.read(bytes, &offset) else { return }
            if tlv.tag == 0x30 {
                if SecCertificateCreateWithData(nil, Data(tlv.raw) as CFData) != nil {
                    found.append(tlv.raw)
                    continue
                }
                collectCertificates(tlv.value, depth: depth + 1, into: &found)
            } else if tlv.tag & 0x20 != 0 {
                collectCertificates(tlv.value, depth: depth + 1, into: &found)
            }
        }
    }

    /// The DER inside "-----BEGIN PKCS7-----" / "-----BEGIN CERTIFICATE-----" text, if any.
    static func pemBody(_ bytes: Bytes) -> Bytes? {
        guard let text = String(bytes: bytes, encoding: .ascii), text.contains("-----BEGIN") else { return nil }
        let lines = text.split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("-----") }
            .joined()
        return Data(base64Encoded: lines, options: .ignoreUnknownCharacters).map { [UInt8]($0) }
    }

    // MARK: - Certificate fields

    private static func value(_ certificate: SecCertificate, _ oid: CFString) -> Any? {
        guard let values = SecCertificateCopyValues(certificate, [oid] as CFArray, nil) as? [CFString: Any],
              let entry = values[oid] as? [CFString: Any] else { return nil }
        return entry[kSecPropertyKeyValue]
    }

    private static func date(_ certificate: SecCertificate, _ oid: CFString) -> Date? {
        guard let number = value(certificate, oid) as? NSNumber else { return nil }
        return Date(timeIntervalSinceReferenceDate: number.doubleValue)
    }

    private static func text(_ certificate: SecCertificate, _ oid: CFString) -> String? {
        if let text = value(certificate, oid) as? String { return text }
        if let number = value(certificate, oid) as? NSNumber { return String(number.int64Value) }
        return nil
    }

    /// Collects the RDN values of a name, skipping the label strings Apple uses as keys.
    private static func name(_ certificate: SecCertificate, _ oid: CFString) -> String? {
        guard let raw = value(certificate, oid) else { return nil }
        let labels: Set<String> = [
            "commonName", "organizationName", "organizationalUnitName", "countryName",
            "stateOrProvinceName", "localityName", "emailAddress", "description",
        ]
        var parts: [String] = []

        func walk(_ any: Any) {
            if let dictionary = any as? [CFString: Any] {
                for (_, nested) in dictionary { walk(nested) }
            } else if let array = any as? [Any] {
                for nested in array { walk(nested) }
            } else if let string = any as? String {
                if !labels.contains(string) && !string.isEmpty && !parts.contains(string) {
                    parts.append(string)
                }
            }
        }

        walk(raw)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
