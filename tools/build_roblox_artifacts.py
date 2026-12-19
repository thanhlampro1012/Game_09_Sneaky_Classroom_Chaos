#!/usr/bin/env python3
"""
Biên dịch đồng bộ mã nguồn 3 lớp chuẩn Anti IDE + Rojo 7.4.4 cho Game 09: Lớp Học Nhất Quỷ Nhì Ma:
1. Game_09_Sneaky_Classroom_Chaos_MVP.rbxlx (Mở thẳng trong Roblox Studio bấm F5 chạy ngay: có sẵn Map 3D Lớp Học 16 Bàn + Cửa Sổ Ragdoll + Hành Lang + Ánh Sáng + 15 Module Luau --!strict)
2. Game_09_Sneaky_Classroom_Chaos_Package.rbxmx (Gói nhúng Model đồng bộ 100% mã nguồn)
3. sourcemap.json (Bản đồ ánh xạ chuẩn Rojo 7.4.4)
"""
from __future__ import annotations

import json
from pathlib import Path
from xml.sax.saxutils import escape

PROJECT_ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = PROJECT_ROOT / "src"
RBXLX_OUT = PROJECT_ROOT / "Game_09_Sneaky_Classroom_Chaos_MVP.rbxlx"
RBXMX_OUT = PROJECT_ROOT / "Game_09_Sneaky_Classroom_Chaos_Package.rbxmx"
SOURCEMAP_OUT = PROJECT_ROOT / "sourcemap.json"


class RefGen:
    def __init__(self) -> None:
        self._n = 0

    def next(self) -> str:
        self._n += 1
        return f"RBX9009{self._n:05d}"


def cdata_source(raw: str) -> str:
    # Chia chuỗi nếu có ']]>' để không làm vỡ khối CDATA XML
    safe = raw.replace("]]>", "]]]]><![CDATA[>")
    return f"<![CDATA[{safe}]]>"


def rgb_floats(r: int, g: int, b: int) -> tuple[float, float, float]:
    return (round(r / 255.0, 6), round(g / 255.0, 6), round(b / 255.0, 6))


MATERIAL_ENUM: dict[str, int] = {
    "Plastic": 256,
    "Wood": 512,
    "Slate": 800,
    "Concrete": 816,
    "Metal": 1088,
    "WoodPlanks": 528,
    "SmoothPlastic": 272,
    "Neon": 288,
}


def part_xml(
    ref: RefGen,
    class_name: str,
    name: str,
    size: tuple[float, float, float],
    pos: tuple[float, float, float],
    rgb: tuple[int, int, int],
    material: str = "SmoothPlastic",
    anchored: bool = True,
    can_collide: bool = True,
    transparency: float = 0.0,
    can_touch: bool = True,
    children_xml: str = "",
) -> str:
    cr, cg, cb = rgb_floats(*rgb)
    mat_val = MATERIAL_ENUM.get(material, 272)
    anch = "true" if anchored else "false"
    coll = "true" if can_collide else "false"
    touch = "true" if can_touch else "false"
    return f"""    <Item class="{class_name}" referent="{ref.next()}">
      <Properties>
        <string name="Name">{escape(name)}</string>
        <bool name="Anchored">{anch}</bool>
        <bool name="CanCollide">{coll}</bool>
        <bool name="CanTouch">{touch}</bool>
        <float name="Transparency">{transparency:.3f}</float>
        <token name="Material">{mat_val}</token>
        <token name="TopSurface">0</token>
        <token name="BottomSurface">0</token>
        <Color3 name="Color">
          <R>{cr}</R>
          <G>{cg}</G>
          <B>{cb}</B>
        </Color3>
        <Vector3 name="size">
          <X>{size[0]:.3f}</X>
          <Y>{size[1]:.3f}</Y>
          <Z>{size[2]:.3f}</Z>
        </Vector3>
        <CoordinateFrame name="CFrame">
          <X>{pos[0]:.3f}</X>
          <Y>{pos[1]:.3f}</Y>
          <Z>{pos[2]:.3f}</Z>
          <R00>1</R00><R01>0</R01><R02>0</R02>
          <R10>0</R10><R11>1</R11><R12>0</R12>
          <R20>0</R20><R21>0</R21><R22>1</R22>
        </CoordinateFrame>
      </Properties>
{children_xml}    </Item>
"""


