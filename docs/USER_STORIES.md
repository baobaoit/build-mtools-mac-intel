# User stories: app BaoEFI

| | |
|---|---|
| Trạng thái | **Đã duyệt** ngày 2026-12-24 |
| Cập nhật | 2027-01-02. US-16 và US-17 đã duyệt phác thảo, **chưa có trong app** |
| Tài liệu liên quan | [PLAN.md](PLAN.md), [TASKS.md](TASKS.md) |

Người dùng duy nhất là **bạn**: dùng Hackintosh, macOS 26, OpenCore 1.0.8, hay sửa `config.plist` và kext, từng bị kext rỗng sau khi unmount EFI.

"Màn hình" là số thứ tự trong bộ 11 ảnh đã duyệt.

## A. Chuẩn bị

### US-01 Thấy các phân vùng EFI (màn hình 1)
Tôi muốn thấy EFI của SSD và USB để chọn đúng ổ.
- Mỗi phân vùng hiện tên ổ, trong máy hay USB, mã `diskNsM`, dung lượng.
- Cắm hoặc rút USB thì danh sách tự cập nhật, kể cả sau khi vừa báo lỗi.
- Có nút Refresh cạnh tiêu đề danh sách. Đang chép hoặc đang ghi thì nút bị khoá.
- Đọc danh sách thất bại thì giữ danh sách cũ, làm mờ, ghi rõ giờ và cho thử lại.
- Không có phân vùng EFI nào thì hiện thông báo rõ ràng.
- Hai ổ trùng UUID thì cả hai bị khoá, kèm lý do.

### US-02 Chép EFI ra máy (màn hình 1, 2)
Tôi muốn chép EFI ra máy để không sửa trực tiếp trên SSD.
- Hỏi mật khẩu đúng một lần.
- Mỗi lần chép tạo một Backup có ngày giờ.
- Thiếu chỗ trống, sai mật khẩu, hoặc hai lần đọc khác nhau thì dừng và không để lại Backup dở dang.
- EFI đang mount thì app báo trước rằng nó sẽ được unmount.
- EFI đang có sẵn kext rỗng thì app báo ngay, vẫn cho sửa.

### US-03 Tự nhận diện OpenCore và tải ocvalidate (màn hình 2)
Tôi muốn app tự biết phiên bản để không phải chọn.
- Nhận diện riêng cho từng SSD, USB.
- Chỉ tải từ GitHub chính thức của Acidanthera. Đã tải rồi thì dùng lại, không cần mạng.
- `ocvalidate` phải tự báo đúng phiên bản thì mới được dùng.
- Mất mạng thì báo lỗi và cho thử lại, Backup vẫn còn.
- Tải bị kẹt thì tự dừng và tự thử lại một lần, không bao giờ chờ mãi.

### US-04 Không nhận diện được phiên bản (màn hình 3)
Tôi muốn bị chặn thay vì kiểm tra theo luật sai.
- Không cho sang bước Edit, có giải thích lý do.
- Có nút kiểm tra bản phát hành mới.
- EFI không có OpenCore (USB trống, USB cài Windows) thì báo riêng là "OpenCore not found".

## B. Sửa

### US-05 Chọn thư mục đã chuẩn bị (màn hình 4)
Tôi muốn chọn thư mục chứa `config.plist` để app tự đọc.
- Thư mục không có `config.plist` thì báo ngay.
- App không bao giờ ghi vào thư mục này.
- Lần sau app nhớ thư mục đã chọn.
- Bấm Reload thì đọc lại và kiểm tra lại từ đầu, trên một bản chép mới lấy từ Backup.

### US-06 Xem khác biệt (màn hình 5)
Tôi muốn biết chính xác cái gì sẽ thay đổi.
- Mỗi mục hiện phiên bản trên EFI, trong thư mục, và kết quả theo bảng ở mục 4 của kế hoạch.
- Thư mục chỉ có vài kext vừa sửa thì các kext khác vẫn được giữ.
- File ẩn như `.DS_Store`, `._*` không bao giờ được chép.
- Dưới `config.plist` có các thiết lập riêng của ổ và kết quả của từng mục (US-14).
- Không có gì khác biệt thì báo "No changes" và không cho ghi.

### US-07 Bị chặn khi có vấn đề (màn hình 6)
Tôi muốn app chặn trước khi SSD bị hỏng, và chỉ cách sửa.
- Chặn khi: kext rỗng hoặc bị cắt cụt, kext không khớp `config.plist`, thiếu file được khai báo, `OpenRuntime.efi` sai phiên bản, Vault bật, plist hỏng, còn serial mẫu, `ocvalidate` báo lỗi, EFI không đủ chỗ.
- Mỗi vấn đề nêu tên file và cách sửa.
- Nút đi tiếp bị khoá cho tới khi hết vấn đề. Không có cách bỏ qua.

