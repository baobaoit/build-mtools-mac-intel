# Dùng app BaoEFI

> **Chưa dùng app này để ghi lên SSD.** Chờ tới khi bài thử trên USB trong [THU_USB.md](THU_USB.md) đạt. Trước lúc đó bạn vẫn có thể chép EFI (chỉ đọc), chọn thư mục và xem các thay đổi.

Cần: Mac Intel, macOS 26, OpenCore từ 0.6.7. Nên có USB cứu hộ boot được.

## Cài

1. Tải app. Cả hai nơi đều cần đăng nhập GitHub:
   - **Bản để thử:** mở [workflow `app`](https://github.com/baobaoit/build-mtools-mac-intel/actions/workflows/app.yml), chọn lượt chạy mới nhất có dấu xanh, kéo xuống mục **Artifacts**, tải file có tên bắt đầu bằng `BaoEFI-`. GitHub xoá file sau 30 ngày.
   - **Bản chính thức:** mục [Releases](https://github.com/baobaoit/build-mtools-mac-intel/releases), tải `BaoEFI.zip`. Hiện chưa có bản nào.
2. Giải nén tới khi thấy `BaoEFI.app`, kéo vào thư mục **Applications**.
3. Mở app. macOS sẽ chặn vì app không có chữ ký trả phí. Vào **System Settings → Privacy & Security**, kéo xuống, bấm **Open Anyway**. Chỉ phải làm một lần cho mỗi bản.

Không cần cài thêm gì. `efi-safe` và mtools nằm sẵn trong app. Xem mình đang dùng bản nào ở menu **BaoEFI → About BaoEFI**.

**Tạo một bản để thử:** mở [workflow `app`](https://github.com/baobaoit/build-mtools-mac-intel/actions/workflows/app.yml), bấm **Run workflow**, chọn nhánh, rồi bấm nút xanh.

| Ô "Also write and restore an EFI on a virtual disk" | Thời gian | Tên file | Dùng để |
|---|---|---|---|
| Tắt | Khoảng 5 phút | `BaoEFI-0.0.3-31dc548` | Xem app, thử Copy |
| Bật | Khoảng 21 phút | `BaoEFI-0.0.4-31dc548-write-tested` | Thử Write và Restore trên USB |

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
| Mọi thứ nằm ngoài `EFI/OC`, ví dụ của Windows | Không đụng tới, không cảnh báo |

Khi còn vấn đề, nút **Review Changes** bị khoá. Mỗi vấn đề có ghi cách sửa.

### Thiết lập riêng của từng ổ

Trong `config.plist` có vài mục thuộc về ổ, không thuộc về thư mục của bạn. App ghép chúng vào bản sắp ghi. Thư mục của bạn không bị sửa.

| Mục | Ổ USB | SSD và mọi ổ không phải USB |
|---|---|---|
| `Target` | Theo thư mục | Luôn là 3, OpenCore không ghi file log |
| `ApplePanic` | Theo thư mục | Giữ của ổ |
| Serial (`MLB`, `ROM`, `SystemSerialNumber`, `SystemUUID`) | Giữ của ổ | Giữ của ổ |

- Các mục này nằm dưới dòng `config.plist` ở bước Edit. Mục nào có mũi tên lên xuống thì bấm vào để đổi giữa **Keep from EFI** và **Use folder**. Bấm **Reload** thì trở về như bảng trên.
- Thư mục có thể để serial mẫu. App chỉ chặn khi bản sắp ghi còn serial mẫu, nghĩa là ổ đích cũng chưa có serial thật. App nói rõ mục nào chưa phải serial thật, trên EFI và trong thư mục. `SystemUUID` trống hoặc là `OEM` thì không sao.
- Muốn đổi serial của ổ thì điền serial thật vào `config.plist` trong thư mục, bấm **Reload**, rồi chọn **Use folder**. Nếu thư mục nằm trong một repo Git, trả lại serial mẫu trước khi commit.
- Muốn tìm lỗi boot thì boot bằng USB, vì `Target` trên SSD luôn là 3.

### Danh sách ổ

Cắm hoặc rút ổ thì danh sách tự cập nhật. Muốn cập nhật ngay, bấm nút mũi tên tròn cạnh chữ **EFI Partitions**. Nếu không đọc được danh sách, app giữ danh sách cũ, làm mờ và ghi rõ giờ của nó. Nút bị khoá khi đang chép hoặc đang ghi.

### Tải `ocvalidate` bị kẹt

App tự dừng nếu 20 giây không kết nối được, 30 giây gần như không nhận được gì, hoặc quá 5 phút, rồi tự thử lại một lần. Vẫn không được thì có nút **Try Again**. Backup vừa chép vẫn còn.

## Khi ghi không thành công

| App báo | Nghĩa là | Việc cần làm |
|---|---|---|
| The write did not start, macOS did not allow the write | Chưa ghi gì, EFI vẫn như cũ | Đọc lý do trên màn hình, hoặc bấm **Show Log** |
| The EFI has changed since it was copied | Chưa ghi gì | Copy lại từ đầu |
| This drive is connected in another way than before | Chưa ghi gì. Ổ đổi từ USB sang kiểu khác hoặc ngược lại, nên luật đã khác | Nối lại như cũ, hoặc Copy lại từ đầu |
| Your original EFI was put back | Ghi lỗi, đã khôi phục bản gốc | EFI vẫn như cũ. Kiểm tra ổ trước khi thử lại |
| **The EFI is damaged. Do not restart this Mac.** | Ghi lỗi và khôi phục cũng lỗi | **Đừng khởi động lại.** Bấm **Restore Backup Now…** |
| The write was cut off | Mất điện hoặc máy tắt khi đang ghi | Bấm **Restore Backup Now…** |
| It is not known how the last write ended | App không đọc được ghi chép của lần ghi trước, log cũng không đủ rõ | Chọn ổ và một Backup để khôi phục. Nếu máy và các ổ vẫn chạy tốt thì bấm **Ignore…** |

App bị tắt đột ngột khi đang ghi thì việc ghi vẫn chạy tiếp. Mở lại app để xem kết quả. Nếu app bị tắt khi hộp thoại mật khẩu còn mở thì nhập mật khẩu vào đó cũng không ghi gì.

## Backup

- Bấm vào một Backup ở bên trái để khôi phục. App sao lưu EFI hiện tại trước, nên macOS có thể hỏi mật khẩu hai lần.
- Bấm nút **…** cạnh Backup để xuất ra ổ khác, đánh dấu **Known Good** hoặc xoá. App không bao giờ tự xoá Backup.
- Xuất ra ổ ngoài xong thì **Eject** ổ rồi mới rút.
- Backup nằm trong `~/Library/Application Support/BaoEFI/Backups`, mỗi bản khoảng 200 MB.
- `config.plist` trong Backup có số serial của máy. Đừng đăng lên mạng.

### Khôi phục thay đổi những gì

| Tình trạng EFI hiện tại | App khôi phục | File ngoài `EFI/OC`, ví dụ Windows |
|---|---|---|
| Hệ thống file tốt, mọi file đều đọc được | Chỉ `EFI/OC` | Giữ như hiện tại. App so từng file trước khi ghi |
| Hệ thống file có lỗi, hoặc có file không đọc được | Dừng, chưa ghi gì. Hỏi bạn có muốn khôi phục cả phân vùng không | Trở về như trong Backup, nếu bạn đồng ý |
| Lần ghi trước bị ngắt, hoặc ghi lỗi mà không tự khôi phục được | Cả phân vùng | Trở về như trong Backup |

Khôi phục lên SSD thì `Target` về 3 dù trong Backup là số khác. Nếu không sửa được an toàn, app báo trước rồi trả lại đúng nguyên bản. Khôi phục cả phân vùng thì luôn đúng nguyên bản, và xong sẽ có nút **Set to 3…** nếu cần.

Nếu EFI không đủ chỗ, app dừng và cho biết còn thiếu bao nhiêu.

### Máy không boot được sau khi ghi

1. Boot từ USB cứu hộ vào macOS trên SSD.
2. Mở BaoEFI, chọn ổ SSD, bấm vào Backup gần nhất chạy tốt, bấm **Restore EFI/OC…**. Nếu app báo cả phân vùng bị hỏng, bấm **Restore Whole Partition…**.

Không mở được app thì dùng Terminal. Lệnh này khôi phục **cả phân vùng EFI**. Gõ dòng dưới, thêm một dấu cách, kéo thư mục Backup vào cửa sổ, rồi bấm Return:

```
"/Applications/BaoEFI.app/Contents/Resources/bin/efi-safe" restore
```
