# BỘ MASTER PROMPTS 5 PHA CHI TIẾT — GAME 09: LỚP HỌC NHẤT QUỶ NHÌ MA (`Sneaky Classroom Chaos`)

Bộ **12 Master Prompts** chia theo **6 chặng (Pha 0 đến Pha 5)** dành riêng cho **Antigravity IDE (Anti IDE) + Roblox Studio + Rojo 7.4.4 (`--!strict`)**. Toàn bộ cấu trúc MVP trong gói ZIP đã chạy hoàn chỉnh ngay khi bấm `Play (F5)`; bạn sử dụng bộ Prompts này để mở rộng chiều sâu hiệu ứng, đạo cụ, âm thanh, bảng xếp hạng và chuyển sang bản thương mại LIVE.

## Quy Tắc Vàng Khi Thực Thi Master Prompts Trong Anti IDE

1. **Thực thi từng Prompt một**: Mỗi lần chỉ gửi đúng **1 Prompt** (từ `Prompt 0.1` đến `Prompt 5.2`) cho AI trong Anti IDE, không gộp nhiều Pha trong một tin nhắn.
2. **Kiểm tra thực tế bằng `Play (F5)` và `Local Server` 2–4 người**: Sau mỗi Prompt, chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`, đồng bộ qua `rojo serve default.project.json` và bấm `Play (F5)` trên Roblox Studio để cảm nhận độ mượt vật lý.
3. **Mở `New Chat` mới sau mỗi 1–2 Pha**: Tệp `AGENTS.md` ở thư mục gốc sẽ tự nạp lại toàn bộ quy tắc kiến trúc và bảo mật cho phiên chat mới, giữ độ chính xác của AI ở mức cao nhất.

## PHA 0 — KIỂM ĐỊNH KHUNG KIẾN TRÚC 15 MODULE `--!STRICT` & MAP 3D LỚP HỌC 16 BÀN

### Prompt 0.1 — Rà Soát Đồng Bộ 3 Lớp, Kiểu Dữ Liệu `--!strict` & Toán Học Bàn Học `4x4`

```text
Hãy đọc kỹ tệp AGENTS.md và kiểm tra toàn bộ 15 module Luau trong `src/` (`shared`, `server`, `client`).
Thực hiện các yêu cầu sau:
1. Xác nhận tất cả tệp `.luau` trong `src/` đều bật `--!strict` ở dòng đầu tiên, không sử dụng `any` không cần thiết và không dùng bất kỳ API cũ nào (`wait`, `spawn`, `delay`, `BodyVelocity`, `BodyGyro`).
2. Kiểm tra `src/shared/GameConfig.luau` và `src/server/ClassroomBuilder.luau` (đồng bộ cùng `STUDIO_COMMAND_BAR_BUILD_MAP.luau`):
   - Lớp học có kích thước chuẩn `48 x 54 studs`, 16 bàn học sinh xếp lưới `4 hàng x 4 cột` với khoảng cách tâm bàn `8.5 studs` (khoảng cách bàn kề trực tiếp `8.5 studs`, bàn chéo `12.02 studs`, luôn nhỏ hơn `MAX_PASS_DISTANCE = 14.5 studs`).
   - Dãy tường bên trái (`X = -24`) có 3 khung cửa sổ mở thông thoáng (`Y = 4.2` đến `12.5 studs`) nhìn thẳng ra **Hành Lang Phạt (`X = -32.5`)** rộng `14 studs` có lan can chắn cao `4.5 studs` an toàn tuyệt đối, không bao giờ làm người chơi rơi khỏi bản đồ.
   - Bục giảng và Bảng Đen đặt ở đầu lớp (`Z = -21`), có đèn báo trạng thái Giám Thị trực quan trên đỉnh bảng.
