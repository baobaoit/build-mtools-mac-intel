# Kế hoạch: app BaoEFI (SwiftUI)

| | |
|---|---|
| Trạng thái | **Đã duyệt** ngày 2026-12-24 |
| Cập nhật | 2027-01-02. Phần nâng cấp OpenCore (D29 đến D35) đã chốt, phác thảo đã duyệt, **chưa có trong app**. Việc cần làm nằm ở giai đoạn 9 và 10 của `TASKS.md` |
| Tài liệu liên quan | [USER_STORIES.md](USER_STORIES.md), [TASKS.md](TASKS.md) |

## 1. Mục tiêu

Cập nhật `config.plist`, kext, ACPI và driver của OpenCore trên phân vùng EFI mà không mount EFI, và không để lại EFI hỏng khi có lỗi.

**Không làm trong bản đầu:** sửa nội dung `config.plist` (trừ các thiết lập riêng của từng ổ ở mục 4), tự tải kext, hỗ trợ Vault, USB định dạng MBR, phát hành cho người khác.

**Thêm sau bản đầu:** chép `OpenCore.efi` từ thư mục của bạn để nâng cấp OpenCore trên ổ. App vẫn không tự tải bộ OpenCore về để cài, và không tự thêm key vào `config.plist`.

## 2. Những gì đã chốt

| # | Quyết định |
|---|---|
| D1 | App là lớp vỏ. Mọi thao tác đọc, ghi, khôi phục phân vùng do `efi-safe` làm |
| D2 | Không mount EFI, không dùng Finder, `cp` hay driver FAT của macOS |
| D3 | Luồng 4 bước: Copy, Edit, Review, Write |
| D4 | Bước Edit: chọn thư mục chứa `config.plist`. App chỉ đọc thư mục này |
| D5 | Chép `config.plist`, `Kexts`, `ACPI`, `Drivers`. Bỏ qua `Tools`. `OpenCore.efi` và `Resources` chỉ được chép khi bạn chọn nâng cấp (D29, D32) |
| D6 | `config.plist` quyết định kext nào được chép, giữ, xoá hay chặn (mục 4) |
| D7 | ACPI và Drivers: chỉ chép file được khai báo, bỏ qua file thừa, không xoá gì trên EFI |
| D8 | Tự nhận diện phiên bản OpenCore từ `OpenCore.efi`, tự tải `ocvalidate` đúng phiên bản. Không có danh sách để chọn |
| D9 | Không nhận diện được phiên bản, `ocvalidate` báo lỗi, hoặc bất kỳ kiểm tra nào hỏng: **chặn ghi** |
| D10 | Giao diện tiếng Anh, chỉ bạn dùng, không có tài khoản Apple Developer |
| D11 | Bố cục 11 màn hình đã duyệt |
| D12 | Backup không bao giờ tự xoá. Bạn tự quyết định khi nào xoá |
| D13 | Code viết theo Red, Yellow, Green (mục 5) |
| D14 | Không cần Xcode trên máy bạn: app là Swift Package trong thư mục `App/`, file `.app` được build trên máy Mac của GitHub |
| D15 | App không bao giờ thấy mật khẩu của bạn: hộp thoại hỏi mật khẩu là của macOS |
| D16 | App tên là **BaoEFI**: "Bao" là từ `baobaoit`. Lệnh `efi-safe` giữ nguyên tên. "EFI Safe Spike" là app thử nghiệm, làm nhanh rồi bỏ, chỉ để trả lời câu hỏi của T0.8 |
| D17 | Chỉ `EFI/OC` là việc của app. File ngoài `EFI/OC` không bị xét, không bị cảnh báo và không bao giờ bị sửa. Trước khi ghi, app chỉ đọc để chắc chắn chúng còn nguyên |
| D18 | Khôi phục mặc định chỉ thay `EFI/OC`. Chỉ khi cả phân vùng hỏng mới khôi phục cả phân vùng, và phải hỏi lại (mục 4) |
| D19 | Backup, bản xuất ra và log được ép xuống hẳn ổ đĩa. Backup không có mặt trong danh sách khi chưa ép xong |
| D20 | GitHub chỉ dùng cho hai việc: chụp ảnh giao diện, và đóng gói sản phẩm cuối. Mọi test không cần Mac chạy tại chỗ trên Linux (mục 9) |
| D21 | Một số thiết lập trong `config.plist` thuộc về ổ, không thuộc về thư mục: `Target`, `ApplePanic` và 4 mục serial. App ghép chúng vào bản sắp ghi theo bảng ở mục 4. Thư mục của bạn không bao giờ bị sửa |
| D22 | Có hai luật: ổ nối bằng USB dùng để tìm lỗi boot nên theo thư mục. Mọi ổ khác, kể cả ổ ngoài không phải USB, theo luật SSD |
| D23 | Trên SSD, `Target` luôn là 3 để OpenCore không ghi file log. Không có lựa chọn khác. Muốn tìm lỗi boot thì dùng USB |
| D24 | Bản sắp ghi còn serial mẫu, serial trống, hoặc `PlatformInfo → Automatic` tắt: **chặn ghi**. Riêng `SystemUUID` trống hoặc là `OEM` thì cho qua. App không bao giờ hiện hay ghi lại số serial |
| D25 | Khôi phục lên SSD ưu tiên máy chạy lại được: `Target` về 3 nếu sửa được an toàn, không thì trả đúng nguyên bản và báo trước |
| D26 | App và mtools để tải luôn chỉ dành cho Intel (x86_64), kể cả khi được build trên máy Apple silicon. Bản cho Apple silicon chỉ dùng để chụp ảnh và chạy test trên GitHub, không cho tải |
| D27 | Icon: hai thanh ổ đĩa giống hệt nhau, chồng lệch. Thanh mờ phía sau là bản gốc, thanh trước là bản copy, phần vàng là phân vùng EFI, dấu tích là đã kiểm tra. Nền lam. Kích thước theo dãy 89, 144, 233, 377, 610 trên khung 1024. Bản vẽ nằm ở `App/Icon/BaoEFI.icon` (định dạng Icon Composer), macOS tự vẽ bản tối, trong suốt và nhuộm màu. Chỉ Xcode đóng gói được icon, nên máy chỉ có Command Line Tools thì build ra app không có icon |
| D28 | App ghi lại mọi việc nó làm vào `app.log`, xem được ở cửa sổ **Window → Log** (⌥⌘L). Không bao giờ có số serial. Tên thư mục người dùng được thay bằng `~`. Đầy 1 MB thì giữ lại một file cũ. Không dùng biểu tượng thường trực trên thanh menu, vì app chỉ mở khi cần |
| D29 | `OpenCore.efi` trong thư mục khác trên ổ thì bạn được chọn **Keep from EFI** hoặc **Use folder**. Mặc định luôn là Keep. Chỉ nhận bản chính thức, mới hơn, hoặc cùng phiên bản nhưng khác RELEASE/DEBUG. Không hạ cấp, muốn lùi thì khôi phục Backup. Ổ phải đang dùng từ 1.0.0 trở lên |
| D30 | Mọi kiểm tra theo phiên bản OpenCore **sẽ nằm trên ổ sau khi ghi**, không theo bản đang có |
| D31 | Khi nâng cấp, driver đi kèm OpenCore đang bật mà lệch phiên bản thì **chặn ghi**. Chỉ lệch RELEASE/DEBUG thì cảnh báo |
| D32 | Khi nâng cấp và có dùng OpenCanopy, app thêm file `Resources` còn **thiếu** trên ổ. File đã có thì giữ nguyên, kể cả khi khác thư mục |
| D33 | `config.plist` thiếu key thì app báo rõ để bạn tự sửa. App không tự thêm key |
| D34 | Trước khi ghi bản nâng cấp, app nhắc thử USB trước và nói rõ nó không kiểm tra được máy có boot hay kext có hợp không. Không bắt buộc, vì app không biết USB đã boot được hay chưa. Ổ đích chính là USB thì bỏ câu thử USB trước, phần còn lại vẫn nói |
| D35 | Phác thảo 5 màn hình của phần nâng cấp đã duyệt ngày 2027-01-02, gồm ba chi tiết: nút **Upgrade to …** trong ô xanh ở bước Edit, làm đúng việc như chọn **Use folder**; dòng kiểm tra **Boot menu files**, tách khỏi kiểm tra driver; ghi chú nêu tên các file `Resources` khác với thư mục và được giữ lại |