def script_item_xml(ref: RefGen, class_name: str, name: str, source: str, children_xml: str = "") -> str:
    return f"""    <Item class="{class_name}" referent="{ref.next()}">
      <Properties>
        <string name="Name">{escape(name)}</string>
        <ProtectedString name="Source">{cdata_source(source)}</ProtectedString>
      </Properties>
{children_xml}    </Item>
"""


def build_classroom_map_xml(ref: RefGen) -> str:
    parts: list[str] = []
    parts.append(part_xml(ref, "Part", "ClassroomFloor", (48, 1, 56), (0, -0.5, 0), (168, 118, 76), "WoodPlanks"))
    parts.append(part_xml(ref, "Part", "HallwayFloor", (17, 1, 56), (-32.5, -0.5, 0), (148, 163, 184), "SmoothPlastic"))
    parts.append(part_xml(ref, "Part", "HallwayOuterRail", (1, 5, 56), (-40.5, 2.5, 0), (71, 85, 105), "Metal"))
    parts.append(part_xml(ref, "Part", "HallwayNorthCap", (17, 8, 1), (-32.5, 4.0, -27.5), (100, 116, 139), "Concrete"))
    parts.append(part_xml(ref, "Part", "HallwaySouthCap", (17, 8, 1), (-32.5, 4.0, 27.5), (100, 116, 139), "Concrete"))

    parts.append(part_xml(ref, "Part", "FrontWall", (48, 18, 1), (0, 9, -27.5), (245, 235, 215), "SmoothPlastic"))
    parts.append(part_xml(ref, "Part", "BackWall", (48, 18, 1), (0, 9, 27.5), (245, 235, 215), "SmoothPlastic"))
    parts.append(part_xml(ref, "Part", "RightWall", (1, 18, 56), (24, 9, 0), (238, 226, 205), "SmoothPlastic"))

    parts.append(part_xml(ref, "Part", "LeftWindowSillWall", (1, 3.8, 56), (-24, 1.9, 0), (226, 212, 188), "SmoothPlastic"))
    parts.append(part_xml(ref, "Part", "LeftWindowTopLintel", (1, 5.0, 56), (-24, 15.5, 0), (226, 212, 188), "SmoothPlastic"))
    for idx, pz in enumerate((-27.0, -9.2, 9.2, 27.0), start=1):
        parts.append(part_xml(ref, "Part", f"WindowPillar_{idx}", (1.2, 9.2, 2.0), (-24, 8.4, pz), (120, 78, 46), "Wood"))

    parts.append(part_xml(ref, "Part", "TeacherPodium", (10, 0.8, 6), (0, 0.4, -19.0), (115, 72, 42), "Wood"))
    parts.append(part_xml(ref, "Part", "TeacherDesk", (6.5, 3.0, 3.0), (0, 2.3, -17.5), (92, 56, 32), "Wood"))
    parts.append(part_xml(ref, "Part", "Blackboard", (22, 7.5, 0.6), (0, 8.2, -26.9), (22, 62, 46), "SmoothPlastic"))
    parts.append(part_xml(ref, "Part", "TeacherAlertLamp", (4.5, 1.0, 0.8), (0, 12.8, -26.8), (34, 197, 94), "Neon", can_collide=False))
    parts.append(part_xml(ref, "SpawnLocation", "ClassroomSpawn", (8, 1, 6), (0, 0.05, 24.5), (168, 118, 76), "SmoothPlastic", can_collide=False, transparency=1.0))

    desk_models: list[str] = []
    for idx in range(1, 17):
        z_idx = idx - 1
        row = z_idx // 4
        col = z_idx % 4
        dx = -12.75 + col * 8.5
        dz = -6.0 + row * 8.5
        d_children = (
            part_xml(ref, "Part", "DeskTop", (4.2, 0.4, 2.6), (dx, 2.6, dz), (196, 142, 92), "Wood")
            + part_xml(ref, "Part", "DeskShelf", (3.4, 0.16, 1.8), (dx, 1.9, dz), (168, 118, 72), "Wood", can_collide=False)
            + part_xml(ref, "Part", "LegLeft", (0.4, 2.4, 2.2), (dx - 1.8, 1.2, dz), (71, 85, 105), "Metal")
            + part_xml(ref, "Part", "LegRight", (0.4, 2.4, 2.2), (dx + 1.8, 1.2, dz), (71, 85, 105), "Metal")
            + part_xml(ref, "Seat", "StudentSeat", (2.2, 0.5, 2.0), (dx, 1.6, dz + 2.1), (146, 98, 57), "Wood", can_touch=False)
            + part_xml(ref, "Part", "SeatBackrest", (2.2, 1.6, 0.25), (dx, 2.55, dz + 3.05), (128, 84, 48), "Wood", can_collide=False)
            + part_xml(ref, "Part", "EvidenceAnchor", (1.4, 0.2, 1.4), (dx, 2.9, dz), (254, 240, 138), "SmoothPlastic", can_collide=False, transparency=1.0)
        )
        desk_models.append(
            f"""      <Item class="Model" referent="{ref.next()}">
        <Properties>
          <string name="Name">Desk_{idx:02d}</string>
        </Properties>
{d_children}      </Item>
"""
        )

    desks_folder = f"""    <Item class="Folder" referent="{ref.next()}">
      <Properties>
        <string name="Name">Desks</string>
      </Properties>
{''.join(desk_models)}    </Item>
"""

    decor_parts: list[str] = [
        part_xml(ref, "Part", "BlackboardFrameTop", (22.8, 0.5, 0.8), (0, 12.15, -26.8), (120, 72, 38), "Wood", can_collide=False),
        part_xml(ref, "Part", "BlackboardFrameBottom", (22.8, 0.6, 1.1), (0, 4.25, -26.65), (120, 72, 38), "Wood", can_collide=False),
        part_xml(ref, "Part", "BlackboardFrameLeft", (0.5, 8.2, 0.8), (-11.2, 8.2, -26.8), (120, 72, 38), "Wood", can_collide=False),
        part_xml(ref, "Part", "BlackboardFrameRight", (0.5, 8.2, 0.8), (11.2, 8.2, -26.8), (120, 72, 38), "Wood", can_collide=False),
        part_xml(ref, "Part", "WallClockRim", (2.8, 2.8, 0.35), (15.5, 12.2, -26.85), (51, 65, 85), "Metal", can_collide=False),
        part_xml(ref, "Part", "ClassroomDoor", (0.4, 9.2, 5.2), (23.35, 4.6, -15.5), (138, 86, 48), "Wood", can_collide=False),
        part_xml(ref, "Part", "HonorBoard", (0.35, 5.4, 11.0), (23.35, 8.2, 4.0), (30, 58, 138), "SmoothPlastic", can_collide=False),
        part_xml(ref, "Part", "BackBookshelf", (6.8, 6.2, 1.5), (15.5, 3.1, 26.1), (120, 74, 42), "Wood", can_collide=False),
        part_xml(ref, "Part", "CornerPlantPot", (2.0, 2.0, 2.0), (21.4, 1.0, -24.8), (180, 83, 9), "SmoothPlastic", can_collide=False),
        part_xml(ref, "Part", "WindowSillTrim", (1.5, 0.28, 55.6), (-24.0, 3.65, 0), (146, 98, 57), "Wood", can_collide=False),
        part_xml(ref, "Part", "HallwayHandrailCap", (1.4, 0.35, 56.0), (-40.5, 5.15, 0), (146, 98, 57), "Wood", can_collide=False),
    ]
    for i, bz in enumerate((-16.0, 0.0, 16.0), start=1):
        decor_parts.append(part_xml(ref, "Part", f"CeilingBeam_{i}", (47.2, 0.7, 1.0), (0, 17.5, bz), (134, 88, 52), "Wood", can_collide=False))
    for i, lp in enumerate(((-10, 17.0, -9.0), (10, 17.0, -9.0), (-10, 17.0, 9.0), (10, 17.0, 9.0)), start=1):
        decor_parts.append(part_xml(ref, "Part", f"CeilingLight_{i}", (5.5, 0.25, 1.1), lp, (255, 251, 235), "Neon", can_collide=False))

    decor_folder = f"""    <Item class="Folder" referent="{ref.next()}">
      <Properties>
        <string name="Name">ClassroomDecorProps</string>
      </Properties>
{''.join(decor_parts)}    </Item>
"""

    return f"""  <Item class="Folder" referent="{ref.next()}">
    <Properties>
      <string name="Name">ClassroomMap</string>
    </Properties>
{''.join(parts)}{desks_folder}{decor_folder}  </Item>
"""


