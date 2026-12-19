# GAME 09: LỚP HỌC NHẤT QUỶ NHÌ MA (`Sneaky Classroom Chaos`) — CHUẨN ANTI IDE + ROJO 7.4.4 (`v2.0 Production-Hardened`)

Gói dự án game Roblox Multiplayer Party hài hước (`8–16 người/server`, hỗ trợ chơi thử ngay 1 người cùng dàn Bot bạn học lầy lội khi bấm `Play / F5`), đóng gói theo đúng quy chuẩn đồng bộ 3 lớp **Antigravity IDE (Anti IDE) + Roblox Studio + Rojo 7.4.4 (`--!strict`)**.

## 1. Mở Chơi Thử Ngay Trong 5 Giây Trên Roblox Studio

1. Giải nén `Game_09_Sneaky_Classroom_Chaos.zip`.
2. Mở thẳng tệp **`Game_09_Sneaky_Classroom_Chaos_MVP.rbxlx`** bằng **Roblox Studio** và bấm **`Play (F5)`** (hoặc mở tab `Test -> Local Server -> 2 to 4 Players` để test chế độ Đổ Tội PvP & Luân Phiên Làm Giám Thị!).
   - Bản `.rbxlx` đã dựng sẵn trọn vẹn **Phòng Học 3D 16 Bàn (`4x4`) + Bục Giảng + Bảng Đen + 3 Khung Cửa Sổ Mở + Hành Lang Phạt Có Lan Can + Ánh Sáng Ấm** và nhúng sẵn toàn bộ 15 module `--!strict`.

## 2. Ba Điểm Ăn Tiền Khác Biệt Hoàn Toàn

- **Chuyền Bom Tang Vật Đổ Tội Phút Chót (`0.60s`)**: Khi đun *Nồi Lẩu Mini* hoặc bật *Loa Kẹo Kéo*, mặt bàn xuất hiện Tang Vật Nóng không thể giấu bằng nút Ngồi Ngoan — phải nhanh tay bấm **`🔥 Hất Đổ Tội Bàn Bên`** ngay trước lúc Giám Thị quay phắt 180 độ lại!
- **Bay Ragdoll Qua Cửa Sổ Ra Hành Lang Vẫn Quậy Tiếp Được**: Bị bắt không bị đá về menu! Nhân vật văng Ragdoll mượt mà qua cửa sổ ra Hành Lang, đứng ngoài cửa sổ **Ném Phấn Trúng Lưng Giám Thị** để giải vây cho cả lớp và kiếm thêm `Xu Quậy Phá`.
- **Luân Phiên Đóng Vai Giám Thị PvP & Phạt Bắt Nhầm**: Hàng đợi công bằng cho người chơi thay phiên lên bục giảng cầm thước đi soi cả lớp (tự động chuyển sang AI Giám Thị khi chỉ có 1 người chơi); chỉ điểm nhầm học sinh ngoan sẽ bị trượt vỏ chuối!

## 3. Phát Triển Mở Rộng Trong Anti IDE

1. Mở thư mục dự án trong **Anti IDE**, chạy `rojo serve default.project.json` để đồng bộ trực tiếp với Roblox Studio.
2. Mở **`MASTER_PROMPTS_5_PHA_ANTI_IDE.md`** và thực thi tuần tự từng Prompt từ `Prompt 0.1` đến `Prompt 5.2`.
3. Kiểm định tự động toàn dự án bất cứ lúc nào bằng lệnh:
   ```bash
   python3 tools/build_roblox_artifacts.py
   python3 tools/verify_project.py
   ```