## 3. Kiến trúc (Domain-Driven Design)

```
Presentation     view model (không import SwiftUI) và SwiftUI view
     │
Application      use case: CopyEFI, PrepareEdit, WriteEFI, RestoreBackup...
     │
Domain           luật nghiệp vụ, Swift thuần, không biết gì về ổ đĩa, mạng, giao diện
     ▲
Infrastructure   gọi efi-safe, mtools, ocvalidate, tải từ GitHub, đọc thư mục
```

Mũi tên phụ thuộc luôn hướng vào Domain. Domain và Application khai báo protocol (port), Infrastructure hiện thực chúng. Nhờ vậy test được toàn bộ luật nghiệp vụ mà không cần ổ đĩa thật.

### Hai vùng nghiệp vụ (bounded context)

| Vùng | Trách nhiệm | Khái niệm chính |
|---|---|---|
| **EFI Safety** | Chép, sao lưu, ghi, khôi phục | `EFIPartition`, `Backup`, `EditSession`, `WriteOutcome` |
| **OpenCore Rules** | Hiểu nội dung EFI và quyết định thay đổi | `OpenCoreVersion`, `SourceFolder`, `ConfigDeclarations`, `DriveSettings`, `ChangePlan`, `CheckReport` |

### Từ vựng chung

| Từ | Nghĩa |
|---|---|
| EFI Partition | Phân vùng EFI trên SSD hoặc USB, xác định bằng UUID, không bằng tên `disk0s1` |
| Backup | Bản chép nguyên trạng của EFI, không bao giờ bị sửa |
| Working Copy | Bản chép để sửa |
| Source Folder | Thư mục của bạn có `config.plist` |
| Change Plan | Danh sách thay đổi: Replace, Update, Add, Remove, Keep, Unchanged, Blocked |
| Check Report | Kết quả mọi kiểm tra. Có một lỗi là không được ghi |
| Edit Session | Một lần làm việc, từ Copy đến Write, trên một phân vùng |
| OpenCore Offer | So `OpenCore.efi` trong thư mục với trên ổ: có được chọn không, và vì sao |
| OpenCore Choice | Bạn chọn giữ `OpenCore.efi` trên ổ hay lấy bản trong thư mục |
| Bundled Driver | Driver nằm trong gói OpenCore chính thức, nên phải đi cùng phiên bản |
| Boot Menu Needs | Các file trong `Resources` mà OpenCanopy không thể thiếu |
| Config Finding | Một điều `ocvalidate` tìm thấy, đã dịch thành: thiếu key, thừa key, hoặc lỗi khác |
| Warning | Điều nên biết nhưng không chặn ghi. Nằm riêng, không thuộc Check Report |
| Drive Settings | Các thiết lập trong `config.plist` thuộc về ổ, và mỗi thiết lập lấy từ đâu |

### Luật bất biến (mỗi luật phải có test)

