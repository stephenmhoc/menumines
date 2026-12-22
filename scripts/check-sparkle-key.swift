#!/usr/bin/env swift
//
// Checks that an app will accept what a Sparkle private key signs.
//
// The two halves of the key are separate secrets. If they ever stopped matching, the release
// would look fine and every copy of it would turn down every update from then on.
//
// Usage: scripts/check-sparkle-key.swift PRIVATE_KEY_FILE APP

import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

guard CommandLine.arguments.count == 3 else { fail("Usage: check-sparkle-key.swift PRIVATE_KEY_FILE APP") }

guard let text = try? String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8),
      let secret = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
    fail("The private key isn't base64.")
}

let publicKey: Data
switch secret.count {
case 32:
    guard let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: secret) else { fail("Not an Ed25519 key.") }
    publicKey = key.publicKey.rawRepresentation
case 96:
    // Sparkle's older format ends with the public half.
    publicKey = secret.suffix(32)
default:
    fail("The private key is \(secret.count) bytes long, not 32 or 96.")
}

let plist = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("Contents/Info.plist")
let embedded = NSDictionary(contentsOf: plist)?["SUPublicEDKey"] as? String
guard let embedded, !embedded.isEmpty else { fail("The app has no SUPublicEDKey.") }
guard embedded == publicKey.base64EncodedString() else {
    fail("The app's SUPublicEDKey isn't the public half of the signing key.")
}
print("The app accepts updates signed with this key.")