def build_shared_folder_xml(ref: RefGen) -> str:
    shared_dir = SRC_DIR / "shared"
    mods: list[str] = []
    for p in sorted(shared_dir.glob("*.luau")):
        mod_name = p.stem
        mods.append(script_item_xml(ref, "ModuleScript", mod_name, p.read_text(encoding="utf-8")))
    return f"""    <Item class="Folder" referent="{ref.next()}">
      <Properties>
        <string name="Name">Shared</string>
      </Properties>
{''.join(mods)}    </Item>
"""


def build_server_script_xml(ref: RefGen) -> str:
    server_dir = SRC_DIR / "server"
    init_src = (server_dir / "init.server.luau").read_text(encoding="utf-8")
    children: list[str] = []
    for p in sorted(server_dir.glob("*.luau")):
        if p.name == "init.server.luau":
            continue
        children.append(script_item_xml(ref, "ModuleScript", p.stem, p.read_text(encoding="utf-8")))
    return script_item_xml(ref, "Script", "Server", init_src, "".join(children))


def build_client_localscript_xml(ref: RefGen) -> str:
    client_dir = SRC_DIR / "client"
    init_src = (client_dir / "init.client.luau").read_text(encoding="utf-8")
    children: list[str] = []
    for p in sorted(client_dir.glob("*.luau")):
        if p.name == "init.client.luau":
            continue
        children.append(script_item_xml(ref, "ModuleScript", p.stem, p.read_text(encoding="utf-8")))
    return script_item_xml(ref, "LocalScript", "Client", init_src, "".join(children))