1. Không thể tạo yêu cầu ghi nếu Check Report còn lỗi.
2. Không thể tạo yêu cầu ghi nếu chưa có Backup.
3. Đọc lại Source Folder thì kết quả kiểm tra cũ hết hiệu lực.
4. Edit Session chỉ ghi được vào đúng phân vùng đã chép ra.
5. Sau khi ghi xong, Edit Session kết thúc. Muốn sửa tiếp phải Copy lại.
6. Ổ đổi cách nối (từ USB sang kiểu khác, hoặc ngược lại) sau khi Copy thì không ghi được, vì luật đã khác.
7. Không thể ghi `OpenCore.efi` khác trên ổ nếu bạn chưa chọn nâng cấp.
8. Để Keep mà thư mục không có `OpenCore.efi`, hoặc có bản giống trên ổ, thì những gì được ghi và những gì bị chặn giống hệt khi chưa có tính năng này. Chỉ thông báo rõ hơn và có thêm cảnh báo.

## 4. Luật thay đổi file

**Kext**

| Trong thư mục | `config.plist` khai báo | Trên EFI | Kết quả |
|---|---|---|---|
| Có | Có | Không | Add |
| Có | Có | Có, khác | Update |
| Có | Có | Có, giống | Unchanged |
| Không | Có | Có | Keep |
| Không | Không | Có | Remove |
| Có | Không | Bất kỳ | **Blocked** |
| Không | Có | Không | **Blocked** |

Mục có `Enabled = false` vẫn tính là đã khai báo, nên kext của nó được chép hoặc giữ. Nhưng nếu thiếu file thì không chặn, vì OpenCore bỏ qua hẳn mục bị tắt.

Kext được tính là đã khai báo nếu chính nó hoặc bất kỳ kext con (PlugIns) nào của nó được khai báo. Update nghĩa là xoá hẳn bản cũ rồi chép bản mới.

**File rỗng**

"EFI" là phân vùng bạn đang chọn để sửa, SSD hoặc USB. App áp thay đổi vào bản chép trên máy, rồi kiểm tra bản đó, tức là đúng nội dung sắp được ghi.

| Nơi | Trên EFI | Trong thư mục của bạn | `config.plist` khai báo | Kết quả |
|---|---|---|---|---|
| ACPI, Drivers | Rỗng | Không có, hoặc bản tốt | Không | Cảnh báo, vẫn ghi được, file giữ nguyên |
| ACPI, Drivers | Rỗng | Bản tốt | Có | Ghi được, file rỗng được thay |
| ACPI, Drivers | Rỗng | Không có | Có | **Blocked** |
| ACPI, Drivers | Tốt | Rỗng | Có | **Blocked** |
| ACPI, Drivers | Không có | Rỗng | Không | Bỏ qua, không chép |
| Kexts | Rỗng | Không có | Không | Ghi được, kext rỗng bị xoá |
| Kexts | Rỗng | Bản tốt | Có | Ghi được, kext rỗng được thay |
| Kexts | Rỗng | Không có | Có | **Blocked** |
| Kexts | Bất kỳ | Rỗng | Bất kỳ | **Blocked** |
| Tools | Rỗng | Không chép | Không | Cảnh báo, vẫn ghi được |
| Tools | Rỗng | Không chép | Có | **Blocked** |

Chỉ xét file trong `EFI/OC`. File rỗng ở nơi khác, ví dụ `EFI/BOOT` hay `EFI/Microsoft`, không được nhắc tới.

**Thiết lập riêng của từng ổ trong `config.plist`**

| Thiết lập | Ổ USB | SSD và mọi ổ không phải USB |
|---|---|---|
| `Misc → Debug → Target` | Theo thư mục | Luôn là 3 |
| `Misc → Debug → ApplePanic` | Theo thư mục | Giữ của EFI |
| `PlatformInfo → Generic`: `MLB`, `ROM`, `SystemSerialNumber`, `SystemUUID` | Giữ của EFI | Giữ của EFI |
| Mọi thứ khác | Theo thư mục | Theo thư mục |

- Khi hai bên khác nhau và đều dùng được, bạn đổi được nguồn ngay trên dòng đó, trừ `Target` trên SSD. Bốn mục serial luôn đi cùng nhau. Bấm Reload thì mọi lựa chọn trở về như bảng trên.
- `Target` là tổng của nhiều số, 1 bật log và 64 ghi log ra file. Vì vậy 65 ghi file, 3 chỉ hiện lên màn hình.
- App chỉ thay đúng giá trị đó trong nội dung file. Ghi chú, thứ tự và khoảng trắng giữ nguyên. Sau khi chép vào bản sắp ghi, app đọc lại từ đó, so các thiết lập này với điều bạn đã thấy, và so phần còn lại với thư mục.

| Trường hợp | Kết quả |
|---|---|
| Không đọc được `ApplePanic` hoặc serial trên EFI | Dừng, bạn chọn |
| Thư mục có `SystemProductName` khác với EFI | Dừng, bạn chọn dùng serial nào |
| Serial trên EFI không dùng được, thư mục có serial thật | Dừng, bạn chọn |
| EFI có `PlatformInfo → Automatic` tắt hoặc không có, thư mục có serial khác | Dừng, bạn chọn. OpenCore đang bỏ qua serial trên EFI đó, nên giữ lại cũng làm máy đổi serial. Nếu serial hai bên giống nhau thì không hỏi, chỉ ghi chú ở bước Review |
| Bản sắp ghi có serial mẫu, hoặc `MLB`, `ROM`, `SystemSerialNumber` trống hay là `OEM` | **Blocked**. Khi cả hai bên đều không dùng được thì nêu tên mục cần sửa của từng bên |
| `SystemUUID` trống hay là `OEM` | Cho qua. OpenCore dùng UUID có sẵn của máy, nên ổ vẫn chạy như trước |
| Thư mục có `PlatformInfo → Automatic` tắt hoặc không có | **Blocked**, vì khi đó OpenCore không dùng 4 mục serial này |
| Một trong các mục trên bị thiếu hoặc lặp lại trong thư mục, hoặc sai kiểu | **Blocked**, nêu tên mục. App không đoán giá trị nào được dùng, và chưa ghép gì. Vì vậy không báo thêm những gì app sẽ tự ghép sau khi bạn sửa xong |
| Thừa khoảng trắng hoặc xuống dòng quanh tên mục hay quanh giá trị | Bỏ qua khoảng trắng đó, giống OpenCore. Vì vậy `Target` và `Target` thừa dấu cách là một mục bị lặp, và serial mẫu thừa dấu cách vẫn là serial mẫu |
| `ROM` ghi bằng `<string>`, không phải `OEM` | Coi là không đọc được, vì OpenCore cũng bỏ qua |
| SSD mà bản sắp ghi có `Target` khác 3 | **Blocked**. Đây là lớp kiểm tra thứ hai, bình thường không xảy ra |

