# Tasks: app BaoEFI

| | |
|---|---|
| Trạng thái | **Đã duyệt** ngày 2026-12-24. Đã sửa 9 lỗi tìm được khi rà soát, thêm nút Refresh và khôi phục riêng `EFI/OC`: đạt toàn bộ trên CI. Ba lỗi giao diện thấy trong ảnh chụp đã sửa và xác nhận bằng ảnh mới. Review PR 1 thấy thêm 5 lỗi, đã sửa (F36 đến F40). T4.9 cần bạn thử VoiceOver và bàn phím. Chờ bạn có máy và USB cho T0.8. Đã thêm thiết lập riêng của từng ổ (giai đoạn 6): giao diện đã xem qua ảnh, ghi và khôi phục đạt trên ổ ảo của macOS. Review PR 3 thấy 9 chỗ, đã sửa hết (F45 đến F54), 4 chỗ sau cùng sửa sau khi merge. Chưa thử trên USB hay SSD thật |
| Cập nhật | 2026-12-26 |
| Tài liệu liên quan | [PLAN.md](PLAN.md), [USER_STORIES.md](USER_STORIES.md) |

**Ký hiệu trạng thái:** ⬜ chưa làm · 🟥 Red · 🟨 Yellow · 🟩 Green, xong · ⛔ đang bị chặn

**Chạy ở đâu:** `Tại đây` = môi trường này · `CI` = máy macOS 26 Intel của GitHub, từ nay chỉ để chụp giao diện và đóng gói · `Bạn` = máy của bạn

Cột "Test viết trước" là bước Red: test này phải fail trước khi viết code.

## Tiến độ

| Giai đoạn | Số task | Xong |
|---|---|---|
| 0. Gỡ rủi ro | 8 | 7 |
| 1. Domain | 11 | 11 |
| 2. Application | 9 | 9 |
| 3. Infrastructure | 12 | 12 |
| 4. Presentation | 9 | 8 |
| Sửa sau khi rà soát | 15 | 15 |
| 5. Đóng gói, thử thật | 6 | 2 |
| 6. Thiết lập riêng của từng ổ | 7 | 7 |
| 7. Build trên máy Apple silicon (thử nghiệm) | 6 | 4 |

## Điều phát hiện khi chia task

Đối chiếu kế hoạch với user story và `efi-safe` hiện tại, tôi thấy các điểm sau cần xử lý:

