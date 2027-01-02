# Tasks: app BaoEFI

| | |
|---|---|
| Trạng thái | **Đã duyệt** ngày 2026-12-24. Đã sửa 9 lỗi tìm được khi rà soát, thêm nút Refresh và khôi phục riêng `EFI/OC`: đạt toàn bộ trên CI. Ba lỗi giao diện thấy trong ảnh chụp đã sửa và xác nhận bằng ảnh mới. Review PR 1 thấy thêm 5 lỗi, đã sửa (F36 đến F40). T4.9 cần bạn thử VoiceOver và bàn phím. Thử trên USB thật (T0.8, T5.3): ghi xong USB vẫn boot được, còn chờ kết quả khôi phục rồi boot lại. Đã thêm thiết lập riêng của từng ổ (giai đoạn 6): giao diện đã xem qua ảnh, ghi và khôi phục đạt trên ổ ảo của macOS. Review PR 3 thấy 9 chỗ, đã sửa hết (F45 đến F54), 4 chỗ sau cùng sửa sau khi merge. Đã ghi lên SSD thật và máy vẫn boot được (T5.4). Chưa thử khôi phục trên ổ thật (T5.5) |
| Cập nhật | 2027-01-02 |
| Tài liệu liên quan | [PLAN.md](PLAN.md), [USER_STORIES.md](USER_STORIES.md), [SO_DO.md](SO_DO.md) |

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
| Sửa sau khi rà soát | 24 | 24 |
| 5. Đóng gói, thử thật | 7 | 4 |
| 6. Thiết lập riêng của từng ổ | 7 | 7 |
| 7. Build trên máy Apple silicon | 7 | 6 |
| 8. Log của app | 4 | 3 |
| 9. Nói rõ key thiếu hoặc thừa | 6 | 0 |
| 10. Nâng cấp OpenCore | 23 | 0 |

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
| F58 | GitHub có lúc không đủ máy Apple silicon: một job chờ 5 phút mới có máy, một job khác chờ 15 phút thì bị hủy mà chưa chạy gì, nên cả lượt bị báo là hỏng. Khác với treo: không mất gì, nhưng phải chạy lại | `release` không chạy job `screens`, nên chỉ cần một máy Mac. Nếu máy đó không được cấp thì chưa có bản nháp nào, chỉ cần chạy lại | T7.4, T7.7 |
| F59 | USB làm theo hướng dẫn của Dortania cho Linux có phân vùng OpenCore loại `0700` (Microsoft basic data), không phải EFI. App chỉ liệt kê phân vùng loại EFI, nên USB không hiện ra mà app không báo gì | Bạn đổi loại phân vùng sang `EF00` bằng `gdisk`, không format, thì app thấy USB. App chưa sửa: gặp USB như vậy vẫn không báo | Chưa có |
| F60 | Mỗi driver có thể giống hệt nhau ở nhiều bản. `OpenRuntime.efi` của 1.0.8 và 1.0.9 là cùng một file | Một mã băm thuộc một danh sách phiên bản, không phải một phiên bản | T10.3, T10.7 |
| F61 | Một symlink trong `Resources` sẽ làm hỏng cả lượt đọc thư mục, kể cả với người không nâng cấp | Đọc `OpenCore.efi` và `Resources` trong lượt riêng | T10.9, T10.10 |
| F62 | `UIScale` là 1 hoặc 2 thì cỡ của menu boot cố định. Là 0 hoặc -1 thì chỉ lúc boot mới biết. Bộ hình của `Auto` cũng vậy | Cỡ cố định mà thiếu thì chặn. Cỡ chưa biết mà đủ một bộ thì cảnh báo | T10.4 |
| F63 | OpenCanopy còn cần `ExtHardDrive.icns`, và cần `Label` khi `PickerAttributes` có số 4. Kế hoạch cũ chỉ nêu `CapsLock.icns` | Lấy danh sách từ mã nguồn của từng bản 1.0.0 đến 1.0.9 | T10.4 |
| F64 | File hình rỗng trên ổ: theo luật "file đã có thì giữ nguyên" thì không sửa được | File rỗng coi như không có | T10.5 |
| F65 | `releases.json` mà app đã lưu không có mã driver | Coi như chưa học, tự học lại | T10.8 |
| F66 | Test hiện có dùng 1.0.9 làm "bản mới chưa biết", sẽ sai khi 1.0.9 vào danh sách | Đổi bản giả thành 1.1.0 | T10.7 |
| F67 | App đang nói "This app does not replace OpenCore.efi" và "OpenCore.efi, Tools and Resources in the folder are ignored" | Sửa cả hai câu | T10.6, T10.16 |
| F68 | Ở giai đoạn 8 và phần "Sửa sau khi rà soát", không có lượt Red thật vì test chưa biên dịch được | Tạo kiểu dữ liệu trả kết quả sai cố ý trước, để test fail ở `#expect` | Giai đoạn 9, 10 |
| F69 | Thêm một mục vào `Check` mà `PrepareEdit` chưa trả kết quả thì mọi lần ghi bị khoá. Đã thử: 51 test fail | Trả danh sách rỗng ngay trong commit thêm mục đó | T10.4 |
| F70 | `mismatches` so bản sắp ghi với danh sách file của thư mục. Danh sách không có `OpenCore.efi` thì nâng cấp đúng vẫn bị báo `copyMismatch`. Nhưng test hiện có lại cấm nó nằm trong danh sách đó | Để ở trường riêng, chỉ ghép vào khi nâng cấp | T10.2, T10.9, T10.12 |
| F71 | `FakeMac` trả mọi file của thư mục, kể cả `OpenCore.efi`, nên test của Application có thể đạt trong khi app thật hỏng | Tách trong `FakeMac` giống `FolderReader` | T10.9 |
| F72 | Danh sách Checks chưa có trạng thái cảnh báo, và lỗi mới không có đường dẫn sẽ bị gắn vào dòng `config.plist` | Thêm trạng thái. Lỗi mới luôn có đường dẫn | T10.3, T10.4, T10.15 |
| F73 | Thiếu hẳn `ACPI`, `Kernel`, `Misc` hoặc `UEFI` thì app dừng lúc đọc thư mục, chưa tới `ocvalidate` | Giữ nguyên vì an toàn, ghi vào kế hoạch là giới hạn | T9.4 |
| F74 | Tên key thừa lấy nguyên từ file của bạn. Ở `PlatformInfo`, file hỏng có thể có serial nằm ở chỗ tên key, và tên đó vào log | Trong log, key thừa ở `PlatformInfo` mà app không biết chỉ ghi "one in PlatformInfo" | T9.5 |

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
| 🟨 | T0.8 | **Bạn thử trên USB cứu hộ** bằng app thử nghiệm: chép, ghi một file thử, boot, khôi phục (xem quy tắc bên dưới) | USB boot được sau khi ghi (**đạt** ngày 2026-12-26, bằng BaoEFI thay cho app thử nghiệm) và sau khi khôi phục (chưa có kết quả) | Bạn | T0.6 |

**Quy tắc khi thử, vì bạn chỉ có một USB:**

1. SSD phải đang boot tốt. Không ghi gì lên SSD trong suốt T0.8.
2. Chép EFI của **cả USB lẫn SSD** ra máy, rồi lưu một bản ở nơi khác.
3. Chỉ ghi lên USB. Nếu USB không boot được, vào máy từ SSD và khôi phục USB từ backup.
4. Chỉ khi USB đã boot lại được thì nó mới được coi là USB cứu hộ, và SSD mới được phép ghi (T5.4).

**Cổng (đã đổi ngày 2026-12-24):** bạn chưa có máy và USB bên cạnh nên giai đoạn 3 đến 5 được làm trước. Nếu T0.8 cho thấy macOS không cho ghi thẳng vào EFI thật thì chỉ phần gọi `efi-safe` (T3.2) phải đổi. **Chưa đạt T0.8 thì chưa được dùng app để ghi lên SSD.** Bạn đã ghi lên SSD (T5.4) khi phần khôi phục của T0.8 chưa thử.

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
| 🟨 | T5.3 | Thử trọn luồng trên USB cứu hộ, gồm cả Restore, theo quy tắc của T0.8 | USB boot được sau khi ghi (**đạt** ngày 2026-12-26) và sau khi khôi phục (chưa có kết quả) | Bạn |
| 🟩 | T5.4 | Thử trên SSD, chỉ thay đổi nhỏ | Máy boot được (**đạt**, bạn báo ngày 2026-12-28) | Bạn |
| ⬜ | T5.5 | Khôi phục SSD từ Backup | Máy boot được, EFI giống hệt Backup | Bạn |
| 🟩 | T5.7 | Icon của app (D27) | Test viết trước: thiếu file icon thì không đóng gói, mỗi lớp đều có hình. Xem ảnh icon do macOS vẽ từ workflow `app-arm` | Tại đây, **CI** |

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