**Nâng cấp OpenCore**

| `OpenCore.efi` trong thư mục | Kết quả |
|---|---|
| Không có | Không có gì để chọn, dòng đó ghi **Keep from EFI** |
| Giống trên ổ | Không có gì để chọn, dòng đó ghi **Unchanged** |
| Bản chính thức, mới hơn | Cho chọn, mặc định Keep |
| Cùng phiên bản, khác RELEASE/DEBUG | Cho chọn, mặc định Keep. Hiện cả loại, ví dụ `1.0.8 RELEASE → 1.0.8 DEBUG`, và không gọi là nâng cấp |
| Cũ hơn | Không cho chọn, nhắc dùng Backup |
| Không nhận ra, kể cả bản tự build hoặc đã ký | Không cho chọn, có nút **Check for New Releases** ngay ở bước Edit |
| Rỗng, hỏng, là symlink, hoặc không đọc được | Không cho chọn, nêu lý do. Phần còn lại của thư mục vẫn dùng được |
| Dùng được, nhưng `Font`, `Image` hoặc `Label` trong `Resources` có symlink, không đọc được, hoặc có hai tên chỉ khác hoa thường | Không cho chọn, nêu tên file. Các phần khác của `Resources` không được đọc |
| Ổ đang dùng bản trước 1.0.0, thư mục có bản khác | Không cho chọn, và chỉ nêu lý do này. Nhiều key đã bị đổi hoặc bỏ |

- Để Keep mà thư mục có bản mới hơn thì có ô xanh giải thích, kèm nút **Upgrade to …**.
- Bấm Reload thì vẫn giữ lựa chọn nâng cấp nếu `OpenCore.efi` trong thư mục không đổi. File đó đổi, hoặc bạn chọn thư mục khác, thì trở về Keep. Các thiết lập riêng của ổ vẫn trở về mặc định như trước.
- Để Keep mà thư mục có bản mới hơn: với key **thừa**, `OpenRuntime.efi` sai phiên bản và lỗi khác của `ocvalidate`, lời khuyên đầu tiên là chọn **Use folder**, không phải bỏ key mới hay tìm driver cũ.
- Lời khuyên đó **không** hiện với key **thiếu** và với giá trị được giữ từ EFI, vì nâng cấp không sửa được hai loại này.
- Chọn nâng cấp thì app tải `ocvalidate` của bản mới nếu chưa có. Không tải được thì chặn ghi và cho thử lại.
- `OpenCore.efi` được ghi cùng lúc với driver, kext và `config.plist`. Ghi xong thì phiên bản hiện cạnh tên ổ được cập nhật.
- App vẫn không đụng tới `Tools` và `EFI/BOOT/BOOTx64.efi`.

Driver đi kèm OpenCore được nhận theo tên file có trong gói chính thức của bất kỳ bản nào. `HfsPlus.efi` và driver khác không có trong gói thì không xét. App so driver trên bản sắp ghi, nên driver được giữ lại từ ổ cũng bị xét.

Nhiều driver giống hệt nhau ở hai bản liền nhau, ví dụ `OpenRuntime.efi` của 1.0.8 và 1.0.9. Vì vậy một file có thể thuộc nhiều phiên bản, và đạt khi bản cần dùng nằm trong số đó. App chỉ có mã băm driver từ 1.0.0. Ổ dùng bản cũ hơn thì chỉ xét `OpenRuntime.efi`, như trước.

Bảng ở bước Edit hiện phiên bản của driver đi kèm. File thuộc nhiều bản thì hiện bản của OpenCore ở cùng phía nếu có, không thì hiện bản mới nhất. Thư mục không có `OpenCore.efi` nhận ra được thì lấy theo bản trên ổ, để một file giống nhau không hiện hai phiên bản khác nhau.

Bảng phải cho thấy ngay đây là thay đổi bình thường hay là lỗi:

| Driver đi kèm OpenCore | Cột phiên bản | Result |
|---|---|---|
| Đúng bản sẽ nằm trên ổ | Phiên bản | `Update`, `Unchanged`… như file khác |
| Sai phiên bản và bị chặn, kể cả driver giữ lại từ ổ | Phiên bản | `Wrong version`, màu đỏ |
| Không trùng gói chính thức nào và bị chặn | `Unofficial` | `Unofficial`, màu đỏ |
| Chỉ bị cảnh báo | Phiên bản hoặc `Unofficial` | Như file khác, cảnh báo hiện riêng |

Không có mã băm driver của bản OpenCore ở cùng phía thì app không kết luận và ghi `Present`, trừ `OpenRuntime.efi`. File khác, như `HfsPlus.efi`, vẫn ghi `Present`. Dòng `OpenCore.efi` cũng ghi `Unofficial` khi app không nhận ra file.

