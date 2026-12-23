import Foundation
import Testing
@testable import GadakCore

@Suite struct QuickParserTests {
    let projects = [Project(name: "별빛 축제", dye: .jjok), Project(name: "작은 도서관", dye: .chija)]

    func parse(_ text: String, now: Date = Fixture.now) -> QuickEntry {
        QuickParser(calendar: Fixture.calendar, now: now, projects: projects, defaultEventMinutes: 60).parse(text)
    }

    @Test func 날짜와_시각과_길이가_있으면_일정이다() {
        let entry = parse("내일 오후 3시 주간회의 1시간 #별빛")
        #expect(entry.kind == .event)
        #expect(entry.title == "주간회의")
        #expect(entry.startAt == Fixture.date(2026, 12, 24, 15))
        #expect(entry.endAt == Fixture.date(2026, 12, 24, 16))
        #expect(entry.projectID == projects[0].id)
    }

    @Test func 까지가_붙으면_할_일이다() {
        let entry = parse("금요일까지 안내서 검토 R-19 !!!")
        #expect(entry.kind == .task)
        #expect(entry.title == "안내서 검토")
        #expect(entry.day == Fixture.date(2026, 12, 25))
        #expect(entry.startAt == nil)
        #expect(entry.codes == ["R-19"])
        #expect(entry.priority == .high)
    }

    @Test(arguments: [
        ("12/24 오전 10시에 결과 공유", 2026, 12, 24, 10, 0, "결과 공유"),
        ("1/29 14:30 창고 정리", 2027, 1, 29, 14, 30, "창고 정리"),
        ("다음주 월요일 9시 배포 점검", 2026, 12, 28, 9, 0, "배포 점검"),
        ("12월 31일 22시 조명 끄기 확인", 2026, 12, 31, 22, 0, "조명 끄기 확인"),
        ("오늘 23:59 신청 마감 확인", 2026, 12, 23, 23, 59, "신청 마감 확인"),
        ("모레 3시 반 자료 전달", 2026, 12, 25, 15, 30, "자료 전달"),
        ("2027-02-01 자정 서류 정리", 2027, 2, 1, 0, 0, "서류 정리"),
        ("내일 오후 12시 점검", 2026, 12, 24, 12, 0, "점검"),
        ("25일 오전 9시 백업", 2026, 12, 25, 9, 0, "백업"),
    ])
    func 날짜_표현(_ text: String, _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ title: String) {
        let entry = parse(text)
        #expect(entry.startAt == Fixture.date(year, month, day, hour, minute))
        #expect(entry.title == title)
    }

    @Test func 시간_범위() {
        let range = parse("내일 오후 3시~5시 디자인 리뷰")
        #expect(range.kind == .event)
        #expect(range.startAt == Fixture.date(2026, 12, 24, 15))
        #expect(range.endAt == Fixture.date(2026, 12, 24, 17))
        #expect(range.title == "디자인 리뷰")
        let exact = parse("12/28 10:00-11:30 인터뷰")
        #expect(exact.endAt == Fixture.date(2026, 12, 28, 11, 30))
        let words = parse("내일 2시부터 4시까지 워크숍")
        #expect(words.kind == .event)
        #expect(words.startAt == Fixture.date(2026, 12, 24, 14))
        #expect(words.endAt == Fixture.date(2026, 12, 24, 16))
        #expect(words.title == "워크숍")
    }

    @Test func 설명서에_적은_예문() {
        let projects = [Project(id: "p", name: "봄 행사 TF", dye: .ssuk)]
        func parse(_ text: String) -> QuickEntry { QuickParser(calendar: Fixture.calendar, now: Fixture.now, projects: projects, defaultEventMinutes: 60).parse(text) }
        let meeting = parse("내일 오후 3시 주간회의 1시간 #봄행사")
        #expect(meeting.kind == .event && meeting.projectID == "p")
        let review = parse("금요일까지 안내서 검토 R-19 !!!")
        #expect(review.kind == .task && review.priority == .high)
        let waiting = parse("@김하나 시안 전달 12/28")
        #expect(waiting.kind == .task && waiting.ownerName == "김하나" && waiting.day == Fixture.date(2026, 12, 28))
        let weekly = parse("매주 월요일 10시 주간회의")
        #expect(weekly.kind == .event && weekly.recurrence != nil)
    }

    @Test func 분으로_적은_길이() {
        let entry = parse("내일 오후 3시 회의 30분")
        #expect(entry.startAt == Fixture.date(2026, 12, 24, 15))
        #expect(entry.endAt == Fixture.date(2026, 12, 24, 15, 30))
        #expect(entry.title == "회의")
        // 시각의 일부인 "30분"은 길이가 아니다.
        let half = parse("내일 오후 3시 30분 회의")
        #expect(half.startAt == Fixture.date(2026, 12, 24, 15, 30))
        #expect(half.endAt == Fixture.date(2026, 12, 24, 16, 30))
        #expect(parse("내일 3시 30분 회의 45분").endAt == Fixture.date(2026, 12, 24, 16, 15))
    }