## Giai đoạn 7: Build trên máy Apple silicon

Bạn duyệt thiết kế ngày 2026-12-26, vì GitHub sẽ ngừng runner Intel. Các workflow cũ giữ nguyên trong lúc thử. Từ 2026-12-28, `release` chuyển sang `app-arm` (T7.7), `app` và `screens` vẫn dùng Intel.

| | ID | Việc | Cách kiểm tra | Chạy ở |
|---|---|---|---|---|
| 🟩 | T7.1 | Script build cho kiến trúc được chọn, và kiểm tra lại từng file chạy | Test viết trước: máy giả là Apple silicon, app cho Apple silicon hoặc universal thì không được đóng gói | Tại đây |
| 🟩 | T7.2 | Workflow `app-arm`: đóng gói app và mtools cho Intel | Mọi file chạy là x86_64, chỉ dùng thư viện của macOS, mở và thoát được qua Rosetta. So với bản `0.0.7` build trên Intel từ cùng code | **CI** |
| 🟩 | T7.3 | Chụp màn hình bằng bản cho Apple silicon (F57), thêm Edit và Review ở cửa sổ nhỏ nhất | Đủ 56 ảnh, đúng cỡ, bố cục giống ảnh từ máy Intel | **CI** |
| 🟩 | T7.4 | Thử ghi trên ổ ảo bằng bản cho Apple silicon | `tests/app.sh` đạt, chạy cùng các test như trên máy Intel | **CI** |
| 🟩 | T7.5 | Workflow `app` cũ vẫn chạy với script đã sửa | Đạt trên máy Intel, không thử ghi | **CI** |
| 🟩 | T7.6 | Mở app từ workflow `app-arm` trên máy của bạn, không ghi gì | App mở được và liệt kê đúng ổ | Bạn |
| 🟨 | T7.7 | `release` build bằng `app-arm` | Lượt chạy thử trên nhánh đạt: đóng gói xong, job `draft` có chạy và thấy đủ file, không tạo bản nháp | **CI** |

**Chỉ chuyển hẳn sang Apple silicon khi** T7.2, T7.3, T7.4 và T7.6 đều đạt. Vài lượt đạt chưa chứng minh được là hết treo: với tỉ lệ 6% cần khoảng 50 job liên tiếp không treo.

## Giai đoạn 8: Log của app

Bạn duyệt mockup ngày 2027-01-02: cửa sổ riêng mở từ menu Window, không có biểu tượng trên thanh menu (D28, US-15).

| | ID | Việc | Kiểm tra | Chạy ở |
|---|---|---|---|---|
| 🟩 | T8.1 | Ghi sự kiện vào `app.log` và đọc lại | Giữ tối đa hai file. Dòng hỏng thì bỏ qua. Xuống dòng trong thông báo không giả được sự kiện khác. Thư mục người dùng thành `~`. Chỉ chủ máy đọc được. Không ghi được thì app vẫn chạy | Tại đây |
| 🟩 | T8.2 | Ghi lại từng việc: ổ, Copy, OpenCore, Edit, kiểm tra, ghi, khôi phục, Backup | Cả nhánh lỗi. Không có số serial, kể cả khi `ocvalidate` nhắc tới nó | Tại đây |
| 🟩 | T8.3 | Lọc, tìm, thứ tự, log của từng lần ghi | Dòng đang chọn không đổi khi có dòng mới | Tại đây |
| 🟨 | T8.4 | Cửa sổ Log và mục trong menu Window | Xem ảnh `14-log`, Light và Dark. Trên máy thật: ⌥⌘L mở cửa sổ, đóng cửa sổ chính thì app vẫn thoát | **CI** (`screens`), Bạn |

## Giai đoạn 9: Nói rõ key thiếu hoặc thừa

Bạn duyệt cách làm và phác thảo ngày 2027-01-02 (D33, D35, US-17). Làm trước giai đoạn 10 vì tự nó đã có ích: EFI không nâng cấp cũng được nhờ. Luật nằm ở mục 4 của [kế hoạch](PLAN.md), phần "Key thiếu hoặc thừa".

### Cách làm mỗi task của giai đoạn 9 và 10

Một task là một commit. Làm đúng thứ tự trong bảng, vì task sau dùng kiểu dữ liệu của task trước.

| Bước | Việc làm | Xong khi |
|---|---|---|
| 1. Red | Tạo kiểu dữ liệu và hàm với phần thân **trả về kết quả sai cố ý** (ví dụ danh sách rỗng), để test biên dịch được. Viết mọi test trong mục "Red" của task | Test chạy và fail ở dòng `#expect`. Lỗi biên dịch **không** tính là Red. Chép một dòng fail vào mô tả commit |
| 2. Yellow | Viết ít code nhất để đạt | Test của task đạt |
| 3. Green | Bỏ trùng lặp, đặt lại tên cho khớp từ vựng ở mục 3 của kế hoạch | Toàn bộ `swift test` đạt, rồi mới commit |
| 4. Ghi lại | Đổi dấu trạng thái trong bảng | |

```
export PATH=/opt/swift/usr/bin:$PATH
swift test --package-path App --filter <tên struct của bộ test>   # bước 1 và 2, vài giây
swift test --package-path App                                     # bước 3
tests/all.sh                                                      # trước mỗi lần push
```

**Push theo nhóm, không push từng task.** Mỗi lần push có sửa `App/Sources` làm workflow `screens` chạy một lượt trên máy Mac của GitHub. Chỗ nào push được thì ghi là **Cổng**.

**Thêm một mục vào `enum` thì sửa mọi `switch` dùng nó trong cùng commit.** Linux không biên dịch phần `Views` khi chạy `swift test`, nên lúc đó phải chạy thêm `tests/views.sh`.

**Mỗi tầng chỉ làm việc của mình:**

| Tầng | Được | Không được |
|---|---|---|
| Domain | Luật, tên gọi, lời báo lỗi và cách sửa | Biết `ocvalidate` in chữ gì, đọc file, tải mạng |
| Infrastructure | Dịch chữ của `ocvalidate` và nội dung `config.plist` sang kiểu của Domain | Quyết định chặn hay không |
| Application | Gọi các port theo đúng thứ tự | Chứa luật |
| Presentation | Lựa chọn của bạn, nhãn, màu | Tự tính lại luật |
| Views | Vẽ | Có câu lệnh `if` về phiên bản OpenCore |

### Các task

| | ID | Tầng | Việc | Chạy ở | Cần trước |
|---|---|---|---|---|---|
| ✅ | T9.1 | Domain | Vị trí của từng mục trong `config.plist` | Tại đây | |
| ✅ | T9.2 | Domain | Bảng key đã biết và gộp lỗi cùng key | Tại đây | T9.1 |
| ✅ | T9.3 | Infrastructure | Dịch câu của `ocvalidate`, đọc driver thiếu `HideVerbose` | Tại đây | T9.1 |
| ✅ | T9.4 | Application | Đổi port `Validator`, `PrepareEdit` dùng kết quả đã dịch | Tại đây | T9.2, T9.3 |
| ✅ | T9.5 | Presentation | Nội dung ô lỗi, số đếm, log | Tại đây | T9.4 |
| ✅ | T9.6 | Views | Đoạn XML và nút **Copy**, 2 màn hình mẫu | Tại đây, **CI** (`screens`) | T9.5 |

#### T9.1 Vị trí của từng mục

`ocvalidate` chỉ nêu tên mục trong cùng, ví dụ `context <Quirks>`, mà `Quirks` có ở bốn nơi.