| Driver đi kèm đang bật | Khi nâng cấp | Khi không nâng cấp |
|---|---|---|
| `OpenRuntime.efi` sai phiên bản | **Blocked** | **Blocked**, như trước |
| Driver khác sai phiên bản, hoặc không phải bản chính thức | **Blocked** | Cảnh báo |
| Đúng phiên bản, khác RELEASE/DEBUG | Cảnh báo | Cảnh báo |

Phải chặn vì OpenCore không tự phát hiện hết. Ví dụ 1.0.8 thêm `IsCdrom` vào giữa dữ liệu của mục boot mà không đổi số giao thức, nên `OpenCanopy.efi` 1.0.7 vẫn được nạp và đọc lệch một ô.

`Resources` chỉ được xét khi nâng cấp, `OpenCanopy.efi` đang bật và `PickerMode` là `External`. Chỉ xét `Font`, `Label`, và bộ hình trong `Image` mà `PickerVariant` chỉ tới. File còn thiếu được thêm dù bắt buộc hay không. `Auto` thì xét cả hai bộ.

| File trong `Resources` | Kết quả |
|---|---|
| Ổ không có, thư mục có | Add |
| Ổ có nhưng rỗng, thư mục có bản tốt | Update. File rỗng được coi như không có |
| Hai bên khác nhau | Giữ bản trên ổ, có ghi chú |
| Thiếu file bắt buộc ở cả hai bên, và app biết bản này cần gì | **Blocked**, nêu tên file. Ví dụ từ 1.0.9 OpenCanopy cần `CapsLock.icns` |
| Chỉ thiếu ở một trong các bộ mà OpenCanopy có thể dùng (xem dưới) | Cảnh báo, vì app không biết máy bạn dùng bộ nào |
| Bản OpenCore mới hơn danh sách mà app biết | Cảnh báo là chưa kiểm tra được |

OpenCanopy không mở được menu nếu thiếu một trong các file sau. Danh sách lấy từ mã nguồn `Platform/OpenCanopy/GuiApp.c` và `GuiApp.h` của từng bản từ 1.0.0 đến 1.0.9.

| Nơi | File bắt buộc |
|---|---|
| `Image/<bộ hình>`, đuôi `.icns` | `Cursor`, `Selected`, `Selector`, `SetDefault`, `Left`, `Right`, `ShutDown`, `Restart`, `BtnFocus`, `Password`, `Dot`, `Enter`, `Lock`, `HardDrive`, `ExtHardDrive`. Từ 1.0.9 thêm `CapsLock` |
| `Font` | `Font_1x.png` và `Font_1x.bin`, hoặc `Font_2x.png` và `Font_2x.bin` |
| `Label`, chỉ khi `PickerAttributes` có số 4 | `EFIBoot`, `Apple`, `AppleRecv`, `AppleTM`, `Windows`, `Other`, `Tool`, `ResetNVRAM`, `Shell`, `SIPEnabled`, `SIPDisabled`, `FirmwareSettings`. Từ 1.0.3 thêm `NetworkBoot`. Đuôi `.lbl` cho màn hình 1x, `.l2x` cho 2x |

- **Cỡ 1x hay 2x** theo `UEFI → Output → UIScale`. Font và nhãn luôn cùng một cỡ, nên được xét chung: đủ font 1x mà chỉ có nhãn 2x thì vẫn là thiếu.

| `UIScale` | Cỡ | Thiếu file thì |
|---|---|---|
| `1` hoặc `2` | Cố định đúng cỡ đó | Chặn nếu cỡ đó thiếu. Không nhắc tới cỡ kia |
| `0` | Chọn theo độ phân giải lúc boot | Đủ một cỡ thì cảnh báo phần thiếu của cỡ kia. Không cỡ nào đủ thì chặn |
| `-1`, không có, hoặc số khác | Giữ cỡ đang lưu trong NVRAM, app không biết | Như `0` |

- **`PickerVariant`:** `Default` là `Acidanthera/GoldenGate`. `Auto` là `Acidanthera/GoldenGate` hoặc `Acidanthera/Chardonnay` tuỳ màu nền, nên xử lý như `UIScale` là `0`. Giá trị khác là đường dẫn trong `Image`.
- Khi không bộ nào đủ, app nêu file thiếu của bộ thiếu ít nhất.

**Key thiếu hoặc thừa trong `config.plist`**

Áp dụng cho mọi lần kiểm tra, không chỉ khi nâng cấp. Mọi trường hợp dưới đây đều **chặn ghi**.

| `ocvalidate` báo | App hiện gì |
|---|---|
| Thiếu key mà app biết | Gộp các lỗi cùng key thành một mục: đường dẫn đầy đủ, giá trị mặc định, đoạn XML và nút **Copy**. `HideVerbose` thì nêu tên từng driver còn thiếu |
| Thiếu key mà app chưa biết | Tên key và mục chứa nó. Không đoán giá trị, nhắc xem `Configuration.pdf` của bản đó |
| Thiếu cả một mục lớn | Tên mục, nhắc lấy từ `Sample.plist` của bản đó và xem lại từng giá trị |
| Key mà bản này không dùng | Tên key và mục chứa nó |
| Lỗi khác | Nguyên văn như trước |

- `ocvalidate` chỉ nêu tên mục trong cùng. Tên như `Quirks` có ở `ACPI`, `Booter`, `Kernel` và `UEFI`, nên với key chưa biết thì app liệt kê mọi vị trí có thể, không chọn bừa một chỗ.
- Nhiều key thiếu được gộp thành một vấn đề, mỗi key một đoạn XML riêng.
- **Giới hạn:** thiếu hẳn `ACPI`, `Kernel`, `Misc`, `UEFI`, hoặc một danh sách mà app phải đọc (`ACPI → Add`, `Kernel → Add`, `UEFI → Drivers`, `Misc → Tools`), thì app dừng ngay lúc đọc thư mục với câu "config.plist is damaged or incomplete". Vẫn an toàn, chỉ là chưa nêu tên mục thiếu.
- Giá trị mặc định lấy từ mã nguồn OpenCore, không lấy từ `Sample.plist`. Hai nơi có thể khác nhau, ví dụ `HideVerbose` trong `Sample.plist` có driver là `true`.

