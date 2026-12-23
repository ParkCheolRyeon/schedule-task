import Foundation

/// 슬랙 서식(mrkdwn)을 다룬다.
public enum SlackText {
    /// 멘션, 링크, 특수 문자를 사람이 읽는 글로 바꾼다. 굵게(*), 코드(`) 같은 서식 기호는 남긴다.
    public static func readable(_ text: String, people: [String: String] = [:]) -> String {
        var text = text
        text.replace(/<@([UW][A-Z0-9]+)(?:\|([^>]*))?>/) { match in "@" + (match.2.map(String.init) ?? people[String(match.1)] ?? String(match.1)) }
        text.replace(/<#([CG][A-Z0-9]+)(?:\|([^>]*))?>/) { match in "#" + (match.2.map(String.init) ?? String(match.1)) }
        text.replace(/<!subteam\^[A-Z0-9]+(?:\|([^>]*))?>/) { match in match.1.map(String.init) ?? "@그룹" }
        text.replace(/<!(here|channel|everyone)(?:\|[^>]*)?>/) { match in "@" + match.1 }
        text.replace(/<((?:https?|mailto|tel):[^|>]+)\|([^>]*)>/) { match in String(match.2) }
        text.replace(/<((?:https?|mailto|tel):[^>]+)>/) { match in String(match.1) }
        return text.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// 서식 기호까지 모두 걷어 낸 글.
    public static func plain(_ text: String, people: [String: String] = [:]) -> String {
        var text = readable(text, people: people)
        text.replace(/```/, with: "")
        text.replace(/`([^`\n]*)`/) { String($0.1) }
        // 굵게와 기울임은 겹쳐 쓰기도 해서(_*제목*_) 바깥부터 두 번 벗긴다.
        for _ in 0..<2 {
            text.replace(/\*([^*\n]+)\*/) { String($0.1) }
            text.replace(/(^|[\s(\[>"'*])_([^_\n]+)_(?=$|[\s.,:;!?)\]"'*])/.anchorsMatchLineEndings()) { String($0.1) + String($0.2) }
            text.replace(/~([^~\n]+)~/) { String($0.1) }
        }
        text.replace(/:([a-z0-9_+\-]+):(?::skin-tone-\d:)?/) { emoji[String($0.1)] ?? "" }
        return text
    }

    /// 화면에 보여 줄 서식 있는 글.
    public static func styled(_ text: String, people: [String: String] = [:]) -> AttributedString {
        var source = readable(text, people: people)
        source.replace(/```\n?/, with: "")
        // 기울임 안에 굵게가 들어간 제목(_*제목*_)은 굵게만 남긴다.
        source.replace(/_\*([^*\n]+)\*_/) { "*" + $0.1 + "*" }
        source.replace(/:([a-z0-9_+\-]+):(?::skin-tone-\d:)?/) { emoji[String($0.1)] ?? String($0.0) }

        var result = AttributedString()
        var rest = Substring(source)
        let token = /\*(?<bold>[^*\n]+)\*|`(?<code>[^`\n]+)`|~(?<strike>[^~\n]+)~|(?<url>https?:\/\/[^\s)>\]]+)|(?<mention>@[가-힣A-Za-z][가-힣A-Za-z0-9._]*)/
        while let match = rest.firstMatch(of: token) {
            result += AttributedString(unwrapItalic(rest[..<match.range.lowerBound]))
            if let bold = match.output.bold {
                var piece = AttributedString(unwrapItalic(bold).replacingOccurrences(of: "`", with: ""))
                piece.inlinePresentationIntent = .stronglyEmphasized
                result += piece
            } else if let code = match.output.code {
                var piece = AttributedString(code)
                piece.inlinePresentationIntent = .code
                result += piece
            } else if let strike = match.output.strike {
                var piece = AttributedString(strike)
                piece.inlinePresentationIntent = .strikethrough
                result += piece
            } else if let url = match.output.url {
                var piece = AttributedString(url)
                piece.link = URL(string: String(url))
                result += piece
            } else if let mention = match.output.mention {
                var piece = AttributedString(mention)
                piece.inlinePresentationIntent = .stronglyEmphasized
                result += piece
            }
            rest = rest[match.range.upperBound...]
        }
        return result + AttributedString(unwrapItalic(rest))
    }

    private static func unwrapItalic(_ text: Substring) -> String {
        String(text).replacing(/(^|[\s(\[])_([^_\n]+)_(?=$|[\s.,:;!?)\]])/.anchorsMatchLineEndings()) { String($0.1) + String($0.2) }
    }

    private static let emoji: [String: String] = [
        "white_check_mark": "✅", "heavy_check_mark": "✔️", "eyes": "👀", "+1": "👍", "pray": "🙏", "tada": "🎉",
        "raised_hands": "🙌", "warning": "⚠️", "bell": "🔔", "fire": "🔥", "bulb": "💡", "calendar": "📅", "x": "❌", "o": "⭕️",
        "rotating_light": "🚨", "smile": "😄", "purple_heart": "💜", "heart": "❤️", "woman-bowing": "🙇‍♀️", "man-bowing": "🙇‍♂️",
        "saluting_face": "🫡", "pushpin": "📌", "memo": "📝", "rocket": "🚀", "exclamation": "❗️", "question": "❓", "star": "⭐️",
    ]
}
