import GadakCore
import SwiftUI

struct RowButtonStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, isSelected: isSelected) }

    private struct Row: View {
        var configuration: Configuration
        var isSelected: Bool
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .background(isSelected ? Palette.selected : isHovering ? Palette.hover : .clear, in: .rect(cornerRadius: Radius.block))
                .opacity(configuration.isPressed ? 0.75 : 1)
                .onHover { isHovering = $0 }
        }
    }
}

struct SolidButtonStyle: ButtonStyle {
    enum Kind { case primary, quiet, danger }
    var kind: Kind = .quiet

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, kind: kind) }

    private struct Face: View {
        var configuration: Configuration
        var kind: Kind
        @State private var isHovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .style(.strong, ink)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(fill, in: .rect(cornerRadius: Radius.block))
                .overlay { if kind != .primary { RoundedRectangle(cornerRadius: Radius.block).strokeBorder(Palette.line) } }
                .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
                .contentShape(.rect)
                .onHover { isHovering = $0 }
        }

        private var ink: Color {
            switch kind {
            case .primary: Palette.onFill
            case .quiet: Palette.ink
            case .danger: Palette.signal
            }
        }

        private var fill: Color {
            switch kind {
            case .primary: isHovering ? Palette.accent.opacity(0.88) : Palette.accent
            case .quiet, .danger: isHovering ? Palette.hover : Palette.surface
            }
        }
    }
}

/// 글자 없는 작은 버튼. 이름은 도움말과 손쉬운 사용에 쓴다.
struct IconButton: View {
    var name: String
    var symbol: String
    var color: Color = Palette.faint
    var action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 26, height: 26)
                .background(isHovering ? Palette.hover : .clear, in: .rect(cornerRadius: Radius.block))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(name)
        .accessibilityLabel(name)
    }
}

struct TightLabelStyle: LabelStyle {
    var color: Color = Palette.faint

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 9, weight: .semibold))
            configuration.title.font(TextStyle.small.font)
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .fixedSize()
    }
}

struct ImportantMark: View {
    var body: some View {
        Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Dye.chija.color).accessibilityLabel("중요")
    }
}

struct UnreadBadge: View {
    var count: Int
    var body: some View {
        Text("새 글 \(count)").style(.tiny, Palette.accent).fixedSize()
    }
}

/// 업무 코드. 누르면 같은 코드의 스레드, 할 일, 파일이 모두 나온다.
struct CodeChip: View {
    var code: String
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            Text(code).style(.tiny, Palette.faint).padding(.horizontal, 5).padding(.vertical, 2)
                .background(Palette.chip, in: .rect(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("\(code) 모아 보기")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { CodeCollection(code: code).frame(width: 380) }
    }
}

struct SectionTitle<Trailing: View>: View {
    var title: String
    var count: Int?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, count: Int? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.count = count
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).style(.heading)
            if let count { Text("\(count)").style(.heading, Palette.fainter).monospacedDigit() }
            Spacer(minLength: 0)
            trailing
        }
        .frame(minHeight: 26)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension EnvironmentValues {
    /// 묶음 제목에 이미 나온 코드. 줄마다 되풀이하지 않는다.
    @Entry var hidesStatus = false
    @Entry var hiddenCode: String?
}

/// 화면 위쪽의 제목과 조작 버튼. 좁아지면 버튼을 다음 줄로 내린다.
struct ScreenHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                heading
                Spacer(minLength: 12)
                trailing.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 12) {
                heading
                FlowLayout(spacing: 8) { trailing }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 18)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).style(.display).lineLimit(1)
            if let subtitle { Text(subtitle).style(.body, Palette.faint).lineLimit(1) }
        }
    }
}

/// 비어 있는 화면. 무엇을 하면 채워지는지 알려 준다.
struct EmptyState<Actions: View>: View {
    var symbol: String
    var title: String
    var message: String
    @ViewBuilder var actions: Actions

    init(_ title: String, symbol: String, message: String, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.symbol = symbol
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 24, weight: .light)).foregroundStyle(Palette.fainter).padding(.bottom, 4)
            Text(title).style(.heading)
            Text(message).style(.body, Palette.faint).multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 340)
            HStack { actions }.padding(.top, 8)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 둘 이상 가운데 하나를 고르는 납작한 선택기.
