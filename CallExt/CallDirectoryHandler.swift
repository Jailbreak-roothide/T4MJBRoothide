import Foundation
import CallKit

// Dùng chung cho CallExt1...CallExt5.
// Mỗi extension tự biết mình là số mấy qua Info.plist (CBExtIndex) và chỉ nạp phần của mình.

final class CallDirectoryHandler: CXCallDirectoryProvider, CXCallDirectoryExtensionContextDelegate {

    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        context.delegate = self

        // Luôn ghi lại toàn bộ danh sách (reload incremental cần xoá trước)
        if context.isIncremental {
            context.removeAllBlockingEntries()
        }

        let index = max(1, Shared.extIndex)
        let start = Int64(index - 1) * Shared.perExt
        let ranges = Rules.load().slice(from: start, count: Shared.perExt)

        for (lo, hi) in ranges {
            // addBlockingEntry(with:) cho số đầu mỗi khoảng — bắt buộc, vì
            // addBlockingEntry(withNextSequential...) cần một số đứng trước đó.
            context.addBlockingEntry(with: CXCallDirectoryPhoneNumber(lo))
            var n = lo + 1
            while n <= hi {
                context.addBlockingEntry(withNextSequentialPhoneNumber: CXCallDirectoryPhoneNumber(n))
                n += 1
            }
        }

        context.completeRequest()
    }

    func requestFailed(for extensionContext: CXCallDirectoryExtensionContext, withError error: Error) {
        // Xem lý do trong Console.app (lọc "CallExt") khi reload bị lỗi
        NSLog("[CallBlocker][CallExt\(Shared.extIndex)] FAILED: \(error.localizedDescription)")
    }
}