### US-14 Giữ thiết lập riêng của từng ổ (màn hình 5 đến 7, 11)
Tôi muốn dùng chung một thư mục cho SSD và USB mà không làm mất thiết lập riêng của chúng.
- SSD luôn có `Target` là 3 để không ghi file log khi boot. USB theo thư mục, để tìm lỗi boot.
- Serial của ổ đích được giữ, trên cả SSD và USB. `ApplePanic` của SSD cũng vậy.
- Ổ ngoài không nối bằng USB theo luật của SSD.
- Mục nào đổi được nguồn thì đổi ngay trên dòng đó. `Target` trên SSD không đổi được.
- Còn serial mẫu, serial trống, hoặc `Automatic` tắt thì không cho ghi, và nói rõ mục nào cần sửa. `SystemUUID` trống hoặc là `OEM` thì cho qua.
- Không đọc được giá trị trên EFI, thư mục dành cho mẫu máy khác, hoặc EFI đang tắt `Automatic`, thì dừng và hỏi tôi.
- Không bao giờ hiện số serial, kể cả trong log và thông báo lỗi.
- Khôi phục `EFI/OC` lên SSD thì `Target` về 3 nếu làm được. Không làm được thì cảnh báo trước khi ghi.
- Không bao giờ sửa thư mục của tôi.

### US-16 Nâng cấp OpenCore từ thư mục (màn hình 5 đến 7)
Tôi muốn đưa OpenCore mới trong thư mục của tôi lên ổ, và được chặn nếu còn thiếu thứ gì.
- `OpenCore.efi` hai bên khác nhau thì tôi chọn **Keep from EFI** hoặc **Use folder**. Tôi chưa chọn thì app không bao giờ thay file này.
- Chỉ nhận bản chính thức, mới hơn, hoặc cùng bản khác RELEASE/DEBUG. Không được chọn thì có lý do.
- Mọi kiểm tra theo bản sẽ nằm trên ổ sau khi ghi.
- Driver đi kèm còn là bản cũ, hoặc menu boot thiếu file bắt buộc, thì bị chặn và nêu đúng tên file.
- Hình và font tôi đã có trên ổ không bao giờ bị ghi đè.
- Sửa thư mục rồi bấm Reload thì không phải chọn lại.
- Trước khi ghi, app nói rõ nó không biết máy có boot được hay không, và nhắc thử USB trước.
- Muốn lùi lại thì khôi phục Backup.
- Tôi không nâng cấp thì mọi thứ được ghi như trước.

### US-17 Biết key nào thiếu hoặc thừa (màn hình 6)
Tôi muốn biết chính xác phải sửa gì trong `config.plist`, và tự tay sửa.
- Mỗi key thiếu hiện một lần, kèm vị trí, giá trị mặc định và nút **Copy**.
- Thiếu `HideVerbose` thì nêu tên từng driver.
- Key mà app chưa biết thì nói là chưa biết, không đoán giá trị.
- App không bao giờ tự thêm key, và không sửa thư mục của tôi.

## C. Ghi

### US-08 Xem lại trước khi ghi (màn hình 7)
Tôi muốn hiểu app sắp làm gì trước khi nó làm thật.
- Hiện mọi thay đổi, ổ đích, Backup sẽ dùng, và các bước sắp chạy.
- `config.plist` ghi rõ mục nào được giữ hoặc đặt lại, không hiện số serial.
- Chưa có gì được ghi cho tới khi tôi bấm nút Write và nhập mật khẩu.

### US-09 Ghi an toàn (màn hình 8, 9)
Tôi muốn chắc chắn dữ liệu trên SSD đúng như bản đã kiểm tra.
- Ghi xong phải đọc lại và so khớp thì mới báo thành công.
- EFI đã thay đổi từ lúc chép thì không ghi, yêu cầu Copy lại.
- Khi đang ghi không đóng được cửa sổ hay thoát app.
- Ghi xong thì phiên sửa kết thúc.

### US-10 Ghi lỗi thì được khôi phục (màn hình 10)
Tôi muốn EFI trở về như cũ nếu ghi thất bại.
- Phân biệt rõ ba trường hợp: chưa ghi gì, đã khôi phục bản gốc, khôi phục thất bại.
- `efi-safe` từ chối ghi thì hiện đúng lý do nó nêu.
- Chỉ nói "có thể đã hỏng" khi thật sự có thể đã ghi.
- Khôi phục thất bại thì cảnh báo đừng khởi động lại và cho thử khôi phục lại ngay.
- Các chỉnh sửa vẫn còn, và xem được log.

