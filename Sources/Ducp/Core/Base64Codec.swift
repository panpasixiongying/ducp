import Foundation

enum Base64EncodingVariant: Equatable {
    case standard
    case urlSafe
}

enum Base64CodecError: Error, Equatable {
    case emptyInput
    case invalidCharacter
    case invalidPadding
    case invalidBase64
    case nonUTF8Result
}

enum Base64Codec {
    static func encode(
        _ input: String,
        variant: Base64EncodingVariant
    ) throws -> String {
        guard !input.isEmpty else {
            throw Base64CodecError.emptyInput
        }

        let encoded = Data(input.utf8).base64EncodedString()
        guard variant == .urlSafe else { return encoded }

        return encoded
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
    }

    static func decode(
        _ input: String,
        variant: Base64EncodingVariant
    ) throws -> String {
        let normalized = input.filter { !isIgnoredWhitespace($0) }
        guard !normalized.isEmpty else {
            throw Base64CodecError.emptyInput
        }

        var content = ""
        var paddingCount = 0
        var hasPadding = false

        for character in normalized {
            if character == "=" {
                hasPadding = true
                paddingCount += 1
                guard paddingCount <= 2 else {
                    throw Base64CodecError.invalidPadding
                }
                continue
            }

            guard !hasPadding else {
                throw Base64CodecError.invalidPadding
            }
            guard isAllowed(character, variant: variant) else {
                throw Base64CodecError.invalidCharacter
            }
            content.append(character)
        }

        let remainder = content.utf8.count % 4
        guard remainder != 1 else {
            throw Base64CodecError.invalidPadding
        }

        let expectedPadding = remainder == 0 ? 0 : 4 - remainder
        guard paddingCount == 0 || paddingCount == expectedPadding else {
            throw Base64CodecError.invalidPadding
        }

        var canonical = content + String(repeating: "=", count: expectedPadding)
        if variant == .urlSafe {
            canonical = canonical
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
        }

        guard let data = Data(base64Encoded: canonical, options: []) else {
            throw Base64CodecError.invalidBase64
        }
        guard let result = String(data: data, encoding: .utf8) else {
            throw Base64CodecError.nonUTF8Result
        }
        return result
    }

    private static func isIgnoredWhitespace(_ character: Character) -> Bool {
        character == " " || character == "\t" || character == "\r" || character == "\n"
    }

    private static func isAllowed(
        _ character: Character,
        variant: Base64EncodingVariant
    ) -> Bool {
        guard character.unicodeScalars.count == 1,
              let scalar = character.unicodeScalars.first
        else {
            return false
        }

        switch scalar.value {
        case 65...90, 97...122, 48...57:
            return true
        case 43, 47:
            return variant == .standard
        case 45, 95:
            return variant == .urlSafe
        default:
            return false
        }
    }
}
