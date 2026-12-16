# CallBlocker — iOS 17+ (5 Call Directory extensions)

Chặn cuộc gọi theo **đầu số** (chặn cả dải số) và theo **số cụ thể**, dùng CallKit
Call Directory. Không cần server, không cần jailbreak.

---

## 1. Build (trên Mac, ~5 phút)

```bash
brew install xcodegen          # nếu chưa có
cd CallBlocker
# sửa project.yml (xem mục 2), rồi:
xcodegen generate
open CallBlocker.xcodeproj
```

Chọn target **CallBlocker** → chọn máy thật (không dùng Simulator, extension
Call Directory không chạy trên Simulator) → bật *Automatically manage signing*
→ chọn Team → Run.

Lần đầu Xcode sẽ hỏi tạo App ID + App Group cho 6 target: bật tự động là xong.

## 2. Cấu hình — CHỈ sửa `project.yml`

Mở `project.yml`, Find & Replace 2 chuỗi rồi điền Team:

| Sửa gì | Giá trị mẫu |
|---|---|
| `com.example.callblocker` → bundle id của bạn | `com.tenban.callblocker` |
| `group.com.example.callblocker` → App Group của bạn | `group.com.tenban.callblocker` |
| `DEVELOPMENT_TEAM: ""` | `ABCDE12345` |

Không cần sửa file Swift nào — `Shared/Shared.swift` đọc bundle id, App Group,
số extension và giới hạn số từ Info.plist (các key `CBAppBundleID`, `CBAppGroup`,
`CBExtCount`, `CBPerExt`, `CBExtIndex` do `project.yml` sinh ra).

Sửa xong, chạy để kiểm tra cho chắc:

```bash
python3 Tools/check_project.py     # bắt lệch bundle id / app group / index
python3 Tools/verify_ranges.py     # test thuật toán chia dải
```

## 3. Dùng

1. Cài đặt › Điện thoại › **Chặn cuộc gọi & Nhận diện** › bật **CallBlocker 1…5**.
2. Mở app: chọn loại số (**Di động 11** / **Máy bàn 12** / Tự chọn), nhập đầu số
   (`024`, `+8424`, `1900`, `849612`…), app hiện **xem trước dải sẽ chặn** → bấm *Thêm đầu số*.
3. Thêm số cụ thể nếu cần → bấm **Áp dụng** (thanh trên cùng).
4. Chặn số lạ: Cài đặt › Điện thoại › **Tắt tiếng người gọi không xác định**.

Quy ước số Việt Nam: di động = `84` + 9 số = **11**; máy bàn = `84` + mã tỉnh 2 số + 8 số = **12**.
Nhập sai loại (ví dụ 024 mà để 11) thì dải chặn sẽ lệch — app có ô xem trước để thấy ngay.

## 4. Giới hạn thật của iOS (quan trọng, đọc trước khi tham)

Mỗi extension chỉ nạp được **khoảng 1–2 triệu số** rồi bị iOS kill vì hết bộ nhớ
(lỗi reload "The operation couldn't be completed"). Vì vậy:

| Cấu hình | Số số | Thực tế |
|---|---|---|
| `CBPerExt: 1500000`, 5 extension (mặc định) | 7.500.000 | chạy được |
| `CBPerExt: 25000000`, 5 extension (bản cũ) | 125.000.000 | **sẽ chết** — extension bị kill, reload lỗi |

- Chặn **024** (máy bàn Hà Nội) = **100 triệu số** → cần ~67 extension ⇒ không khả thi.
  Nếu cần chặn 024, hãy chặn dải hẹp hơn (`84243`, `84246`…) hoặc thêm số cụ thể.
- Muốn nhiều số hơn: tăng `CBPerExt` (thử 2.000.000) rồi test; hoặc thêm target
  `CallExt6`, `CallExt7`… (copy 1 block trong `project.yml`, đổi 4 chỗ: tên target,
  `PRODUCT_BUNDLE_IDENTIFIER`, `info.path`, `CBExtIndex`), thêm vào `dependencies`
  của app và tăng `CBExtCount` ở **cả 6** block. Sau đó chạy lại `check_project.py`.
