import Foundation

/// Android's encoding of an RSA-2048 public key: the numbers its verifier uses, precomputed, in little-endian words.
enum AdbPublicKey {
    static func encode(modulus: Data, exponent: UInt32) -> Data? {
        guard modulus.count == 256, let top = modulus.first, top & 0x80 != 0 else { return nil }
        let bytes = [UInt8](modulus.reversed())
        var n = [UInt32](repeating: 0, count: 64)
        for (index, byte) in bytes.enumerated() { n[index / 4] |= UInt32(byte) << UInt32(8 * (index % 4)) }

        // The inverse of n modulo 2^32, by Newton's method: each step doubles the right bits.
        var inverse: UInt32 = 1
        for _ in 0..<5 { inverse = inverse &* (2 &- n[0] &* inverse) }

        // 2^4096 mod n: 2^2048 mod n is the complement of n, then doubled 2048 times.
        var r = subtract([UInt32](repeating: 0, count: 64), n).value
        for _ in 0..<2048 {
            var carry: UInt32 = 0
            for index in 0..<64 {
                let next = r[index] >> 31
                r[index] = r[index] << 1 | carry
                carry = next
            }
            let less = subtract(r, n)
            if carry == 1 || !less.borrowed { r = less.value }
        }

        var out = Data()
        for word in [64, 0 &- inverse] + n + r + [exponent] {
            withUnsafeBytes(of: word.littleEndian) { out.append(contentsOf: $0) }
        }
        return out
    }

    private static func subtract(_ a: [UInt32], _ b: [UInt32]) -> (value: [UInt32], borrowed: Bool) {
        var out = a
        var borrow: UInt64 = 0
        for index in a.indices {
            let difference = UInt64(a[index]) &- UInt64(b[index]) &- borrow
            out[index] = UInt32(truncatingIfNeeded: difference)
            borrow = difference >> 63
        }
        return (out, borrow == 1)
    }
}
