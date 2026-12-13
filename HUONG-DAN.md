# Lịch âm gia đình – hướng dẫn cài (≈10 phút)

## 1. Database (Supabase)
1. Dùng project Supabase sẵn có (bảng đều có tiền tố `lich_` nên không đụng app khác) hoặc tạo project mới.
2. SQL Editor → dán toàn bộ `schema.sql` → Run.
3. Đặt mã giới thiệu (đổi `MA-GIA-DINH` thành mã của đại ca, không phân biệt hoa/thường):
   ```sql
   insert into lich_settings (key, value)
   values ('invite_code_hash', lich_sha(upper('MA-GIA-DINH')))
   on conflict (key) do update set value = excluded.value;
   ```
4. Project Settings → API: copy **Project URL** và **anon / publishable key**.

## 2. Điền cấu hình
Mở `config.js`, dán URL và key vào 2 dòng. (Để trống = chạy DEMO, mã vào là `DEMO`.)

## 3. Đưa lên GitHub Pages (giống app máy tính)
Tạo repo mới (ví dụ `lich-am`), đẩy toàn bộ file trong thư mục này lên (trừ `schema.sql`, `HUONG-DAN.md` nếu muốn), bật Pages.
Link sẽ dạng `https://vqit.github.io/lich-am/`.

## 4. Dùng trên iPhone
Mở link bằng Safari → Chia sẻ → Thêm vào Màn hình chính → mở app từ icon, nhập mã + tên một lần.
(Safari và icon Màn hình chính lưu dữ liệu riêng, nên nếu đã nhập mã trong Safari rồi thêm vào Màn hình chính thì sẽ phải nhập lại 1 lần trong app.)

## Quản lý thiết bị
- Xem ai đã vào: `select name, created_at, last_seen, revoked from lich_devices order by created_at;`
- Chặn 1 người: `update lich_devices set revoked = true where name = 'Tên';`
- Đổi mã: chạy lại câu insert ở bước 3 (thiết bị đã vào vẫn dùng được).
- Đá hết thiết bị cũ: `update lich_devices set revoked = true;`