def generate_rbxlx() -> None:
    ref = RefGen()
    map_xml = build_classroom_map_xml(ref)
    shared_xml = build_shared_folder_xml(ref)
    server_xml = build_server_script_xml(ref)
    client_xml = build_client_localscript_xml(ref)

    ar, ag, ab = rgb_floats(135, 128, 118)
    oar, oag, oab = rgb_floats(165, 175, 190)

    xml_doc = f"""<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">
  <External>null</External>
  <External>nil</External>
  <Item class="Workspace" referent="{ref.next()}">
    <Properties>
      <string name="Name">Workspace</string>
      <float name="Gravity">196.2</float>
      <float name="FallenPartsDestroyHeight">-500</float>
    </Properties>
{map_xml}  </Item>
  <Item class="Lighting" referent="{ref.next()}">
    <Properties>
      <string name="Name">Lighting</string>
      <float name="Brightness">2.4</float>
      <float name="ClockTime">14.5</float>
      <Color3 name="Ambient"><R>{ar}</R><G>{ag}</G><B>{ab}</B></Color3>
      <Color3 name="OutdoorAmbient"><R>{oar}</R><G>{oag}</G><B>{oab}</B></Color3>
    </Properties>
  </Item>
  <Item class="ReplicatedStorage" referent="{ref.next()}">
    <Properties>
      <string name="Name">ReplicatedStorage</string>
    </Properties>
{shared_xml}  </Item>
  <Item class="ServerScriptService" referent="{ref.next()}">
    <Properties>
      <string name="Name">ServerScriptService</string>
    </Properties>
{server_xml}  </Item>
  <Item class="StarterPlayer" referent="{ref.next()}">
    <Properties>
      <string name="Name">StarterPlayer</string>
    </Properties>
    <Item class="StarterPlayerScripts" referent="{ref.next()}">
      <Properties>
        <string name="Name">StarterPlayerScripts</string>
      </Properties>
{client_xml}    </Item>
  </Item>
</roblox>
"""
    RBXLX_OUT.write_text(xml_doc, encoding="utf-8")