- **File:** `Domain/OpenCoreRules/ConfigFinding.swift` (mới), test `ConfigFindingTests.swift` (mới).
- **Tạo:** `enum ConfigFinding { missingKey(String, in: String), unusedKey(String, in: String), other(String) }` và `ConfigSection.places(named:)` trả về các đường dẫn.
- **Red:**
  - `Generic` cho đúng `PlatformInfo → Generic`. `Drivers` cho `UEFI → Drivers`. `Custom` cho `Misc → Serial → Custom`.
  - `Quirks` cho 4 nơi: `ACPI`, `Booter`, `Kernel`, `UEFI`. `Add` cho 4 nơi: `ACPI`, `DeviceProperties`, `Kernel`, `NVRAM`. `Patch` cho 3 nơi: `ACPI`, `Booter`, `Kernel`. `Delete` cho 3 nơi: `ACPI`, `DeviceProperties`, `NVRAM`.
  - `root` nghĩa là tầng ngoài cùng, đường dẫn rỗng.
  - Tên lạ trả về chính tên đó, không đoán.
- **Nguồn:** các dòng `OC_SCHEMA_DICT`, `ARRAY_IN`, `MAP_IN` có tên trong `Library/OcConfigurationLib/OcConfigurationLib.c` của 1.0.9.

#### T9.2 Key đã biết và gộp lỗi

- **File:** `Domain/OpenCoreRules/KnownConfigKeys.swift` (mới), `Problem.swift`, `ConfigDeclarations.swift`.
- **Tạo:** ba loại `Problem` mới: `missingKeys([MissingConfigKey], needed:)`, `missingSections([...], needed:)`, `unusedKeys([...], openCore:)`. Thêm `File.lacksHideVerbose`, mặc định `false` để test cũ vẫn biên dịch.
- **Red:** mỗi dòng dưới đây là một test.

| `ocvalidate` báo, với OpenCore 1.0.9 | Kết quả |
|---|---|
| 2 lần thiếu `HideVerbose` ở `Drivers`, và `OpenRuntime.efi`, `HfsPlus.efi` thiếu key này | **Một** vấn đề, một key, nêu cả hai tên driver, đoạn XML `<key>HideVerbose</key>` và `<false/>` |
| Thiếu `HideVerbose`, `SimpleTextInputEx`, `DeviceColors` | Một vấn đề có 3 key. Tiêu đề: `config.plist lacks 3 keys that OpenCore 1.0.9 expects` |
| Thiếu `ClearTaskSwitchBit` ở `Quirks` | Chỉ `Booter → Quirks`, vì key này đã biết |
| Thiếu `Foo` ở `Quirks` | Key chưa biết: nêu cả 4 nơi có thể, không có giá trị, không có đoạn XML, nhắc `Configuration.pdf` |
| Thiếu `Quirks` ở `Booter` | Thiếu cả mục: nhắc lấy từ `Sample.plist` và xem lại từng giá trị |
| Thiếu `NVRAM` ở `root` | Thiếu cả mục `NVRAM` |
| Thiếu `Unload` ở `UEFI` | Key đã biết với danh sách rỗng, **không** phải thiếu cả mục |
| 3 lần thừa `HideVerbose` ở `Drivers`, với 1.0.7 | Một vấn đề. Tiêu đề: `config.plist has a key that OpenCore 1.0.7 does not use: HideVerbose` |
| `other` | Nguyên văn như trước |
| Thiếu `HideVerbose` nhưng không tìm ra driver nào thiếu | Vẫn báo key, không nêu tên driver, không biến mất |

- **Giá trị mặc định:** đúng 5 dòng trong bảng của kế hoạch. `Unload` là `<array/>`, `DeviceColors` là `<data></data>`.

#### T9.3 Dịch câu của `ocvalidate`

- **File:** `Infrastructure/OCValidate.swift`, `FolderReader.swift`.
- **Cách làm:** viết hàm dịch riêng, từ một câu thành một `ConfigFinding`. Task này **chưa** đổi port, nên app chưa dùng tới hàm này và vẫn chạy như cũ.
- **Test cũ phải sửa:** "Reads the files and what config.plist declares" so cả `OpenRuntime.efi`, nên kết quả mong đợi thêm `lacksHideVerbose: true`.
- **Red, với đúng câu chữ thật của `ocvalidate`:**
  - `OCS: Missing key HideVerbose, context <Drivers>!` thành `missingKey`.
  - `OCS: No schema for DeviceColors at 1 index, context <Generic>!` thành `unusedKey`. Số `1` bị bỏ.
  - `OCS: Missing key NVRAM, context <root>!` thành `missingKey` ở `root`.
  - Câu bị cắt `OCS: Missing key Foo, context <Gen`, câu `OCS: No type match for …`, và câu có chữ `hidden` đều là `other`, giữ nguyên chữ.
  - `config.plist` có một driver thiếu `HideVerbose`: chỉ driver đó có `lacksHideVerbose`. Driver ghi kiểu chữ trước 0.7.3 thì không bị tính.
  - File trong `ACPI` và `Misc → Tools` không bao giờ bị tính, dù được đọc bằng cùng một hàm.
- **Test với công cụ thật** (`LiveOCValidateTests`): `Sample.plist` của 1.0.7 kiểm bằng 1.0.8 cho 50 `missingKey HideVerbose`. Chiều ngược lại cho 50 `unusedKey`. Chèn đúng đoạn XML của T9.2 vào thì 1.0.8 không báo gì.

#### T9.4 `PrepareEdit` dùng kết quả đã dịch

- **File, trong cùng một commit:** `Ports.swift` (`validateConfig` trả `[ConfigFinding]`), `OCValidate.swift`, `FakeMac.swift`, `PrepareEdit.swift`, `DriveSettings.problem(fromValidator:)`. Tách ra thì có commit không biên dịch được.
- **`FakeMac`:** giữ `messages` cho test cũ (thành `other`), thêm `findings`. Hàm `validate(_:version:)` của `OCValidate` vẫn trả chữ.
- **Red:**
  - Có `missingKey` thì vẫn chặn ghi và vẫn nằm ở mục kiểm tra `ocvalidate`.
  - Câu nói về giá trị được giữ từ EFI vẫn ra `ocvalidateOnKept`, như trước.
  - Driver nêu tên được đọc từ `config.plist` **trong thư mục**, vì đó là file bạn sẽ sửa.
  - Thư mục không có lỗi thì kết quả giống hệt trước.
  - Giới hạn đã biết: `config.plist` thiếu hẳn `UEFI` thì vẫn dừng lúc đọc thư mục, như hiện nay. Thiếu `NVRAM` thì tới được đây và nêu đúng tên.

#### T9.5 Nội dung ô lỗi

- **File:** `Presentation/ProgressStep.swift`, `ChangeList.swift`, `Texts+Log.swift`. Thêm kiểu cho từng key: tên, vị trí, ghi chú, đoạn XML.
- **Red:**
  - Dòng `ocvalidate` trong Checks ghi `3 missing keys` khi chỉ thiếu key, còn lại ghi `N problems` như cũ.
  - Dòng `config.plist` được đánh dấu lỗi.
  - Chữ được chép đúng bằng đoạn XML đang hiện.
  - Log có tên key, kể cả `DeviceColors` trong `PlatformInfo`. Log không có số serial: dùng lại test serial hiện có với `missingKey("MLB", in: "Generic")`.

#### T9.6 Đoạn XML và nút Copy

- **File:** `Views/Components.swift` (`ProblemBox`), `Screens.swift`.
- **Làm:** theo khung 2 của phác thảo. Mỗi key một ô nền trắng, chữ đều nét cho XML, nút **Copy** có nhãn VoiceOver nêu tên key.
- **Màn hình mẫu:** `06d-missing-keys` (3 key) và `06e-unused-key`.
- **Kiểm tra:** `tests/views.sh` tại đây. Sau khi push, **mở từng ảnh** Light và Dark.

**Cổng 9:** `tests/all.sh` đạt, push, xem ảnh. Chưa đạt thì chưa sang giai đoạn 10.

## Giai đoạn 10: Nâng cấp OpenCore từ thư mục

Bạn duyệt thiết kế và phác thảo ngày 2027-01-02 (D29 đến D35, US-16). Cách làm mỗi task giống giai đoạn 9.

**Vì sao theo thứ tự này:** lựa chọn nâng cấp chỉ xuất hiện trên màn hình ở T10.16. Trước đó mọi luật, kiểm tra và phần chép đã xong và có test, còn app vẫn chạy như đang giữ **Keep from EFI**. Dừng ở bất kỳ task nào thì app vẫn an toàn.

