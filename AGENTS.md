# AGENTS.md — Quy Chuẩn Kiến Trúc & Bảo Mật Cho Antigravity IDE (Game 09: Lớp Học Nhất Quỷ Nhì Ma)

Tài liệu này định nghĩa bộ quy tắc bắt buộc cho AI Agent trong **Antigravity IDE (Anti IDE)** khi phát triển, nâng cấp và kiểm định dự án **Game 09: Lớp Học Nhất Quỷ Nhì Ma (`Sneaky Classroom Chaos`)** trên **Roblox Studio + Rojo 7.4.4**.

## 1. Quy Chuẩn Đồng Bộ Mã Nguồn 3 Lớp 100%

1. **Lớp 1 (`src/`)**: Toàn bộ 15 tệp mã nguồn Luau trong `src/shared`, `src/server`, `src/client` bắt buộc có `--!strict` ở dòng đầu tiên, không sử dụng kiểu ngầm định lỏng lẻo và không gọi API cũ đã ngừng khuyến nghị (`wait`, `spawn`, `delay`, `BodyVelocity`, `BodyGyro`).
2. **Lớp 2 (`Game_09_Sneaky_Classroom_Chaos_MVP.rbxlx`)**: Tệp Place mở thẳng trong Roblox Studio (bấm `Play / F5` chạy ngay cả khi chưa bật `rojo serve`), tích hợp sẵn Map 3D Lớp Học 16 bàn + Hành lang + Cửa sổ mở + Ánh sáng và toàn bộ Script đồng bộ 100% từng ký tự với `src/`.
3. **Lớp 3 (`Game_09_Sneaky_Classroom_Chaos_Package.rbxmx` & `sourcemap.json`)**: Gói nhúng Model và bản đồ ánh xạ Rojo.
- **Quy tắc bắt buộc**: Bất kỳ chỉnh sửa nào trong `src/` hoặc `STUDIO_COMMAND_BAR_BUILD_MAP.luau` đều phải chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py` để tái đồng bộ cả 3 lớp đạt 100% byte-parity.

## 2. Ba Trụ Cột Gameplay & Ràng Buộc Kỹ Thuật Bắt Buộc

### A. Chuyền Tay Tang Vật Đổ Tội Phút Chót (`Hot-Potato Evidence Passing`)
- Lớp học gồm **16 bàn học (`4 hàng x 4 cột`, khoảng cách tâm bàn `8.5 studs`)**. Khoảng cách chéo giữa hai bàn kề nhau là `8.5 * sqrt(2) = 12.02 studs`, luôn nhỏ hơn bán kính chuyền chuẩn `MAX_PASS_DISTANCE = 14.5 studs` (và `20.5 studs` khi nâng cấp *Tay Hất Siêu Tốc*), đảm bảo mọi vị trí ngồi đều có ít nhất 3 bàn lân cận để đẩy tang vật sang.
- **Chống Ping-Pong Vô Hạn & Exploit**: Server áp hồi chiêu chuyền `0.35s` mỗi người chơi, cấp khiên miễn nhận trả ngược `0.45s` cho người vừa hất đi, và giới hạn tối đa `5` lần chuyền cho mỗi món tang vật trước khi Giám Thị quay đầu xong.
- Khi thử nghiệm 1 người (`Play / F5` trong Studio), các bàn trống lân cận tự động có **NPC Học Sinh (`Bot Classmates`)** ngồi học và ăn vụng để người chơi có thể hất tang vật đổ tội cho Bot và xem Bot bị hất bay Ragdoll qua cửa sổ ngay lập tức.

### B. Bay Ragdoll Ra Hành Lang Không Đá Về Menu (`Hallway Ragdoll & Window Pranks`)
- Khi Giám Thị quay lại bắt gặp học sinh đang làm hành động quậy phá hoặc có **Tang Vật Nóng** nằm trên mặt bàn, học sinh đó **KHÔNG bị loại về menu**.
- Server gắn tạm cầu lăn mượt `RagdollBumperSphere` (`CanCollide = true`, ma sát thấp `0.05`) quanh nhân vật để không vướng cạnh tường, đồng thời bắn `ClientImpulseEvent` về Client sở hữu nhân vật để kích hoạt `Humanoid:ChangeState(Enum.HumanoidStateType.Physics)` và xung lực parabol bay vọt qua khung cửa sổ mở bên trái (`X = -24, Y = 4.2..12.5`) đáp xuống **Hành Lang Phạt (`X = -32.5, Z = [-22..22]`)** có lan can chắn cao `4.5 studs` chống rơi xuống vực.
- Sau `1.15s`, Server kiểm tra tọa độ thực tế; nếu nhân vật chưa lọt sang vùng Hành Lang do kẹt vật lý hiếm gặp, Server tự động đặt CFrame nhân vật ra Hành Lang an toàn và khôi phục trạng thái đứng thẳng để người chơi tiếp tục dùng bộ nút **Ném Phấn Trúng Lưng Giám Thị** (giải vây cho lớp + nhận `Xu Quậy Phá`) và **Quăng Vỏ Chuối**.

### C. Luân Phiên Làm Giám Thị (`Fair Queue PvP & AI Teacher Hybrid`)
- Cuối mỗi hiệp (`90s`), hệ thống chọn người chơi tiếp theo trong hàng đợi công bằng (`TeacherQueue`) chưa làm Giám Thị gần nhất (hoặc người dùng *Vé Làm Giám Thị Ván Kế*) lên bục giảng đóng vai **Giám Thị PvP**. Nếu phòng chỉ có 1 người chơi thật hoặc Giám Thị PvP thoát giữa chừng, **AI Giám Thị** tự động tiếp quản mượt mà không làm gián đoạn hiệp đấu.
- **Chống Giám Thị PvP Spam Bắt Bừa**: Trước mỗi cú quay phắt 180 độ bắt lỗi, hệ thống bắt buộc phát cảnh báo nháy đỏ vàng **`0.60 giây`** (`WARNING_WINDOW_SEC = 0.60`) cho toàn lớp kịp phản xạ ngồi ngoan hoặc hất tang vật sang bàn bên. Nếu Giám Thị PvP chỉ điểm phạt nhầm một học sinh đang ngồi ngoan và bàn sạch tang vật, chính Giám Thị bị trượt vỏ chuối choáng `2.2s` và học sinh bị oan được đền bù `+25 Xu Quậy Phá`.

## 3. Chuẩn Giao Diện Mobile & Bảo Mật Chống Exploit/DoS

- **Cụm nút cảm ứng Mobile gọn dưới `392px`**: Toàn bộ cụm nút hành động góc dưới bên phải thu gọn trong chiều rộng `392px`, mỗi nút cao tối thiểu `48px`, tự đổi bộ nút theo đúng 3 vai trò (*Đang Ngồi Bàn*, *Đang Ở Hành Lang*, *Đang Làm Giám Thị*) và hiển thị trực tiếp số dư `Xu Quậy Phá`.
- **Chống Mua Nhầm Robux (`Smart Purchase Blockers`)**: Chặn mở bảng thanh toán *Thẻ Ân Xá Vào Lớp Ngay* nếu người chơi không đang bị phạt ngoài hành lang; chặn mua *Vé Làm Giám Thị* nếu người chơi đang là Giám Thị hoặc đã đứng đầu hàng đợi ván kế tiếp.
- **Lọc Mọi Gói Tin Client (`SecurityGuard.luau`)**: Kiểm tra kiểu dữ liệu, lọc `NaN`/`math.huge`, kiểm tra danh sách trắng (`Whitelist`) cho mọi ID hành động/nâng cấp và giới hạn tốc độ gửi gói tin tối đa `8 gói/giây` mỗi kênh.