| # | Phát hiện | Cách xử lý | Task |
|---|---|---|---|
| F1 | Máy bạn không có Xcode | App là Swift Package, build trên CI, bạn tải `.app` về. Xem giao diện bằng ảnh chụp từ CI | T0.2, T4.8 |
| F2 | `efi-safe pull` truyền dữ liệu qua đường mà hộp thoại mật khẩu của macOS không truyền được | Cho `pull` ghi thẳng ra file | T0.3 |
| F3 | `efi-safe` chưa báo tiến trình, màn hình 8 cần biết đang ở bước nào | Ghi mốc từng bước vào log | T0.4 |
| F4 | Mở lại app sau khi bị tắt: phải phân biệt "đang ghi" với "bị mất điện" | Đang ghi thì có file khoá. macOS tự xoá khoá khi khởi động lại | T0.4, T2.7 |
| F5 | Mỗi lần `pull` tốn 400 MB vì có cả bản để sửa | Xoá bản để sửa khi xong phiên, chỉ giữ Backup 200 MB | T3.9 |
| F6 | Reload nhiều lần có thể chồng thay đổi lên nhau | Mỗi lần luôn bắt đầu từ bản chép mới lấy từ Backup | T2.5 |
| F7 | `config.plist` khai báo kext nhưng để `Enabled = false`, và thiếu file | Không chặn, vì OpenCore bỏ qua mục bị tắt | T1.4 |
| F8 | EFI không có OpenCore | Báo riêng, không lẫn với "không nhận diện được" | T1.2 |
| F9 | Reload mà đọc thư mục thất bại thì kết quả kiểm tra cũ vẫn còn dùng được | Kết quả cũ luôn bị huỷ, kể cả khi đọc lại thất bại | T2.5 |
| F10 | EFI đang hỏng, bấm khôi phục rồi Cancel ở hộp mật khẩu: app có thể quên là EFI đang hỏng | Nhớ tình trạng hỏng cho tới khi khôi phục thành công, kể cả qua các lần mở app | T1.11, T2.7, T2.8 |
| F11 | EFI đang hỏng thì không cần, và có thể không đọc được, để sao lưu hiện trạng | Khôi phục khi EFI đang hỏng thì bỏ qua bước sao lưu hiện trạng | T2.8 |
| F12 | File rỗng không được khai báo trong `ACPI`, `Drivers` hay `Tools` trên EFI sẽ chặn ghi, mà app lại không xoá file ở đó (D7) | Bạn chọn: chỉ cảnh báo, không chặn, không xoá. File rỗng **có** được khai báo vẫn bị chặn. `efi-safe` cũng theo luật này | T1.8, T2.5 |
| F13 | `efi-safe` xoá khoá trước khi ghi `finished` vào log, nên app có thể báo nhầm là bị mất điện | Ghi `finished` trước, xoá khoá sau. Ai cũng đọc được mã tiến trình đang ghi | T0.4, T2.7 |
| F14 | File bị cắt cụt mà `config.plist` không nhắc tới cũng sẽ chặn ghi, giống F12 | Theo đúng lựa chọn của bạn ở F12: chỉ cảnh báo, không chặn, không xoá | T1.8, T2.5 |
| F15 | App mở từ Finder không có thiết lập ngôn ngữ, nên mtools đổi chữ có dấu trong tên file thành `_` | App luôn đặt UTF-8 khi gọi công cụ | T3.6 |
| F16 | Kết quả của lần ghi trước còn nằm trong log có thể bị đọc nhầm thành kết quả lần này | Mỗi lần ghi bắt đầu với log trống, log cũ được giữ riêng | T3.2, T3.9 |
| F17 | Đóng app khi hộp thoại mật khẩu còn mở, rồi mới nhập mật khẩu: việc ghi vẫn chạy nhưng app không biết | Vẫn an toàn, vì `efi-safe` tự kiểm EFI trước khi ghi và tự khôi phục. T4.6 không cho đóng app lúc này | T4.6 |
| F18 | EFI đang hỏng, mở một Backup ra xem rồi chọn ổ khác thì cảnh báo biến mất khỏi màn hình | Khi EFI đang hỏng, không rời được cảnh báo, trừ khi đã khôi phục hoặc ổ không còn nữa | T4.6 |
| F19 | USB bị hỏng khi đang ghi rồi vứt đi: app chờ khôi phục nó mãi và chặn ghi mọi ổ khác | Ổ không còn cắm thì có nút **Give Up This Drive**, có hỏi lại | T4.6 |
| F20 | Bấm Discard thì bản để sửa (200 MB) vẫn nằm lại trên máy, F5 chỉ mới lo trường hợp ghi xong | Kết thúc phiên bằng cách nào cũng xoá. Bản còn sót khi app bị tắt thì xoá ở lần mở sau | T4.4 |
| F21 | Đang đọc thư mục mà mở một Backup rồi Cancel thì màn hình kẹt ở "Reading" | Không mở được Backup khi đang đọc thư mục hoặc đang tải `ocvalidate` | T4.4, T4.7 |
| F22 | Ảnh chụp thật: bản Backup sắp khôi phục bị ghi nhầm là "Before the current work", mất nhãn "Known good" | Chỉ bản mà phiên sửa bắt đầu từ đó mới có nhãn này | T4.7 |
| F23 | Ảnh chụp thật: khi có lỗi, phần giải thích lỗi nằm khuất dưới danh sách, phải cuộn mới thấy | Còn lỗi thì chỉ mở sẵn nhóm có lỗi, giống mockup | T4.4 |
| F24 | Ảnh chụp thật: lý do khoá ổ nhân bản bị cắt cụt. Khi đang ghi thì ổ đang chọn mất tô sáng. Giá trị dính sát vào tên mục | Cho xuống dòng, giữ tô sáng, canh phải như mockup | T4.2, T4.8 |
| F25 | Rà soát: app và `efi-safe` cảnh báo cả file rỗng ngoài `EFI/OC`, ví dụ file của Windows. App cũng không nói vì sao `efi-safe` từ chối | Chỉ xét `EFI/OC`. Hiện đúng lý do `efi-safe` nêu | R1 |
| F26 | Rà soát: bản chép dở (200 MB) còn sót khi app bị tắt giữa lúc Copy không bao giờ được dọn | Dọn mỗi lần mở app, không đụng tới Backup | R2 |
| F27 | Rà soát: tải `ocvalidate` bị kẹt thì chờ mãi | Giới hạn thời gian, tự thử lại một lần, rồi mới báo | R3 |
| F28 | Rà soát: Backup vừa chép có thể còn nằm trong bộ nhớ đệm khi bắt đầu ghi EFI, mất điện lúc đó thì mất cả hai. Xuất ra USB rồi rút ngay cũng vậy | Ép xuống ổ đĩa trước khi ghi. Bản xuất ra được đọc lại từ chính ổ đó | R4 |
| F29 | Rà soát: đọc danh sách ổ lỗi một lần thì app ngừng theo dõi việc cắm rút ổ | Tiếp tục theo dõi, giữ danh sách cũ kèm giờ, thêm nút Refresh | R5 |
| F30 | Rà soát: file ghi chép của lần ghi trước bị hỏng thì app báo lỗi mỗi lần mở, không có lối ra | Xem log của lần ghi mới nhất. Không đủ rõ thì hỏi bạn | R6 |
| F31 | Rà soát: báo "có thể đã hỏng" dù chưa ghi gì | Ép log xuống ổ đĩa ngay trước khi ghi. Log không có dòng `writing` nghĩa là chưa ghi | R7 |
| F32 | Rà soát F17: app bị tắt khi hộp thoại mật khẩu còn mở, nhập mật khẩu sau đó vẫn ghi | Trước khi ghi, `efi-safe` kiểm tra app còn mở. Không còn thì không ghi | R8 |
| F33 | Rà soát: kext có thêm phần cho PowerPC bị báo là hỏng. Lệnh trùng tên từ Homebrew có thể được dùng thay lệnh của macOS | Bỏ qua phần PowerPC, vẫn kiểm đủ phần Intel. Luôn ưu tiên lệnh của macOS | R9 |
| F34 | Khôi phục Backup thay cả phân vùng, nên cũng đưa file của Windows về bản cũ | Chỉ thay `EFI/OC`. Cả phân vùng hỏng thì hỏi trước (mục 4 của kế hoạch) | T4.10 |
| F35 | Ảnh chụp thật: dòng báo refresh lỗi bị cắt mất phần giờ và thiếu biểu tượng, nút Refresh nằm sát mép phải. Nút "…" cạnh Backup không hiện trong Dark Mode, lỗi này có từ lượt 51551748514 mà lúc đó bị bỏ sót | Cho xuống dòng, thêm biểu tượng, đặt nút thẳng hàng với nút "…". Nút "…" có màu chỉ định rõ, và mỗi chế độ sáng tối được chụp trong một cửa sổ mới, giống khi mở app. Ảnh mới (51583818724) có đủ cả ba. Vì sửa cả hai chỗ cùng lúc nên không biết nút "…" từng mất do app hay do cách chụp | R5, T4.8 |
| F36 | Review PR 1: đang hỏi khôi phục, sau cảnh báo "không rõ lần ghi trước kết thúc ra sao", mà chọn ổ khác thì cảnh báo mất. Sau đó màn hình nói chỉ thay `EFI/OC` nhưng app ghi cả phân vùng | Cảnh báo ở lại. Câu hỏi luôn nói đúng việc sẽ làm, và app từ chối ghi nhiều hơn điều bạn đã đồng ý | R10 |
| F37 | Review PR 1: EFI hỏng tới mức không đọc được thì `efi-safe restore` từ chối ghi, nên không cứu được | Khôi phục không cần đọc được trước. Nếu macOS không cho mở ổ thì báo chưa ghi gì | R11 |
| F38 | Review PR 1: EFI hỏng, rồi file ghi chép cũng hỏng, thì app dựa vào log của một lần ghi cũ hơn và quên mất chỗ hỏng | Tính cả log đã cất. Log mới nhất đã bị cất thì hỏi bạn | R12 |
| F39 | Review PR 1: OpenCore 0.8.0 trở về trước không bao giờ ghi được, vì `ocvalidate` của các bản đó không in dòng phiên bản khi kiểm tra file | Chỉ từ chối khi nó ghi một phiên bản khác. Phiên bản đã được kiểm tra lúc cài | R13 |
| F40 | Review PR 1: sửa chữ trên màn hình, hoặc code chỉ Mac biên dịch được, mà workflow `screens` không chạy | Chạy khi sửa bất kỳ code nào của app | R14 |
| F41 | SSD dùng `Target` là 3 để không ghi log, USB và thư mục dùng 65. App chép nguyên `config.plist` nên SSD sẽ ghi log mỗi lần boot, và serial thật trên ổ bị thay bằng serial mẫu. `ocvalidate` không báo cả hai lỗi này | Ghép thiết lập riêng của từng ổ vào bản sắp ghi, chặn khi còn serial mẫu (mục 4 của kế hoạch) | T6.1 đến T6.6 |
| F42 | Khôi phục một Backup của SSD có `Target` là 65 thì SSD lại ghi log | Đặt về 3 khi khôi phục `EFI/OC`. Không sửa được an toàn thì trả nguyên bản và cảnh báo trước | T6.3 |
| F43 | Đọc `config.plist` bằng bộ đọc plist rồi ghi lại sẽ mất ghi chú và đổi thứ tự các mục | Chỉ thay đúng giá trị trong nội dung file. Mục bị lặp hoặc đọc ra hai nghĩa khác nhau thì chặn, không đoán | T6.4 |
| F44 | Mỗi lệnh app chạy xong để lại 2 file chưa đóng. Trên Linux, quá khoảng 1350 file mở thì Foundation đọc ra ngoài vùng nhớ khi chạy lệnh, nên `tests/all.sh` dừng giữa chừng. Bản Foundation của macOS không có đoạn code đó | Đóng file ngay khi lệnh kết thúc | T3.1 |
| F45 | Review PR 3: thư mục thiếu hoặc lặp một mục thì app báo thêm lỗi không có thật, ví dụ bảo điền serial thật dù ổ đã có | Chỉ báo mục đó và những lỗi thật khác. Không báo những gì app sẽ tự ghép | R15 |
| F46 | Review PR 3: khi serial của cả hai bên đều không dùng được, app chỉ kể mục của thư mục, không nói mục nào trên ổ | Nêu tên mục của từng bên, không nêu giá trị | R16 |
| F47 | Review PR 3: app chặn `SystemUUID` trống hoặc là `OEM`, và nói `OEM` chỉ chạy trên máy Mac thật. Với `SystemUUID` thì không đúng | Cho qua, theo ý bạn | R17 |
| F48 | Review PR 3: EFI đang tắt `Automatic` thì OpenCore không dùng serial trên đó, nhưng app vẫn giữ lại mà không hỏi, nên máy đổi serial | Bạn chọn. Serial hai bên giống nhau thì ghi chú ở bước Review | R18 |
| F49 | Review PR 3: serial bị ghi sai kiểu thì `ocvalidate` in luôn giá trị, và app hiện nguyên câu | Giấu giá trị ngay khi đọc kết quả của `ocvalidate`. Không rõ là mục nào thì cũng giấu | R19 |
| F50 | Review PR 3: đọc `config.plist` trong Backup bị lỗi thì app coi như Backup không có file đó, nên khôi phục xong `Target` vẫn là 65 mà không cảnh báo, hoặc nêu sai lý do | Dừng khi chưa ghi gì và nêu đúng lỗi. Sau khi khôi phục cả phân vùng thì báo là không đọc được `Target` | R20 |
| F51 | Review PR 3: OpenCore bỏ khoảng trắng quanh tên mục, app thì không, nên không thấy `Target` bị lặp | Bỏ khoảng trắng giống OpenCore | R21 |
| F52 | Thấy khi sửa F51: OpenCore cũng bỏ khoảng trắng quanh giá trị. Serial mẫu thừa một dấu cách thì app coi là serial thật và **cho ghi** | Bỏ khoảng trắng quanh giá trị trước khi so | R21 |
| F53 | Review PR 3: `ROM` ghi bằng `<string>` thì OpenCore bỏ qua, nhưng app coi là serial thật | Chỉ nhận `OEM` hoặc để trống, còn lại coi là không đọc được | R22 |
| F54 | Review PR 3: test của menu chạy mãi khi app sai, thay vì báo lỗi. Test của sidebar và bước chờ dùng chung cũng vậy | Mọi vòng chờ trong test giao diện dừng sau 20 giây và báo lỗi | R23 |
| F55 | 8 trên 129 job `macos-26-intel` của repo này bị treo: giới hạn của bước và của script đều không chạy, mất log. [Dự án khác báo cùng triệu chứng](https://github.com/actions/runner-images/issues/15596) ngày 2026-12-25: 7 trên 435 job Intel, 0 trên 1350 job Apple silicon. GitHub chưa trả lời, **chưa biết nguyên nhân** | Thử chạy trên máy Apple silicon. Khi cả máy treo thì chỉ giới hạn của job dừng được, và trễ khoảng 5 phút | T7.2, T7.3 |
| F56 | Trên máy Apple silicon, `build-app.sh` đóng gói ra app không chạy được trên máy Intel mà không báo gì | Luôn build cho Intel, và từ chối đóng gói nếu có file nào không phải chỉ dành cho Intel | T7.1 |
| F57 | Màn hình của máy Apple silicon trên GitHub nhỏ hơn máy Intel, nên macOS co cửa sổ lại: rộng khoảng 1024 thay vì 1160, cao khoảng 677 thay vì 760. App vẫn cuộn được, nhưng cỡ mặc định thì không được chụp lần nào, mà workflow vẫn đạt vì chỉ đếm số ảnh | Khi chụp thì cửa sổ giữ nguyên cỡ dù màn hình nhỏ. Ảnh nhỏ hơn cỡ phải chụp là lỗi | T7.3 |
| F58 | GitHub có lúc không đủ máy Apple silicon: một job chờ 5 phút mới có máy, một job khác chờ 15 phút thì bị hủy mà chưa chạy gì, nên cả lượt bị báo là hỏng. Khác với treo: không mất gì, nhưng phải chạy lại | Chưa sửa. Cần tính tới nếu chuyển bản phát hành sang Apple silicon | T7.4 |

## Giai đoạn 0: Gỡ rủi ro

| | ID | Việc | Test viết trước, hoặc cách kiểm tra | Chạy ở | Cần trước |
|---|---|---|---|---|---|
| 🟩 | T0.1 | Cài Swift tại đây | Một package mẫu có một test đạt và một test fail đúng như viết | Tại đây | |
| 🟩 | T0.2 | Tạo khung `App/`: các module Domain, Application, Infrastructure, Presentation, App | Test kiến trúc: Domain không import gì, Application chỉ import Domain | Tại đây | T0.1 |
| 🟩 | T0.3 | `efi-safe pull` ghi thẳng ra file | `pull` vẫn cho kết quả như cũ, không có dữ liệu nào đi qua stdout | Tại đây | |
| 🟩 | T0.4 | `efi-safe` ghi mốc từng bước vào log: kiểm tra, ghi, đọc lại, khôi phục, kết quả | Log của mỗi nhánh (xong, chưa ghi, đã khôi phục, khôi phục thất bại) có đúng chuỗi mốc | Tại đây | |
| 🟩 | T0.5 | `efi-safe` xin quyền admin bằng hộp thoại của macOS khi được app gọi | Có tuỳ chọn thì không gọi `sudo`. Bấm Cancel thì không ghi gì | Tại đây, CI | T0.3 |
| 🟩 | T0.6 | App thử nghiệm hai nút: Copy và Write. Dùng xong bỏ, không theo TDD | Mở được trên macOS 26, log đúng | CI | T0.5 |
| 🟩 | T0.7 | Test CI tự ghi lại lệnh đang treo trước khi hết giờ | Giả lập một lệnh treo, log phải nêu đúng tên lệnh | Tại đây, CI | |
| ⬜ | T0.8 | **Bạn thử trên USB cứu hộ** bằng app thử nghiệm: chép, ghi một file thử, boot, khôi phục (xem quy tắc bên dưới) | USB boot được sau khi ghi và sau khi khôi phục | Bạn | T0.6 |

**Quy tắc khi thử, vì bạn chỉ có một USB:**

1. SSD phải đang boot tốt. Không ghi gì lên SSD trong suốt T0.8.
2. Chép EFI của **cả USB lẫn SSD** ra máy, rồi lưu một bản ở nơi khác.
3. Chỉ ghi lên USB. Nếu USB không boot được, vào máy từ SSD và khôi phục USB từ backup.
4. Chỉ khi USB đã boot lại được thì nó mới được coi là USB cứu hộ, và SSD mới được phép ghi (T5.4).

**Cổng (đã đổi ngày 2026-12-24):** bạn chưa có máy và USB bên cạnh nên giai đoạn 3 đến 5 được làm trước. Nếu T0.8 cho thấy macOS không cho ghi thẳng vào EFI thật thì chỉ phần gọi `efi-safe` (T3.2) phải đổi. **Chưa đạt T0.8 thì chưa được dùng app để ghi lên SSD.**

## Giai đoạn 1: Domain

Swift thuần, chạy toàn bộ tại đây.

| | ID | Việc | Test viết trước | Story |
|---|---|---|---|---|
| 🟩 | T1.1 | `EFIPartition`, `PartitionID` | Hai phân vùng cùng UUID thì cả hai bị khoá. Đổi tên `disk0s1` vẫn là cùng một phân vùng | US-01 |
| 🟩 | T1.2 | `OpenCoreVersion`, `ReleaseCatalog` | Mã băm có trong danh mục cho đúng phiên bản. Mã lạ cho "không nhận diện được". Không có file cho "không có OpenCore" | US-03, 04 |
| 🟩 | T1.3 | `EFIPath` | So tên không phân biệt hoa thường. `.DS_Store` và `._*` bị loại | US-06 |
| 🟩 | T1.4 | `ConfigDeclarations` | Kext con được khai báo thì kext chính tính là đã khai báo. Mục `Enabled = false` thiếu file không bị chặn | US-06, 07 |
| 🟩 | T1.5 | Luật kext | Mỗi dòng trong bảng ở mục 4 của kế hoạch là một test (7 test) | US-06, 07 |
| 🟩 | T1.6 | Luật ACPI và Drivers | Chỉ chép file được khai báo. File thừa bị bỏ qua. Không bao giờ xoá | US-06 |
| 🟩 | T1.7 | `ChangePlan` | Đếm đúng số thay đổi. Không có khác biệt thì không ghi được. Có Blocked thì không đi tiếp được | US-06, 08 |
| 🟩 | T1.8 | `CheckReport` và từng loại vấn đề | Mỗi vấn đề có tên file và cách sửa. Còn một lỗi là không đạt. Thiếu một kiểm tra cũng là không đạt | US-07 |
| 🟩 | T1.9 | Luật `OpenRuntime.efi` | Cùng phiên bản thì đạt. Khác, hoặc không nhận ra, thì chặn. Không khai báo thì bỏ qua | US-07 |
| 🟩 | T1.10 | `Backup` | Chỉ dùng được cho đúng phân vùng. "Known good" không xoá được. File bị thay đổi thì không dùng được | US-12, 13 |
| 🟩 | T1.11 | `EditSession`, `WriteOutcome` | 5 luật bất biến ở mục 3 của kế hoạch, mỗi luật một test. Phân biệt đủ các kết quả ghi | US-08 đến 11 |

## Giai đoạn 2: Application

Use case chạy với port giả, toàn bộ tại đây.

| | ID | Việc | Test viết trước | Story |
|---|---|---|---|---|
| 🟩 | T2.1 | Khai báo các port và bản giả cho test | Bản giả ghi lại đúng thứ tự lời gọi | tất cả |
| 🟩 | T2.2 | `ListPartitions` | Danh sách đổi khi cắm hoặc rút USB | US-01 |
| 🟩 | T2.3 | `CopyEFI` | Lỗi ở bất kỳ bước nào cũng không để lại Backup dở dang. EFI có sẵn kext rỗng thì cảnh báo nhưng vẫn xong | US-02 |
| 🟩 | T2.4 | `PrepareOpenCore` | Đã có `ocvalidate` thì không tải lại. Mất mạng thì báo lỗi, Backup vẫn còn | US-03, 04 |
| 🟩 | T2.5 | `PrepareEdit` | Luôn bắt đầu từ bản chép mới. Reload hai lần cho cùng kết quả. Kiểm tra chạy trên image, không phải trên thư mục | US-05 đến 07 |
| 🟩 | T2.6 | `WriteEFI` | Không gọi ghi khi kiểm tra chưa đạt. Ghi xong thì phiên kết thúc | US-08 đến 10 |
| 🟩 | T2.7 | `ResumeWrite` khi mở app | Đủ 4 tình huống: đang ghi, đã xong, đã khôi phục, bị ngắt do mất điện | US-11 |
| 🟩 | T2.8 | `RestoreBackup` | Sao lưu hiện trạng trước. Sao lưu thất bại thì không khôi phục | US-12 |
| 🟩 | T2.9 | `ManageBackups` | Xuất ra phải so khớp. Không có đường nào tự xoá | US-13 |

## Giai đoạn 3: Infrastructure

| | ID | Việc | Test viết trước | Chạy ở | Story |
|---|---|---|---|---|---|
| 🟩 | T3.1 | Chạy lệnh ngoài | Tên file có dấu cách, dấu nháy vẫn đúng. Huỷ được. Output dài không gây treo | Tại đây | tất cả |
| 🟩 | T3.2 | Gọi `efi-safe`, đọc log | Mỗi loại log cho đúng `WriteOutcome` | Tại đây | US-02, 09 đến 11 |
| 🟩 | T3.3 | Đọc danh sách ổ từ `diskutil` | Dữ liệu mẫu cho SSD, USB, ổ nhân bản, không có EFI. Mẫu viết tay theo cấu trúc của `diskutil`, lệnh thật được thử ở T3.12 | Tại đây | US-01 |
| 🟩 | T3.4 | Theo dõi cắm rút ổ | Gắn và tháo ổ ảo thì nhận được thông báo | CI | US-01 |
| 🟩 | T3.5 | Đọc thư mục nguồn | Không ghi gì vào thư mục. Bỏ file ẩn. Đọc được `Sample.plist` chính thức | Tại đây | US-05, 06 |
| 🟩 | T3.6 | Đọc và áp thay đổi vào image bằng mtools | Update xoá hẳn kext cũ. EFI đầy thì báo lỗi, không cắt cụt file | Tại đây | US-06 |
| 🟩 | T3.7 | Kiểm tra image | File rỗng, cắt cụt, plist hỏng, Vault bật, thiếu file đều bị bắt | Tại đây | US-07 |
| 🟩 | T3.8 | Danh mục mã băm OpenCore từ 0.6.7 | Đủ 84 bản, không trùng mã | Tại đây | US-03 |
| 🟩 | T3.9 | Lưu trữ Backup và thông tin kèm theo | Mất hoặc hỏng file thông tin thì Backup vẫn hiện và khôi phục được. Xong phiên thì xoá bản để sửa | Tại đây | US-12, 13 |
| 🟩 | T3.10 | Tải và lưu `ocvalidate`, tìm bản phát hành mới | Tải dở thì không thay bản đang dùng. Sai phiên bản thì từ chối | Tại đây | US-03, 04 |
| 🟩 | T3.11 | Chạy `ocvalidate` | File chính thức đạt. File có lỗi cho đúng nội dung lỗi. Đọc phiên bản từ chữ in ra, không từ mã lỗi | Tại đây | US-07 |
| 🟩 | T3.12 | Chạy trọn luồng trên ổ ảo | Copy, Edit, Write, Restore bằng công cụ thật, so từng byte | **CI** | tất cả |

## Giai đoạn 4: Presentation

View model test tại đây. View kiểm tra bằng ảnh chụp trên CI.

| | ID | Việc | Test viết trước | Màn hình | Story |
|---|---|---|---|---|---|
| 🟩 | T4.1 | Điều hướng giữa các bước | Không có đường nào nhảy cóc qua Review. Trạng thái vô lý không biểu diễn được | tất cả | tất cả |
| 🟩 | T4.2 | Thanh bên: phân vùng và Backup | Ổ bị khoá thì không chọn được, có lý do | tất cả | US-01, 13 |
| 🟩 | T4.3 | Copy và nhận diện | Báo trước khi phải unmount. Nút Continue chỉ mở khi `ocvalidate` sẵn sàng | 1 đến 3 | US-02 đến 04 |
| 🟩 | T4.4 | Edit | Nhãn đúng cho từng loại thay đổi. Còn lỗi thì nút Review khoá | 4 đến 6 | US-05 đến 07 |
| 🟩 | T4.5 | Review | Hiện đủ thay đổi, ổ đích, Backup | 7 | US-08 |
| 🟩 | T4.6 | Write | Đang ghi thì không đóng, không thoát được. Đủ 3 kiểu lỗi. Khôi phục thất bại thì cảnh báo đừng khởi động lại | 8 đến 10 | US-09 đến 11 |
| 🟩 | T4.7 | Restore và quản lý Backup | Xoá phải hỏi lại. Backup hỏng thì khoá nút | 11 | US-12, 13 |
| 🟩 | T4.8 | Chụp ảnh 11 màn hình để bạn so với mockup | Đủ 11 ảnh, cả Light và Dark Mode | **CI** | tất cả |
| 🟨 | T4.9 | VoiceOver, bàn phím | Mọi nút có nhãn. Đi hết luồng chỉ bằng bàn phím | CI, Bạn | tất cả |

## Sửa sau khi rà soát code

Bạn duyệt cách sửa và phác thảo ngày 2026-12-24. Test viết trước code ở từng tầng. Phần `efi-safe` đã chạy và thấy fail trước khi sửa. Phần app thì lúc viết test chưa có code để biên dịch nên không có lượt chạy fail riêng. Bù lại, đã cố ý làm hỏng code app 6 kiểu và cả 6 đều bị test bắt. CI (51573827784) đã đạt trên macOS 26 Intel. Cột "Chưa thử" là phần còn lại, chỉ thử được trên máy của bạn hoặc trong ảnh chụp mới.

| | ID | Việc | Test viết trước | Chưa thử |
|---|---|---|---|---|
| 🟩 | R1 | Chỉ xét `EFI/OC`, hiện lý do `efi-safe` từ chối (F25) | File rỗng ở `EFI/BOOT`, `EFI/Microsoft` không bị nhắc. File rỗng trong `EFI/OC` vẫn bị chặn | |
| 🟩 | R2 | Dọn bản chép dở khi mở app (F26) | Bản chép dở mất, Backup còn nguyên | |
| 🟩 | R3 = T4.13 | Giới hạn thời gian tải (F27) | Kẹt một lần thì tự thử lại, kẹt hai lần thì báo. Đã thử với một máy chủ giả đứng im: `curl` tự dừng sau 36 giây | |
| 🟩 | R4 = T4.12 | Ép Backup và bản xuất ra xuống ổ đĩa (F28) | Đúng thứ tự: file, thư mục, rồi mới thành Backup. Ép không được thì không có Backup | Đọc lại từ USB thật |
| 🟩 | R5 | Nút Refresh, cách A (F29) | Đủ 3 trạng thái. Kết quả về muộn không đè lên kết quả mới | |
| 🟩 | R6 = T4.11 | Ghi chép của lần ghi trước bị hỏng (F30) | Log cho biết đã xong thì tự quên. Log ghi dở thì cảnh báo. Không có log thì hỏi | |
| 🟩 | R7 | Chỉ báo "có thể đã hỏng" khi có thể đã ghi (F31) | Bị ngắt trước dòng `writing` thì báo chưa ghi gì | Mất điện thật |
| 🟩 | R8 | Không ghi khi app đã tắt (F32) | App tắt trước khi ghi thì không byte nào đổi. App tắt sau khi đã ghi thì vẫn ghi đến hết | Hộp thoại mật khẩu thật |
| 🟩 | R9 | Kext có phần PowerPC, ưu tiên lệnh của macOS (F33) | Phần PowerPC bị bỏ qua, phần Intel bị cắt cụt vẫn bị bắt. Lệnh giả trong `PATH` không được dùng | |
| 🟩 | T4.10 | Khôi phục chỉ `EFI/OC` (F34) | File ngoài `EFI/OC` giống từng byte. Hệ thống file lỗi thì dừng, chưa ghi gì, và chỉ ghi cả phân vùng khi được đồng ý | |
| 🟩 | R10 | Không ghi nhiều hơn điều đã đồng ý (F36) | Chọn ổ khác thì cảnh báo vẫn còn. Đồng ý `EFI/OC` mà phân vùng đang hỏng thì không ghi gì | |
| 🟩 | R11 | Khôi phục EFI không đọc được (F37) | Khôi phục xong giống từng byte. Ghi lỗi mà vẫn không đọc được thì báo hỏng, không báo "chưa thay đổi" | Ổ hỏng thật |
| 🟩 | R12 | Không quên EFI đang hỏng (F38) | Log cũ ghi "đã xong" không thay được log của lần ghi hỏng. Sửa xong thì tự quên | |
| 🟩 | R13 | `ocvalidate` của bản OpenCore cũ (F39) | Chạy bản chính thức 0.6.9, 0.8.0, 0.8.1, 1.0.8 với file đúng và file sai | Bản 0.6.7 và 0.6.8 chỉ có cho Mac |
| 🟩 | R14 | Bộ lọc của workflow `screens` (F40) | Push chỉ sửa code ngoài phần giao diện, workflow vẫn chạy (51591391152) | |
| 🟩 | R15 | Không báo lỗi không có thật (F45) | Mục không đọc rõ đi cùng serial mẫu, cùng `Target` 65, và thiếu `SystemProductName`: chỉ một lỗi, không có menu thừa. `Automatic` tắt vẫn bị báo | |
| 🟩 | R16 | Nêu tên serial không dùng được trên EFI (F46) | Chỉ `ROM` trên ổ là mẫu thì nói đúng `ROM` | |
| 🟩 | R17 | Cho qua `SystemUUID` trống hoặc là `OEM` (F47) | Giữ nguyên trên ổ và ghi được, cả USB và SSD. UUID mẫu vẫn bị chặn | Ổ thật |
| 🟩 | R18 | EFI đang tắt `Automatic` (F48) | Hỏi trước, cả USB và SSD. Review nói rõ OpenCore sẽ bắt đầu dùng serial | |
| 🟩 | R19 | Giấu serial trong lỗi của `ocvalidate` (F49) | Chạy bản chính thức 0.6.9, 0.8.0, 0.8.1, 1.0.8 với serial sai kiểu, cả khi giá trị xuống dòng hoặc câu bị cắt | |
| 🟩 | R20 | Không bỏ qua lỗi đọc Backup (F50) | Lỗi khi hỏi và lỗi khi ghi: chưa ghi gì, nêu đúng lỗi. Ổ USB không bị cảnh báo thừa. Thêm test cho bước đọc lại `Target`, trước đây chưa test nào kiểm tra | Mac ảo, ổ thật |
| 🟩 | R21 | Bỏ khoảng trắng giống OpenCore (F51, F52) | `Target` lặp mà thừa dấu cách bị chặn, serial mẫu thừa dấu cách vẫn bị nhận ra. 2.200 file sinh ngẫu nhiên, so với `ocvalidate` 1.0.8 | |
| 🟩 | R22 | `ROM` ghi bằng `<string>` (F53) | Chuỗi 12, 8, 5 và 3 ký tự đều bị coi là không đọc được. `OEM` và để trống như trước | |
| 🟩 | R23 | Test không treo (F54) | Làm app quên lựa chọn: test báo lỗi sau 21 giây, trước đây chạy mãi | |

## Giai đoạn 5: Đóng gói, thử thật

| | ID | Việc | Cách kiểm tra | Chạy ở |
|---|---|---|---|---|
| 🟩 | T5.1 | Đóng gói `.app` kèm `efi-safe`, mtools và giấy phép GPL | Mở được trên macOS 26, chạy đúng khi đường dẫn có dấu cách | **CI** |
| 🟩 | T5.6 | Workflow `app`: đóng gói để thử, tải từ Artifacts, không cần tag | Tải được app chạy được. Ô thử ghi chạy hết luồng trên ổ ảo | **CI** |
| 🟨 | T5.2 | [Hướng dẫn](HUONG_DAN_APP.md) cài và dùng, gồm cách cho phép app không chữ ký | Bạn làm theo được | Bạn |
| ⬜ | T5.3 | Thử trọn luồng trên USB cứu hộ, gồm cả Restore, theo quy tắc của T0.8 | USB boot được sau khi ghi và sau khi khôi phục | Bạn |
| ⬜ | T5.4 | Thử trên SSD, chỉ thay đổi nhỏ | Máy boot được | Bạn |
| ⬜ | T5.5 | Khôi phục SSD từ Backup | Máy boot được, EFI giống hệt Backup | Bạn |

## Giai đoạn 6: Thiết lập riêng của từng ổ

Bạn duyệt thiết kế và phác thảo ngày 2026-12-25. Làm trước T5.3 vì đổi nội dung `config.plist` được ghi vào ổ. Luật nằm ở mục 4 của [kế hoạch](PLAN.md).

| | ID | Việc | Test viết trước | Chạy ở |
|---|---|---|---|---|
| 🟩 | T6.1 | Luật cho USB và SSD, serial mẫu, lựa chọn của bạn | Đủ từng dòng của hai bảng ở mục 4. Số serial không có trong mọi mô tả và thông báo lỗi | Tại đây |
| 🟩 | T6.2 | Ghép vào bản sắp ghi, rồi đọc lại từ chính bản đó để kiểm tra | Ghép sai, hoặc đổi thêm bất cứ gì khác, thì bị chặn | Tại đây |
| 🟩 | T6.3 | Khôi phục lên SSD thì `Target` về 3 | Không sửa được an toàn thì trả nguyên bản. Không ghi khác với điều đã báo trên màn hình | Tại đây |
| 🟩 | T6.4 | Sửa đúng giá trị trong nội dung `config.plist` | Giữ nguyên ghi chú, thứ tự, khoảng trắng, ngày sửa. Mục lặp, thiếu, sai kiểu thì bị nêu tên | Tại đây |
| 🟩 | T6.5 | Dòng thiết lập ở Edit, ghi chú ở Review, câu hỏi và kết quả Restore | Nhãn, lựa chọn, thông báo cho từng trường hợp | Tại đây |
| 🟩 | T6.6 | Màn hình SwiftUI, thêm 8 màn hình mẫu | Xem từng ảnh, Light và Dark, cả khi cửa sổ hẹp nhất | **CI** (`screens`) |
| 🟩 | T6.7 | Trọn luồng trên ổ ảo của Mac | Ổ ảo theo luật SSD: ghi và khôi phục xong `Target` là 3, serial còn nguyên. Tại đây còn chạy với công cụ thật và lệnh macOS giả, cho cả USB và SSD | **CI** (`app`, có ô thử ghi) |

## Giai đoạn 7: Build trên máy Apple silicon (thử nghiệm)

Bạn duyệt thiết kế ngày 2026-12-26, vì GitHub sẽ ngừng runner Intel. Các workflow cũ giữ nguyên trong lúc thử.

| | ID | Việc | Cách kiểm tra | Chạy ở |
|---|---|---|---|---|
| 🟩 | T7.1 | Script build cho kiến trúc được chọn, và kiểm tra lại từng file chạy | Test viết trước: máy giả là Apple silicon, app cho Apple silicon hoặc universal thì không được đóng gói | Tại đây |
| 🟨 | T7.2 | Workflow `app-arm`: đóng gói app và mtools cho Intel | Mọi file chạy là x86_64, chỉ dùng thư viện của macOS, mở và thoát được qua Rosetta. So với bản `0.0.6` build trên Intel từ cùng code | **CI** |
| 🟩 | T7.3 | Chụp màn hình bằng bản cho Apple silicon (F57), thêm Edit và Review ở cửa sổ nhỏ nhất | Đủ 56 ảnh, đúng cỡ, bố cục giống ảnh từ máy Intel | **CI** |
| 🟩 | T7.4 | Thử ghi trên ổ ảo bằng bản cho Apple silicon | `tests/app.sh` đạt, chạy cùng các test như trên máy Intel | **CI** |
| 🟩 | T7.5 | Workflow `app` cũ vẫn chạy với script đã sửa | Đạt trên máy Intel, không thử ghi | **CI** |
| ⬜ | T7.6 | Mở app từ workflow `app-arm` trên máy của bạn, không ghi gì | App mở được và liệt kê đúng ổ | Bạn |

**Chỉ chuyển hẳn sang Apple silicon khi** T7.2, T7.3, T7.4 và T7.6 đều đạt. Vài lượt đạt chưa chứng minh được là hết treo: với tỉ lệ 6% cần khoảng 50 job liên tiếp không treo.

## Mỗi user story được làm ở đâu

| Story | Domain | Application | Infrastructure | Presentation |
|---|---|---|---|---|
| US-01 Danh sách EFI | T1.1 | T2.2 | T3.3, T3.4 | T4.2, R5 |
| US-02 Copy | T1.10 | T2.3, R2 | T0.3, T0.5, T3.2, R4 | T4.3 |
| US-03 Nhận diện, tải `ocvalidate` | T1.2 | T2.4 | T3.8, T3.10, R3, R13 | T4.3 |
| US-04 Không nhận diện được | T1.2 | T2.4 | T3.10 | T4.3 |
| US-05 Chọn thư mục | T1.3 | T2.5 | T3.5 | T4.4 |
| US-06 Xem khác biệt | T1.3 đến T1.7 | T2.5 | T3.5, T3.6 | T4.4 |
| US-07 Chặn khi có lỗi | T1.4, T1.5, T1.8, T1.9 | T2.5 | T3.7, T3.11, R1, R9 | T4.4 |
| US-08 Review | T1.7, T1.11 | T2.6 | | T4.5 |
| US-09 Ghi an toàn | T1.11 | T2.6 | T0.4, T3.2 | T4.6 |
| US-10 Ghi lỗi thì khôi phục | T1.11 | T2.6 | T0.4, T3.2, R7 | T4.6, R1 |
| US-11 App bị tắt khi đang ghi | T1.11 | T2.7, R6 | T0.4, T3.2, R8, R12 | T4.6, R6 |
| US-12 Khôi phục Backup | T1.10, T4.10 | T2.8, T4.10 | T3.2, T3.9, T4.10, R11 | T4.7, T4.10, R10 |
| US-13 Xuất, quản lý Backup | T1.10 | T2.9 | T3.9, R4 | T4.2, T4.7 |
| US-14 Thiết lập riêng của từng ổ | T6.1, R15 đến R18 | T6.2, T6.3, R20 | T6.4, R19, R21, R22 | T6.5, T6.6, R18 |

## Nhật ký

| Ngày | Việc |
|---|---|
| 2026-12-24 | Viết bản nháp |
| 2026-12-24 | T0.1 xong: Swift 6.3.3 chạy test được tại đây |
| 2026-12-24 | T0.2, T0.3, T0.4, T0.7 xong. T0.5 và T0.6 chờ lượt CI cuối giai đoạn 0. Thêm `tests/local.sh` để test `efi-safe` ngay tại đây trong vài giây |
| 2026-12-24 | Giai đoạn 1 xong: 73 test. Thêm so với danh sách: từ chối hai tên FAT không phân biệt được, bắt kext rỗng nằm trong kext khác, bỏ qua kết quả kiểm tra về muộn sau khi Reload |
| 2026-12-24 | Giai đoạn 2 xong: tổng cộng 126 test. Thêm F9 đến F12 |
| 2026-12-24 | CI cuối giai đoạn 0 (51524142764): 8/9 job đạt, `dialog` fail. Chép và ghi qua hộp thoại mật khẩu đạt. Phần "app bị tắt khi đang khôi phục" bị test dừng ở giây 230, khi việc ghi đã xong và đang so khớp. Có thể do giới hạn chờ quá ngắn (lần ghi trước trên cùng máy mất 232 giây), **chưa chứng minh được**. Test đã sửa để phân biệt "chậm" với "đã chết", tách thành nhóm `quit`. Chờ duyệt chạy lại CI |
| 2026-12-24 | F12 đã quyết định và làm xong ở cả app lẫn `efi-safe`. Bạn cho chạy lại CI một lượt |
| 2026-12-24 | CI (51529044479) đạt toàn bộ: `build`, `local`, `spike` và 8 nhóm test trên macOS 26 Intel. App bị tắt khi đang khôi phục thì việc khôi phục vẫn chạy đến hết. Giai đoạn 0 chỉ còn T0.8 |
| 2026-12-24 | Chốt tên app là BaoEFI. Đã đổi tên các module, hộp thoại mật khẩu và tài liệu. App thử nghiệm giữ tên cũ vì đang được dùng để thử USB |
| 2026-12-24 | Giai đoạn 3: xong T3.1 đến T3.3 và T3.5 đến T3.11, tổng cộng 225 test. Trọn luồng Copy, Edit, Write, Restore đã chạy tại đây với OpenCore 1.0.8, `ocvalidate`, mtools và `efi-safe` thật, chỉ lệnh riêng của macOS là giả. Phép kiểm tra file bị cắt cụt đã thử trên 258 file thật (driver OpenCore, Lilu, VirtualSMC, WhateverGreen, AppleALC, NVMeFix, RTL8111, IntelMausi, HfsPlus): không báo nhầm file nào. T3.4 và T3.12 chờ lượt CI cuối giai đoạn 3. Thêm F14 đến F17 |
| 2026-12-24 | CI cuối giai đoạn 3 (51537855946): job `app` đạt 225 test. Theo dõi cắm rút ổ và trọn luồng Copy, Edit, Write, Restore trên ổ đĩa ảo đã chạy trên macOS 26 Intel với công cụ thật. **Cả lượt vẫn tính là fail**: 11/12 job đạt, `test (core)` bị giới hạn 900 giây của test cắt ngang khi bước cuối (khôi phục) còn đang đọc ổ ảo. Không có phép so sánh nào sai. Máy CI lần này chậm hơn từ trước khi `efi-safe` chạy (tạo ổ ảo 76 giây so với 42 giây), và phần `efi-safe` đã đổi không thêm lần đọc ghi ổ nào. Vì vậy nhiều khả năng là do máy chậm, nhưng **chưa chứng minh được** cho tới khi chạy lại |
| 2026-12-24 | Tách nhóm `core` làm hai (`core` và `mounted`) để chạy song song, không bỏ bước nào. Bạn cho chạy một lượt CI, dùng chung cho bản sửa này và cuối giai đoạn 4 |
| 2026-12-24 | Giai đoạn 4: đã viết xong view model (64 test) và các màn hình SwiftUI. Thêm F18 đến F21. Đã thử cố ý làm hỏng view model 13 kiểu, bổ sung test cho một kiểu chưa bị bắt. Màn hình SwiftUI chỉ biên dịch được trên Mac, nên chờ CI. Đóng gói `.app` cũng chờ lượt CI này |
| 2026-12-24 | CI cuối giai đoạn 4 (51544788579): **fail**. Hai nhóm `core` và `mounted` vừa tách đều đạt, mỗi nhóm khoảng 8 phút. Job `screens` đạt: đủ 13 màn hình, mỗi màn hình có ảnh Light và Dark. Job `app` lỗi biên dịch ở `BaoEFIApp.swift`, nên test của app chưa chạy trong lượt này. Job `package` bị cắt sau 24 phút ở bước build và GitHub không giữ log, nên **chưa biết nguyên nhân** |
| 2026-12-24 | Sửa tại đây, chưa chạy trên CI: lỗi biên dịch, F22 đến F24. Bước đóng gói giờ tự dừng sau 13 phút và in ra đang kẹt ở lệnh nào. Danh sách tên nút cho VoiceOver trong job `screens` chỉ đọc được nút của cửa sổ, không đọc được nút của app, nên chuyển sang đọc từ app thật trong job `package`. CI đang dừng, bạn cho phép thêm một lượt |
| 2026-12-24 | Cũng trong lượt 51544788579, job `guards` chạy quá mọi giới hạn mà không dừng: 900 giây trong script, 17 phút của bước, 20 phút của job. `package` có cùng dấu hiệu. Nhiều khả năng máy ảo của GitHub bị treo, chưa chứng minh được. `guards` không đổi và đã đạt ở lượt trước |
| 2026-12-24 | CI cuối giai đoạn 4, chạy lại (51551748514): **đạt toàn bộ**, 14 job macOS và 1 job Linux. 300 test của app đạt trên macOS 26 Intel, gồm trọn luồng trên ổ ảo. `BaoEFI.app` đóng gói xong sau 2 phút và mở được từ thư mục có dấu cách. 13 màn hình khớp mockup, F22 đến F24 đã hết. Log bị cắt nên chưa đọc được tên nút cho VoiceOver (T4.9) |
| 2026-12-24 | Theo góp ý của bạn, chuyển test không cần macOS sang Linux: tài khoản Free chỉ chạy cùng lúc 5 job macOS. `tests/linux.sh` chạy nguyên văn `efi-safe` và `tests/e2e.sh` bằng Bash 3.2, chỉ thay các lệnh riêng của macOS: 5 nhóm xong trong khoảng 45 giây. Cố ý làm hỏng `efi-safe` 7 kiểu, cả 7 đều bị bắt. Mỗi lần push còn 8 job macOS thay vì 14, và chỉ chạy khi Linux đã đạt. Trước khi phát hành, hoặc khi chạy tay, vẫn chạy đủ mọi nhóm trên macOS. Bạn cho chạy một lượt CI để kiểm tra workflow mới trước khi qua giai đoạn 5 |
| 2026-12-24 | CI kiểm tra workflow mới (51559137306): Linux đạt, 7/8 job macOS đạt, `test (mounted)` **bị huỷ** vì chạy quá 27 phút. Bước test không dừng dù đã quá cả giới hạn của script lẫn của bước, và GitHub không lưu log. Dấu hiệu giống job `guards` ở lượt 51544788579: có thể máy ảo của GitHub bị treo, **chưa chứng minh được**. Không chạy lại. So với workflow cũ: 8 job macOS thay vì 14, job phải chờ máy lâu nhất là 550 giây thay vì 1009 giây. Không tính `mounted`, cả lượt mất khoảng 21 phút thay vì 34 phút |
| 2026-12-24 | Rà soát code tìm được 9 lỗi (F25 đến F33). Bạn chốt cách sửa, nút Refresh kiểu A và khôi phục riêng `EFI/OC` (F34). Đã làm xong R1 đến R9 và T4.10, test viết trước: 359 test của app, `tests/local.sh`, `tests/linux.sh` đều đạt tại đây. Giao diện SwiftUI mới chỉ được kiểm tra kiểu dữ liệu tại đây, **chưa biên dịch trên Mac**. Lượt CI và giai đoạn 5 chờ bạn cho phép |
| 2026-12-24 | Bạn cho chạy một lượt CI cho các bản sửa sau rà soát. Kiểm tra lại trước khi chạy, thấy hai chỗ chắc chắn hoặc rất dễ làm lượt này fail và đã sửa: `tests/screens.sh` đòi đúng 26 ảnh trong khi giờ có 17 màn hình (34 ảnh). Trọn luồng trên ổ ảo giờ ghi 3 lần thay vì 2, mỗi lần khoảng 4 phút, nên nới giới hạn của job `app` thêm 10 phút |
| 2026-12-24 | CI cho các bản sửa sau rà soát (51573827784): **đạt toàn bộ** sau khoảng 28 phút, gồm cả `mounted`. 359 test của app không có lỗi trên macOS 26 Intel, trọn luồng trên ổ ảo gồm khôi phục riêng `EFI/OC` rồi cả phân vùng. Đủ 34 ảnh của 17 màn hình. Xem ảnh thì thấy F35, đã sửa. SwiftUI không chạy được tại đây nên chỉ kiểm tra được kiểu dữ liệu, **chờ ảnh chụp mới để xác nhận**. Tên nút cho VoiceOver vẫn chưa đọc được (T4.9) |
| 2026-12-24 | Theo ý bạn, GitHub chỉ còn hai việc: `screens` chụp ảnh khi sửa giao diện (1 máy Mac), `release` đóng gói khi có tag và tạo bản nháp gồm `BaoEFI.zip` và mtools. Mọi test không cần Mac gom vào `tests/all.sh`, chạy tại đây khoảng 75 giây. Phần kiểm tra code giao diện trên Linux (`tests/views.sh`) trước đây chỉ nằm trong thư mục tạm, nay có trong repo: thử cố ý viết sai 4 kiểu, cả 4 đều bị bắt. `release` **chưa chạy lần nào** vì chưa có tag |
| 2026-12-24 | Workflow đóng gói đổi tên từ `package` thành `release`. Chốt cách đánh số `v0.x.y` cho tới khi ghi và khôi phục được trên SSD thật, lúc đó là `v1.0.0` (mục 9 của kế hoạch) |
| 2026-12-24 | Lượt đầu tiên của workflow `screens` (51583818724): đạt, 1 máy Mac, 3 phút 39 giây. Đã xem đủ 34 ảnh, F35 đã hết. Còn một điểm chưa rõ: ảnh "Getting ready" ở Dark Mode có một chấm tròn tối, trống ở góc phải thanh tiêu đề, 16 ảnh Dark Mode khác không có. App không đặt nút nào ở đó. Theo dõi ở lượt sau |
| 2026-12-24 | Review PR 1 thấy 5 lỗi (F36 đến F40), đã ghi trong PR. Đã sửa, test viết trước và đã thấy fail trước khi sửa (trừ R14, là cấu hình). Cố ý phá 7 chỗ sửa thì test bắt được cả 7. Chưa thử: ổ hỏng thật, và `efi-safe` mới trên máy Mac |
| 2026-12-24 | Workflow `screens` cho các bản sửa của PR 1 (51591391152): đạt, 1 máy Mac, 3 phút. Đã xem đủ 34 ảnh, giống lượt trước. Chấm tròn tối ở "Getting ready" không còn, nên nhiều khả năng chỉ do lúc chụp |
| 2026-12-24 | PR 1 đã merge vào `main` (31dc548). Lượt `screens` trên `main` (51593993009) đạt, 34 ảnh khớp với lượt đã xem. Môi trường cloud không cho push tag, nên bạn tự tạo tag khi cần. Theo ý bạn, thêm workflow `app` để lấy app thử từ Artifacts, `release` dùng lại phần build của nó. `v0.1.0` chỉ tạo sau khi thử USB đạt |
| 2026-12-24 | Lượt đầu tiên của workflow `app` (51604806256): **kẹt** ở bước "Build the app" hơn 20 phút, bình thường khoảng 2 phút rưỡi. Vượt cả giới hạn của script lẫn của bước mà không dừng, giống ba job kẹt trước đây (`package`, `guards`, `mounted`). Bước đóng gói đã kẹt 2 trong 5 lần chạy. **Chưa biết nguyên nhân.** Bạn cho phép huỷ và chạy lại một lượt. Giới hạn của cả job giảm từ 70 xuống 35 phút khi không thử ghi |
| 2026-12-24 | Lượt thứ hai của workflow `app` (51609660502): đạt sau 3 phút rưỡi, bước từng kẹt chỉ mất 1 phút 43 giây với cùng code app. App mở được trên macOS 26 Intel và liệt kê được ổ. Có bản `BaoEFI-0.0.2-caaa5f7` để tải tới 23/1/2027, **chưa qua bài thử ghi**. Danh sách tên nút cho VoiceOver trong log vẫn trống |
| 2026-12-25 | Theo yêu cầu của bạn, thêm thiết lập riêng của từng ổ (F41 đến F43, US-14, giai đoạn 6). Test viết trước ở từng tầng. Trọn luồng với OpenCore 1.0.8, `ocvalidate`, mtools và `efi-safe` thật chạy hai lượt, một lượt như USB và một lượt như SSD, cả hai bên đều có `Target` là 65. Cố ý làm hỏng code 30 kiểu: 29 kiểu bị bắt ngay, kiểu còn lại cho thấy app chưa chặn một mục bị lặp mà tên viết bằng mã ký tự, đã sửa. Cũng sửa F44. `tests/all.sh` đạt. **Chưa thử trên Mac**: màn hình mới chờ ảnh của workflow `screens`, trọn luồng trên ổ ảo (T6.7) chờ bạn cho phép |
| 2026-12-25 | Workflow `screens` (51723390966): **fail** ở bước build, chưa có ảnh nào. Trình biên dịch Swift trên Mac bị lỗi khi dịch dấu tích trong menu ở bước Edit. Linux dùng cùng phiên bản 6.3.3 nhưng không gặp, nên không tái hiện được tại đây. Đã đổi sang cách nối mà app đã dùng cho hộp thông báo, cách đó đã biên dịch được trên Mac. Bạn đã cho chạy lại |
| 2026-12-25 | Workflow `screens` (51724435285): **đạt**, đủ 50 ảnh của 25 màn hình. Đã xem từng ảnh, Light và Dark, cả cửa sổ hẹp nhất: không có chữ bị cắt hay chồng nhau, các dòng mới khớp phác thảo. Ảnh không cho thấy hai chỗ: menu khi đang mở, và ô "Target will be set to 3" ở bước Edit vì nằm dưới phần phải cuộn. Hai chỗ này mới được kiểm tra bằng test, chưa được nhìn trên Mac |
| 2026-12-25 | Bạn cho chạy workflow `app` với ô thử ghi (51725438964): **đạt** sau 20 phút, 463 test không có lỗi trên macOS 26 Intel. Trên ổ ảo theo luật SSD, cả ổ và thư mục đều có `Target` là 65: ghi xong thì ổ có `Target` là 3 và giữ serial của ổ, khôi phục `EFI/OC` xong thì `config.plist` chỉ khác bản gốc ở `Target`, khôi phục cả phân vùng thì giống từng byte. Có bản `BaoEFI-0.0.4-45c31b1-write-tested` để tải tới 24/1/2027. Luật USB chưa chạy trên Mac, vì ổ ảo không phải USB |
| 2026-12-25 | Review PR 3 thấy 9 chỗ, đã ghi trong PR. Theo ý bạn, sửa 5 chỗ cần sửa trước khi merge (F45 đến F49) và cho qua `SystemUUID` trống hoặc là `OEM`. 4 chỗ còn lại (bình luận 6 đến 9 trong PR) để sau. Test viết trước và đã thấy fail trước khi sửa. Cố ý làm hỏng 29 kiểu ở phần vừa sửa: 25 kiểu bị bắt ngay, 1 kiểu cần thêm test, 2 kiểu cho thấy điều kiện thừa nên đã bỏ, 1 kiểu không đổi gì trên màn hình. Thử mọi tổ hợp của ổ, thư mục và lựa chọn (1,7 triệu): không có trường hợp nào ghi `Target` khác 3 lên SSD hay ghi serial mẫu. Chạy `ocvalidate` 1.0.8 với 960 serial sai kiểu, đủ mọi độ dài: không lần nào lộ giá trị. **Chưa thử trên Mac** |
| 2026-12-25 | Workflow `screens` (51736521099): **đạt**, 52 ảnh của 26 màn hình. So với lượt trước: 48 ảnh giống, 2 ảnh đổi đúng chỗ vừa sửa, 2 ảnh mới là bước Review khi EFI đang tắt `Automatic`. Đã xem 4 ảnh này: câu dài tự xuống dòng, không bị cắt, kể cả ở cửa sổ hẹp nhất |
| 2026-12-25 | Bạn cho chạy workflow `app` với ô thử ghi cho các bản sửa của PR 3 (51737679809): **đạt** sau 22 phút, 478 test không có lỗi trên macOS 26 Intel, gồm ghi và khôi phục trên ổ ảo theo luật SSD. Có bản `BaoEFI-0.0.5-235fab0-write-tested` để tải tới 24/1/2027. Theo ý bạn, đã trả lời và đóng bình luận 1 đến 5, và merge PR 3 khi workflow này đạt |
| 2026-12-25 | PR 3 đã merge vào `main` (23b3336). Lượt `screens` trên `main` (51740906032) đạt, đủ 52 ảnh. Theo ý bạn, sửa tiếp 4 chỗ "để sau được" (F50, F51, F53, F54). Trong lúc sửa thấy thêm F52: serial mẫu thừa một dấu cách lọt qua bước chặn. Test viết trước và đã thấy fail trước khi sửa. Cố ý làm hỏng 11 kiểu, cả 11 đều bị bắt. So với `ocvalidate` 1.0.8 trên 2.200 file sinh ngẫu nhiên: code cũ đọc sai 4 file, code mới không sai file nào. **Chưa thử trên Mac** |
| 2026-12-25 | PR 4 (F50 đến F54). Workflow `app` với ô thử ghi (51742282615): **đạt** sau 19 phút, 484 test không có lỗi trên macOS 26 Intel, có bản `BaoEFI-0.0.6-aef1f8d-write-tested` để tải tới 24/1/2027. Workflow `screens` (51741866617) lần đầu **kẹt** ở bước build và chụp ảnh, vượt cả giới hạn của script lẫn của bước, bị dừng sau 25 phút và không để lại log, giống các lần kẹt trước. **Vẫn chưa biết nguyên nhân.** Bạn cho phép chạy lại một lần: đạt sau hơn 4 phút với cùng code, 52 ảnh giống lượt trước. Theo ý bạn, merge PR 4 khi lượt này đạt |
| 2026-12-26 | Theo yêu cầu của bạn, thử build trên máy Apple silicon (giai đoạn 7, F55, F56). Thêm workflow `app-arm` và `scripts/check-arch.sh`, sửa `build.sh`, `build-app.sh`, `open-app.sh`. Test viết trước và đã thấy fail: script cũ đóng gói app cho Apple silicon mà không báo lỗi. Cố ý làm hỏng 12 kiểu, 10 kiểu bị bắt ngay, 2 kiểu cho thấy dữ liệu giả của test sai, đã sửa và bắt được cả 12. `ocvalidate` từ OpenCore 1.0.0 có phần cho Apple silicon (đã xem 1.0.0, 1.0.7, 1.0.8), các bản từ 0.9.8 trở về trước (đã xem 11 bản) chỉ có cho Intel nên cần Rosetta. `tests/all.sh` đạt. **Chưa chạy trên Mac** |
| 2026-12-26 | Lượt đầu của workflow `app-arm` (51896966736) trên máy Apple silicon: cả hai job chạy xong sau 2 phút, không treo. **Đóng gói đạt**: mọi file chạy chỉ dành cho Intel, app mở và thoát được qua Rosetta. Chưa so được với bản build trên Intel và chưa xem app dùng thư viện nào, vì môi trường này không tải được Artifacts. Cỡ file zip gần bằng bản Intel của cùng commit (1.164.411 và 1.164.529 byte). **Chụp hình chưa đạt** dù workflow báo đạt: đủ 52 ảnh, chữ và màu đúng, nhưng cửa sổ bị co lại (F57). Workflow `app` cũ trên Intel, không thử ghi (51896964476): đạt sau 3 phút rưỡi với script đã sửa |
| 2026-12-26 | Bạn cho sửa phần chụp hình (F57), không đụng tới app. Test viết trước cho script. Chương trình chụp được chạy thử tại đây với màn hình giả 1024 × 768: bỏ phần sửa đi thì ra đúng cỡ của lượt hỏng và lần này bị báo lỗi, có phần sửa thì đủ 56 ảnh đúng cỡ. Ảnh bị cắt ở mép màn hình cũng bị báo lỗi. Sửa thêm một test lúc đạt lúc hỏng: lệnh `shasum` giả thoát mà không đọc dữ liệu, `shasum` thật thì không như vậy. **Chưa chạy trên Mac** |
| 2026-12-26 | Workflow `app-arm` (51898934848) và `screens` (51898934838) cho bản sửa F57: **đạt**, không treo. Đủ 56 ảnh trên cả hai loại máy, cùng kích thước. So từng ảnh giữa Apple silicon và Intel, và so 52 ảnh cũ với lượt trước: chỉ lệch rất nhẹ, nhiều nhất 0,23% điểm ảnh. Cửa sổ nhỏ nhất thật ra là 1018 × 584: Edit và Review cuộn được, hàng nút luôn hiện, không có chữ chồng hay bị cắt. Đến nay 4 job Apple silicon, chưa job nào treo, còn quá ít để kết luận |
| 2026-12-26 | Bạn cho chạy bài thử ghi trên máy Apple silicon (`app-arm`, 51935721273), không cần merge trước. **Thử ghi đạt**: 484 test, danh sách test đã chạy và đã bỏ qua giống hệt lượt trên Intel (51742282615). Chép, sửa, ghi, khôi phục trên ổ ảo rồi so từng byte mất 77 giây, trên Intel mất 696 giây, chưa rõ vì sao nhanh hơn nhiều như vậy. Riêng test hỏi GitHub danh sách OpenCore mới thì không kết nối được. Test này vốn được phép hỏng vì GitHub giới hạn số lần hỏi. **Đóng gói đạt.** Job `screens` bị hủy sau 15 phút vì GitHub không có máy trống (F58), nên GitHub báo cả lượt là hỏng. Không chạy lại, vì ảnh đã đạt ở lượt trước. Đến nay 6 job Apple silicon đã chạy, chưa job nào treo |