| | ID | Tầng | Việc | Chạy ở | Cần trước |
|---|---|---|---|---|---|
| ✅ | T10.1 | Domain | `OpenCoreOffer`: được chọn hay không, vì sao | Tại đây | Cổng 9 |
| ✅ | T10.2 | Domain | `OpenCoreChoice`, `ChangePlan` có `OpenCore.efi` | Tại đây | T10.1 |
| ✅ | T10.3 | Domain | Luật driver đi kèm, và cảnh báo không chặn | Tại đây | T10.2 |
| ✅ | T10.4 | Domain | `BootMenuNeeds`: OpenCanopy cần file nào | Tại đây | T10.3 |
| ✅ | T10.5 | Domain | Thêm file `Resources` còn thiếu | Tại đây | T10.4 |
| ✅ | T10.6 | Domain | Lời khuyên khi có thể nâng cấp | Tại đây | T10.3 |
| ✅ | T10.7 | Infrastructure | Mã băm driver từ 1.0.0, thêm bản 1.0.9 | Tại đây | T10.3 |
| ✅ | T10.8 | Infrastructure | Bản mới học được có cả driver | Tại đây | T10.7 |
| ✅ | T10.9 | Infrastructure | Đọc `OpenCore.efi`, `Resources` và cách hiện menu | Tại đây | T10.1, T10.4 |
| ✅ | T10.10 | Infrastructure | Chép `OpenCore.efi` và `Resources` vào bản sắp ghi | Tại đây | T10.5, T10.9 |
| ✅ | T10.11 | Application | `PrepareEdit` khi để Keep | Tại đây | T10.6, T10.7, T10.9 |
| ✅ | T10.12 | Application | `PrepareEdit` khi nâng cấp | Tại đây | T10.10, T10.11 |
| ✅ | T10.13 | Application | Tìm bản phát hành mới khi đang ở Edit | Tại đây | T10.8 |
| ✅ | T10.14 | Presentation | Nhớ lựa chọn qua Reload | Tại đây | T10.12, T10.13 |
| ✅ | T10.15 | Presentation | Bảng, Checks, ghi chú, Review, log, tên ổ | Tại đây | T10.14 |
| ✅ | T10.16 | Views | Màn hình Edit | Tại đây | T10.15 |
| ✅ | T10.17 | Views | Màn hình Review, 10 màn hình mẫu | Tại đây, **CI** (`screens`) | T10.16 |
| ⬜ | T10.18 | Mọi tầng | Trọn luồng với gói OpenCore thật | Tại đây | T10.12 |
| ⬜ | T10.19 | Mọi tầng | Cố ý làm hỏng từng luật | Tại đây | T10.17, T10.18 |
| ⬜ | T10.20 | Tài liệu | `README`, hướng dẫn, sơ đồ | Tại đây | T10.17 |
| ⬜ | T10.21 | | Thử ghi trên ổ ảo của Mac | **CI** (`app`), hỏi bạn trước | T10.19 |
| ⬜ | T10.22 | | Nâng cấp USB, boot, khôi phục | Bạn | T10.20, T10.21 |
| ⬜ | T10.23 | | Nâng cấp SSD | Bạn | T10.22 |

### 10A. Domain

#### T10.1 `OpenCoreOffer`

- **File:** `Domain/OpenCoreRules/OpenCoreOffer.swift` (mới).
- **Tạo:** `FolderOpenCore` (`none`, `file(FileDigest)`, `unusable(Reason)`), `OpenCoreOffer`, và `ReleaseCatalog.offer(onEFI:inFolder:resources:)`. `resources` là lý do không đọc được `Resources`, không có thì là `nil`.
- **Thứ tự xét:** không có, giống nhau, ổ quá cũ, không dùng được, không nhận ra, cũ hơn, `Resources` không đọc được, rồi mới tới hai trường hợp được chọn. Mỗi lần chỉ nêu một lý do.
- **Red:** mỗi dòng là một test.

| Trên EFI | Trong thư mục | Kết quả |
|---|---|---|
| 1.0.8 RELEASE | Không có | `notInFolder` |
| 1.0.8 RELEASE | Cùng mã băm | `same` |
| 1.0.8 RELEASE | 1.0.9 RELEASE | `upgrade(1.0.9)` |
| 1.0.8 RELEASE | 1.0.9 DEBUG | `upgrade(1.0.9)`, giữ loại DEBUG |
| 1.0.8 RELEASE | 1.0.8 DEBUG | `otherBuild` |
| 1.0.8 RELEASE | 1.0.7 RELEASE | `older(1.0.7)` |
| 1.0.8 RELEASE | Mã lạ | `notRecognized` |
| 1.0.8 RELEASE | Rỗng, hỏng, symlink, không đọc được | `unusable`, giữ đúng lý do |
| 1.0.8 RELEASE | 1.0.9 RELEASE, `Resources` có symlink | `unusable`, nêu tên symlink |
| 1.0.8 RELEASE | Cùng mã băm, `Resources` có symlink | `same`, không báo thừa |
| 1.0.0 RELEASE | 1.0.9 RELEASE | `upgrade`, vì 1.0.0 là bản thấp nhất được phép |
| 0.9.9 RELEASE | 1.0.9 RELEASE | `tooOldOnEFI` |
| 0.9.9 RELEASE | Mã lạ, hoặc không dùng được | `tooOldOnEFI`, chỉ một lý do |
| 0.9.9 RELEASE | Cùng mã băm | `same`, không báo thừa |

#### T10.2 `OpenCoreChoice` và `ChangePlan`

- **File:** `OpenCoreOffer.swift`, `ChangePlan.swift`.
- **Tạo:** `enum OpenCoreChoice { keep, useFolder(FileDigest) }`. Lựa chọn **mang theo mã băm của file bạn đã chọn**. Nhờ vậy file đổi thì lựa chọn tự hết hiệu lực, không cần nhớ xoá.
- **Red:**
  - Chọn `a9`, thư mục vẫn `a9`, được phép: dùng thư mục.
  - Chọn `a9`, thư mục giờ là `aa`: trở về Keep.
  - Chọn `a9` nhưng không còn được phép (`older`, `unusable`…): trở về Keep.
  - `ChangePlan` mặc định **không bao giờ** có `OpenCore.efi`, dù hai bên khác nhau (luật bất biến 7).
  - Chọn nâng cấp: `OpenCore.efi` là thay đổi đầu tiên. Chỉ khác mỗi file đó thì vẫn là `ready`.
  - Nâng cấp, và bản sắp ghi có đúng `OpenCore.efi` của thư mục: `mismatches` **không báo gì** (F70).
  - Nâng cấp mà bản sắp ghi còn `OpenCore.efi` cũ: `mismatches` báo `copyMismatch`.
  - Để Keep mà bản sắp ghi có `OpenCore.efi` khác trên ổ: `mismatches` báo `copyMismatch`.

#### T10.3 Luật driver đi kèm

- **File:** `ReleaseCatalog.swift` (`Release.drivers`, không có thì là `nil`), `BundledDrivers.swift` (mới, thay `openRuntimeProblems` trong `ContentRules.swift`), `CheckReport.swift` (đổi `.openRuntime` thành `.bundledDrivers`), `Problem.swift`, `Warning.swift` (mới, cùng thư mục).
- **Cùng commit, vì đang dùng tên cũ:** `PrepareEdit.swift`, `Texts.swift` (tên mục thành `Drivers match OpenCore`), `CheckReportTests`, `PrepareEditTests`. `PrepareEdit` lúc này luôn truyền "không nâng cấp".
- **Loại lỗi mới:** `bundledDriverMismatch`, có đường dẫn của driver để dòng đó được đánh dấu. Tiêu đề: `Drivers/OpenCanopy.efi is from 1.0.7, but this EFI will use OpenCore 1.0.9`.
- **Lưu ý:** cảnh báo là kiểu riêng, **không** nằm trong `CheckReport`, nên không thể vô tình chặn hay mở khoá việc ghi.
- **Red:** bản cần dùng là 1.0.9, trừ khi ghi khác.

