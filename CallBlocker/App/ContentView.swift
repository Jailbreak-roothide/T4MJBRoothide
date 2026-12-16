import SwiftUI
import UIKit
import Combine
import CallKit

struct ContentView: View {
    @State private var rules: Rules = Rules.load()
    @State private var statuses: [CXCallDirectoryManager.EnabledStatus] =
        Array(repeating: .unknown, count: Shared.extCount)
    @State private var numberInput = ""
    @State private var prefixInput = ""
    @State private var typeSel = 0            // 0 = di động (11), 1 = máy bàn (12), 2 = tự chọn
    @State private var customTotal = 11
    @State private var message = ""
    @State private var busy = false
    @State private var dirty = false

    var body: some View {
        NavigationStack {
            List {
                statusSection
                silentSection
                prefixSection
                numberSection
                applySection
                if !message.isEmpty {
                    Section { Text(message).font(.footnote) }
                }
            }
            .navigationTitle("Chặn số")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        commit()
                    } label: {
                        if busy { ProgressView() } else { Text("Áp dụng") }
                    }
                    .disabled(busy)
                }
            }
            .onAppear { refreshStatus() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                refreshStatus()
            }
        }
    }

    // MARK: - Sections

    private var statusSection: some View {
        Section("Trạng thái") {
            ForEach(1...Shared.extCount, id: \.self) { i in
                HStack(spacing: 8) {
                    Image(systemName: statuses[i - 1] == .enabled ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .foregroundStyle(statuses[i - 1] == .enabled ? Color.green : Color.orange)
                    Text("CallBlocker \(i)")
                    Spacer()
                    Text(countText(i)).font(.caption).foregroundStyle(.secondary)
                }
            }

            Text("Tổng đang chặn: ~\(rules.totalCount().formatted()) / \(Shared.totalMax.formatted()) số")
                .font(.footnote).foregroundStyle(.secondary)

            if !allOn {
                Button("Mở Cài đặt để bật chặn cuộc gọi") { openCallSettings() }
                Text("Cài đặt › Điện thoại › Chặn cuộc gọi & Nhận diện › bật TẤT CẢ “CallBlocker 1…\(Shared.extCount)”.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Text("Mỗi extension nạp tối đa \(Shared.perExt.formatted()) số (đổi bằng CBPerExt trong project.yml).")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var silentSection: some View {
        Section("Chặn số lạ (không có trong danh bạ)") {
            Text("iOS không cho app tự chặn mọi số ngoài danh bạ. Hãy bật: Cài đặt › Điện thoại › Tắt tiếng người gọi không xác định.")
                .font(.footnote)
            Button("Mở Cài đặt") {
                if let u = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(u)
                }
            }
        }
    }

    private var prefixSection: some View {
        Section {
            Picker("Loại số", selection: $typeSel) {
                Text("Di động 11").tag(0)
                Text("Máy bàn 12").tag(1)
                Text("Tự chọn").tag(2)
            }
            .pickerStyle(.segmented)

            if typeSel == 2 {
                Stepper("Tổng \(customTotal) chữ số", value: $customTotal, in: 9...15)
            }

            TextField("Vd: 024 hoặc +8424 hoặc 1900", text: $prefixInput)
                .keyboardType(.phonePad)
                .autocorrectionDisabled()

            previewRow

            Button("Thêm đầu số") { addPrefix() }

            ForEach(rules.prefixes) { p in
                VStack(alignment: .leading, spacing: 2) {
                    Text("+\(p.digits)…").font(.body.monospaced())
                    Text(rangeText(p)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in
                rules.prefixes.remove(atOffsets: offsets)
                dirty = true
            }
        } header: {
            Text("Chặn theo đầu số")
        } footer: {
            Text("Số VN: di động 84 + 9 số = 11; máy bàn 84 + 2 số tỉnh + 8 số = 12. Chặn 024 = ~10 triệu số, cần nhiều extension.")
        }
        .onChange(of: typeSel) { value in
            if value == 0 { customTotal = 11 }
            if value == 1 { customTotal = 12 }
        }
    }

    private var numberSection: some View {
        Section("Chặn số cụ thể") {
            TextField("Vd: 0901234567", text: $numberInput)
                .keyboardType(.phonePad)
                .autocorrectionDisabled()
            Button("Thêm số") { addNumber() }
            ForEach(rules.numbers, id: \.self) { n in
                Text("+\(n)").font(.body.monospaced())
            }
            .onDelete { offsets in
                rules.numbers.remove(atOffsets: offsets)
                dirty = true
            }
        }
    }

    private var applySection: some View {
        Section {
            Button(dirty ? "Áp dụng thay đổi" : "Cập nhật lại danh sách") { commit() }
                .disabled(busy)
            Button("Xoá tất cả", role: .destructive) {
                rules.prefixes = []
                rules.numbers = []
                dirty = true
                commit()
            }
        } footer: {
            Text(dirty
                 ? "Có thay đổi chưa áp dụng — bấm “Áp dụng” để iOS nạp lại danh sách."
                 : "Danh sách đã được nạp vào iOS.")
        }
    }

    // MARK: - Derived

    private var allOn: Bool {
        var on = 0
        for s in statuses where s == .enabled { on += 1 }
        return on == Shared.extCount
    }

    private var currentTotal: Int {
        switch typeSel {
        case 0: return 11
        case 1: return 12
        default: return customTotal
        }
    }

    private var previewRange: (Int64, Int64)? {
        return Rules.range(digits: rules.normalize(prefixInput), total: currentTotal)
    }

    private var previewRow: some View {
        Group {
            if let r = previewRange {
                VStack(alignment: .leading, spacing: 2) {
                    Text("+\(r.0) → +\(r.1)").font(.caption.monospaced())
                    Text("~\((r.1 - r.0 + 1).formatted()) số").font(.caption)
                }
                .foregroundStyle(.secondary)
            } else {
                Text("Nhập đầu số để xem trước dải sẽ chặn")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func countText(_ i: Int) -> String {
        let start = Int64(i - 1) * Shared.perExt
        let n = rules.count(from: start, count: Shared.perExt)
        return n > 0 ? "~\(n.formatted()) số" : "trống"
    }

    private func rangeText(_ p: PrefixRule) -> String {
        guard let r = Rules.range(digits: p.digits, total: p.total) else { return "không hợp lệ" }
        return "+\(r.0) → +\(r.1) · ~\((r.1 - r.0 + 1).formatted()) số"
    }

    // MARK: - Actions

    private func openCallSettings() {
        CXCallDirectoryManager.sharedInstance.openSettings { _ in }
    }

    private func addPrefix() {
        let d = rules.normalize(prefixInput)
        guard Rules.range(digits: d, total: currentTotal) != nil else {
            message = "Đầu số không hợp lệ: phải ngắn hơn \(currentTotal) chữ số."
            return
        }
        var test = rules
        test.prefixes.append(PrefixRule(digits: d, total: currentTotal))
        test.prefixes = Array(Set(test.prefixes)).sorted { $0.id < $1.id }
        let need = test.totalCount()
        guard need <= Shared.totalMax else {
            message = "Vượt giới hạn: cần ~\(need.formatted()) số, tối đa \(Shared.totalMax.formatted()). Xoá bớt đầu số, hoặc tăng CBPerExt / thêm target CallExtN trong project.yml."
            return
        }
        rules = test
        prefixInput = ""
        message = ""
        dirty = true
    }

    private func addNumber() {
        let d = rules.normalize(numberInput)
        guard d.count >= 8, d.count <= 15, !rules.numbers.contains(d) else {
            message = "Số không hợp lệ hoặc đã có trong danh sách."
            return
        }
        rules.numbers.append(d)
        numberInput = ""
        message = ""
        dirty = true
    }

    private func commit() {
        guard !busy else { return }
        busy = true
        rules.save()

        var failed: [String] = []
        let g = DispatchGroup()
        for i in 1...Shared.extCount {
            g.enter()
            CXCallDirectoryManager.sharedInstance.reloadExtension(withIdentifier: Shared.extID(i)) { err in
                DispatchQueue.main.async {
                    if let e = err { failed.append("#\(i): \(e.localizedDescription)") }
                    g.leave()
                }
            }
        }
        g.notify(queue: .main) {
            busy = false
            dirty = false
            if failed.isEmpty {
                message = "Đã áp dụng: ~\(rules.totalCount().formatted()) số."
            } else {
                message = "Lỗi nạp: " + failed.joined(separator: " | ")
                    + " — nếu lỗi bộ nhớ, giảm CBPerExt trong project.yml rồi build lại."
            }
            refreshStatus()
        }
    }

    private func refreshStatus() {
        var arr = Array(repeating: CXCallDirectoryManager.EnabledStatus.unknown, count: Shared.extCount)
        let g = DispatchGroup()
        for i in 1...Shared.extCount {
            g.enter()
            CXCallDirectoryManager.sharedInstance.getEnabledStatusForExtension(withIdentifier: Shared.extID(i)) { s, _ in
                DispatchQueue.main.async {
                    if i - 1 < arr.count { arr[i - 1] = s }
                    g.leave()
                }
            }
        }
        g.notify(queue: .main) { statuses = arr }
    }
}