struct SegmentPicker<Value: Hashable>: View {
    @Binding var selection: Value
    var options: [(value: Value, title: String)]
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = option.value }
                } label: {
                    Text(option.title).style(isOn ? .smallStrong : .small, isOn ? Palette.ink : Palette.faint)
                        .padding(.horizontal, 11).frame(height: 24)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 5).fill(Palette.surface).shadow(color: .black.opacity(0.10), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "on", in: namespace)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Palette.sunken, in: .rect(cornerRadius: 7))
        .fixedSize()
    }
}

/// 넘치면 다음 줄로 넘어가는 배치. 한 줄 안에서는 가운데를 맞춘다.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, origin) in zip(subviews, place(subviews, width: bounds.width).origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, origins: [CGPoint]) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var rows: [[Int]] = [[]]
        var x = 0.0
        var widest = 0.0
        for (index, size) in sizes.enumerated() {
            if x > 0, x + size.width > width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append(index)
            x += size.width + spacing
            widest = max(widest, x - spacing)
        }
        var origins = [CGPoint](repeating: .zero, count: sizes.count)
        var y = 0.0
        for row in rows where !row.isEmpty {
            let height = row.map { sizes[$0].height }.max() ?? 0
            var x = 0.0
            for index in row {
                origins[index] = CGPoint(x: x, y: y + (height - sizes[index].height) / 2)
                x += sizes[index].width + spacing
            }
            y += height + spacing
        }
        return (CGSize(width: widest, height: max(0, y - spacing)), origins)
    }
}

/// 입력칸 모양.
struct FieldBox: ViewModifier {
    var isFocused = false
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(TextStyle.body.font)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Palette.sunken, in: .rect(cornerRadius: Radius.block))
            .overlay { RoundedRectangle(cornerRadius: Radius.block).strokeBorder(isFocused ? Palette.accent : .clear, lineWidth: 1.5) }
    }
}

extension Text {
    /// 입력칸의 안내 글자. 직접 쓴 글과 헷갈리지 않게 옅게 보인다.
    static func hint(_ text: String) -> Text { Text(text).foregroundStyle(Palette.fainter) }
}

extension View {
    /// 날짜 고르는 칸도 화면의 다른 시각처럼 24시간제로 보이게 한다.
    func koreanClock() -> some View { environment(\.locale, Locale(identifier: "ko_KR@hours=h23")) }

    func fieldBox(isFocused: Bool = false) -> some View { modifier(FieldBox(isFocused: isFocused)) }
}

/// 입력을 마쳤을 때(return, 포커스 이동)만 저장하는 글 상자. 글자마다 저장하고 되돌리기가 쌓이는 것을 막는다.
struct CommitField: View {
    var placeholder: String
    var text: String
    var axis: Axis = .horizontal
    var commit: (String) -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $draft, prompt: .hint(placeholder), axis: axis).accessibilityLabel(placeholder)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onAppear { draft = text }
            .onChange(of: text) { if !isFocused { draft = text } }
            .onChange(of: isFocused) { if !isFocused { save(draft) } }
            .onSubmit { save(draft) }
            .onDisappear { save(draft) }
    }

    private func save(_ value: String) {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value != text { commit(value) }
    }
}

struct ProjectDot: View {
    var project: Project?
    var body: some View { Circle().fill(project.tint).frame(width: 7, height: 7).accessibilityLabel(project?.name ?? "프로젝트 없음") }
}

struct MenuChevron: View {
    var body: some View { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.fainter) }
}

extension View {
    /// 직접 그린 라벨을 그대로 쓰는 메뉴. 기본 모양은 색 점을 지워 버린다.
    func plainMenu() -> some View { menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize() }
}

/// 프로젝트를 고르는 메뉴.
struct ProjectMenu: View {
    @Environment(AppModel.self) private var model
    var selection: RecordID?
    var choose: (RecordID?) -> Void

    var body: some View {
        Menu {
            Button("프로젝트 없음") { choose(nil) }
            ForEach(model.activeProjects) { project in Button(project.name) { choose(project.id) } }
        } label: {
            HStack(spacing: 6) {
                ProjectDot(project: model.project(selection))
                Text(model.project(selection)?.name ?? "프로젝트 없음").style(.body).lineLimit(1)
                MenuChevron()
            }
            .contentShape(.rect)
        }
        .plainMenu()
    }
}
