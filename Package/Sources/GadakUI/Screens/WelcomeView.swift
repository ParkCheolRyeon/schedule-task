import GadakCore
import SwiftUI

/// 첫 실행 안내. 권한은 여기서 단추를 눌렀을 때만 요청한다.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    var close: () -> Void

    var body: some View {
        @Bindable var preferences = model.preferences
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    ForEach([Dye.jjok, .chija, .ssuk], id: \.self) { dye in Capsule().fill(dye.color).frame(width: 34, height: 4) }
                }
                Text("흩어진 스레드의 가닥을 잡습니다").style(.display)
                Text("여러 TF의 스레드, 할 일, 일정, 파일을 한곳에 모으고 지금 누구 차례인지 알려 드립니다.").style(.body, Palette.faint).lineSpacing(4)
            }
            VStack(spacing: 0) {
                step("person", "내 이름", "공지 글에서 내 몫을 골라낼 때 씁니다.") {
                    TextField("이름", text: $preferences.myName, prompt: .hint("이름")).accessibilityLabel("이름").fieldBox().frame(width: 150)
                }
                step("calendar", "캘린더", "맥 캘린더와, 맥에 추가한 Google 계정의 일정을 함께 봅니다.") {
                    switch model.calendars.access {
                    case .granted: done("연결됨")
                    case .denied: Button("설정 열기") { CalendarService.openPrivacySettings() }.buttonStyle(SolidButtonStyle())
                    case .notAsked: Button("연결") { Task { await model.calendars.requestAccess() } }.buttonStyle(SolidButtonStyle())
                    }
                }
                step("bell", "알림", "일정과 마감, 내 차례가 된 스레드를 알려 드립니다.") {
                    switch model.notifications.access {
                    case .granted: done("켜짐")
                    case .denied: Button("설정 열기") { NotificationService.openSystemSettings() }.buttonStyle(SolidButtonStyle())
                    case .notAsked:
                        Button("켜기") {
                            Task {
                                await model.notifications.requestAccess()
                                model.reschedule()
                            }
                        }
                        .buttonStyle(SolidButtonStyle())
                    case .unavailable: Text("앱으로 실행하면 쓸 수 있습니다").style(.small, Palette.fainter)
                    }
                }
                step("link", "슬랙", "스레드를 자동으로 가져옵니다. 나중에 설정에서 해도 됩니다.") {
                    if model.slack.isConnected { done("연결됨") } else { SettingsLink { Text("설정에서 연결") }.buttonStyle(SolidButtonStyle()) }
                }
            }
            HStack {
                Text("언제든 \(HotKey.label)로 바로 적을 수 있습니다").style(.small, Palette.faint)
                Spacer()
                Button("시작하기") {
                    model.preferences.hasFinishedWelcome = true
                    close()
                }
                .buttonStyle(SolidButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .background(Palette.canvas, in: .rect(cornerRadius: Radius.sheet))
    }

    private func done(_ text: String) -> some View { Label(text, systemImage: "checkmark").labelStyle(TightLabelStyle(color: Palette.accent)) }

    private func step<Control: View>(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).style(.strong)
                Text(detail).style(.small, Palette.faint)
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }
}
