# Phiên bản Web (GitHub Pages)

VipLang chạy được trên trình duyệt. Bản web được build bằng Flutter Web và tự
động publish lên **GitHub Pages** bằng workflow `.github/workflows/web_pages.yml`.

- Địa chỉ: `https://pabhassaracitto.github.io/viplang/`
- Build chạy trên mỗi Pull Request (chỉ kiểm tra) và **deploy khi push vào `master`**.

## Chẩn đoán triển khai ngày 04/12/2026

- Run `42688927796` trên `master`: **Build Flutter Web thành công**, nhưng
  **Deploy to GitHub Pages thất bại (404)**. Annotation yêu cầu bật GitHub Pages.
- API repository trả `has_pages: false`; nghĩa là chưa có site Pages, không phải
  lỗi biên dịch Flutter hay lỗi dữ liệu bài học.
- Thử bật Pages bằng API trong phiên sửa lỗi bị trả **403 — Resource not
  accessible by integration**. Kết nối hiện tại không đủ quyền thiết lập Pages;
  cần chủ repository thực hiện bước 2 bên dưới trong giao diện GitHub.
- Sau khi bật nguồn **GitHub Actions**, merge bản sửa vào `master` để build/deploy
  bản mới. Nếu chỉ cần xuất bản code đã có trên `master`, chạy workflow
  **Web — build & GitHub Pages → Run workflow → master**. Build trên PR không
  deploy, và chạy thủ công trên nhánh khác `master` cũng không deploy.
- Kiểm tra job **Deploy to GitHub Pages** có trạng thái xanh trước khi coi địa chỉ
  web là hoạt động. Không thể xác nhận web đã live chỉ từ job build xanh.

## 1. Cách hoạt động trên web

| Tính năng | Native (Android/iOS/Desktop) | Web |
|---|---|---|
| Học, bài tập, quiz, mind game | ✅ | ✅ |
| Tiến độ, streak, XP, mục tiêu | ✅ (Hive) | ✅ (lưu trong trình duyệt – IndexedDB) |
| Nghe audio bài học | MP3 đã tải / đã nhập, hoặc tải khi cần | Ưu tiên **MP3 đã nhập**, sau đó phát trực tiếp từ máy chủ |
| Nhập MP3 từ máy | ✅ file / thư mục | ✅ file / thư mục, lưu IndexedDB trong trình duyệt |
| Tải toàn bộ audio từ máy chủ | ✅ | ❌ (phát trực tiếp khi học) |
| Nhắc học bằng thông báo | ✅ Android/iOS/macOS | ❌ (công tắc bị vô hiệu) |
| Đọc bài bằng giọng máy (TTS) | ✅ | ✅ (Web Speech API của trình duyệt) |
| Nghe MP3 ngoại tuyến | ✅ (sau khi tải/nhập audio) | MP3 đã nhập không cần mạng để phát; tải trang app lần đầu vẫn cần mạng |

Trình duyệt không được đọc đường dẫn tùy ý trên máy. Người dùng cấp quyền qua
bộ chọn file/thư mục; MP3 được lưu trong IndexedDB riêng của app, không upload.
Thông báo nền vẫn không được hỗ trợ như app native.
Mã nguồn tách phần này qua **conditional import**:

- `lib/core/services/local_file_store.dart` → `_io.dart` (native) / `_stub.dart` (web)
- `lib/core/services/notification_service.dart` → `_io.dart` / `_stub.dart`

Mọi file khác KHÔNG được `import 'dart:io'` trực tiếp (sẽ làm hỏng build web).

## 2. Bật GitHub Pages (chỉ làm một lần)

Workflow dùng cơ chế **GitHub Actions** để deploy, nên cần chọn đúng nguồn:

1. Vào **Settings → Pages**.
2. Mục **Build and deployment → Source** chọn **GitHub Actions**.

(Có thể làm bằng CLI: `gh api -X POST repos/<owner>/<repo>/pages -f build_type=workflow`.)

Sau đó merge PR vào `master` → workflow `Web — build & GitHub Pages` chạy và
trang sẽ xuất hiện ở địa chỉ trên.

## 3. Build tại máy

```bash
mkdir -p assets/animations assets/audio assets/data
flutter pub get

# Chạy thử dev (đường dẫn gốc)
flutter run -d chrome

# Build đúng như CI (có tiền tố /viplang/)
flutter build web --release --base-href "/viplang/"
```

Kết quả nằm ở `build/web/`. Để xem thử tại đường dẫn gốc (kể cả môi trường
preview), build riêng với base `/` rồi phục vụ thư mục output:

