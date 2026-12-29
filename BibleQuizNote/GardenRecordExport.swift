import SwiftUI
import UIKit

// 기록 내보내기 — 안드로이드 RecordExport.kt·ExportRecordLink.kt(웹 components/ExportRecordLink). GET /api/account/export(text/plain).
// 받은 글은 파일로 만들어 「파일에 저장」 창으로 넘기고, 창이 닫히면 임시 파일을 지운다(앱 안에 따로 남기지 않는다).
// 인증서 이미지·묵상 기록 내보내기도 같은 저장·공유 창을 쓴다.

/// 웹 lib 의 EXPORT_SENTENCE·EXPORT_LABEL 과 같은 문구
enum RecordExportText {
    static let sentence = "기록은 서버에 남지만, 원하면 언제든 파일로 받아 둘 수 있어요. 심은 말씀·맺은 열매·푼 문제·달란트·출석한 날이 담겨요 — 개인정보는 들어가지 않아요."
    static let label = "내 기록 파일로 받기"
    static let changed = "로그인 상태가 바뀌었어요. 계정을 확인한 뒤 기록을 다시 받아 주세요."

    /** 서버 사본인지 — 머리줄과 세 구역이 있어야 한다 */
    static func valid(_ text: String) -> Bool {
        text.hasPrefix("성경 퀴즈 노트 — 내 기록 사본\n") && ["심은 말씀", "푼 문제", "출석한 날"].allSatisfy { text.contains($0) }
    }

    static func failure(status: Int?) -> String {
        switch status {
        case 429: return "기록을 너무 자주 요청했어요. 잠시 후 다시 시도해 주세요."
        case 401: return changed
        case 404: return bqCopy("아직 내려받을 기록이 없어요. 문제를 푼 뒤 다시 시도해 주세요.")
        default: return "기록 파일을 받지 못했어요. 연결을 확인하고 다시 시도해 주세요."
        }
    }
}

/// 저장할 파일 하나 — 시트 항목
struct GardenExportFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// 「파일에 저장」 창(UIDocumentPicker, 내보내기). 결과는 저장·취소 둘로 알린다.
struct GardenExportPicker: UIViewControllerRepresentable {
    let url: URL
    let done: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(!urls.isEmpty) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done(false) }
    }
}

/// 공유 창(UIActivityViewController). 「사진에 저장」은 뺀다 — 사진 보관함 쓰기 허락 문구(Info.plist)가 없으면 그 자리에서 앱이 멈춘다.
struct GardenActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    var done: () -> Void = {}

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.excludedActivityTypes = [.saveToCameraRoll]
        vc.completionWithItemsHandler = { _, _, _, _ in done() }
        return vc
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

@MainActor
final class RecordExportModel: ObservableObject {
    @Published var busy = false
    @Published var notice: String?
    @Published var file: GardenExportFile?

    func prepare() async {
        guard !busy, file == nil else { return }
        busy = true; notice = nil
        let r = await GardenNet.send("GET", "/api/account/export", accept: "text/plain")
        busy = false
        guard let r, r.ok, let text = r.text, RecordExportText.valid(text) else {
            notice = RecordExportText.failure(status: r?.status)
            return
        }
        let name = "성경퀴즈노트-내기록-\(GardenDate.todayKey()).txt"
        guard let url = GardenShareFile.write(Data(text.utf8), name: name) else {
            notice = "파일을 저장하지 못했어요. 다시 시도해 주세요."
            return
        }
        file = GardenExportFile(url: url)
    }

    func finish(saved: Bool) {
        GardenShareFile.remove(file?.url)
        file = nil
        notice = saved ? "내 기록 파일을 저장했어요." : "저장을 취소했어요."
    }
}

/// 기록·정원 화면에서 그 자리에서 바로 받는다(설정으로 돌려보내지 않는다)
struct GardenExportRecordLink: View {
    @StateObject private var model = RecordExportModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(RecordExportText.sentence).font(.body).foregroundStyle(Bq.muted)
            GardenTextLink(title: model.busy ? "기록 파일 준비 중…" : RecordExportText.label, strong: true) { Task { await model.prepare() } }
                .disabled(model.busy)
            if let n = model.notice { Text(n).font(.body).foregroundStyle(Bq.muted) }
        }
        .sheet(item: $model.file, onDismiss: { if model.file != nil { model.finish(saved: false) } }) { f in
            GardenExportPicker(url: f.url) { saved in model.finish(saved: saved) }
        }
    }
}
