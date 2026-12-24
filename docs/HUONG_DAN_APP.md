# Dùng app BaoEFI

> **Chưa dùng app này để ghi lên SSD.** Chờ tới khi bài thử trên USB trong [THU_USB.md](THU_USB.md) đạt. Trước lúc đó bạn vẫn có thể chép EFI (chỉ đọc), chọn thư mục và xem các thay đổi.

Cần: Mac Intel, macOS 26, OpenCore từ 0.6.7. Nên có USB cứu hộ boot được.

## Cài

1. Mở lần chạy CI mới nhất đã đạt trong tab **Actions** trên GitHub, ví dụ [lần chạy 51551748514](https://github.com/baobaoit/build-mtools-mac-intel/actions/runs/51551748514), kéo xuống mục **Artifacts**, tải `BaoEFI`. Bạn cần đăng nhập GitHub.
2. Giải nén tới khi thấy `BaoEFI.app`, kéo vào thư mục **Applications**.
3. Mở app. macOS sẽ chặn vì app không có chữ ký trả phí. Vào **System Settings → Privacy & Security**, kéo xuống, bấm **Open Anyway**. Chỉ phải làm một lần cho mỗi bản.

Không cần cài thêm gì. `efi-safe` và mtools nằm sẵn trong app.

## Sửa EFI

1. **Copy.** Chọn ổ ở bên trái, bấm **Copy to This Mac**, nhập mật khẩu của máy. App đọc EFI hai lần, so khớp, rồi lưu thành một Backup. Nếu EFI đang mount thì macOS unmount nó trước.
   App tự nhận ra phiên bản OpenCore và tải đúng bản `ocvalidate`. Lần đầu cần có mạng.
2. **Edit.** Bấm **Choose Folder…**, chọn thư mục có `config.plist`. `Kexts`, `ACPI`, `Drivers` phải nằm cạnh file đó. App chỉ đọc thư mục này.
   Sửa xong file trong thư mục thì bấm **Reload**.
3. **Review.** Xem lại những gì sẽ thay đổi.
4. **Write.** Bấm **Write to …**, nhập mật khẩu. Đừng tắt máy hay rút ổ. App ghi, đọc lại và so từng byte.

### App xử lý từng file ra sao

| Trường hợp | App làm gì |
|---|---|
| Có trong thư mục, khác trên EFI | Thay bản trên EFI |
| Có trong thư mục, chưa có trên EFI | Thêm |
| Kext không có trong thư mục, `config.plist` có nhắc | Giữ bản trên EFI |
| Kext trên EFI mà `config.plist` không nhắc | Xoá khỏi EFI |
| Kext trong thư mục mà `config.plist` không nhắc | Chặn, bạn phải sửa một trong hai |
| File thừa trong `ACPI`, `Drivers` trên EFI | Để nguyên |
| `OpenCore.efi`, `Tools`, `Resources` | Không đụng tới. App không nâng cấp OpenCore |

Khi còn vấn đề, nút **Review Changes** bị khoá. Mỗi vấn đề có ghi cách sửa.

## Khi ghi không thành công

| App báo | Nghĩa là | Việc cần làm |
|---|---|---|
| The write did not start, macOS did not allow the write | Chưa ghi gì, EFI vẫn như cũ | Bấm **Show Log** để xem lý do |
| The EFI has changed since it was copied | Chưa ghi gì | Copy lại từ đầu |
| Your original EFI was put back | Ghi lỗi, đã khôi phục bản gốc | EFI vẫn như cũ. Kiểm tra ổ trước khi thử lại |
| **The EFI is damaged. Do not restart this Mac.** | Ghi lỗi và khôi phục cũng lỗi | **Đừng khởi động lại.** Bấm **Restore Backup Now…** |
| The write was cut off | Mất điện hoặc máy tắt khi đang ghi | Bấm **Restore Backup Now…** |

App bị tắt đột ngột khi đang ghi thì việc ghi vẫn chạy tiếp. Mở lại app để xem kết quả.

## Backup

- Bấm vào một Backup ở bên trái để khôi phục. App sao lưu EFI hiện tại trước, nên macOS có thể hỏi mật khẩu hai lần.
- Bấm nút **…** cạnh Backup để xuất ra ổ khác, đánh dấu **Known Good** hoặc xoá. App không bao giờ tự xoá Backup.
- Backup nằm trong `~/Library/Application Support/BaoEFI/Backups`, mỗi bản khoảng 200 MB.
- `config.plist` trong Backup có số serial của máy. Đừng đăng lên mạng.

### Máy không boot được sau khi ghi

1. Boot từ USB cứu hộ vào macOS trên SSD.
2. Mở BaoEFI, chọn ổ SSD, bấm vào Backup gần nhất chạy tốt, bấm **Restore to …**.

Không mở được app thì dùng Terminal. Gõ dòng dưới, thêm một dấu cách, kéo thư mục Backup vào cửa sổ, rồi bấm Return:

```
"/Applications/BaoEFI.app/Contents/Resources/bin/efi-safe" restore
```
