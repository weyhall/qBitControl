import Foundation

struct TorrentNameParser {
    private static let nonMediaExtensions: Set<String> = [
        "exe", "msi", "dmg", "pkg", "apk", "ipa", "deb", "rpm",
        "zip", "rar", "7z", "tar", "gz", "xz", "bz2",
        "pdf", "epub", "mobi", "azw3", "doc", "docx", "xls", "xlsx", "ppt", "pptx",
        "flac", "mp3", "wav", "ape", "ogg", "m4a", "aac", "cue", "dsf", "dff",
        "bin", "img", "nrg"
    ]

    private static let videoExtensions: Set<String> = [
        "mkv", "mp4", "avi", "ts", "m2ts", "mov", "wmv", "flv", "rmvb", "webm", "iso", "mpg", "mpeg", "m4v"
    ]

    private static let nonMediaKeywords: [String] = [
        "ubuntu-", "ubuntu_", "debian-", "archlinux", "fedora-", "centos-",
        "kali-linux", "windows_11", "windows.11", "windows_10", "windows.10",
        "win11_", "win10_", "proxmox-ve", "esxi-", "nixos-"
    ]

    // Compiled regex helpers
    private static let leadingBracketRegex = try! NSRegularExpression(
        pattern: #"^(?:\s*(?:\[[^\]]+\]|【[^】]+】))+"#,
        options: []
    )
    private static let seasonEpisodeRegex = try! NSRegularExpression(
        pattern: #"(?i)(?<![A-Za-z0-9])S(\d{1,2})[\s._-]*E(\d{1,3})(?![0-9])"#
    )
    private static let seasonRangeRegex = try! NSRegularExpression(
        pattern: #"(?i)(?<![A-Za-z0-9])S(\d{1,2})\s*[-–~]\s*S?(\d{1,2})(?![A-Za-z0-9])"#
    )
    private static let seasonOnlyRegex = try! NSRegularExpression(
        pattern: #"(?i)(?<![A-Za-z0-9])S(\d{1,2})(?![A-Za-z0-9])"#
    )
    private static let seasonWordRegex = try! NSRegularExpression(
        pattern: #"(?i)(?<![A-Za-z0-9])Season[\s._-]*(\d{1,2})(?![0-9])"#
    )
    private static let chineseSeasonRegex = try! NSRegularExpression(
        pattern: #"第\s*([0-9一二三四五六七八九十]+)\s*季"#
    )
    private static let episodeTagRegex = try! NSRegularExpression(
        pattern: #"(?i)(?<![A-Za-z0-9])EP?(\d{1,3})(?![0-9pPkK])"#
    )
    private static let chineseEpisodeRegex = try! NSRegularExpression(
        pattern: #"[第全]\s*(\d{1,3})\s*[集话話]"#
    )
    private static let animeBracketEpisodeRegex = try! NSRegularExpression(
        pattern: #"\[\s*(\d{1,3})(?:v\d)?\s*\]"#
    )
    private static let animeDashEpisodeRegex = try! NSRegularExpression(
        pattern: #"\s-\s(\d{1,3})(?:v\d)?(?:\s|\[|$)"#
    )
    private static let yearRegex = try! NSRegularExpression(
        pattern: #"(?<![0-9])(19\d{2}|20[0-3]\d)(?![0-9pPkK])"#
    )
    private static let techBoundaryRegex = try! NSRegularExpression(
        pattern: #"(?i)(?:^|[\s._\-\[\(【])(2160p|1080p|1080i|720p|576p|480p|4K|UHD|BluRay|Blu-Ray|BDRip|BRRip|BDMV|REMUX|WEB-DL|WEBDL|WEBRip|HDTV|DVDRip|HDRip|HMAX|NF|AMZN|DSNP|ATVP|HULU|B-Global|CR|ABEMA|Baha|x264|x265|H\.?264|H\.?265|HEVC|AVC|AV1|VP9|10bit|8bit|HDR10\+?|HDR|DoVi|DV|Atmos|DDP\d(?:\.\d)?|DD\d(?:\.\d)?|DTS(?:-HD)?|TrueHD|FLAC|AAC|AC3|COMPLETE|PROPER|REPACK|EXTENDED|UNRATED|IMAX|60fps|国语|粤语|中字|双语|简繁|内封|内嵌|外挂|JPSC|JPTC|CHS|CHT|BIG5|GB)(?=$|[\s._\-\[\]\)】])"#
    )
    private static let cjkScalarRegex = try! NSRegularExpression(
        pattern: #"[\u4E00-\u9FFF\u3400-\u4DBF\u3040-\u30FF\uAC00-\uD7AF]"#
    )
    private static let latinStartRegex = try! NSRegularExpression(
        pattern: #"[A-Za-z]"#
    )