| Từ bản | Key | Mặc định |
|---|---|---|
| 1.0.2 | `UEFI → Unload` | Danh sách rỗng |
| 1.0.4 | `Booter → Quirks → ClearTaskSwitchBit` | `false` |
| 1.0.8 | `UEFI → Drivers → HideVerbose`, ở từng driver | `false` |
| 1.0.9 | `PlatformInfo → Generic → DeviceColors` | Dữ liệu rỗng |
| 1.0.9 | `UEFI → AppleInput → SimpleTextInputEx` | `Disabled` |

**Khôi phục**

| Tình trạng EFI hiện tại | Kết quả |
|---|---|
| Hệ thống file tốt, mọi file đều đọc được | Chỉ thay `EFI/OC`, so mọi file bên ngoài với hiện trạng, rồi ghi |
| Hệ thống file có lỗi, hoặc có file không đọc được | Dừng. Chỉ ghi cả phân vùng khi bạn đồng ý ở màn hình riêng |
| Lần ghi trước bị ngắt, hoặc ghi lỗi mà không tự khôi phục được | Cảnh báo, ghi cả phân vùng, không sao lưu hiện trạng |
| Không đủ chỗ | Dừng, báo còn thiếu bao nhiêu. Không tự chuyển sang cả phân vùng |
| Hai lần đọc khác nhau | Dừng. Không tự chuyển sang cả phân vùng |
| Lần ghi trước đã làm hỏng, và giờ không đọc được | Vẫn ghi cả phân vùng, rồi đọc lại để so |

File trong Backup được ghi lại đúng như lúc sao lưu, kể cả khi có file rỗng. Riêng `Target` khi khôi phục lên ổ không phải USB:

| Khôi phục | `Target` trong Backup khác 3 |
|---|---|
| Chỉ `EFI/OC` | Đặt về 3, báo trước và sau khi ghi. Không sửa được an toàn thì trả đúng nguyên bản và cảnh báo trước khi ghi |
| Cả phân vùng | Trả đúng nguyên bản. Xong thì báo `Target` là bao nhiêu và có nút **Set to 3…**, nút này khôi phục lại `EFI/OC` của chính Backup đó |

Đọc `config.plist` trong Backup bị lỗi thì khác với Backup không có `config.plist`: khôi phục `EFI/OC` thì dừng, chưa ghi gì, và nêu lỗi. Đã ghi xong cả phân vùng thì báo là không đọc được `Target`.

**Kiểm tra bắt buộc trước khi ghi:** hệ thống file sạch, file khớp từng byte với thư mục (`config.plist` khớp trừ các thiết lập riêng của ổ), không có file rỗng hay plist hỏng, mọi kext, ACPI, driver, tool được khai báo đều tồn tại, `OpenRuntime.efi` cùng phiên bản OpenCore sẽ nằm trên ổ (khi nâng cấp thì mọi driver đi kèm đang bật, và `Resources` đủ file), Vault tắt, không có serial mẫu, `Target` hợp với ổ, `ocvalidate` không báo lỗi.

## 5. Cách viết code

**TDD theo Red, Yellow, Green** cho từng hành vi nhỏ:

| Bước | Việc làm | Điều kiện sang bước sau |
|---|---|---|
| Red | Viết test trước | Test chạy và fail đúng lý do |
| Yellow | Viết lượng code ít nhất để test đạt | Test đạt |
| Green | Dọn code, bỏ trùng lặp | Toàn bộ test vẫn đạt, rồi mới commit |

**Các tầng test**

| Tầng | Kiểm tra gì | Chạy ở đâu |
|---|---|---|
| Domain | Mọi luật ở mục 3 và 4 | Tại đây (Linux) |
| Application | Use case với các port giả | Tại đây (Linux) |
| Infrastructure | mtools và `ocvalidate` thật trên image | Tại đây (Linux) |
| `efi-safe` | Từ chối, dry run, khôi phục khi ghi lỗi, ổ nhân bản, bị ngắt giữa chừng. Lệnh riêng của macOS được thay bằng lệnh giả | Tại đây (`tests/local.sh`, `tests/linux.sh`) |
| Infrastructure | `efi-safe`, `diskutil`, quyền admin trên ổ ảo | Mac (`tests/e2e.sh`, `tests/app.sh`), **không tự chạy nữa** |
| View model | Trạng thái nút, thông báo, chuyển bước | Tại đây (Linux) |
| SwiftUI view | Tên, kiểu dữ liệu | Tại đây (`tests/views.sh`) |
| SwiftUI view | Ảnh chụp từng màn hình để so với mockup | GitHub, workflow `screens` |
| Máy thật | USB trước, SSD sau, có boot thử | Máy của bạn |

**SwiftUI**

- `NavigationSplitView`, `Form`, `Table` và các thành phần có sẵn của macOS 26, không tự vẽ lại.
- View nhỏ, không chứa luật nghiệp vụ. Trạng thái nằm trong model `@Observable` chạy trên `@MainActor`.
- Mỗi màn hình có trạng thái dạng `enum`, để không tồn tại trạng thái vô lý như "đang ghi" và "chưa chép" cùng lúc.
- Swift 6 strict concurrency, `async/await`. Việc nặng không chạy trên luồng giao diện.
- Truyền phụ thuộc qua initializer, không dùng singleton.
- Mỗi màn hình có dữ liệu giả để chụp ảnh trên GitHub (thay cho Xcode Preview), hỗ trợ VoiceOver, bàn phím, Dark Mode.
- Không dùng thư viện ngoài.

## 6. Các giai đoạn