3. Chạy `python3 tools/build_roblox_artifacts.py` và `python3 tools/verify_project.py` đảm bảo cả 3 lớp (`src/`, `*_MVP.rbxlx`, `*_Package.rbxmx`) đồng bộ 100% từng byte.
```

### Prompt 0.2 — Củng Cố Bộ Lọc Chống Exploit/DoS (`SecurityGuard`) & Hồ Sơ Lưu Trữ (`DataProfileService`)

```text
Đọc AGENTS.md và rà soát `src/server/SecurityGuard.luau` cùng `src/server/DataProfileService.luau`:
1. Trong `SecurityGuard.luau`, đảm bảo mọi gói tin từ 6 `RemoteEvents` chiều Client -> Server đều đi qua:
   - Bộ giới hạn tốc độ trượt (`Rate Limiter`) theo từng người chơi và từng loại sự kiện, chặn spam liên tục gây nghẽn Server.
   - Bộ lọc chống `NaN` (`val == val`), chống `math.huge`, kiểm tra độ dài chuỗi `<= 48` ký tự và đối chiếu danh sách trắng (`Whitelist`) cho `prankId`, `targetDeskId`, `hallwayActionId` và `upgradeId`.
2. Trong `DataProfileService.luau`, đảm bảo lưu trữ `DataStoreService` (`SneakyClassroomProfile_v1`) bọc trong `pcall` an toàn để chạy mượt ngay trong Studio khi chưa bật API Services, lưu đầy đủ `PrankCoins`, `TotalScore`, `FriendsFramed`, `TeacherCatches`, `OwnedUpgrades` và tự động lưu khi `PlayerRemoving` cũng như `game:BindToClose`.
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py` đảm bảo 100% PASS.
```

## PHA 1 — VÒNG LẶP QUẬY PHÁ, LUÂN PHIÊN GIÁM THỊ (AI + PVP) & BOT BẠN CÙNG LỚP

### Prompt 1.1 — Hoàn Thiện Chu Kỳ Giám Thị Quay Bảng, Tín Hiệu Cảnh Báo `0.60s` & Hàng Đợi Giám Thị PvP Công Bằng

```text
Đọc AGENTS.md và nâng cấp `src/server/TeacherController.luau`:
1. Hoàn thiện máy trạng thái 3 pha của Giám Thị trên bục giảng:
   - `WRITING_BOARD` (Giám Thị quay mặt lên bảng viết phấn, dài ngẫu nhiên `3.2s – 6.5s` ở chế độ AI, hoặc cho phép Giám Thị PvP chủ động bấm kích hoạt sau thời gian hồi tối thiểu `2.8s`).
   - `WARNING_06S` (Phát tín hiệu chấm than nháy vàng-đỏ kèm âm báo "cạch phấn" kéo dài đúng `0.60s` cộng thêm phần bù cá nhân cho học sinh đã nâng cấp *Gương Chiếu Hậu Gắn Bàn*).
   - `SCANNING_CLASS` (Giám Thị xoay 180 độ nhìn xuống lớp trong `2.2s`, quét phát hiện toàn bộ bàn đang thực hiện hành động quậy phá hoặc có **Tang Vật Nóng** nằm trên mặt bàn).
2. Cơ chế Luân phiên Giám Thị PvP & Xử phạt bắt nhầm:
   - Cuối mỗi hiệp 90 giây, chọn người chơi kế tiếp trong `TeacherQueue` (ưu tiên người có *Vé Giám Thị* hoặc người chờ lâu nhất) dịch chuyển lên bục giảng đóng vai Giám Thị; nếu phòng chỉ có 1 người chơi thật hoặc Giám Thị thoát game giữa hiệp, tự động chuyển sang AI Giám Thị không làm đứt nhịp ván đấu.
   - Khi Giám Thị PvP chủ động chỉ điểm bắt lỗi một bàn đang ngồi ngoan và không có tang vật, áp hình phạt trượt vỏ chuối choáng `2.2s` cho Giám Thị và thưởng đền bù `+25 Xu Quậy Phá` cho học sinh bị chỉ nhầm.
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

### Prompt 1.2 — Hệ Thống 6 Hành Động Quậy Phá & Bot Học Sinh Lấp Chỗ Trống Sống Động

```text
Đọc AGENTS.md và nâng cấp `src/server/RoundAndEvidenceService.luau`:
1. Đảm bảo toàn bộ 6 chế độ tại bàn học hoạt động mượt mà với đạo cụ 3D hiển thị trực quan trên mặt bàn:
   - `act_innocent`: Tư thế ngồi thẳng mở sách giáo khoa (an toàn khi Giám Thị nhìn xuống, trừ khi trên mặt bàn đang dính Tang Vật Nóng!).
   - `crispy_drumstick` (Ăn vụng đùi gà), `boba_straw` (Hút trộm trà sữa), `mini_hotpot` (Đun nồi lẩu mini bốc khói nhận xu cao nhưng dễ sinh Tang Vật Nóng), `bluetooth_meme` (Bật loa nhún nhảy), `paper_plane` (Phóng máy bay giấy lên bảng).
