// SPDX-License-Identifier: GPL-3.0-or-later
// Language and language-pack catalog (data only; implementation original to TinyFlow for macOS).

import Foundation

public struct ModelFile: Hashable, Sendable {
    public let name: String
    public let bytes: Int64
    public let sha256: String

    public init(name: String, bytes: Int64, sha256: String) {
        self.name = name
        self.bytes = bytes
        self.sha256 = sha256
    }
}

public enum PackCatalog {
    /// Verified `.tzf.gz` downloads at pinned Hugging Face revision.
    public static let packs: [String: ModelFile] = [
        "am": ModelFile(name: "am.tzf", bytes: 36730123, sha256: "51a75b6df8bdc1b1d220015c5a9849499dfe63b8e1c59b7e9d4fa5777f6bb827"),
        "ar": ModelFile(name: "ar.tzf", bytes: 31288180, sha256: "ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3"),
        "be": ModelFile(name: "be.tzf", bytes: 36771925, sha256: "550c75a2e67f7d9a8f9a294a30d174ea3d4e6823035ce7905581f034c406f744"),
        "bg-sr-hr-bs-sl-mk": ModelFile(name: "bg-sr-hr-bs-sl-mk.tzf", bytes: 36792910, sha256: "5a0818f88129b4ca15a6e5684901329a056661d9b8b8025d69ac8bb242d9d189"),
        "bn": ModelFile(name: "bn.tzf", bytes: 35834382, sha256: "acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791"),
        "el": ModelFile(name: "el.tzf", bytes: 35845004, sha256: "d3f8672c1908d2bcc34c92ee33b32ea89deea0c0e94559b923d5b4a7f3cc2361"),
        "en-es-it-pt": ModelFile(name: "en-es-it-pt.tzf", bytes: 32201841, sha256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20"),
        "en-km": ModelFile(name: "en-km.tzf", bytes: 30127841, sha256: "3c967ecf85208ef859f8610084df306b844f01a82f072aeda1413f960774d590"),
        "en-ru-uk": ModelFile(name: "en-ru-uk.tzf", bytes: 33400935, sha256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"),
        "fa": ModelFile(name: "fa.tzf", bytes: 35815690, sha256: "88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f"),
        "fr-de": ModelFile(name: "fr-de.tzf", bytes: 32274593, sha256: "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226"),
        "gu-bn-pa-si-or-as": ModelFile(name: "gu-bn-pa-si-or-as.tzf", bytes: 38290793, sha256: "5199fb8981ed019731d7baa1b078043607814b9c10ee76f0ef741a4583d9c83d"),
        "he": ModelFile(name: "he.tzf", bytes: 37799563, sha256: "dcda824d137c690816796803af6dfccaab82beb3a1d9387e446803b12aa2d365"),
        "hi-mr-ur": ModelFile(name: "hi-mr-ur.tzf", bytes: 31845582, sha256: "e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed"),
        "hu-fi-et": ModelFile(name: "hu-fi-et.tzf", bytes: 37774766, sha256: "1a9748a89206e1dd0d34111d36e9c26e6ce81118da9258287601adcaaebca353"),
        "id-ms": ModelFile(name: "id-ms.tzf", bytes: 31307736, sha256: "5f4dc3a9a59b4ffbac3dfcef3cbd487c1859cb3967f38c1400e7a85230ae7eac"),
        "ja": ModelFile(name: "ja.tzf", bytes: 38764152, sha256: "a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7"),
        "ka-hy": ModelFile(name: "ka-hy.tzf", bytes: 36813389, sha256: "28977ea8f4dae34968e1bc8f717dc8c34773fdbad97e5991c4fa369e22e5d73b"),
        "kk-ky": ModelFile(name: "kk-ky.tzf", bytes: 37766858, sha256: "9af0bc3bb49824d7c5e02a9f81118b19d5d8984af75479a8ab18e8e0ccc7bd12"),
        "ko": ModelFile(name: "ko.tzf", bytes: 37771646, sha256: "90628502ceb88b0d06f7d47a0d01f2a2c5be7ff5df940050c8a58837396a24f0"),
        "ku": ModelFile(name: "ku.tzf", bytes: 36787158, sha256: "142e1985f19571e75761fecd7d40d27d67f6c21090e4245cdebbb28205b08ae8"),
        "lt-lv": ModelFile(name: "lt-lv.tzf", bytes: 36807639, sha256: "908d833e27a77289c20ff114b9567e45836d33eb7b79af037df649906b7d6991"),
        "mn": ModelFile(name: "mn.tzf", bytes: 36715471, sha256: "4ad0c074a4996f2e7de27a96504b5967fb53dc218b1c701c7c7b34d87f50f295"),
        "my": ModelFile(name: "my.tzf", bytes: 35838550, sha256: "d0deec7b8c745e5f66424c3b98e745d300b0c5f881372a040216dfcbdffda7ce"),
        "nl-sv-no-da-is-af": ModelFile(name: "nl-sv-no-da-is-af.tzf", bytes: 38278216, sha256: "f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234"),
        "pl-cs-sk": ModelFile(name: "pl-cs-sk.tzf", bytes: 31813763, sha256: "66ecf9a7b787e9dc77e8b1eb56357e38f309101ea8c531825b34961f8da891fd"),
        "ro-sq": ModelFile(name: "ro-sq.tzf", bytes: 36809390, sha256: "3ded1e7a2330cf38ebabbf1521d90f91ab6f3c32fbf01be009910fc190546d91"),
        "ta-te-kn-ml": ModelFile(name: "ta-te-kn-ml.tzf", bytes: 38749394, sha256: "650a602c38c3472f0edc7aed79419fa059dc1b8887dc2e49e2333503add04853"),
        "tg": ModelFile(name: "tg.tzf", bytes: 36742394, sha256: "362f72d70df36b7c7dfeb78b440165d2c3035468dcb39eed0997aa371ebe2f69"),
        "th-lo": ModelFile(name: "th-lo.tzf", bytes: 36804870, sha256: "0293cfe94a3a344c308365e348570427d6436f7bcc737da961d69eedc4c2b7d8"),
        "tk": ModelFile(name: "tk.tzf", bytes: 36778359, sha256: "17c8a03f92f6a80f3d20536fea81b685b8fe801f7b2226c767cf0f27fb27c967"),
        "tr-az": ModelFile(name: "tr-az.tzf", bytes: 31313496, sha256: "8c24de3262e4615cb0734a32be7ebf9e48eaddf60d9a9bfd4f95d16bb0691a78"),
        "tt-ba": ModelFile(name: "tt-ba.tzf", bytes: 37754681, sha256: "3417ec872ce7cd9fff0935534a01d788d05b66d5c3e1b6c84f2b46d020442052"),
        "uz": ModelFile(name: "uz.tzf", bytes: 34192838, sha256: "28593eb4d94907077162a508c3953913e25ee1ae7e1c49888812e86e4a955546"),
        "vi": ModelFile(name: "vi.tzf", bytes: 36794068, sha256: "57435cb0ccc03aabd571b15fe550dcb5474f7abc75d4e7f541aaa7d5cf6d25fe"),
        "yue": ModelFile(name: "yue.tzf", bytes: 39728127, sha256: "8e7cce5aed5c546930259bb7f0eb5073b72194c2a403775b5b30e00c32fec29e"),
        "zh": ModelFile(name: "zh.tzf", bytes: 37248428, sha256: "533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59"),
    ]
}

public struct Language: Hashable, Sendable, Identifiable {
    public let code: String
    public let label: String
    public let packKey: String
    public var id: String { code }
    public var model: ModelFile { PackCatalog.packs[packKey]! }

    /// Acoustic identity used by TinyLID; Kurdish variants are distinct, other subtags share one base class.
    public var lidKey: String {
        switch code {
        case "ku-Kurmanji", "ku-Sorani": return code.lowercased()
        default:
            let base = code.split(separator: "-").first?.split(separator: "_").first ?? ""
            return base.lowercased()
        }
    }

    /// Conservative hesitation filler removal targets English and Arabic only.
    public var supportsFillerRemoval: Bool {
        let base = code.split(separator: "-").first?.split(separator: "_").first?.lowercased() ?? ""
        return base == "en" || base == "ar"
    }

    /// Short uppercase tag shown on the live caption badge in Auto-detect mode.
    public var badge: String {
        switch code {
        case "ku-Kurmanji": return "KU-K"
        case "ku-Sorani": return "KU-S"
        default:
            let base = code.split(separator: "-").first?.split(separator: "_").first ?? ""
            return base.isEmpty ? code.uppercased() : base.uppercased()
        }
    }

    public var nativeName: String {
        let base = code.split(separator: "-").first?.split(separator: "_").first.map(String.init) ?? code
        return Locale(identifier: base).localizedString(forLanguageCode: base) ?? label
    }

    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return label.localizedCaseInsensitiveContains(q)
            || code.localizedCaseInsensitiveContains(q)
            || nativeName.localizedCaseInsensitiveContains(q)
    }

    public static let all: [Language] = [
        Language(code: "af", label: "Afrikaans", packKey: "nl-sv-no-da-is-af"),
        Language(code: "sq", label: "Albanian", packKey: "ro-sq"),
        Language(code: "am", label: "Amharic", packKey: "am"),
        Language(code: "ar", label: "Arabic", packKey: "ar"),
        Language(code: "ar-DZ", label: "Arabic (Algeria)", packKey: "ar"),
        Language(code: "ar-EG", label: "Arabic (Egypt)", packKey: "ar"),
        Language(code: "ar-Gulf", label: "Arabic (Gulf)", packKey: "ar"),
        Language(code: "ar-IQ", label: "Arabic (Iraq)", packKey: "ar"),
        Language(code: "ar-Levantine", label: "Arabic (Levantine)", packKey: "ar"),
        Language(code: "ar-LY", label: "Arabic (Libya)", packKey: "ar"),
        Language(code: "ar-MR", label: "Arabic (Mauritania)", packKey: "ar"),
        Language(code: "ar-MA", label: "Arabic (Morocco)", packKey: "ar"),
        Language(code: "ar-SD", label: "Arabic (Sudan)", packKey: "ar"),
        Language(code: "ar-TN", label: "Arabic (Tunisia)", packKey: "ar"),
        Language(code: "ar-YE", label: "Arabic (Yemen)", packKey: "ar"),
        Language(code: "hy", label: "Armenian", packKey: "ka-hy"),
        Language(code: "as", label: "Assamese", packKey: "gu-bn-pa-si-or-as"),
        Language(code: "az", label: "Azerbaijani", packKey: "tr-az"),
        Language(code: "ba", label: "Bashkir", packKey: "tt-ba"),
        Language(code: "be", label: "Belarusian", packKey: "be"),
        Language(code: "bn", label: "Bengali", packKey: "bn"),
        Language(code: "bs", label: "Bosnian", packKey: "bg-sr-hr-bs-sl-mk"),
        Language(code: "bg", label: "Bulgarian", packKey: "bg-sr-hr-bs-sl-mk"),
        Language(code: "my", label: "Burmese", packKey: "my"),
        Language(code: "yue", label: "Cantonese", packKey: "yue"),
        Language(code: "zh-Hans", label: "Chinese (Simplified)", packKey: "zh"),
        Language(code: "zh-Hant", label: "Chinese (Traditional)", packKey: "zh"),
        Language(code: "hr", label: "Croatian", packKey: "bg-sr-hr-bs-sl-mk"),
        Language(code: "cs", label: "Czech", packKey: "pl-cs-sk"),
        Language(code: "da", label: "Danish", packKey: "nl-sv-no-da-is-af"),
        Language(code: "nl", label: "Dutch", packKey: "nl-sv-no-da-is-af"),
        Language(code: "en", label: "English", packKey: "en-ru-uk"),
        Language(code: "et", label: "Estonian", packKey: "hu-fi-et"),
        Language(code: "fi", label: "Finnish", packKey: "hu-fi-et"),
        Language(code: "fr", label: "French", packKey: "fr-de"),
        Language(code: "ka", label: "Georgian", packKey: "ka-hy"),
        Language(code: "de", label: "German", packKey: "fr-de"),
        Language(code: "el", label: "Greek", packKey: "el"),
        Language(code: "gu", label: "Gujarati", packKey: "gu-bn-pa-si-or-as"),
        Language(code: "he", label: "Hebrew", packKey: "he"),
        Language(code: "hi", label: "Hindi", packKey: "hi-mr-ur"),
        Language(code: "hi-Deva", label: "Hindi (Devanagari)", packKey: "hi-mr-ur"),
        Language(code: "hu", label: "Hungarian", packKey: "hu-fi-et"),
        Language(code: "is", label: "Icelandic", packKey: "nl-sv-no-da-is-af"),
        Language(code: "id", label: "Indonesian", packKey: "id-ms"),
        Language(code: "it", label: "Italian", packKey: "en-es-it-pt"),
        Language(code: "ja-Hira", label: "Japanese (Hiragana)", packKey: "ja"),
        Language(code: "ja", label: "Japanese (Kanji and Kana)", packKey: "ja"),
        Language(code: "ja-Kana", label: "Japanese (Katakana)", packKey: "ja"),
        Language(code: "kn", label: "Kannada", packKey: "ta-te-kn-ml"),
        Language(code: "kk", label: "Kazakh", packKey: "kk-ky"),
        Language(code: "km", label: "Khmer", packKey: "en-km"),
        Language(code: "ko", label: "Korean", packKey: "ko"),
        Language(code: "ku-Kurmanji", label: "Kurdish (Kurmanji)", packKey: "ku"),
        Language(code: "ku-Sorani", label: "Kurdish (Sorani)", packKey: "ku"),
        Language(code: "ky", label: "Kyrgyz", packKey: "kk-ky"),
        Language(code: "lo", label: "Lao", packKey: "th-lo"),
        Language(code: "lv", label: "Latvian", packKey: "lt-lv"),
        Language(code: "lt", label: "Lithuanian", packKey: "lt-lv"),
        Language(code: "mk", label: "Macedonian", packKey: "bg-sr-hr-bs-sl-mk"),
        Language(code: "ms", label: "Malay", packKey: "id-ms"),
        Language(code: "ml", label: "Malayalam", packKey: "ta-te-kn-ml"),
        Language(code: "mr", label: "Marathi", packKey: "hi-mr-ur"),
        Language(code: "mr-Deva", label: "Marathi (Devanagari)", packKey: "hi-mr-ur"),
        Language(code: "mn", label: "Mongolian", packKey: "mn"),
        Language(code: "no-Bokmål", label: "Norwegian (Bokmål)", packKey: "nl-sv-no-da-is-af"),
        Language(code: "no-Nynorsk", label: "Norwegian (Nynorsk)", packKey: "nl-sv-no-da-is-af"),
        Language(code: "or", label: "Odia", packKey: "gu-bn-pa-si-or-as"),
        Language(code: "fa", label: "Persian", packKey: "fa"),
        Language(code: "pl", label: "Polish", packKey: "pl-cs-sk"),
        Language(code: "pt", label: "Portuguese", packKey: "en-es-it-pt"),
        Language(code: "pa", label: "Punjabi", packKey: "gu-bn-pa-si-or-as"),
        Language(code: "ro", label: "Romanian", packKey: "ro-sq"),
        Language(code: "ru", label: "Russian", packKey: "en-ru-uk"),
        Language(code: "sr", label: "Serbian (Cyrillic)", packKey: "bg-sr-hr-bs-sl-mk"),
        Language(code: "sr_latn", label: "Serbian (Latin)", packKey: "bg-sr-hr-bs-sl-mk"),
        Language(code: "si", label: "Sinhala", packKey: "gu-bn-pa-si-or-as"),
        Language(code: "sk", label: "Slovak", packKey: "pl-cs-sk"),
        Language(code: "sl", label: "Slovenian", packKey: "bg-sr-hr-bs-sl-mk"),
        Language(code: "es", label: "Spanish", packKey: "en-es-it-pt"),
        Language(code: "sv", label: "Swedish", packKey: "nl-sv-no-da-is-af"),
        Language(code: "tg", label: "Tajik", packKey: "tg"),
        Language(code: "ta", label: "Tamil", packKey: "ta-te-kn-ml"),
        Language(code: "tt", label: "Tatar", packKey: "tt-ba"),
        Language(code: "te", label: "Telugu", packKey: "ta-te-kn-ml"),
        Language(code: "th", label: "Thai", packKey: "th-lo"),
        Language(code: "tr", label: "Turkish", packKey: "tr-az"),
        Language(code: "tk", label: "Turkmen", packKey: "tk"),
        Language(code: "uk", label: "Ukrainian", packKey: "en-ru-uk"),
        Language(code: "ur", label: "Urdu", packKey: "hi-mr-ur"),
        Language(code: "uz-Cyrl", label: "Uzbek (Cyrillic)", packKey: "uz"),
        Language(code: "uz-Latn", label: "Uzbek (Latin)", packKey: "uz"),
        Language(code: "uz-Latin-Russian", label: "Uzbek (Mixed)", packKey: "uz"),
        Language(code: "vi", label: "Vietnamese", packKey: "vi"),
    ]

    public static func byCode(_ code: String) -> Language? {
        all.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }
    }

    public static let en = all.first { $0.code == "en" }!
    public static let ar = all.first { $0.code == "ar" }!
}