### US-11 App bị tắt giữa lúc ghi
Tôi muốn biết kết quả dù app bị tắt đột ngột.
- Việc ghi vẫn chạy đến hết.
- Mở lại app thì thấy ngay: đang ghi, đã xong, hay đã khôi phục.
- Đang có một lần ghi chưa xong thì không cho bắt đầu lần khác.
- App đã tắt mà việc ghi chưa bắt đầu thì không ghi nữa.
- Ghi chép của lần ghi trước bị hỏng thì app tự xem log. Log không đủ rõ thì hỏi tôi.

## D. Backup

### US-12 Khôi phục từ Backup (màn hình 11)
Tôi muốn quay lại một thời điểm cũ khi máy không boot được.
- Chỉ hiện Backup thuộc đúng phân vùng đang chọn.
- Chỉ `EFI/OC` trở về như cũ, mọi thứ khác như Windows giữ nguyên. Riêng `Target` trên SSD theo US-14.
- Cả phân vùng EFI bị hỏng thì app dừng, giải thích, và chỉ khôi phục cả phân vùng khi tôi đồng ý.
- Tự sao lưu trạng thái hiện tại trước khi khôi phục. Vì là hai việc, macOS có thể hỏi mật khẩu hai lần.
- File Backup đã bị thay đổi thì không cho dùng.
- Dùng được cả khi máy đang boot từ USB cứu hộ.

### US-13 Xuất và quản lý Backup (thanh bên)
Tôi muốn giữ Backup ở nơi khác và đánh dấu bản tốt.
- Xuất ra ổ khác, đọc lại từ ổ đó để so khớp, rồi nhắc Eject trước khi rút.
- Đánh dấu "Known good".
- Không bao giờ tự xoá. Hiện dung lượng để bạn quyết định.
- Xoá Backup có hỏi lại. Bản "Known good" phải bỏ đánh dấu trước.

## E. Log

### US-15 Xem app đã làm gì (cửa sổ Log)
Tôi muốn biết app đã làm gì và lỗi gì đã xảy ra, kể cả những lần mở trước.
- Mở từ thanh menu, **Window → Log** hoặc ⌥⌘L, kể cả khi app đang ghi.
- Dòng mới nhất ở trên. Lọc được cảnh báo và lỗi, và tìm được theo chữ.
- Dòng về một lần ghi thì mở được log từng bước của lần đó.
- Chép được để gửi cho người khác: không có số serial, không có tên thư mục người dùng.
- Không ghi được log thì app vẫn chạy bình thường.

## Đối chiếu với những gì đã thảo luận

| Mong muốn của bạn | User story | Đáp ứng? |
|---|---|---|
| Đọc ghi EFI an toàn, không phụ thuộc flush khi unmount | US-02, US-09 | Có |
| Không bị kext rỗng nữa | US-02, US-07 | Có |
| Không đụng Finder, `cp`, driver FAT | US-02, US-09 | Có, trừ khi EFI đang mount sẵn: phải unmount qua macOS |
| Hiểu lệnh sẽ làm gì trước khi chạy (dry run) | US-08 | Có |
| Chọn thư mục đã chỉnh sửa | US-05, US-06 | Có |
| Chép cả ACPI và Drivers | US-06 | Có |
| Chặn khi kext không khớp hoặc `ocvalidate` lỗi | US-07 | Có |
| Tự nhận diện OpenCore cho SSD và USB | US-03, US-04 | Có |
| Không nâng cấp OpenCore khi chưa được tôi chọn | US-05, US-16 | Có |
| Nâng cấp OpenCore bằng file trong thư mục | US-16 | Chưa làm |
| Báo key thiếu để tôi tự sửa | US-17 | Chưa làm |
| SSD không ghi log khi boot, USB và thư mục thì có, không mất serial | US-14 | Có, trừ khi khôi phục một Backup mà `Target` không sửa được an toàn: app cảnh báo trước |
| Hỏi mật khẩu một lần, không hỏng khi tắt cửa sổ | US-02, US-11 | Có |
| Chỉ tập trung vào `EFI/OC`, không đụng bên ngoài | US-06, US-12 | Có, trừ khi cả phân vùng hỏng và bạn đồng ý khôi phục hết |
| An toàn khi mất điện | US-12 | **Một phần**: không ngăn được, chỉ khôi phục được từ USB cứu hộ |
| Thử trên máy thật trước khi tin dùng | Giai đoạn 0 và 5 | Có |