    @Test func 반복_일정() {
        let weekly = parse("매주 월요일 10시 주간회의")
        #expect(weekly.recurrence == Recurrence(frequency: .weekly))
        #expect(weekly.startAt == Fixture.date(2026, 12, 28, 10))
        #expect(weekly.title == "주간회의")
        #expect(weekly.kind == .event)
        // 오늘(수) 이미 지난 시각이면 다음 주부터.
        #expect(parse("매주 수요일 10시 스탠드업").startAt == Fixture.date(2026, 12, 30, 10))
        #expect(parse("매월 25일 정산").day == Fixture.date(2026, 12, 25))
    }

    @Test func 지금부터_세는_시간() {
        let entry = parse("30분 뒤 전화하기")
        #expect(entry.startAt == Fixture.date(2026, 12, 23, 18, 30))
        #expect(entry.title == "전화하기")
        #expect(parse("3일 뒤 회신 확인").day == Fixture.date(2026, 12, 26))
    }

    @Test func 지난_시각만_적으면_내일이다() {
        #expect(parse("9시 메일 보내기").startAt == Fixture.date(2026, 12, 24, 9))
        #expect(parse("저녁 8시 배포").startAt == Fixture.date(2026, 12, 23, 20))
    }

    @Test func 알림과_담당자() {
        let entry = parse("내일 11시 미팅 10분 전 알림")
        #expect(entry.remindBefore == [10])
        #expect(entry.title == "미팅")
        #expect(parse("@김하나 시안 전달 금요일").ownerName == "김하나")
    }

    @Test(arguments: ["안내서 v4.6 검토", "2일차 교육 자료 정리", "3시간짜리 영상 편집", "book.example.com/qr/1/2/3 확인", "1.2.3 배포 노트"])
    func 날짜가_아닌_숫자는_건드리지_않는다(_ text: String) {
        let entry = parse(text)
        #expect(entry.day == nil && entry.startAt == nil)
    }

    @Test func 빈_입력도_안전하다() {
        for text in ["", " ", "#", "@", "!!!", "내일", "R-19", "~", "25시 99분", "13/45", "0/0", "매주", "12/31(목)"] {
            _ = parse(text)
        }
        #expect(parse("13/45 점검").day == nil)
        #expect(parse("2/30 점검").day == nil)
    }
}

@Suite struct MessageImporterTests {
    func run(_ text: String) -> [MessageImporter.Candidate] {
        MessageImporter(calendar: Fixture.calendar, now: Fixture.now, myName: "홍길동").candidates(in: text)
    }

    @Test func 담당자별_불릿을_나눈다() {
        let result = run(
            """
            *[할 일] 축제 준비 목록 3차 공유 <!here>*
            목록 3차 공유드립니다. 어제 이야기한 내용을 넣었습니다.

            <@U06AAAAAAAA|홍길동>
            • *12/18(금) 0시:* 안내 화면 자동 전환 *`R-09`* (오전에 제가 확인하겠습니다)
            • *12/23(수) 23:59* 공연 신청 접수 마감 *`Q-04`*
            • *12/24 이후* 명단을 옮기고 사본 지우기 *`Q-10`*
            • 문자가 잘 오는지 확인 *`R-18`*
            <@U03BBBBBBBB|김하나>
            • *12/21(월)까지* 주차 재안내 *`T-12`*
            • *12/16~12/23:* 의자 대여 *`M-01`*
            감사합니다.
            """)
        #expect(result.count == 6)
        #expect(result.filter(\.isMine).count == 4)
        #expect(result[0].title == "안내 화면 자동 전환 (오전에 제가 확인하겠습니다)")
        #expect(result[0].codes == ["R-09"])
        #expect(result[0].dueAt == Fixture.date(2026, 12, 18, 0))
        #expect(result[0].dueHasTime)
        #expect(result[1].title == "공연 신청 접수 마감")
        #expect(result[1].dueAt == Fixture.date(2026, 12, 23, 23, 59))
        #expect(result[2].dueAt == Fixture.date(2026, 12, 24))
        #expect(!result[2].dueHasTime)
        #expect(result[3].dueAt == nil)
        #expect(result[4].ownerName == "김하나")
        #expect(result[4].dueAt == Fixture.date(2026, 12, 21))
        #expect(result[4].title == "주차 재안내")
        #expect(result[5].dueAt == Fixture.date(2026, 12, 23))
    }