def generate_rbxmx() -> None:
    ref = RefGen()
    shared_xml = build_shared_folder_xml(ref)
    server_xml = build_server_script_xml(ref)
    client_xml = build_client_localscript_xml(ref)

    xml_doc = f"""<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">
  <External>null</External>
  <External>nil</External>
  <Item class="Folder" referent="{ref.next()}">
    <Properties>
      <string name="Name">Game_09_Sneaky_Classroom_Chaos_Package</string>
    </Properties>
{shared_xml}{server_xml}{client_xml}  </Item>
</roblox>
"""
    RBXMX_OUT.write_text(xml_doc, encoding="utf-8")


def generate_sourcemap() -> None:
    shared_children = [
        {
            "name": p.stem,
            "className": "ModuleScript",
            "filePaths": [f"src/shared/{p.name}"],
        }
        for p in sorted((SRC_DIR / "shared").glob("*.luau"))
    ]
    server_children = [
        {
            "name": p.stem,
            "className": "ModuleScript",
            "filePaths": [f"src/server/{p.name}"],
        }
        for p in sorted((SRC_DIR / "server").glob("*.luau"))
        if p.name != "init.server.luau"
    ]
    client_children = [
        {
            "name": p.stem,
            "className": "ModuleScript",
            "filePaths": [f"src/client/{p.name}"],
        }
        for p in sorted((SRC_DIR / "client").glob("*.luau"))
        if p.name != "init.client.luau"
    ]

    sourcemap = {
        "name": "Game_09_Sneaky_Classroom_Chaos",
        "className": "DataModel",
        "children": [
            {
                "name": "ReplicatedStorage",
                "className": "ReplicatedStorage",
                "children": [
                    {
                        "name": "Shared",
                        "className": "Folder",
                        "filePaths": ["src/shared"],
                        "children": shared_children,
                    }
                ],
            },
            {
                "name": "ServerScriptService",
                "className": "ServerScriptService",
                "children": [
                    {
                        "name": "Server",
                        "className": "Script",
                        "filePaths": ["src/server", "src/server/init.server.luau"],
                        "children": server_children,
                    }
                ],
            },
            {
                "name": "StarterPlayer",
                "className": "StarterPlayer",
                "children": [
                    {
                        "name": "StarterPlayerScripts",
                        "className": "StarterPlayerScripts",
                        "children": [
                            {
                                "name": "Client",
                                "className": "LocalScript",
                                "filePaths": ["src/client", "src/client/init.client.luau"],
                                "children": client_children,
                            }
                        ],
                    }
                ],
            },
        ],
    }
    SOURCEMAP_OUT.write_text(json.dumps(sourcemap, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main() -> None:
    generate_rbxlx()
    generate_rbxmx()
    generate_sourcemap()
    print(
        f"[OK] Synced 3 layers: {RBXLX_OUT.name} ({RBXLX_OUT.stat().st_size / 1024:.1f} KB), "
        f"{RBXMX_OUT.name} ({RBXMX_OUT.stat().st_size / 1024:.1f} KB), {SOURCEMAP_OUT.name}"
    )


if __name__ == "__main__":
    main()