| Driver đang bật | Nâng cấp | Keep |
|---|---|---|
| `OpenRuntime.efi` của bản khác | Chặn | Chặn |
| `OpenRuntime.efi` có mã thuộc cả 1.0.8 và 1.0.9 | Đạt | Đạt |
| `OpenCanopy.efi` của 1.0.7 | Chặn, nêu `1.0.7` | Cảnh báo |
| `ResetNvramEntry.efi` tự build, mã lạ | Chặn | Cảnh báo |
| `OpenCanopy.efi` DEBUG của 1.0.9, OpenCore RELEASE | Cảnh báo | Cảnh báo |
| `HfsPlus.efi` mã bất kỳ | Bỏ qua | Bỏ qua |
| OpenCore 1.0.2, `OpenNetworkBoot.efi` của 1.0.5. Gói 1.0.2 chưa có driver này | | Cảnh báo |
| `opencanopy.EFI` của 1.0.7 | Chặn, không phân biệt hoa thường | Cảnh báo |
| `OpenCanopy.efi` của 1.0.7 nhưng `Enabled = false` | Bỏ qua | Bỏ qua |
| `OpenCanopy.efi` được khai báo nhưng không có file | Không báo ở đây, `missingFile` đã báo | Như bên trái |
| OpenCore 0.9.9, không có mã driver | | Chỉ xét `OpenRuntime.efi` |

- Hàm cho biết phiên bản của một driver, dùng cho bảng ở bước Edit: file thuộc 1.0.8 và 1.0.9 thì theo OpenCore ở cùng phía. Không bản nào trùng thì lấy bản mới nhất. Mã lạ thì `nil`.
- Test T1.9 cũ phải đạt, chỉ được đổi tên hàm, không đổi kết quả mong đợi.

#### T10.4 `BootMenuNeeds`

- **File:** `Domain/OpenCoreRules/BootMenuNeeds.swift` (mới), `ConfigDeclarations.swift` (`picker`: cách hiện, bộ hình, `PickerAttributes`, `UIScale`), `CheckReport.swift`, `Problem.swift`.
- **Cùng commit, nếu không thì mọi lần ghi bị khoá (F69):** `PrepareEdit.swift` trả `.bootMenuFiles: []`, `Texts.swift` có tên mục, `ProgressStep.checks` **chưa hiện** dòng này. T10.15 mới cho hiện khi nâng cấp.
- **Loại lỗi mới:** `missingBootMenuFile`, có đường dẫn. Tiêu đề: `OpenCanopy 1.0.9 needs CapsLock.icns`. Không dùng lại `missingFile`, vì câu của nó nói file nằm trong `config.plist`.
- **Red:**
  - Chỉ xét khi `OpenCanopy.efi` đang bật **và** `PickerMode` là `External`. Thiếu một trong hai thì không cần gì.
  - Đủ 15 hình với 1.0.8. Với 1.0.9 mà thiếu `CapsLock.icns` thì chặn, nêu đúng tên.
  - Bỏ từng file bắt buộc một, mỗi lần đều bị chặn và nêu đúng tên file đó.
  - `SdCard.icns`, `Background.icns` thiếu thì không sao.
  - `UIScale` là 0, -1, hoặc không có, và chỉ có `Font_1x`: cảnh báo.
  - `UIScale` là 1 và chỉ có `Font_1x`: đạt, không cảnh báo.
  - `UIScale` là 2 và chỉ có `Font_1x`: **chặn**.
  - Chỉ có `Font_1x.png` và `Font_2x.bin`: chặn.
  - Cần nhãn, chỉ có `Font_1x` và nhãn `.l2x`: chặn, vì không cỡ nào đủ cả hai.
  - `PickerAttributes` là 17 thì không cần `Label`. Là 21 (có số 4) thì cần. `NetworkBoot` chỉ cần từ 1.0.3.
  - `Auto`: đủ `GoldenGate`, thiếu `Chardonnay` thì cảnh báo. Thiếu cả hai thì chặn, nêu file của bộ thiếu ít nhất.
  - `PickerVariant` là `Vendor\Set` đọc đúng thành `Vendor/Set`.
  - File bắt buộc rỗng thì coi như thiếu.
  - Phiên bản mới hơn 1.0.9: chỉ cảnh báo là chưa kiểm tra được, không chặn.
  - Toàn bộ test cũ vẫn đạt, và danh sách Checks trên màn hình không đổi.

#### T10.5 Thêm file `Resources` còn thiếu

- **File:** `ChangePlan.swift`.
- **Red:**
  - Ổ không có, thư mục có: `add`. Ổ có file rỗng, thư mục có bản tốt: `update`.
  - Hai bên khác nhau: giữ bản trên ổ, và tên file nằm trong danh sách `resourcesKept`. Hai bên giống nhau: không nhắc gì.
  - Chỉ ổ có: không đụng tới. **Không bao giờ** có `remove` trong `Resources`.
  - Chỉ xét `Font`, `Label`, và `Image/<bộ hình đang dùng>`. `Auto` thì xét cả hai bộ. `Audio` và bộ hình khác thì bỏ qua.
  - File không bắt buộc, ví dụ `SdCard.icns`, cũng được thêm nếu ổ chưa có.
  - File rỗng trong thư mục thì không chép.
  - Để Keep, hoặc không dùng OpenCanopy: không có thay đổi nào trong `Resources`.

#### T10.6 Lời khuyên khi có thể nâng cấp

- **File:** `Problem.swift`: `fix(canUpgrade:)`, và `fix` cũ là trường hợp `false`.
- **Red:**
  - `canUpgrade` chỉ đúng khi kết quả T10.1 là `upgrade` **và** đang để Keep. `otherBuild` thì không.
  - Key thừa, `openRuntimeMismatch` và lỗi khác của `ocvalidate`: khi có thể nâng cấp thì câu đầu là `Choose Use folder for OpenCore.efi to upgrade`.
  - Key **thiếu**, mục thiếu và `ocvalidateOnKept`: câu **không đổi**, vì nâng cấp không sửa được.
  - Lỗi khác, ví dụ kext rỗng: câu không đổi.
  - Sửa câu sai sự thật: `This app does not replace OpenCore.efi.` không còn ở đâu cả. Giữ lại `Restore a backup in which OpenCore works.`
  - Chữ của các `Problem` mới khớp phác thảo, khung 1 và 2.

**Cổng 10A:** `tests/all.sh` đạt, push.

### 10B. Infrastructure

#### T10.7 Mã băm driver và bản 1.0.9

- **File:** `KnownDrivers.swift` (mới), `KnownReleases.swift`, `scripts/known-releases.sh` (mới).
- **Làm:** script tải gói chính thức và in ra hai bảng. **Không chép tay** mã băm nào. Mỗi bản OpenCore mới chỉ cần chạy lại script.
- **Red:**
  - Có 86 bản, bản mới nhất là 1.0.9. Mã của `OpenCore.efi` 1.0.9 RELEASE là `504ebfd4052cbfa7c9737dfabb4a6b89dbc70331c0322b1adda6c4bd61bcb44d`, DEBUG là `5d46d70b99da495ea8caee2aad7546ea60516ad6d3fa29d5d9007e58f15abb5d`.
  - Đủ 904 dòng driver: 34 driver mỗi gói ở 1.0.0 đến 1.0.2, 45 ở 1.0.3 và 1.0.4, 52 từ 1.0.5, nhân với RELEASE và DEBUG.
  - Mã `OpenRuntime.efi` ở hai bảng giống nhau ở cả 20 gói.
  - Bản trước 1.0.0 có `drivers` là `nil`.
  - Test với mạng thật: tải 1.0.9, mọi mã khớp bảng.
- **Sửa test cũ:** `ReleaseTests` đang dùng 1.0.9 làm "bản mới chưa biết", và đếm 84, 86. Đổi bản giả thành `1.1.0`, số thành 86, 88. Ý nghĩa của test giữ nguyên.

#### T10.8 Bản mới học được có cả driver

- **File:** `Releases.swift` (`Learned`, `inspect`).
- **Red:**
  - Học bản `1.1.0` thì nhớ mã của mọi file `Drivers/*.efi`, kể cả sau khi mở lại app.
  - `releases.json` kiểu cũ, không có driver: coi như chưa học, lần kiểm tra sau học lại. Không báo lỗi, không dừng app.
  - Gói thiếu `OpenRuntime.efi` thì vẫn không học gì, như trước.