2. Tự động lấp các bàn trống quanh người chơi thật bằng các **NPC Học Sinh (`Bot Classmates`, duy trì tối thiểu 8 bàn có người ngồi trong lớp)**:
   - Các Bot tự biết lén ăn vụng khi Giám Thị quay đi, đôi lúc cuống cuồng giấu đồ chậm nhịp, và hoàn toàn có thể nhận Tang Vật Nóng do người chơi ném sang cũng như bị hất bay Ragdoll ra hành lang khi bị đổ tội thành công!
   - Ngay khi có người chơi thật mới vào server, thu hồi 1 Bot để nhường ngay bàn học cho người chơi thật.
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

## PHA 2 — VẬT LÝ CHUYỀN TAY TANG VẬT ĐỔ TỘI & BAY RAGDOLL RA HÀNH LANG PHÁ TIẾP

### Prompt 2.1 — Cơ Chế "Chuyền Bom Tang Vật Phút Chót" (`Hot-Potato Evidence Passing`) & Đường Bay Parabol Giữa Các Bàn

```text
Đọc AGENTS.md và nâng cấp logic Tang Vật Nóng trong `src/server/RoundAndEvidenceService.luau` cùng hiệu ứng thị giác trên Client:
1. Cơ chế sinh và chuyền Tang Vật Nóng:
   - Trong lúc cả lớp đang quậy phá (đặc biệt khi đun *Nồi Lẩu Mini* hoặc bật *Loa Kẹo Kéo*), trên bàn sẽ xuất hiện một **Tang Vật Nóng** bốc khói/phát sáng mà việc bấm "Ngồi Ngoan" thông thường KHÔNG thể giấu kịp vào ngăn bàn.
   - Cách thoát duy nhất trong 0.60 giây cảnh báo là bấm nút **"Hất Tang Vật Sang Bàn Bên!"** (hoặc chạm trực tiếp vào bàn bạn ngồi cạnh trong bán kính `14.5 studs`, nâng lên `20.5 studs` nếu có nâng cấp *Tay Hất Siêu Tốc*).
2. Hiệu ứng vật lý và chống gian lận Ping-Pong:
   - Hiển thị vật thể tang vật bay vút theo quỹ đạo vòng cung parabol kèm vệt `Beam` cam đỏ từ bàn người ném sang mặt bàn mục tiêu trong `0.18s`.
   - Kiểm tra chặt trên Server: người ném phải thực sự đang giữ tang vật trên bàn mình, bàn đích đang có học sinh (người chơi thật hoặc Bot) ngồi trong lớp, không vượt quá `5` lần chuyền mỗi đợt cảnh báo và gắn khiên chống trả ngược `0.45s` để hai bên không kẹt vòng lặp trong cùng một khung hình.
   - Ghi nhận chỉ số `FriendsFramed` và thưởng nóng `+30 Xu Đổ Tội Thành Công` cho người hất cuối cùng nếu nạn nhân bị Giám Thị bắt quả tang!
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

### Prompt 2.2 — Xung Lực Bay Ragdoll Qua Cửa Sổ (`ClientImpulseEvent` + `RagdollBumperSphere`) & Chế Độ Trêu Lớp Từ Hành Lang

```text
Đọc AGENTS.md, `src/server/RagdollService.luau` và `src/client/ClientImpulseHandler.luau`:
1. Tối ưu cảm giác bay Ragdoll 0ms độ trễ qua khung cửa sổ hành lang:
   - Khi một học sinh bị Giám Thị bắt quả tang, Server gắn tạm khối cầu vô hình `RagdollBumperSphere` (`Radius = 2.6 studs`, `Friction = 0.05`, `Elasticity = 0.35`) vào `HumanoidRootPart` và gửi `ClientImpulseEvent` kèm vector vận tốc tính sẵn hướng thẳng qua tâm khung cửa sổ mở gần nhất (`X = -24, Y = 7.8`) ra Hành Lang Phạt (`X = -32.5`).
   - Client sở hữu nhân vật lập tức chuyển `Humanoid` sang trạng thái ngã nhào vật lý và áp xung lực tức thì; sau `1.15s`, Server xác minh tọa độ — nếu nhân vật chưa sang tới vùng Hành Lang (`X <= -26`), Server đặt CFrame an toàn ra sàn Hành Lang rồi tháo `RagdollBumperSphere` để nhân vật đứng dậy nguyên vẹn 100% máu, không bao giờ chết hay văng về menu.
