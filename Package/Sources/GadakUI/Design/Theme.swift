import AppKit
import CoreText
import GadakCore
import SwiftUI

/// 밝은 모드와 어두운 모드 색을 한 쌍으로 묶는다.
private func paired(_ light: UInt32, _ dark: UInt32, alpha: (light: Double, dark: Double) = (1, 1)) -> Color {
    Color(
        nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: isDark ? alpha.dark : alpha.light)
        })
}

extension NSColor {
    convenience init(hex: UInt32, alpha: Double = 1) {
        self.init(
            srgbRed: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: alpha)
    }
}

enum Palette {
    /// 바탕
    static let canvas = paired(0xF6F7F9, 0x1B1D22)
    /// 바탕 위에 얹는 면
    static let surface = paired(0xFFFFFF, 0x25282F)
    /// 바탕보다 들어간 면(입력칸, 보드 칸)
    static let sunken = paired(0xECEEF2, 0x15171B)
    static let line = paired(0x1A2233, 0xFFFFFF, alpha: (0.09, 0.10))
    static let hover = paired(0x1A2233, 0xFFFFFF, alpha: (0.045, 0.06))
    static let selected = paired(0x2F4F9E, 0x8EA8F5, alpha: (0.10, 0.18))

    static let ink = Color.primary
    static let faint = paired(0x5F6675, 0xA3A9B6)
    static let fainter = paired(0x767D8C, 0x8A909D)

    /// 홍화. "내 차례 / 지남 / 지금"에만 쓴다.
    static let signal = paired(0xCF3A54, 0xFF7F90)
    static let accent = paired(0x2F4F9E, 0x8EA8F5)
    /// 홍화나 쪽색으로 채운 면 위의 글자
    static let onFill = paired(0xFFFFFF, 0x15171B)
    static let chip = paired(0xECEEF2, 0x2B2F37)
}

extension Dye {
    var color: Color {
        switch self {
        case .jjok: paired(0x2F4F9E, 0x8EA8F5)
        case .chija: paired(0xB3760A, 0xEDB84A)
        case .ssuk: paired(0x44784D, 0x8BC592)
        case .jacho: paired(0x7A4F9A, 0xC09AE3)
        case .ok: paired(0x12797A, 0x5FC9C4)
        case .gammul: paired(0x9C5730, 0xE0986C)
        }
    }
}

extension Optional where Wrapped == Project {
    var tint: Color { self?.dye.color ?? Palette.fainter }
}

enum TextStyle {
    /// 화면 제목
    case display
    /// 상세 화면 제목, 큰 숫자
    case title
    /// 묶음 제목
    case heading
    /// 본문
    case body
    case strong
    /// 보조 정보
    case small
    case smallStrong
    case tiny

    var font: Font {
        switch self {
        case .display: Fonts.suit(27, .bold)
        case .title: Fonts.suit(18, .bold)
        case .heading: Fonts.suit(14.5, .bold)
        case .body: Fonts.suit(13, .regular)
        case .strong: Fonts.suit(13, .semibold)
        case .small: Fonts.suit(11.5, .medium)
        case .smallStrong: Fonts.suit(11.5, .bold)
        case .tiny: Fonts.suit(10.5, .semibold)
        }
    }
}

public enum Fonts {
    private static let family = "SUIT Variable"

    static func suit(_ size: CGFloat, _ weight: Font.Weight) -> Font { .custom(family, fixedSize: size).weight(weight) }

    /// 앱에 넣어 둔 글꼴을 이 프로세스에서만 쓸 수 있게 등록한다.
    public static func register() {
        guard let url = Bundle.module.url(forResource: "SUIT-Variable", withExtension: "ttf", subdirectory: "Fonts") else {
            assertionFailure("글꼴 파일이 번들에 없습니다")
            return
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}

extension View {
    func style(_ style: TextStyle, _ color: Color = Palette.ink) -> some View {
        font(style.font).foregroundStyle(color)
    }
}

/// 모서리 둥글기. 크기에 따라 셋만 쓴다.
enum Radius {
    static let block: CGFloat = 6
    static let panel: CGFloat = 10
    static let sheet: CGFloat = 16
}