    @Test func 날짜만_있는_불릿은_아래로_이어진다() {
        let result = run(
            """
            @홍길동(개발팀) 님
            • 12/11(금):
                ◦ 10시 초대장 보내기 R-09
                ◦ 무대 사진 결과 공유 R-07
            • 12/13(일): 최종 참가 인원 확정 R-12
            """)
        #expect(result.map(\.dueAt) == [Fixture.date(2026, 12, 11), Fixture.date(2026, 12, 11), Fixture.date(2026, 12, 13)])
        #expect(result.allSatisfy { $0.isMine })
        #expect(result[1].title == "무대 사진 결과 공유")
    }

    @Test func 할_일_아래_불릿은_메모가_된다() {
        let result = run(
            """
            @홍길동
            • 12/9(수) 23:59: 최종 출연자 확정 R-12
                ◦ 순서는 '가나다'로 한다
                ◦ 명단은 서랍에 보관한다
            """)
        #expect(result.count == 1)
        #expect(result[0].notes == "순서는 '가나다'로 한다\n명단은 서랍에 보관한다")
    }

    @Test func 화살표로_적은_담당자() {
        let result = run(
            """
            • 조명 배치 변경 이유 공유 12/8
                ◦ → @홍길동
            • 간식 담당자 정하기 12/9
                ◦ → @김하나, @홍길동
            """)
        #expect(result.map(\.ownerName) == ["홍길동", "김하나, 홍길동"])
        #expect(result.allSatisfy { $0.isMine })
    }

    @Test func 날짜_제목_아래의_일정과_완료_표시() {
        let result = run(
            """
            _*12/2(수)*_
            • 현수막 마감 (*`W-01`*, @김하나 )
            ```• 완료 초대장 발송 (R-14, @홍길동 )```
            _*12/3(목)*_
            • 무대 조명 설치 (*`M-01`*, <@U06AAAAAAAA|홍길동> )
            *[11/30까지 완료된 부분]*
            • 순서표 다듬기 (11/27) @홍길동
            """)
        #expect(result.count == 4)
        #expect(result[0].ownerName == "김하나" && result[0].dueAt == Fixture.date(2026, 12, 2))
        #expect(result[1].isDone && result[1].title == "초대장 발송")
        #expect(result[2].isMine && result[2].dueAt == Fixture.date(2026, 12, 3) && result[2].title == "무대 조명 설치")
        #expect(result[3].isDone)
    }

    @Test func 취소선을_친_줄은_끝낸_일이다() {
        let result = run("@홍길동\n• ~12/21(월): 의자 빌리기~\n• 12/28(월): ~3층~ 2층 청소")
        #expect(result.map(\.isDone) == [true, false])
        #expect(result[0].title == "의자 빌리기")
    }

    @Test func 할_일이_없는_글() {
        #expect(run("넵! 확인했습니다 감사합니다~").isEmpty)
        #expect(run("").isEmpty)
        #expect(run("• 안녕하세요\n• 반갑습니다").isEmpty)
    }
}

@Suite struct WorkCodeTests {
    @Test func 코드_찾기() {
        #expect(WorkCode.find(in: "*`K-07`·`K-08` 옮기기* R-19, R-19") == ["K-07", "K-08", "R-19"])
        #expect(WorkCode.find(in: "ZX-846 티켓") == ["ZX-846"])
        #expect(WorkCode.find(in: "/s/NN-1-6 열기 NN-1-6") == [])
        #expect(WorkCode.find(in: "UTF-8x") == [])
        #expect(WorkCode.remove(from: "`R-19` 결과 공유").trimmingCharacters(in: .whitespaces) == "결과 공유")
    }
}

@Suite struct SlackTextTests {
    @Test func 읽을_수_있는_글로_바꾼다() {
        let raw = "<@U06AAAAAAAA|홍길동> 님 <@U0BBBBBBBBB> <https://a.com/x|링크> &amp; <!here> <#C01AAAAAA|공지>"
        #expect(SlackText.readable(raw, people: ["U0BBBBBBBBB": "김하나"]) == "@홍길동 님 @김하나 링크 & @here #공지")
        #expect(SlackText.plain("_*`R-19` [제목]*_ 입니다 :white_check_mark: :unknown_one:") == "R-19 [제목] 입니다 ✅ ")
        #expect(SlackText.plain("snake_case_name 2*3*4") == "snake_case_name 234")
    }

    @Test func 서식은_남기고_기호는_감춘다() {
        let styled = SlackText.styled("*굵게* `코드` https://a.com/b 끝 _*제목*_")
        #expect(String(styled.characters) == "굵게 코드 https://a.com/b 끝 제목")
        #expect(styled.runs.contains { $0.link == URL(string: "https://a.com/b") })
        #expect(styled.runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
    }
}