2. Nâng cấp 3 hành động tương tác vui nhộn dành riêng cho người đang đứng phạt ngoài Hành Lang (`penaltyRemainingSec = 14s`):
   - **Ném Phấn Trúng Lưng Giám Thị**: Vẽ đường phấn bay từ cửa sổ vào bục giảng; nếu Giám Thị đang quét lớp hoặc sắp quay đầu, cú ném làm Giám Thị giật mình quay lên bảng thêm `2.5s` giải cứu cả lớp và thưởng `+18 Xu Quậy Phá` + trừ `3s` thời gian phạt cho người ném!
   - **Quăng Vỏ Chuối Vào Bục Giảng**: Tạo bẫy vỏ chuối làm Giám Thị trượt ngã vui nhộn ở lượt đi tuần kế tiếp.
   - **Xin Xỏ Năn Nỉ**: Rút ngắn nhẹ thời gian đứng hành lang để sớm quay lại bàn học quậy tiếp.
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

## PHA 3 — KINH TẾ F2P, MONETIZATION THÔNG MINH & BẢNG XẾP HẠNG VUA NHẤT QUỶ NHÌ MA

### Prompt 3.1 — Hoàn Thiện 4 Nâng Cấp `Xu Quậy Phá` F2P & Bảng Tổng Kết Danh Hiệu Hài Hước Cuối Hiệp

