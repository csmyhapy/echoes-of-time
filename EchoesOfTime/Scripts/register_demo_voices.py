#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
把 DemoVoices 目录下的台/港 demo m4a 注册进 Xcode 工程（project.pbxproj）。

每个音频需要四处条目：
1. PBXBuildFile（Resources 构建阶段引用）
2. PBXFileReference（文件引用）
3. DemoVoices PBXGroup children
4. PBXResourcesBuildPhase files

幂等：若文件名已在 pbxproj 中出现则跳过。
"""

import re
import secrets
from pathlib import Path

PROJ = Path(__file__).resolve().parents[2] / "EchoesOfTime.xcodeproj" / "project.pbxproj"

BASES = [
    # 台湾（TTSMaker 1606 淑芬，臺灣通用女聲）
    "demo_tw_person", "demo_tw_node_childhood", "demo_tw_node_wedding",
    "demo_tw_node_factory", "demo_tw_node_later", "demo_tw_photo_c1",
    "demo_tw_photo_w2", "demo_tw_photo_worker", "demo_tw_photo_later",
    # 港澳
    "demo_hk_person", "demo_hk_node_childhood", "demo_hk_node_wedding",
    "demo_hk_node_factory", "demo_hk_node_later", "demo_hk_photo_c1",
    "demo_hk_photo_w2", "demo_hk_photo_worker", "demo_hk_photo_later",
]

ID_RE = re.compile(r"\b[0-9A-F]{24}\b")


def fresh_id(existing: set) -> str:
    while True:
        x = secrets.token_hex(12).upper()
        if x not in existing:
            existing.add(x)
            return x


def main():
    text = PROJ.read_text(encoding="utf-8")
    existing = set(ID_RE.findall(text))

    todo = [b for b in BASES if f"{b}.m4a" not in text]
    if not todo:
        print("所有台/港音频已注册，无需改动。")
        return

    build_lines, ref_lines, group_lines, phase_lines = [], [], [], []

    for base in todo:
        fname = f"{base}.m4a"
        build_id = fresh_id(existing)
        ref_id = fresh_id(existing)

        build_lines.append(
            f"\t\t{build_id} /* {fname} in Resources */ = "
            f"{{isa = PBXBuildFile; fileRef = {ref_id} /* {fname} */; }};"
        )
        ref_lines.append(
            f"\t\t{ref_id} /* {fname} */ = {{isa = PBXFileReference; "
            f"lastKnownFileType = file; path = {fname}; sourceTree = \"<group>\"; }};"
        )
        group_lines.append(f"\t\t\t\t{ref_id} /* {fname} */,")
        phase_lines.append(f"\t\t\t\t{build_id} /* {fname} in Resources */,")

    # 1) PBXBuildFile 段
    text = text.replace(
        "/* End PBXBuildFile section */",
        "\n".join(build_lines) + "\n\t/* End PBXBuildFile section */",
        1,
    )
    # 2) PBXFileReference 段
    text = text.replace(
        "/* End PBXFileReference section */",
        "\n".join(ref_lines) + "\n\t/* End PBXFileReference section */",
        1,
    )
    # 3) DemoVoices group children：锚定现有最后一条简中音频
    group_anchor = "BFA53C2BF6349F5E27BDB3A6 /* demo_photo_later.m4a */,"
    text = text.replace(
        group_anchor,
        group_anchor + "\n" + "\n".join(group_lines),
        1,
    )
    # 4) Resources 构建阶段 files：锚定现有最后一条简中音频 buildFile
    phase_anchor = "A239FAFFB765AD09806F9A91 /* demo_photo_later.m4a in Resources */,"
    text = text.replace(
        phase_anchor,
        phase_anchor + "\n" + "\n".join(phase_lines),
        1,
    )

    PROJ.write_text(text, encoding="utf-8")
    print(f"已注册 {len(todo)} 个音频：")
    for b in todo:
        print(f"  + {b}.m4a")


if __name__ == "__main__":
    main()