#### T10.9 Đọc thêm từ thư mục

- **File:** `UpgradeFiles.swift` (mới), `FolderReader.swift`, `PortTypes.swift`, `FakeMac.swift`.
- **Tạo trong `PreparedFolder`, không đụng tới `files`:** `openCore` (kiểu `FolderOpenCore`), `upgradeFiles` (`OpenCore.efi` cùng `Font`, `Image`, `Label`, kèm mã băm), và `resourcesProblem`.
- **Cách làm:** đọc `OpenCore.efi` và `Resources` trong một lượt riêng. Lượt đó lỗi thì chỉ tắt lựa chọn nâng cấp. **Không** thêm chúng vào `FolderReader.parts`, vì một symlink ở đó sẽ làm hỏng cả lượt đọc. `FileListing` chỉ lọc được tầng ngoài cùng, nên đọc từng thư mục `Font`, `Image`, `Label`.
- **`FakeMac`:** tách `OpenCore.efi` và `Resources` khỏi `files` đúng như trên (F71).
- **Red:**
  - `files` **không bao giờ** có `OpenCore.efi` hay `Resources`. Test cũ "Hidden files and everything outside config.plist, ACPI, Drivers and Kexts are left out" phải đạt mà không sửa.
  - Thư mục không có `OpenCore.efi`: `none`, và mọi kết quả khác giống hệt trước.
  - File bình thường: `file` với đúng mã băm. Rỗng, cắt cụt (dùng `FileFormat.efi`), symlink, không có quyền đọc: `unusable` với đúng lý do, còn `Kexts` và `config.plist` vẫn đọc được.
  - Symlink trong `Resources/Image`, hoặc hai tên chỉ khác hoa thường: có `resourcesProblem` nêu tên file, phần còn lại vẫn đọc được.
  - Symlink trong `Resources/Audio`: không sao, vì app không đọc chỗ đó.
  - `.DS_Store`, `._CapsLock.icns` bị bỏ qua.
  - Đọc đúng `PickerMode`, `PickerVariant`, `PickerAttributes`, `UIScale`. Thiếu `Misc → Boot` hoặc `UEFI → Output` thì không báo lỗi ở đây.
  - Thư mục không bị sửa: dùng lại test "Nothing in the folder is changed".

#### T10.10 Chép vào bản sắp ghi

- **File:** `MtoolsImageStore.swift` (`newFiles`).
- **Red:**
  - Kế hoạch có `OpenCore.efi`: bản sắp ghi có đúng từng byte của thư mục, `EFI/BOOT/BOOTx64.efi` và `Tools` không đổi.
  - Kế hoạch có một file trong `Resources/Image/Acidanthera/GoldenGate` mà ổ chưa có thư mục đó: thư mục được tạo, `fsck` sạch.
  - Kế hoạch không có hai loại này, thư mục có symlink trong `Resources`: vẫn chép được như trước.
  - Thiếu chỗ thì báo `full` với đúng số cần và số còn.

**Cổng 10B:** `tests/all.sh` đạt, push.

### 10C. Application

#### T10.11 `PrepareEdit` khi để Keep

- **File:** `PrepareEdit.swift`. Thêm `openCore` (được chọn gì, đang chọn gì, bản sẽ nằm trên ổ), `canUpgrade` và `warnings` vào `PreparedEdit`. Phiên bản của driver đi kèm vào chung `versionsOnEFI`, `versionsInFolder`.
- **Red:**
  - Luật bất biến 8: với thư mục không có `OpenCore.efi`, và với file giống trên ổ, thì kế hoạch, báo cáo và thứ tự gọi các port giống hệt trước.
  - Thư mục có 1.0.9 mà không chọn gì: `OpenCore.efi` không nằm trong kế hoạch, `ocvalidate` chạy là của 1.0.8. `upgradeFiles` không được ghép vào danh sách file.
  - `OpenRuntime.efi` giống nhau ở 1.0.8 và 1.0.9: cột phiên bản ghi bản của OpenCore ở cùng phía. `HfsPlus.efi` thì không có phiên bản.
  - Driver khác lệch phiên bản: có cảnh báo, vẫn ghi được.

#### T10.12 `PrepareEdit` khi nâng cấp

- **Cách làm:** chỉ khi nâng cấp mới ghép `upgradeFiles` vào danh sách file của thư mục, rồi dùng chung danh sách đó cho `ChangePlan` và `mismatches`. `.bootMenuFiles` giờ có kết quả thật.
- **Red:**
  - Nâng cấp đúng thì báo cáo đạt, không có `copyMismatch` (F70).
  - Chọn `useFolder(a9)`: kế hoạch có `OpenCore.efi`. `ocvalidate` 1.0.9 được tải nếu chưa có, **trước khi** kiểm tra, và chạy trên bản sắp ghi.
  - Đã có `ocvalidate` 1.0.9 thì không tải lại.
  - Mất mạng: mục `ocvalidate` là "Could not run", không ghi được, `PreparedEdit` mang theo lý do tải lỗi. Các kiểm tra khác vẫn chạy.
  - **Không** dùng `ocvalidate` 1.0.8 thay thế khi 1.0.9 tải lỗi.
  - Giữ `OpenCanopy.efi` 1.0.7 từ ổ thì bị chặn, dù thư mục không có file đó.
  - File trong thư mục đổi giữa lúc đọc và lúc chép: `copyMismatch`, không ghi được.
  - `WriteRequest` chỉ tạo được khi báo cáo đạt: dùng lại test T1.11 với kế hoạch nâng cấp.

#### T10.13 Tìm bản phát hành mới khi đang ở Edit

- **File:** `UseCases/LookForReleases.swift` (mới), `UseCases.swift`.
- **Red:** tìm thấy bản mới, không có bản mới, mất mạng: ba kết quả khác nhau. Không đụng tới phiên sửa đang mở.

**Cổng 10C:** `tests/all.sh` đạt, push.

### 10D. Presentation và Views

#### T10.14 Nhớ lựa chọn

- **File:** `AppModel+Edit.swift`, `AppModel+Screens.swift` (`Editing.openCoreChoice`), `PrepareEdit.swift` (lựa chọn mà thư mục cho phép).
- **Red:**

| Bạn làm gì | Lựa chọn nâng cấp |
|---|---|
| Mới chọn thư mục | Keep |
| Chọn **Use folder**, hoặc bấm nút **Upgrade to 1.0.9** | Use folder, kiểm tra lại từ đầu |
| Bấm Reload, `OpenCore.efi` không đổi | Giữ nguyên |
| Bấm Reload, `OpenCore.efi` đã đổi | Keep |
| Bấm Reload khi `ocvalidate` tải lỗi (**Try Again**) | Giữ nguyên, tải lại |
| Đổi serial hoặc `Target` sang nguồn khác | Giữ nguyên |
| Vào Review rồi **Back to Edit** | Giữ nguyên |
| Chọn thư mục khác | Keep |
| Chọn lại **Keep from EFI** | Keep |
| Gọi chọn khi không được phép, hoặc khi đang đọc | Không có gì xảy ra |
| **Check for New Releases** tìm thấy bản đó | Đọc lại thư mục, giờ cho chọn, vẫn là Keep |
| **Check for New Releases** không tìm thấy, hoặc mất mạng | Báo lý do. Kết quả đang có giữ nguyên, vẫn ghi được |

#### T10.15 Những gì hiện trên màn hình