```text
Đọc AGENTS.md, `src/shared/GameConfig.luau` và `src/server/RoundAndEvidenceService.luau`:
1. Kiểm tra hiệu lực thực tế của cả 4 nâng cấp F2P mua bằng `Xu Quậy Phá`:
   - `rearview_mirror` (*Gương Chiếu Hậu Gắn Bàn*): Gửi tín hiệu cảnh báo sớm riêng cho người sở hữu trước `0.45s` so với cả lớp.
   - `long_arm_toss` (*Tay Hất Tang Vật Siêu Tốc*): Mở rộng tầm chuyền tang vật từ `14.5` lên `20.5 studs` (hất vượt qua 2 dãy bàn!) và giảm hồi chiêu hất.
   - `sniper_chalk` (*Phấn Bắn Tỉa Hành Lang*): Tăng thưởng xu khi ném phấn từ ngoài cửa sổ lên `+28 Xu` và giảm thêm `4.5s` án phạt.
   - `backpack_pad` (*Đệm Cặp Sách Chống Phạt*): Giảm thời gian đứng phạt ngoài hành lang từ `14s` xuống còn `9s`.
2. Cuối mỗi tiết học 90 giây, gửi bảng vinh danh 3 danh hiệu vui nhộn lên màn hình toàn server:
   - 🏆 **Trùm Quậy Đỉnh Nhất Tiết** (Tổng điểm quậy cao nhất).
   - 😈 **Thánh Đổ Tội Bạn Thân** (Số pha chuyền tang vật hại bạn bị bắt nhiều nhất).
   - 🎯 **Xạ Thủ Hành Lang** (Cứu lớp từ ngoài cửa sổ nhiều lần nhất).
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

### Prompt 3.2 — Kiểm Định Hệ Thống Gamepass, Developer Products & Chốt Chặn Chống Mua Phí Robux

```text
Đọc AGENTS.md, `src/shared/MonetizationConfig.luau` và `src/server/MonetizationService.luau`:
1. Rà soát toàn bộ 3 Gamepass (*Bàn VIP Cuối Lớp*, *Gương Thần Báo Sớm*, *Kho Ăn Vụng Hoàng Gia x2 Xu*) và 3 Developer Products (*Vé Làm Giám Thị Ván Kế*, *Combo Nồi Lẩu Đổ Tội Cả Dãy*, *Thẻ Ân Xá Vào Lớp Tức Thì*).
2. Kiểm tra nghiêm ngặt các chốt chặn bảo vệ người chơi trước khi gọi `PromptProductPurchase`:
   - Nếu người chơi bấm mua *Thẻ Ân Xá Vào Lớp Tức Thì* trong khi đang ngồi yên ổn trong lớp (không ở Hành Lang), chặn mở bảng trừ Robux và hiện thông báo `"Bạn đang ở trong lớp rồi, không cần dùng Thẻ Ân Xá!"`.
   - Nếu người chơi bấm mua *Vé Làm Giám Thị Ván Kế* khi đang là Giám Thị hoặc đã có vé ưu tiên đứng đầu hàng đợi, chặn mua trùng và báo rõ cho người chơi.
3. Giữ cờ `DEV_FREE_TEST_IN_STUDIO = true` khi chạy trên `RunService:IsStudio()` để test miễn phí toàn bộ 6 gói trong Studio, và sẵn sàng đổi sang `false` kèm ID thật khi Publish LIVE.
4. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

## PHA 4 — TỐI ƯU GIAO DIỆN MOBILE `<= 392PX`, HIỆU ỨNG ÂM THANH & ĐẠO CỤ 3D VUI NHỘN

### Prompt 4.1 — Tinh Chỉnh Giao Diện Mobile 1 Ngón Tay (`<= 392px`) Tự Đổi Theo 3 Vai Trò

```text
Đọc AGENTS.md và nâng cấp `src/client/ClassroomHudController.luau`:
1. Đảm bảo cụm nút điều khiển cảm ứng góc dưới phải luôn gọn trong khung rộng tối đa `392px` (không che tầm nhìn nhân vật và không đè lên nút Jump mặc định của Roblox Mobile), mọi nút bấm có kích thước tối thiểu `48x48px`.
2. Thanh HUD phía trên hiển thị sắc nét:
   - Số dư `🪙 Xu Quậy Phá` cập nhật tức thì kèm hiệu ứng nảy số khi ăn vụng hoặc đổ tội thành công.
   - Đồng hồ đếm ngược tiết học, vai trò hiện tại và tên người sắp làm Giám Thị hiệp kế tiếp.
   - Băng cảnh báo lớn giữa màn hình nháy đỏ-vàng `⚠️ GIÁM THỊ SẮP QUAY ĐẦU! NGỒI NGOAN HOẶC HẤT TANG VẬT NGAY!` khi vào cửa sổ `0.60s`.
3. Tự động chuyển đổi mượt 3 bộ nút hành động theo trạng thái thực của người chơi (*Trong Lớp* / *Ngoài Hành Lang* / *Giám Thị PvP*), làm nổi bật nút **`🔥 HẤT ĐỔ TỘI SANG BÀN BÊN!`** bằng viền sáng cam nhấp nháy ngay khi bàn mình đang dính Tang Vật Nóng.
4. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

### Prompt 4.2 — Hiệu Ứng Âm Thanh Vui Nhộn Gắn Neo Độc Lập & Hạt Khói Nồi Lẩu / Bụi Phấn

```text
Đọc AGENTS.md và nâng cấp phản hồi âm thanh - hình ảnh (Game Juice) trên Server và Client:
1. Khi phát âm thanh va chạm Ragdoll qua cửa sổ, tiếng còi Giám Thị hoặc tiếng nổ khói nồi lẩu đổ tội:
   - Luôn gắn `Sound` vào một `Part` neo vô hình độc lập (`Anchored = true, CanCollide = false, Transparency = 1`) đặt tại tọa độ sự kiện trong `Workspace` và tự dọn bằng `Debris:AddItem(anchor, 2.5)` để âm thanh không bị cắt cụt khi nhân vật bay đi xa.