| GĐ | Nội dung | Xong khi |
|---|---|---|
| 0 | **Gỡ rủi ro trước.** Thử xin quyền admin từ app không có chữ ký. Thử `efi-safe` trên USB thật. Làm rõ vì sao test CI đôi khi bị đơ | Ghi được USB thật từ một app thử nghiệm, và boot được USB đó |
| 1 | Domain | Mọi luật ở mục 3 và 4 có test đạt |
| 2 | Application | Chạy trọn luồng Copy đến Write bằng port giả, gồm cả các nhánh lỗi |
| 3 | Infrastructure | Chạy trọn luồng trên ổ ảo với công cụ thật |
| 4 | Presentation | Đủ 11 màn hình, đúng mockup, nút bị khoá đúng lúc |
| 5 | Đóng gói và thử thật | Ghi SSD thật thành công, máy boot được, khôi phục được từ backup |

Giai đoạn 0 đứng đầu vì nếu macOS không cho app ghi vào EFI thì các giai đoạn sau phải thiết kế lại.

## 7. Rủi ro

| Rủi ro | Cách xử lý |
|---|---|
| macOS chặn ghi vào EFI hoặc chặn app không chữ ký xin quyền admin | Thử ở giai đoạn 0. Phương án lùi: app chuẩn bị mọi thứ, bạn chạy lệnh ghi trong Terminal |
| Test CI trên macOS đôi khi bị đơ, chưa rõ nguyên nhân | Không chạy lại CI khi chưa được bạn đồng ý. Từ 2026-12-24, các test này không còn tự chạy trên GitHub |
| Lỗi chỉ xảy ra trên macOS lộ ra muộn, vì test cần Mac không còn tự chạy | Khi sửa phần đọc hoặc ghi EFI thì nhắc bạn cân nhắc chạy lại `tests/e2e.sh` và `tests/app.sh`. Luôn thử trên USB trước SSD |
| GitHub sẽ ngừng runner macOS Intel. Hiện `macos-26-intel` chưa có ngày, `macos-15-intel` ngừng ngày 29/11/2027 | `release` build trên runner Apple silicon bằng workflow `app-arm` (`TASKS.md`, giai đoạn 7). `app` và `screens` vẫn dùng Intel |
| Không còn runner Intel thì bản x86_64 không được thử ghi trên máy Intel nào của GitHub | Chưa chốt. Hướng đang nghĩ tới: chạy `tests/app.sh` trên máy của bạn |
| Mất điện lúc ghi | Không loại bỏ được. Có backup và USB cứu hộ |
| Tắt app khi hộp thoại mật khẩu còn mở, rồi mới nhập mật khẩu | Ngay trước khi ghi, `efi-safe` kiểm tra app còn mở. Không còn thì không ghi. Đã bắt đầu ghi thì luôn ghi đến hết |
| OpenCore ra bản mới | App tải gói chính thức mới và tính mã băm để nhận diện |
| Nâng cấp OpenCore qua mọi kiểm tra mà máy vẫn không boot | Không loại bỏ được. App nhắc thử USB trước. Backup có cả `OpenCore.efi` cũ, nhưng máy không boot thì cần USB cứu hộ hoặc máy khác để khôi phục |
| OpenCore thêm key hoặc icon bắt buộc mà app chưa biết | Key lạ: app vẫn chặn và nêu tên, chỉ thiếu giá trị gợi ý. Icon lạ: chỉ cảnh báo được. Mỗi bản OpenCore mới cần xem lại hai danh sách này |

## 8. Một task được coi là xong khi

- Có test viết trước, đã thấy fail, rồi đạt.
- Toàn bộ test cũ vẫn đạt.
- Đúng tầng kiến trúc, không phụ thuộc ngược.
- `TASKS.md` được cập nhật.

## 9. Quy tắc chạy test và workflow

Áp dụng từ ngày 2026-12-24, thay cho quy tắc chạy CI trước đó.

| | Khi nào | Làm gì |
|---|---|---|
| `tests/all.sh`, trên Linux | Trước mỗi lần push, và trước khi tạo tag | Mọi test không cần Mac |
| Workflow `screens` | Tự chạy khi push có sửa code của app (`App/Sources`, `App/Package.swift`) | Build app, chụp mọi màn hình ở cả Light và Dark Mode, báo lỗi nếu có ảnh nhỏ hơn cỡ phải chụp. Từng ảnh phải được xem lại, vì máy không biết giao diện có đẹp và đủ chữ hay không |
| Workflow `app` | Khi bạn bấm **Run workflow** trên trang Actions. Tự chạy khi sửa chính file workflow này trên nhánh khác `main` | Build mtools và app, mở thử app, đưa lên Artifacts trong 30 ngày. Có ô bật thêm bài thử ghi và khôi phục trên ổ ảo |
| Workflow `app-arm` | Khi bạn bấm **Run workflow**, và khi `release` gọi. Trên nhánh khác `main` thì tự chạy khi sửa file workflow này, phần chụp hình hoặc icon | Chạy trên máy Apple silicon: build app và mtools cho Intel, mở thử qua Rosetta, đưa lên Artifacts. Chụp mọi màn hình bằng bản cho Apple silicon. Có ô thử ghi trên ổ ảo, khi đó chỉ đóng gói nếu bài thử ghi đạt. Khi `release` gọi thì chỉ đóng gói, không chụp hình và không thử ghi |
| Workflow `release` | Khi có tag dạng `v0.1.0`. Trên nhánh khác `main` thì tự chạy thử khi sửa chính file này | Build bằng workflow `app-arm`, kiểm tra đủ file, rồi tạo bản nháp trong Releases. Bạn thử xong rồi tự bấm Publish. Lượt chạy thử làm mọi bước, trừ tạo bản nháp |

