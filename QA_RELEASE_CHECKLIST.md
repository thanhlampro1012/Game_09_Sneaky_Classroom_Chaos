# Release Checklist — Sneaky Classroom Chaos (Lớp Học Nhất Quỷ Nhì Ma)

Danh sách kiểm tra kỹ thuật, playtest Studio và chuẩn bị media DevOrbit trước khi publish public.

## 1. Kiểm tra tự động
- [x] `Python 3.13`, `Rojo 7.4.4`, `Selene 0.27.1`, `luau-lsp` hoạt động đầy đủ.
- [x] `python -X utf8 tools/build_roblox_artifacts.py` đồng bộ 3 lớp (`src/`, `_MVP.rbxlx`, `_Package.rbxmx`, `sourcemap.json`).
- [x] `python -X utf8 tools/verify_project.py` đạt **`10/10 CHECKS PASSED`** + `Extra: luau-lsp` (0 lỗi) + `selene (0 errors/0 warnings)` + `rojo build OK`.
- [x] CI `.github/workflows/ci.yml` tự cài Rokit `v1.2.0` + `luau-lsp` và chạy kiểm định mỗi lần push.
- [x] DataStore v2 có `SessionLock` (`jobId`, `lockedAt`, TTL 300s), `isReady`, `canPersist`, và lưu bền `ProcessedReceipts` (FIFO 80 ID) trong `DataProfileService.luau` + `MonetizationService.luau`.

## 2. Playtest Matrix (Roblox Studio / Private Server)
- [ ] **Solo (`Play / F5`) + Bot:** Bot tự ngồi đủ bàn lân cận, ăn vụng và chuyền tang vật; VIP cuối lớp `Desk_16` luôn có ≥ 2 bot trong tầm hất `14.5 studs`.
- [ ] **Chuyền Tang Vật Nóng (`Hot-Potato`):** Hồi chiêu `0.35s`, khiên chống trả ngược `0.45s`, giới hạn tối đa `5` lần chuyền, hiệu ứng bay tang vật mượt.
- [ ] **Ragdoll qua cửa sổ & Hành lang phạt:** Nhân vật bay vọt qua khung cửa sổ trái (`X = -24`) đáp xuống hành lang an toàn; thử **Ném Phấn** trúng bảng/lưng Giám Thị, **Quăng Vỏ Chuối**, **Xin Tha** và chống bấm Reset trốn phạt.
- [ ] **Giám Thị PvP (2P+):** Hàng đợi công bằng, cảnh báo đỏ/vàng `0.60s`, bắt nhầm học sinh ngoan bị trượt vỏ chuối choáng `2.2s`, AI tự tiếp quản khi Giám Thị rời phòng.
- [ ] **Sự kiện giữa tiết, Skin Bàn 3D, Emote & Cài Đặt Máy Yếu:** Kiểm tra 3 sự kiện ngẫu nhiên, 4 skin bàn (`classic_wood`, `pastel_candy`, `neon_gaming`, `golden_boss`), 3 emote 1 chạm, Potato Mode / BGM / SFX / Reduce Motion, rejoin giữ nguyên dữ liệu.

### Device Emulator (bắt buộc kiểm cả **VI** và **EN**)
| Cỡ màn hình | Chế độ | Kiểm tra chính | VI | EN |
| :--- | :--- | :--- | :---: | :---: |
| `320×568` | Dọc · Touch | Cụm nút ≤ `392px`, mỗi nút ≥ `48px`, không cắt chữ | [ ] | [ ] |
| `390×844` | Dọc · Touch | Nút hành động không đè thumbstick/jump, đổi đúng 3 vai trò | [ ] | [ ] |
| `844×390` | Ngang · Touch | Roblox topbar inset không che thanh trạng thái / Shop / Cài đặt | [ ] | [ ] |
| `768×1024` | iPad | Tầm nhìn cả lớp 16 bàn rõ ràng, Shop cuộn mượt | [ ] | [ ] |
| `1920×1080` | PC | Ánh sáng, đồng hồ tường 3D, bảng điểm & chuyển góc camera | [ ] | [ ] |

## 3. Asset ID thật trước khi Publish LIVE
Điền đủ **6 Asset ID** vào [MonetizationConfig.luau](src/shared/MonetizationConfig.luau) và đổi **`DEV_FREE_TEST_IN_STUDIO = false`**:

| Loại | Key | Giá | Asset ID |
| :--- | :--- | :---: | :---: |
| GamePass | `vip_backrow` | 79 R$ | `0` |
| GamePass | `magic_mirror` | 99 R$ | `0` |
| GamePass | `royal_snack_pack` | 149 R$ | `0` |
| DevProduct | `teacher_ticket` | 25 R$ | `0` |
| DevProduct | `row_hotpot_bomb` | 19 R$ | `0` |
| DevProduct | `instant_hallway_pardon` | 15 R$ | `0` |

Chạy cổng kiểm tra cuối trước khi mở public:
```powershell
python -X utf8 tools/build_roblox_artifacts.py; python -X utf8 tools/verify_project.py --release
```

## 4. Ảnh thật & Clip cho Roblox / DevOrbit
- [ ] Icon `512×512` và 3 ảnh in-game thật (tỉ lệ `16:9`):
  1. Toàn cảnh lớp học 16 bàn + Giám Thị quay đầu cảnh báo đỏ/vàng.
  2. Khoảnh khắc hất Nồi Lẩu tang vật sang bàn bạn.
  3. Cảnh học sinh bay Ragdoll qua cửa sổ ra hành lang phạt.
- [ ] Quay 1 clip `10–15s` cảnh chuyền tang vật phút chót + bay cửa sổ.
- [ ] Thay ảnh `D:\GITHUB\DevOrbit\media\covers\sneaky-classroom-chaos.jpg`, sau đó chạy trong `D:\GITHUB\DevOrbit`:
```powershell
python scripts/media_variants.py; python scripts/media_variants.py --check
```
- [ ] Bật API Services trên bản thử riêng, test `ProcessReceipt` & `SessionLock` (rejoin nhanh), phân loại độ tuổi, test private server trước khi mở public.