2. Thêm hiệu ứng `ParticleEmitter` nhẹ cho khói thơm bốc lên từ *Nồi Lẩu Mini* trên mặt bàn (giúp cả lớp lẫn Giám Thị PvP dễ dàng nhận ra "quả bom tang vật" đang nằm ở bàn nào!) và vệt bụi phấn trắng khi học sinh ngoài hành lang ném phấn trúng bục giảng.
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

## PHA 5 — KIỂM ĐỊNH CHÉO MULTIPLAYER 8–16 NGƯỜI & XUẤT BẢN LIVE LÊN ROBLOX

### Prompt 5.1 — Kiểm Toán Chéo Chống Rò Rỉ Kết Nối (`Maid/Cleanup`) & Chịu Tải Server 16 Người

```text
Đọc AGENTS.md và thực hiện kiểm toán bộ nhớ, kết nối sự kiện trên toàn bộ 15 module Luau:
1. Đảm bảo khi bất kỳ người chơi nào rời phòng giữa chừng (`Players.PlayerRemoving`):
   - Giải phóng sạch ghế ngồi của người đó, xóa tang vật mồ côi nếu đang bay dở, rút tên khỏi `TeacherQueue`, lưu hồ sơ `DataStore` và nếu người rời đi đang là Giám Thị PvP thì chuyển quyền mượt về AI Giám Thị ngay trong khung hình đó mà không gây lỗi `nil` ở vòng lặp `Heartbeat`.
2. Đảm bảo không có bất kỳ vòng lặp `SetNetworkOwner` dư thừa nào chạy ở tần số 60Hz trong `Heartbeat` (chỉ gán theo sự kiện thay đổi trạng thái ghế ngồi / Ragdoll).
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`.
```

### Prompt 5.2 — Chuẩn Hóa Xuất Bản LIVE & Sẵn Sàng Cho `Roblox Moments`

```text
Đọc AGENTS.md, `src/shared/MonetizationConfig.luau` và hoàn tất danh sách kiểm tra trước khi Publish lên Roblox:
1. Kiểm tra lại toàn bộ ID Gamepass và Developer Products trong `src/shared/MonetizationConfig.luau`: khi đã điền ID thật từ Roblox Creator Hub, chuyển `DEV_FREE_TEST_IN_STUDIO = false`.
2. Bật `Enable Studio Access to API Services` trong Game Settings -> Security trên Roblox Studio để kiểm tra lưu/tải `DataStore` thật lần cuối, đặt kích thước máy chủ tối đa (`Max Players = 16`) để phòng học luôn rộn ràng và tối ưu góc camera mặc định nhìn rõ toàn cảnh các pha bay Ragdoll qua cửa sổ (rất thuận lợi cho người chơi quay clip ngắn `Roblox Moments`).
3. Chạy `python3 tools/build_roblox_artifacts.py && python3 tools/verify_project.py`, xác nhận đạt `ALL CHECKS PASSED (100%)` trên toàn bộ bài kiểm định trước khi bấm `Publish to Roblox`.
```
