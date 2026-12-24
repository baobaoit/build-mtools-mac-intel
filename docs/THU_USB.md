# Thử trên USB cứu hộ (task T0.8)

Mục đích: biết chắc macOS cho phép ghi thẳng vào EFI, và USB vẫn boot được sau khi ghi. CI chỉ thử được trên ổ ảo.

**Quy tắc:** SSD phải đang boot tốt, và **không ghi gì lên SSD** trong suốt bài thử. App thử nghiệm chỉ cho ghi vào ổ nối bằng USB. Đừng rút USB hay tắt máy khi đang ghi.

## 1. Cài app thử nghiệm

1. Mở [lần chạy CI 51529044479](https://github.com/baobaoit/build-mtools-mac-intel/actions/runs/51529044479), kéo xuống mục **Artifacts**, tải `spike-app`. Bạn cần đăng nhập GitHub. Đừng dùng bản của lần chạy cũ hơn. GitHub xoá bản tải này vào ngày 24/3/2027, nên hãy tải trước ngày đó.
2. Giải nén tới khi thấy `EFI Safe Spike.app`, kéo vào thư mục **Applications**.
3. Mở app. macOS sẽ chặn vì app không có chữ ký trả phí. Vào **System Settings → Privacy & Security**, kéo xuống, bấm **Open Anyway**.

## 2. Sao lưu cả hai ổ

1. Cắm USB, bấm **Refresh**.
2. Chọn EFI của **SSD**, bấm **1. Copy to This Mac**. Bước này chỉ đọc. Nếu EFI đang mount thì nó sẽ được unmount.
3. Chọn EFI của **USB**, bấm **1. Copy to This Mac**.
4. Trong Finder, bấm **Go → Go to Folder…**, dán `~/Library/Application Support/EFI Safe Spike`. Chép cả thư mục này sang một nơi khác, ví dụ ổ ngoài hoặc máy khác.

Đừng đăng các bản sao lưu này lên mạng. `config.plist` bên trong có số serial của máy bạn.

## 3. Ghi và khôi phục

1. Vẫn chọn EFI của **USB**, bấm **2. Write Test File to USB**. App thêm một file nhỏ `EFI-SAFE-TEST.TXT` vào EFI.
2. Bấm **3. Restore USB from Copy**. EFI trở về như cũ.
3. Bấm lại **2. Write Test File to USB**.

Mỗi lần, khung bên dưới phải có dòng `exit 0` và `was written and verified` hoặc `was restored and verified`. Nếu không, dừng lại, **đừng khởi động lại**, và gửi tôi nội dung trong khung.

## 4. Boot sau khi ghi

Khởi động lại, boot từ **USB**. Vào được macOS là đạt.

## 5. Khôi phục bằng Terminal, rồi boot lần nữa

App thử nghiệm không nhớ bản chép sau khi đóng, nên bước này dùng Terminal. Đây cũng là cách cứu USB nếu nó không boot được: boot từ SSD rồi làm đúng bước này.

1. Trong thư mục ở mục 2, tìm thư mục chép **đầu tiên** của USB. Tên có dạng `disk4s1 2026-12-24T…`.
2. Mở Terminal, gõ dòng dưới, thêm một dấu cách, kéo thư mục đó vào cửa sổ Terminal, rồi bấm Return:

   ```
   "/Applications/EFI Safe Spike.app/Contents/Resources/bin/efi-safe" restore
   ```

3. Kiểm tra tên ổ hiện ra đúng là USB. Gõ tên phân vùng được hỏi, ví dụ `disk4s1`, rồi nhập mật khẩu của máy. Terminal không hiện ký tự nào khi bạn gõ mật khẩu.
4. Khởi động lại, boot từ **USB** lần nữa. Vào được là đạt.

## 6. Báo lại cho tôi

| Câu hỏi | Trả lời |
|---|---|
| Copy SSD và USB có `exit 0` không? | |
| Hộp thoại mật khẩu của macOS có hiện không, mỗi thao tác hỏi mấy lần? | |
| macOS có hỏi thêm quyền nào khác không? | |
| Write và Restore có `exit 0` không? | |
| USB boot được sau khi ghi không? | |
| USB boot được sau khi khôi phục bằng Terminal không? | |

Nếu có lỗi, gửi kèm nội dung trong khung của app.