- Nếu app báo "Lỗi nạp…" → giảm `CBPerExt` (800000) rồi build lại.

## 5. Cách chia tải

Danh sách số được gộp thành các khoảng liên tiếp, sắp xếp tăng dần rồi cắt thành
từng đoạn `CBPerExt` số. Extension thứ i (theo `CBExtIndex`) chỉ nạp đoạn thứ i.
Trong một extension: số đầu mỗi khoảng dùng `addBlockingEntry(with:)`, các số sau
dùng `addBlockingEntry(withNextSequentialPhoneNumber:)` — bắt buộc, vì API
"sequential" cần một số đứng trước.

## 6. Checklist test trên máy thật

- [ ] Bật đủ 5 extension trong Cài đặt, app hiện 5/5 màu xanh
- [ ] Thêm `849612` (di động 11) → xem trước ~100.000 số → Áp dụng → "Đã áp dụng"
- [ ] Gọi thử từ số trong dải → máy không đổ chuông
- [ ] Gọi từ số ngoài dải → vẫn đổ chuông (đảm bảo không chặn oan)
- [ ] Tắt 1 extension → app báo cam đúng extension đó
- [ ] Xoá hết → Áp dụng → số bị chặn trước đó gọi vào được
- [ ] Thêm ~1.5 triệu số → Áp dụng xong không lỗi (nếu lỗi: giảm CBPerExt)

## 7. Đã sửa gì so với bản gửi ban đầu

| # | Vấn đề | Hậu quả | Đã sửa |
|---|---|---|---|
| 1 | `perExt = 25.000.000` | extension bị iOS kill, reload lỗi, không chặn được gì | về 1.500.000, chỉnh được từ `project.yml` (`CBPerExt`) |
| 2 | Số đầu mỗi khoảng gọi `addBlockingEntry(withNextSequential…)` khi chưa có số trước | entry đầu bị bỏ / lỗi API | số đầu dùng `addBlockingEntry(with:)`, phần còn lại mới sequential |
| 3 | Bundle id / App Group khai báo 2 nơi (Swift + project.yml) | đổi tên app là trạng thái extension đọc sai → luôn báo 0/5 | đọc từ Info.plist, một nguồn duy nhất là `project.yml` |
| 4 | Index extension lấy bằng `bundleIdentifier.suffix(1)` | thêm CallExt10 là sai; đổi bundle id cũng sai | đọc `CBExtIndex` từ Info.plist |
| 5 | Lưu/đọc bằng Codable cứng | thêm field mới → mất sạch danh sách đã nhập | decode "dễ tính", thiếu key thì lấy mặc định |
| 6 | Không có xem trước dải số, dễ nhập sai tổng chữ số | chặn sai dải, không biết mình vừa chặn 10 triệu số | chọn loại số + xem trước `+8496… → +8496…` và số lượng |
| 7 | Mỗi lần thêm 1 số là reload cả 5 extension | chậm, dễ lỗi dây chuyền | có trạng thái "chưa áp dụng" + nút **Áp dụng** một lần |
| 8 | Không thấy extension nào bật/tắt, không biết cái nào lỗi | khó debug | bảng trạng thái từng extension + số số nó phụ trách |
| 9 | Lỗi reload không rõ lý do | không biết phải giảm perExt hay do extension chưa bật | báo lỗi theo từng extension + gợi ý giảm CBPerExt |
| 10 | Không có công cụ test | sửa logic là phải build lên máy mới biết | `Tools/verify_ranges.py` + `Tools/check_project.py` |

## 8. Ghi chú

- Thư mục `Tools/` chỉ dùng để test trên Mac/PC, không nằm trong app bundle.
- `App/Info.plist`, `CallExt/InfoN.plist`, `*.entitlements` **không** có sẵn trong
  repo — `xcodegen generate` sinh ra từ `project.yml`. Muốn đổi gì thì sửa
  `project.yml`, đừng sửa file sinh ra.
- Chưa có App Icon. Muốn có: tạo `App/Assets.xcassets/AppIcon.appiconset` (1024×1024)
  và thêm `- path: App/Assets.xcassets` vào `sources` của target app.