- GitHub không chặn giúp khi test tại chỗ chưa đạt. `tests/all.sh` chưa đạt thì không push.
- Workflow fail thì dừng, báo bạn, không tự chạy lại.
- Bản từ workflow `app` mang số `0.0.x`, tăng sau mỗi lượt. File chỉ có để tải khi mọi bước đã đạt. Trước khi bấm Write hay Restore trên USB, dùng bản có đuôi `write-tested`.
- Bản từ workflow `app-arm` có tên `BaoEFI-arm-trial-…` và mang số `0.0.0`. **Không dùng để Write hay Restore** lên USB hoặc SSD: bài thử ghi ở đó chạy cùng code nhưng là bản cho Apple silicon, không phải bản bạn tải.
- `release` không thử ghi. Muốn thử thì chạy workflow `app` có ô thử ghi trên đúng commit sắp tạo tag.
- Nếu `app-arm` không dùng được, đổi `app-arm.yml` thành `app.yml` ở dòng `uses` trong `release.yml` là quay về máy Intel: hai workflow nhận cùng tham số và tạo cùng file.
- Mỗi lần tạo tag phải hỏi bạn trước.
- Test cần Mac (`tests/e2e.sh`, `tests/app.sh`) không tự chạy. Muốn chạy lại trên GitHub thì phải hỏi bạn. **Không chạy nhóm `dialog` và `quit` trên máy thật của bạn:** chúng tạo một tài khoản admin tạm và không xoá.
- `tests/all.sh` cần quyền root và tự mount, nên nếu sau này chạy trong container thì phải dùng chế độ `--privileged`. Chưa thử.

**Đánh số phiên bản**

| Tag | Khi nào |
|---|---|
| `v0.1.0` | Bản đầu tiên đã thử USB đạt (T5.3). Trước đó dùng bản `0.0.x` từ Artifacts |
| `v0.1.1`, `v0.1.2`… | Sửa lỗi |
| `v0.2.0`, `v0.3.0`… | Có tính năng mới, hoặc đổi cách ghi EFI |
| `v1.0.0` | Đã thử USB, đã ghi và khôi phục được trên SSD thật (T5.3 đến T5.5) |

- Bản để thử thì lấy từ workflow `app`, không cần tag. Bạn tự tạo tag: phiên làm việc trên cloud không push được tag.
- Không dùng lại tag cũ. Bản có lỗi thì sửa rồi lên số tiếp theo.
- Chỉ dùng số, không có đuôi như `-beta`. Tag có đuôi không làm workflow chạy.

## 10. Câu hỏi đã trả lời

| # | Câu hỏi | Trả lời |
|---|---|---|
| Q1 | Cách hiểu Red, Yellow, Green | Đúng ý |
| Q2 | Chạy test Swift ở đâu | Được tải Swift để chạy tại đây. Máy bạn chưa có Xcode |
| Q3 | Giữ backup bao lâu | Không tự xoá, bạn tự quyết định |
| Q4 | User story | Tạm ổn |
| Q5 | Chạy CI một lượt ở cuối giai đoạn 0, 3, 4, 5 | Được |
| Q6 | Kext bị tắt mà thiếu file thì không chặn | Đồng ý |
| Q7 | Khôi phục có thể hỏi mật khẩu hai lần | Chấp nhận |
| Q8 | USB để thử | Chỉ có một USB cứu hộ. Quy tắc thử nằm ở `TASKS.md`, T0.8 |
| Q9 | File rỗng trên EFI mà `config.plist` không khai báo (`ACPI`, `Drivers`, `Tools`) | Chỉ cảnh báo, không chặn, không xoá |
| Q10 | Tên app | BaoEFI |
| Q11 | File hỏng nằm ngoài `EFI/OC` | Bỏ qua. `EFI/BOOT/BOOTx64.efi` là file mặc định khi cài Windows |
| Q12 | Khôi phục phần nào | Chỉ lỗi OC thì khôi phục OC, lỗi cả phân vùng thì khôi phục cả phân vùng |
| Q13 | Nút Refresh | Cách A: cạnh tiêu đề "EFI Partitions" |
| Q14 | Workflow làm gì | Chỉ đóng gói sản phẩm cuối, không chạy test cần Mac. Riêng giao diện vẫn được chụp ảnh khi có sửa |
| Q15 | Phát hành thế nào | Tag tạo bản nháp trong Releases chỉ bạn thấy. Đánh số theo mục 9 |
| Q16 | Test `crash` và `clone` trên Mac | Bỏ, chỉ chạy trên Linux |
| Q17 | Lấy app để thử khi chưa có tag | Workflow `app`, tải từ Artifacts, giữ 30 ngày. Có ô bật bài thử ghi trên ổ ảo |
| Q18 | `Target`, `ApplePanic` và serial khác nhau giữa SSD, USB và thư mục | Giữ theo ổ đích, chặn ghi khi còn serial mẫu. SSD chỉ được ghi `Target` là 3 |
| Q19 | Khôi phục Backup của SSD có `Target` là 65 | Về 3 nếu làm được, nếu không thì chấp nhận 65 |
| Q20 | Ổ ngoài không phải USB | Giống SSD trong máy |
| Q21 | `SystemUUID` trống hoặc là `OEM` | Cho qua |
| Q22 | Thay runner Intel bằng gì | Thử runner Apple silicon trước, giữ nguyên các workflow cũ. Build hai bản riêng, không làm bản universal. Chỉ bản x86_64 được cho tải. Từ 2026-12-28, `release` dùng `app-arm` |
| Q23 | Nâng cấp OpenCore bằng cách nào | Chọn chép `OpenCore.efi` từ thư mục, mặc định không chép. Không để app tự tải cả bộ |
| Q24 | App có tự thêm key thiếu không | Không. App báo rõ, bạn tự sửa, để giữ đúng mục đích của app |
