# build-mtools-mac-intel

Build [GNU mtools](https://www.gnu.org/software/mtools/) cho Mac Intel (x86_64), kèm `efi-safe`: công cụ sửa phân vùng EFI thông qua image thay vì mount rồi ghi trực tiếp.

## Cách hoạt động

1. `pull`: unmount EFI, đọc toàn bộ phân vùng hai lần và so khớp, rồi tạo `original.img` (bản sao lưu) và `work.img` (bản để sửa).
2. Bạn sửa `work.img` bằng mtools. SSD không bị đụng tới.
3. `push`: chỉ ghi khi mọi kiểm tra đều đạt, sau đó đọc lại và đối chiếu SHA-256. Nếu sai, tự ghi lại bản gốc.

Việc ghi, đối chiếu và khôi phục chạy trong một tiến trình riêng, chỉ hỏi mật khẩu một lần. Nếu cửa sổ Terminal bị đóng giữa chừng, tiến trình này vẫn chạy đến hết. Kết quả nằm trong `efi-safe.log` ở thư mục làm việc, dòng cuối là `finished` khi đã xong.

`push` từ chối ghi nếu: phân vùng không phải loại EFI, UUID hoặc kích thước không khớp, `fsck_msdos` báo lỗi, trong `EFI/OC` có file rỗng (kext, `.efi`, `.aml`; file rỗng trong `ACPI`, `Drivers`, `Tools` mà `config.plist` không nhắc tới thì chỉ cảnh báo; file nằm ngoài `EFI/OC`, ví dụ của Windows, không được xét), `config.plist` sai cú pháp, máy không đủ chỗ trống, có hai ổ trùng UUID (ổ nhân bản), hoặc EFI đã thay đổi kể từ lúc `pull`.

Ngay trước khi ghi, `efi-safe` ép bản sao lưu và log xuống hẳn ổ đĩa. Vì vậy sau khi mất điện, log không có dòng `@ writing` nghĩa là chưa ghi gì. `efi-safe` luôn dùng lệnh có sẵn của macOS trước, kể cả khi máy có cài lệnh trùng tên từ Homebrew.

### Không dùng Finder, `cp` hay driver FAT của macOS

| Việc | Công cụ | Đụng tới driver FAT của macOS? |
|---|---|---|
| Đọc/ghi phân vùng EFI | `dd` trên `/dev/rdiskNsM` (thiết bị thô, EFI đã unmount) | Không |
| Đọc/sửa file trong image | mtools | Không |
| Kiểm tra image | `fsck_msdos -n` (chỉ đọc, chạy trên file image) | Không |

`efi-safe` không bao giờ mount EFI. Nếu EFI đang được mount sẵn (bởi bạn, OCAT, Hackintool...) thì nó unmount trước khi đọc. Lần unmount đó buộc phải qua driver của macOS, nên hãy tránh mount EFI ngay từ đầu.

## App BaoEFI

Giao diện đồ hoạ cho `efi-safe`, dành cho OpenCore trên macOS 26. App đang được phát triển và **chưa nên dùng để ghi lên SSD**. Xem [hướng dẫn](docs/HUONG_DAN_APP.md) và [tiến độ](docs/TASKS.md).

## Cài đặt

Lấy file `.tar.gz` từ Releases, hoặc tự build (cần Xcode Command Line Tools):

```sh
scripts/build.sh
```

Sau đó giải nén và thêm vào `PATH`:

```sh
tar -xzf mtools-*-macos-x86_64.tar.gz
export PATH="$PWD/$(ls -d mtools-*-macos-x86_64)/bin:$PATH"
```

Nếu macOS chặn file tải bằng trình duyệt: `xattr -dr com.apple.quarantine mtools-*-macos-x86_64`

## Sử dụng

```sh
efi-safe list                       # tìm phân vùng EFI, ví dụ disk0s1
efi-safe pull disk0s1 ~/efi-work    # thư mục phải chưa tồn tại

IMG=~/efi-work/work.img
mdir  -i $IMG ::/EFI                                  # liệt kê
mcopy -i $IMG ::/EFI/OC/config.plist .                # chép ra
mcopy -o -i $IMG config.plist ::/EFI/OC/config.plist  # chép vào, ghi đè

# Cập nhật kext: xoá bản cũ trước để không lẫn file cũ và mới
mdeltree -i $IMG ::/EFI/OC/Kexts/Lilu.kext
mcopy -s -i $IMG Lilu.kext ::/EFI/OC/Kexts/

mdel  -i $IMG ::/EFI/old.efi                          # xoá file

efi-safe check ~/efi-work           # kiểm tra image
efi-safe push  ~/efi-work           # ghi lại, phải gõ tên phân vùng để xác nhận
```

Nên thêm thư mục chứa `config.plist` của bạn vào `check` và `push`. Khi đó `efi-safe` so từng byte `config.plist`, `Kexts`, `ACPI`, `Drivers` trong image với thư mục, và từ chối ghi nếu có file bị cắt cụt, thiếu, hoặc sót lại từ kext bản cũ:

```sh
efi-safe push ~/efi-work ~/Documents/OpenCore/OC
```

**Cẩn thận với `config.plist`:** cách này chép nguyên file của bạn vào EFI, gồm cả serial và `Misc → Debug → Target`. Nếu file của bạn có serial mẫu hoặc `Target` là 65, EFI sẽ mất serial thật và OpenCore sẽ ghi file log mỗi lần boot. App BaoEFI tự giữ các mục này theo từng ổ, xem [hướng dẫn](docs/HUONG_DAN_APP.md#thiết-lập-riêng-của-từng-ổ).

Quay về bản gốc: `efi-safe restore ~/efi-work`

`restore` ghi lại **cả phân vùng EFI**, gồm cả file của Windows. App BaoEFI có thêm cách chỉ khôi phục `EFI/OC`.

Sau khi `push`, muốn sửa tiếp thì `pull` lại vào thư mục mới.

### Xem trước với `--dry-run`

Thêm `--dry-run` (hoặc `-n`) vào bất kỳ lệnh nào để xem nó sẽ làm gì:

```sh
efi-safe pull disk0s1 ~/efi-work --dry-run
efi-safe push ~/efi-work --dry-run
```

Dry run in từng bước kèm lệnh thật, không hỏi mật khẩu, không unmount, không ghi vào EFI hay thư mục làm việc. `push --dry-run` còn kiểm tra `work.img` và liệt kê file được thêm (`+`), sửa (`~`), xoá (`-`).

Dry run không biết được EFI trên SSD có thay đổi kể từ lúc `pull` hay không, và macOS có cho phép ghi hay không, vì hai việc này cần quyền quản trị.

## Giới hạn cần biết

- **Mất điện khi đang `push` vẫn có thể làm hỏng EFI.** Cách này thu hẹp thời gian rủi ro, không loại bỏ hoàn toàn. Hãy cắm sạc và không để máy ngủ.
- Chép `original.img` ra ổ khác, và có sẵn USB boot được, trước lần `push` đầu tiên.
- Không mount EFI giữa `pull` và `push`: việc mount có thể làm thay đổi phân vùng, khi đó `push` sẽ từ chối.
- Công cụ không kiểm tra cấu hình có đúng với OpenCore hay không. Hãy chạy thêm `ocvalidate` với `config.plist`.
- Image chứa số serial/SMBIOS trong `config.plist`. Đừng đưa lên mạng.
- Nếu macOS báo `Operation not permitted`, quyền ghi thẳng vào ổ đang bị chặn. `efi-safe` không tìm cách vượt qua.
- Mới kiểm thử trên ổ ảo của macOS 26 Intel, chưa kiểm thử trên SSD trong của máy thật.

## Đóng gói app để thử

Mở [workflow `app`](https://github.com/baobaoit/build-mtools-mac-intel/actions/workflows/app.yml), bấm **Run workflow**, rồi tải app trong mục **Artifacts** của lượt chạy. Không cần tag. Chi tiết: [HUONG_DAN_APP.md](docs/HUONG_DAN_APP.md).

## Phát hành

1. Chạy `tests/all.sh` trên Linux. GitHub không chạy test, nên bước này là bắt buộc.
2. Push tag dạng `v0.1.0` (cách đánh số: [PLAN.md](docs/PLAN.md), mục 9). GitHub Actions build mtools và app BaoEFI giống hệt workflow `app`, rồi tạo một bản nháp trong Releases.
3. Tải bản nháp về thử, rồi bấm **Publish**.

Test cần máy Mac không tự chạy. Sau khi sửa phần đọc hoặc ghi EFI, hãy chạy workflow `app` với ô thử ghi được bật: nó chạy `tests/app.sh` trên một ổ ảo. `tests/e2e.sh` thử kỹ hơn, cần chạy trên một máy Mac không dùng cho việc khác.

mtools dùng giấy phép GPL-3.0-or-later, xem `COPYING` trong gói tải về.