- **File:** `ChangeList.swift`, `ProgressStep.swift`, `Note.swift`, `Texts.swift`, `Texts+Log.swift`, `AppModel+Write.swift`. Thêm trạng thái `warning` vào `ProgressStep.State`, nên cùng commit sửa `StepSymbol` trong `Views/Components.swift` và chạy `tests/views.sh`.
- **Red, bước Edit:**
  - Dòng `OpenCore.efi` đứng đầu, lấy từ kết quả T10.1, không lấy từ `ChangePlan`. Nhãn cho đủ mọi kết quả: `notInFolder` là `Keep from EFI`, `same` là `Unchanged`.
  - Sau khi chọn: `upgrade` ghi `Upgrade`, `otherBuild` ghi `Use folder`.
  - Lời khuyên của từng lỗi lấy theo `canUpgrade`. `ProblemBox` đang gọi thẳng `problem.fix`, T10.16 đổi theo.
  - Nhóm `Resources` nằm giữa `Drivers` và `Kexts`, chỉ có khi nâng cấp. File bắt buộc còn thiếu là một dòng `Missing` trong nhóm này.
  - Driver đi kèm OpenCore bị chặn ghi `Wrong version` hoặc `Unofficial` thay cho `1 problem`. File lạ ghi `Unofficial` thay cho `Present`, theo bảng ở mục 4 của kế hoạch. Chỉ bị cảnh báo thì vẫn `Update`. Domain trả lời file có phải bản chính thức không, Presentation chỉ chọn chữ.
  - Tóm tắt thư mục: `OpenCore 1.0.9, config.plist, 3 drivers, 3 kexts`.
  - Checks: `Drivers match OpenCore` ghi `1 problem, 1 warning` và là `failed`. Chỉ có cảnh báo thì ghi `1 warning` và là `warning`, vẫn bấm được **Review Changes**. `Boot menu files` chỉ hiện khi nâng cấp. `ocvalidate` ghi bản sẽ nằm trên ổ.
  - Ô xanh chỉ hiện khi để Keep mà có bản mới hơn. Ghi chú file `Resources` được giữ nêu đủ tên.
- **Red, Review, log, tên ổ:**
  - Review ghi `OpenCore 1.0.7 → 1.0.9`. Khác loại thì ghi `1.0.8 RELEASE → 1.0.8 DEBUG`. Không đổi thì vẫn `1.0.8, not changed`.
  - Câu `BaoEFI cannot tell whether this Mac starts with OpenCore 1.0.9…` có ở **mọi** lần đổi `OpenCore.efi`, kể cả trên USB. Câu `Try it on a USB drive first` chỉ bỏ khi ổ đích là USB.
  - Ghi xong (`written`) thì tên ổ ở cột trái là 1.0.9. Mọi kết quả khác thì vẫn 1.0.7.
  - Log ghi bản cũ, bản mới, và các cảnh báo.

#### T10.16 Màn hình Edit

- **File:** `EditView.swift`, `Components.swift`. Dùng lại kiểu menu của `SettingRow`, không vẽ loại mới.
- **Làm:** khung 1, 2, 3 và 5 của phác thảo. Sửa câu ở `ChooseFolder`, vì `OpenCore.efi` và `Resources` không còn luôn bị bỏ qua.
- **Kiểm tra:** `tests/views.sh`.

#### T10.17 Màn hình Review và màn hình mẫu

- **File:** `ReviewView.swift`, `Screens.swift`.
- **Màn hình mẫu:** `05f-upgrade-offered`, `05g-upgrade-blocked`, `05h-upgrade-ready`, `05i-opencore-older`, `05j-opencore-not-recognized`, `05k-opencore-damaged`, `05l-upgrade-offline`, `07d-review-upgrade`. Thêm `05m-upgrade-blocked-smallest` và `07e-review-upgrade-smallest` ở cỡ cửa sổ nhỏ nhất, vì nội dung dài nhất.
- **Kiểm tra:** mở từng ảnh, Light và Dark, so với phác thảo. Ảnh cũ của bước Edit (`05`, `06`) có thêm dòng `OpenCore.efi` và tên kiểm tra mới, ngoài ra không đổi. Mọi ảnh cũ khác không được đổi.

**Cổng 10D:** `tests/all.sh` đạt, push, `screens` đạt và đã xem hết ảnh.

### 10E. Thử trọn luồng

#### T10.18 Với gói OpenCore thật, trên Linux

- **File:** `FullFlow.swift`: cho chọn bản trên ổ và bản trong thư mục.
- **Kiểm tra,** cho cả USB và SSD:
  - 1.0.7 lên 1.0.8 và 1.0.8 lên 1.0.9. Lần đầu bị chặn vì thiếu key. Sửa `config.plist` bằng **đúng đoạn XML mà app đưa ra**, Reload, lựa chọn vẫn còn, rồi ghi được.
  - Đọc lại từ ổ: `OpenCore.efi` và `OpenRuntime.efi` đúng mã của bản mới. `EFI/BOOT/BOOTx64.efi` không đổi.
  - Khôi phục Backup: `EFI/OC` giống từng byte bản cũ, trừ `Target` trên SSD.
  - Để Keep với thư mục của bản mới: bị chặn, ổ không đổi byte nào.
  - **Thêm một lượt có OpenCanopy,** 1.0.8 lên 1.0.9, `PickerMode` là `External`, hình và font thật lấy từ `OcBinaryData`. Cả hai bên thiếu `CapsLock.icns`: bị chặn và nêu đúng tên. Bỏ file đó vào thư mục, Reload: ghi được. Đọc lại từ ổ có `CapsLock.icns`, mọi hình cũ giống từng byte.

#### T10.19 Cố ý làm hỏng từng luật

- **Làm:** sửa sai từng chỗ dưới đây, chạy test, phải có test fail, rồi trả lại. Kiểu nào không bị bắt thì thêm test.
  - Cho hạ cấp. Cho nâng cấp từ 0.9.9. Mặc định là Use folder. Reload làm mất lựa chọn. File đổi mà lựa chọn vẫn còn.
  - Dùng `ocvalidate` của bản cũ. Bỏ qua driver giữ từ ổ. Đổi chặn thành cảnh báo ở `OpenCanopy.efi`.
  - Ghi đè file `Resources` đã có. Quên `CapsLock`. Quên `ExtHardDrive`. Quên một driver khi gộp `HideVerbose`.
  - Bỏ qua `UIScale`. Khuyên **Use folder** khi key bị thiếu. Ghép `upgradeFiles` khi để Keep. Coi cảnh báo là lỗi.
  - Chép `OpenCore.efi` khi để Keep. Cập nhật tên ổ khi ghi lỗi.

#### T10.20 Tài liệu

- `README.md`: dòng "OpenCore itself is not updated". `HUONG_DAN_APP.md`: bảng "App xử lý từng file ra sao", thêm mục "Nâng cấp OpenCore" gồm chuẩn bị thư mục, thử USB trước, và cách lùi lại. `SO_DO.md`: thêm nhánh nâng cấp ở bước Edit.

**Cổng 10E:** `tests/all.sh` đạt, push. Từ đây cần bạn.

#### T10.21 đến T10.23: cần bạn

- **T10.21:** chạy workflow `app` có ô thử ghi. Phải được bạn đồng ý trước, theo mục 9 của kế hoạch.
- **T10.22, trên USB cứu hộ, theo đúng thứ tự:**
  1. SSD đang boot tốt, và đã xuất Backup của cả hai ổ ra nơi khác.
  2. Nâng cấp USB từ bản đang dùng lên 1.0.9 bằng app.
  3. Boot từ USB. Xem menu có hình, vào được macOS.
  4. Khôi phục USB từ Backup, rồi boot lại.