    static func parse(_ rawName: String) -> ParsedMediaQuery? {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lowered = trimmed.lowercased()
        for keyword in nonMediaKeywords {
            if lowered.contains(keyword) {
                return nil
            }
        }

        // Check file extension (reject obvious non-media files, strip video extensions)
        var working = trimmed
        if let dotRange = working.range(of: ".", options: .backwards) {
            let ext = String(working[dotRange.upperBound...]).lowercased()
            if !ext.isEmpty && ext.count <= 5 && ext.allSatisfy({ $0.isLetter || $0.isNumber }) {
                if nonMediaExtensions.contains(ext) {
                    return nil
                }
                if videoExtensions.contains(ext) {
                    working = String(working[..<dotRange.lowerBound])
                }
            }
        }

        // Check leading fansub bracket format:
        // Case A: [SubGroup][Title][01][1080p][JPSC] (all-bracketed)
        // Case B: [SubGroup] Title - 01 [1080p] or 【字幕组】片名 / English [01][1080p]
        let bracketMatches = leadingBracketRegex.matches(in: working, range: fullRange(of: working))
        let isBracketFansub = !bracketMatches.isEmpty

        if let match = bracketMatches.first,
           let range = Range(match.range, in: working) {
            let stripped = String(working[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !stripped.isEmpty {
                working = stripped
            } else {
                // Entire string consists of bracketed tokens like [Group][Title][01][1080p]
                let tokenRegex = try! NSRegularExpression(pattern: #"\[([^\]]+)\]|【([^】]+)】"#)
                let tokens = tokenRegex.matches(in: working, range: fullRange(of: working)).compactMap { m -> String? in
                    if let r = Range(m.range(at: 1), in: working) {
                        return String(working[r]).trimmingCharacters(in: .whitespaces)
                    }
                    if let r = Range(m.range(at: 2), in: working) {
                        return String(working[r]).trimmingCharacters(in: .whitespaces)
                    }
                    return nil
                }
                if tokens.count >= 2 {
                    // Drop the leading fansub group token, unwrap title token, keep remaining tokens bracketed
                    let titleToken = tokens[1]
                    let rest = tokens.dropFirst(2).map { "[\($0)]" }.joined(separator: " ")
                    working = rest.isEmpty ? titleToken : "\(titleToken) \(rest)"
                } else if let first = tokens.first {
                    working = first
                }
            }
        }

        // 1. Detect season/episode markers BEFORE cutting title
        var season: Int?
        var episode: Int?
        var mediaTypeHint: MediaType?
        var boundaryIndex: String.Index = working.endIndex

        func updateBoundary(_ index: String.Index) {
            if index < boundaryIndex {
                boundaryIndex = index
            }
        }

        let nsFull = fullRange(of: working)

        if let match = seasonEpisodeRegex.firstMatch(in: working, range: nsFull),
           let fullR = Range(match.range, in: working),
           let sR = Range(match.range(at: 1), in: working),
           let eR = Range(match.range(at: 2), in: working) {
            season = Int(working[sR])
            episode = Int(working[eR])
            mediaTypeHint = .tv
            updateBoundary(fullR.lowerBound)
        } else if let match = seasonRangeRegex.firstMatch(in: working, range: nsFull),
                  let fullR = Range(match.range, in: working),
                  let sR = Range(match.range(at: 1), in: working) {
            season = Int(working[sR])
            mediaTypeHint = .tv
            updateBoundary(fullR.lowerBound)
        } else {
            if let match = seasonOnlyRegex.firstMatch(in: working, range: nsFull),
               let fullR = Range(match.range, in: working),
               let sR = Range(match.range(at: 1), in: working) {
                season = Int(working[sR])
                mediaTypeHint = .tv
                updateBoundary(fullR.lowerBound)
            } else if let match = seasonWordRegex.firstMatch(in: working, range: nsFull),
                      let fullR = Range(match.range, in: working),
                      let sR = Range(match.range(at: 1), in: working) {
                season = Int(working[sR])
                mediaTypeHint = .tv
                updateBoundary(fullR.lowerBound)
            } else if let match = chineseSeasonRegex.firstMatch(in: working, range: nsFull),
                      let fullR = Range(match.range, in: working),
                      let sR = Range(match.range(at: 1), in: working) {
                season = parseChineseNumber(String(working[sR]))
                mediaTypeHint = .tv
                updateBoundary(fullR.lowerBound)
            }

            if let match = episodeTagRegex.firstMatch(in: working, range: nsFull),
               let fullR = Range(match.range, in: working),
               let eR = Range(match.range(at: 1), in: working) {
                episode = Int(working[eR])
                mediaTypeHint = .tv
                updateBoundary(fullR.lowerBound)
            } else if let match = chineseEpisodeRegex.firstMatch(in: working, range: nsFull),
                      let fullR = Range(match.range, in: working),
                      let eR = Range(match.range(at: 1), in: working) {
                episode = Int(working[eR])
                mediaTypeHint = .tv
                updateBoundary(fullR.lowerBound)
            } else if isBracketFansub,
                      let match = animeBracketEpisodeRegex.firstMatch(in: working, range: nsFull),
                      let fullR = Range(match.range, in: working),
                      let eR = Range(match.range(at: 1), in: working) {
                episode = Int(working[eR])
                mediaTypeHint = .tv
                updateBoundary(fullR.lowerBound)
            } else if let match = animeDashEpisodeRegex.firstMatch(in: working, range: nsFull),
                      let fullR = Range(match.range, in: working),
                      let eR = Range(match.range(at: 1), in: working) {
                episode = Int(working[eR])
                mediaTypeHint = .tv
                updateBoundary(fullR.lowerBound)
            }
        }

        // Also check if another season marker occurs even earlier than the first matched episode (e.g. "庆余年.第二季.Joy.of.Life.S02.2024")
        if let match = chineseSeasonRegex.firstMatch(in: working, range: nsFull),
           let fullR = Range(match.range, in: working),
           let sR = Range(match.range(at: 1), in: working) {
            if season == nil {
                season = parseChineseNumber(String(working[sR]))
                mediaTypeHint = .tv
            }
            updateBoundary(fullR.lowerBound)
        }

        // Extract secondary title if a Chinese season marker sits between CJK title and Latin title
        var preSplitSecondary: String?
        if let chMatch = chineseSeasonRegex.firstMatch(in: working, range: nsFull),
           let chRange = Range(chMatch.range, in: working) {
            let afterSeason = String(working[chRange.upperBound...])
            let afterCleaned = cutAtTechOrYearOrSeason(afterSeason)
            if !afterCleaned.isEmpty && containsLatin(afterCleaned) && !containsCJK(afterCleaned) {
                preSplitSecondary = afterCleaned
            }
        }

        // 2. Find technical token boundary
        if let techMatch = techBoundaryRegex.firstMatch(in: working, range: nsFull),
           let techR = Range(techMatch.range, in: working) {
            updateBoundary(techR.lowerBound)
        }

        // 3. Extract release year (1900...2035) from full working string
        let yearMatches = yearRegex.matches(in: working, range: nsFull)
        var extractedYear: Int?
        var extractedYearRange: Range<String.Index>?

        if !yearMatches.isEmpty {
            // Prefer the last valid year not at index 0 (handles "2001.A.Space.Odyssey.1968" and "Blade.Runner.2049.2017")
            let candidates: [(Int, Range<String.Index>)] = yearMatches.compactMap { m in
                guard let r = Range(m.range(at: 1), in: working),
                      let y = Int(working[r]),
                      (1900...2035).contains(y) else {
                    return nil
                }
                return (y, r)
            }

            if let techMatch = techBoundaryRegex.firstMatch(in: working, range: nsFull),
               let techR = Range(techMatch.range, in: working) {
                let beforeTech = candidates.filter { $0.1.lowerBound <= techR.lowerBound && $0.1.lowerBound > working.startIndex }
                if let best = beforeTech.last {
                    extractedYear = best.0
                    extractedYearRange = best.1
                } else if let best = candidates.filter({ $0.1.lowerBound > working.startIndex }).last {
                    extractedYear = best.0
                    extractedYearRange = best.1
                }
            } else if let best = candidates.filter({ $0.1.lowerBound > working.startIndex }).last {
                extractedYear = best.0
                extractedYearRange = best.1
            }

            if let yr = extractedYearRange {
                updateBoundary(yr.lowerBound)
            }
        }

        // 4. Extract raw title prefix
        let rawTitle = String(working[..<boundaryIndex])
        let cleanedTitle = normalizeTitle(rawTitle)

        // 5. Split bilingual title if applicable
        var (primaryTitle, secondaryTitle) = splitBilingualTitle(cleanedTitle)
        if secondaryTitle == nil, let pre = preSplitSecondary, !pre.isEmpty {
            secondaryTitle = pre
        }

        // Validate minimum length
        guard isValidTitle(primaryTitle) else {
            return nil
        }

        return ParsedMediaQuery(
            title: primaryTitle,
            secondaryTitle: secondaryTitle,
            year: extractedYear,
            season: season,
            episode: episode,
            mediaTypeHint: mediaTypeHint
        )
    }

    // MARK: - Helpers

    private static func fullRange(of string: String) -> NSRange {
        NSRange(string.startIndex..<string.endIndex, in: string)
    }

    private static func cutAtTechOrYearOrSeason(_ text: String) -> String {
        var cut = text.endIndex
        let ns = fullRange(of: text)

        for regex in [seasonEpisodeRegex, seasonRangeRegex, seasonOnlyRegex, seasonWordRegex, yearRegex, techBoundaryRegex] {
            if let m = regex.firstMatch(in: text, range: ns),
               let r = Range(m.range, in: text),
               r.lowerBound < cut {
                cut = r.lowerBound
            }
        }
        return normalizeTitle(String(text[..<cut]))
    }

    private static func normalizeTitle(_ raw: String) -> String {
        var s = raw
        // Replace common separators with spaces
        s = s.replacingOccurrences(of: ".", with: " ")
        s = s.replacingOccurrences(of: "_", with: " ")
        // Strip outer brackets and trailing punctuation
        let trimSet = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "-–—_[]()【】（）/{}|,:;"))
        s = s.trimmingCharacters(in: trimSet)
        // Strip stray brackets inside if they wrap only whitespace
        s = s.replacingOccurrences(of: #"\[\s*\]|\(\s*\)|【\s*】"#, with: " ", options: .regularExpression)
        // Remove standalone trailing hyphen or bracket residue
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        s = s.trimmingCharacters(in: trimSet)
        return s
    }

    private static func splitBilingualTitle(_ title: String) -> (String, String?) {
        // Case 1: explicit "/" or "|" separator
        for sep in [" / ", "/", " | ", "|"] {
            if title.contains(sep) {
                let parts = title.components(separatedBy: sep)
                    .map { normalizeTitle($0) }
                    .filter { isValidTitle($0) }
                if parts.count >= 2 {
                    return (parts[0], parts[1])
                }
            }
        }

        // Case 2: CJK title followed by Latin/English title (e.g. "流浪地球2 The Wandering Earth II")
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        if containsCJK(trimmed), let firstChar = trimmed.unicodeScalars.first, isCJKScalar(firstChar) {
            if let splitRange = trimmed.range(of: #"\s+(?=[A-Za-z])"#, options: .regularExpression) {
                let firstPart = normalizeTitle(String(trimmed[..<splitRange.lowerBound]))
                let secondPart = normalizeTitle(String(trimmed[splitRange.upperBound...]))
                if isValidTitle(firstPart), isValidTitle(secondPart), containsLatin(secondPart) {
                    return (firstPart, secondPart)
                }
            }
        }

        return (title, nil)
    }

    private static func containsCJK(_ string: String) -> Bool {
        cjkScalarRegex.firstMatch(in: string, range: fullRange(of: string)) != nil
    }

    private static func containsLatin(_ string: String) -> Bool {
        latinStartRegex.firstMatch(in: string, range: fullRange(of: string)) != nil
    }

    private static func isCJKScalar(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF)
            || (scalar.value >= 0x3400 && scalar.value <= 0x4DBF)
            || (scalar.value >= 0x3040 && scalar.value <= 0x30FF)
            || (scalar.value >= 0xAC00 && scalar.value <= 0xD7AF)
    }

    private static func isValidTitle(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if containsCJK(trimmed) {
            return trimmed.count >= 1
        }
        return trimmed.count >= 2
    }

    private static func parseChineseNumber(_ text: String) -> Int? {
        if let num = Int(text) {
            return num
        }
        let map: [Character: Int] = [
            "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
            "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10
        ]
        if text.count == 1, let ch = text.first, let val = map[ch] {
            return val
        }
        if text.hasPrefix("十"), text.count == 2, let ch = text.last, let val = map[ch] {
            return 10 + val
        }
        if text.hasSuffix("十"), text.count == 2, let ch = text.first, let val = map[ch] {
            return val * 10
        }
        if text.count == 3, let first = text.first, let last = text.last,
           text[text.index(after: text.startIndex)] == "十",
           let tens = map[first], let ones = map[last] {
            return tens * 10 + ones
        }
        return nil
    }
}