```bash
flutter build web --release --base-href "/"
python3 -m http.server 8080 --bind 0.0.0.0 --directory build/web
```

Không phục vụ trực tiếp `build/web/` tại `/` với bản build có base `/viplang/`:
trình duyệt sẽ tìm sai vị trí JavaScript và assets. Với bản build Pages, server
phải mount thư mục output tại `/viplang/`.

## 4. Ghi chú kỹ thuật

- **SPA routing**: `go_router` dùng URL dạng `/theme/05/day/2`. GitHub Pages không
  rewrite được, nên workflow copy `index.html` thành `404.html` để F5 trên URL sâu vẫn mở được app.
- **Nguồn audio**: đổi bằng `--dart-define=AUDIO_PRIMARY_BASE_URL=...` và
  `--dart-define=AUDIO_FALLBACK_BASE_URL=...` (cùng cơ chế với native, xem `docs/AUDIO_HOSTING.md`).
- **CORS**: thẻ `<audio>` của trình duyệt phát được file cross-origin mà không cần CORS,
  nên web phát trực tiếp từ Supabase/GitHub không cần cấu hình thêm.
- **Metadata PWA**: `web/manifest.json` và `web/index.html` (tên, màu theme, icon).

## 5. Nhập audio và học vượt

- **Cài đặt → Dữ liệu âm thanh → Nhập MP3 có sẵn từ máy** hiển thị trên cả web
  và native. Chọn nhiều file hoặc một thư mục (quét cả thư mục con).
- Tên file cần có số track **3–54**, ví dụ `Track 03.mp3`, `07.mp3`, hoặc
  `theme02_track07.mp3`. File không nhận diện được sẽ có lý do bỏ qua.
- Trên web, thư mục dùng bộ chọn `webkitdirectory`; tùy trình duyệt/thiết bị có
  thể không hỗ trợ. Khi đó dùng chọn nhiều file. Không thể lấy đường dẫn thư mục
  thật bằng `getDirectoryPath()` trên web. Android có thể hạn chế quyền đọc
  thư mục; chọn nhiều file là phương án thay thế khi không quét được.
- Web lưu MP3 trong **trình duyệt và origin hiện tại**. Đổi trình duyệt, đổi host,
  dùng chế độ riêng tư hoặc xóa dữ liệu trang có thể làm mất kho audio. Lỗi quota
  được báo trong kết quả nhập, không báo thành công giả.
- **Lộ trình học → Mở khóa học vượt (nâng cao)** cần đọc cảnh báo, đánh dấu hiểu
  rủi ro và xác nhận. Chế độ này cho phép chọn mọi chủ đề/ngày nhưng không sửa
  `isUnlocked`, tiến độ, XP hay badge. Có thể tắt để trở về khóa tuần tự.
- Chọn bài khóa sẽ nhắc học tuần tự và chỉ đường vào Cài đặt; không mở trực tiếp.
- Khi MP3 thiếu, đang chờ nạp hoặc phát lỗi (kể cả file local), nút **Nghe bằng
  giọng đọc máy (TTS)** vẫn có thể dùng nếu bài có văn bản và TTS được bật. Không
  bắt buộc tải MP3 thành công trước. Cần giọng tiếng Anh của hệ điều hành/trình
  duyệt; giọng cloud có thể cần mạng. Lỗi/hủy TTS không tính là đã nghe hết bài.

### Kiểm tra thủ công trước khi phát hành

1. Nhập `Track 03.mp3` bằng chọn file rồi thư mục, kiểm tra số file và kết quả
   ghi đè; tải lại trang và thử phát lại mà không gọi máy chủ audio.
2. Thử hủy bộ chọn, thư mục trống, file HTML đổi đuôi MP3, tên không nhận diện,
   và trình duyệt hết quota; không được báo nhập thành công giả.
3. Chọn một chủ đề/ngày khóa → vào Cài đặt; nút xác nhận mở khóa phải vô hiệu
   trước khi đánh dấu. Bật chế độ, mở lại app, kiểm tra học được ngày 2/chủ đề
   cuối; tắt chế độ và kiểm tra khóa tuần tự trở lại, tiến độ không tự tăng.
4. Không có MP3 / chặn mạng máy chủ / dùng MP3 hỏng: thử nút TTS, nghe hết,
   dừng giữa chừng, và thử khi thiết bị thiếu giọng tiếng Anh. Chỉ đọc hoàn tất
   mới kích hoạt hoàn thành nghe; không phát MP3 chồng lên TTS.