- **T10.23:** chỉ làm khi cả bốn bước trên đạt. Khôi phục trên ổ thật (T5.3, T5.5) hiện **chưa thử**, mà đó là đường lùi duy nhất khi nâng cấp hỏng. Vì vậy nên xong T5.3 trước.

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
| US-15 Xem app đã làm gì | | T8.1 | T8.1 | T8.2 đến T8.4 |
| US-16 Nâng cấp OpenCore | T10.1 đến T10.6 | T10.11 đến T10.13 | T10.7 đến T10.10 | T10.14 đến T10.17 |
| US-17 Biết key nào thiếu hoặc thừa | T9.1, T9.2 | T9.4 | T9.3 | T9.5, T9.6 |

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
| 2026-12-26 | PR 5 đã merge vào `main` (eba9f88). Lượt `screens` trên `main` (51938366500) đạt. Workflow `app-arm` với ô thử ghi trên `main` (51959918664): lần đầu bị hủy sau 3 phút, khi job `screens` vẫn chưa được cấp máy. Chạy lại thì **đạt** cả 3 job: 484 test, có bản `BaoEFI-arm-trial-4-eba9f88` để tải tới 25/1/2027. Đến nay 9 job Apple silicon đã chạy trọn, chưa job nào treo |
| 2026-12-26 | **Lần ghi đầu tiên lên ổ thật.** Bạn sửa EFI của USB cứu hộ bằng BaoEFI, không có lỗi, và USB vẫn boot vào macOS. Trước đó phải đổi loại phân vùng của USB (F59). Bản đã dùng là từ workflow `app-arm`, mở và liệt kê ổ được trên máy Intel của bạn (T7.6). Mục 9 của kế hoạch vẫn dặn không dùng bản này để ghi, vì bài thử ghi ở đó chạy bản cho Apple silicon. **Chưa có kết quả khôi phục USB rồi boot lại**, nên T0.8 và T5.3 chưa xong và SSD chưa được phép ghi |
| 2026-12-27 | Thêm [SO_DO.md](SO_DO.md): sơ đồ tuần tự của một lần sửa EFI và lưu đồ của cả app (PR 6, đã merge). Đối chiếu file này với hiện trạng: bảng tiến độ chưa cộng R15 đến R23, đã sửa thành 24 |
| 2026-12-28 | **Lần ghi đầu tiên lên SSD thật.** Bạn báo đã ghi lên SSD trong của máy Hackintosh bằng BaoEFI, và máy vẫn boot bình thường, nên T5.4 đạt. **Chưa thử Restore trên ổ thật nào**, nên T0.8, T5.3 và T5.5 chưa xong. Cảnh báo trong README và hướng dẫn đổi từ "chưa dùng để ghi lên SSD" thành "tự chịu rủi ro" |
| 2026-12-28 | Theo yêu cầu của bạn, `release` build bằng `app-arm` thay cho `app` (T7.7). Trước đó so hai bản build từ cùng commit e18b1c0, trên Intel (51896964476) và Apple silicon (51896966736): cùng danh sách file, cùng thư viện (đều của macOS), cùng phiên bản macOS tối thiểu, và **mọi phần mã máy, dữ liệu của app và mtools giống nhau từng byte**. Chỉ khác số phiên bản, mã nhận dạng bản build và chữ ký, nên T7.2 đạt. Mới có 9 job Apple silicon chạy trọn, chưa đủ 50 để nói là hết treo, nên giữ `app` để quay lại khi cần. **Chưa chạy trên GitHub** |
| 2027-01-02 | Thêm icon (D27, T5.7). Test viết trước và đã thấy fail. Ảnh icon do macOS vẽ ở lượt `app-arm` đầu (53222152574) cho thấy ở bản tối, lòng dấu tích bị tô đặc, vì dấu tích là nét vẽ. Đổi thành hình khép kín, lượt sau (53223816539) đúng ở cả 6 giao diện và các cỡ từ 16 đến 1024. **Chưa xem trên máy của bạn** |
| 2027-01-02 | Thêm log của app và cửa sổ Log (D28, US-15, giai đoạn 8). Mọi test không cần Mac đều đạt. Đã thử cố ý bỏ phần che thông báo của `ocvalidate` về serial: test báo lỗi đúng. Lượt `screens` đầu (53238109156) biên dịch được trên macOS, nhưng ảnh cho thấy cột Time và Area chiếm chỗ của nội dung. Đã giới hạn hai cột, ảnh ở lượt sau (53238638950) đúng. **Chưa mở trên máy của bạn** |
| 2027-01-02 | Rà lại test của phần log (T8.1 đến T8.3). Phần này **không theo TDD**: code viết trước hoặc cùng lúc với test, không có bước Red. Để bù lại, cố ý làm hỏng 83 kiểu: lần đầu 37 kiểu không bị bắt. Đã thêm test, không phải sửa code của app, giờ bắt được 82. Kiểu còn lại là bỏ `locale` cố định của ngày giờ, không thấy khác biệt tại đây vì máy Linux dùng sẵn kiểu giờ đó. Cửa sổ SwiftUI không nằm trong phép thử này |
| 2027-01-02 | Theo yêu cầu của bạn, tách `AppModel.swift` (690 dòng) thành 9 file theo từng bước của app, file chính còn 97 dòng. Code chuyển nguyên văn, không đổi hành vi và không sửa test nào. Đổi lại, một số biến và hàm trước đây chỉ dùng trong một file giờ cả tầng Presentation thấy được. Các tầng khác vẫn không sửa được trạng thái của app |
| 2027-01-02 | Bạn duyệt phác thảo nâng cấp OpenCore. Chia thành giai đoạn 9 (6 task) và 10 (23 task), chưa viết code. Khi chia đã đối chiếu với gói chính thức và mã nguồn 1.0.0 đến 1.0.9, thấy thêm F60 đến F68 và sửa kế hoạch theo đó |
| 2027-01-02 | Đối chiếu kế hoạch, tasks và code bằng `sourcekit-lsp`, thử trên bản sao. Sửa 15 chỗ không khớp hoặc còn thiếu, thêm F69 đến F73. Số task không đổi, chưa viết code |
| 2027-01-02 | Xong giai đoạn 9 (T9.1 đến T9.6), theo TDD. Với `ocvalidate` thật: `Sample.plist` 1.0.7 kiểm bằng 1.0.8 cho 50 key thiếu, chèn đoạn XML của app vào thì hết lỗi. Xem ảnh thấy dòng cuối của đoạn XML bị cắt ở ô `HideVerbose`, đã sửa và xem lại (lượt `screens` 53301654362). Các ảnh cũ không đổi. Thêm F74 |
| 2027-01-02 | Xong nhóm 10A (T10.1 đến T10.6), theo TDD. Luật đã có và có test, nhưng app **chưa** cho chọn nâng cấp: `PrepareEdit` vẫn luôn để Keep. So 62 ảnh với lượt trước (lượt `screens` 53304406073): chỉ dòng `OpenRuntime matches OpenCore` ở bước Edit đổi thành `Drivers match OpenCore`. Khi làm T10.2 thấy thêm một chỗ hở và đã sửa: chọn nâng cấp mà thư mục không còn `OpenCore.efi`, bản sắp ghi cũng không có, thì `mismatches` không báo gì. Giờ báo `copyMismatch` |
| 2027-01-02 | Xong nhóm 10B (T10.7 đến T10.10), theo TDD. App nhận ra 1.0.9 mà không cần mạng, và có mã của 904 driver, in bằng `scripts/known-releases.sh` và khớp với các gói đã tải riêng trước đó. App đọc được `OpenCore.efi` và `Resources` của thư mục và chép được vào bản sắp ghi, nhưng **chưa** cho chọn nâng cấp. Không có `OpenCore.efi` dùng được thì `Resources` không được đọc. Lượt `screens` 53306465167 đạt. Chưa so ảnh của lượt này vì mạng của phiên không tải được, nhưng nhóm này không sửa file nào của giao diện |
| 2027-01-02 | Xong nhóm 10C (T10.11 đến T10.13), theo TDD. `PrepareEdit` đã tính và kiểm tra được một lần nâng cấp, nhưng màn hình **chưa** có chỗ để chọn, nên app vẫn luôn giữ `OpenCore.efi` trên ổ. Hết chỗ trên ổ thì không tải `ocvalidate` mới. So 62 ảnh (lượt `screens` 53310315037 với 53304406073): chỉ ảnh `06-blocked` khác, cột **On EFI** của `OpenRuntime.efi` ghi `1.0.8` thay cho `Present` |
| 2027-01-02 | Bạn duyệt cách ghi `Wrong version` và `Unofficial` cho driver đi kèm OpenCore, để không nhầm lỗi với nâng cấp. Dùng `Unofficial` vì `Not official` rộng hơn cột. Đã thử trên bản sao: mọi test cũ đạt mà không phải sửa. Làm trong T10.15, đã cập nhật phác thảo |
| 2027-01-02 | Xong nhóm 10D (T10.14 đến T10.17), theo TDD. Màn hình đã cho chọn nâng cấp `OpenCore.efi`. Đã xem 10 màn hình mới ở Light và Dark (lượt `screens` 53323313112), khớp với phác thảo. So 62 ảnh cũ với lượt 53310315037: chỉ bước chọn thư mục (câu về `OpenCore.efi`) và bước Edit (thêm dòng `OpenCore.efi`, `06-blocked` ghi `Unofficial`) thay đổi. Lượt `screens` đầu (53322158427) báo lỗi vì ảnh đầu tiên chụp ra trang trắng, nên giờ ảnh trống được chụp lại. Cũng nhờ xem ảnh mà thấy và sửa một câu hướng dẫn bị cắt cuối. `app-arm` 53322158414: job `package` bị hủy vì không được cấp máy (F58) |
