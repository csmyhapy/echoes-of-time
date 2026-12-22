#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
生成台湾 / 港澳 demo 人物的本地口音旁白（m4a）。

- 台湾：macOS 系统语音 Grandma（中文（台湾）），台湾国语腔调。
- 港澳：macOS 系统语音 Sinji（善怡，zh_HK），粤语。

流程：say 合成 aiff → afconvert 转 AAC m4a（44.1kHz 单声道，对齐现有 demo 音频）
→ afinfo 读取真实时长，写入 demo_voices_manifest.json，供 DemoData 回填 duration。

用法：
    python3 EchoesOfTime/Scripts/gen_demo_voices.py
"""

import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VOICE_DIR = ROOT / "Resources" / "DemoVoices"
MANIFEST = Path(__file__).resolve().parent / "demo_voices_manifest.json"

# 音色与语速（words/min；None 表示系统默认语速）。
# 【臺版現狀】臺版示範檔案旁白已改用 TTSMaker 離線素材：音色 1606 淑芬（臺灣通用女聲），
# 外部合成 mp3 已轉 44.1kHz 單聲道 AAC m4a 入包（見 Resources/DemoVoices/demo_tw_*.m4a），
# 不再由本腳本經系統 say 合成。本機可選台灣國語："Grandma (中文（台湾）)"（舊版拼接，機械）、
# "Meijia (中文（台湾）)"（新版神經語音，年輕女聲），均不貼奶奶角色，故未採用。
TW_VOICE = "Meijia (中文（台湾）)"
TW_RATE = None
HK_VOICE = "Sinji"
HK_RATE = None

# base 名 -> 口述文本（与 Services/DemoData.swift 内对应人物/章节/照片 story 保持一致）
TW = {
    "demo_tw_person": (
        "我是林玉貞，臺南人，一九三八年生。這一輩子大部分時間都在菜市場度過，"
        "年輕時跟著丈夫辛苦打拼，把一雙兒女拉拔長大。我這輩子沒什麼大作為，"
        "就守著這個家，守著攤子上的買買賣賣。如今兒孫都在身邊，回想起來，"
        "那些苦日子，也都變成了溫暖的回憶。"
    ),
    "demo_tw_node_childhood": (
        "我出生在臺南鄉下的三合院，後院是一片稻埕，阿爸種田，阿母顧家事。"
        "放了學，我就坐門口寫功課，聽隔壁柑仔店的廣播。日子雖然清苦，"
        "那時的天光、蟬鳴，到現在都還記得。"
    ),
    "demo_tw_node_wedding": (
        "民國四十九年冬天結的婚。紅襖是跟表姊借的，院子裡擺了八桌，牆上貼大紅囍字。"
        "他穿一件洗得發白的中山裝，站得直直的。結婚照是隔年才到照相館補拍的。"
    ),
    "demo_tw_node_factory": (
        "四十七年進的菜市場，雞鴨魚肉一擺就是一整天，三班輪著顧。站久了腿會腫，"
        "耳朵到現在還嗡嗡的。一整攤姐妹在一起，中午提著鋁便當去食堂，"
        "那是我年輕時最有力氣的十幾年。"
    ),
    "demo_tw_node_later": (
        "退休以後，我就在院子裡種點菜，紅了就掛在簷下。孫子孫女一回來，"
        "我就擀皮包水餃。日子慢，人也老了，可一大家子坐在一起，心裡就踏實。"
    ),
    "demo_tw_photo_c1": "夏天打著赤腳在田埂邊跑，水剛過小腿，清涼得很。",
    "demo_tw_photo_w2": "照相館補拍的，他嫌自己站太直，像根竹竿。",
    "demo_tw_photo_worker": "我在這個攤子前站了三十年，閉著眼都知道哪樣貨賣得快。",
    "demo_tw_photo_later": "孫女包得歪歪扭扭，還非要擺在最中間。",
}

HK = {
    "demo_hk_person": (
        "我係陳少芳，香港出世，一九四零年生。年輕時先喺茶餐廳做伙記，"
        "後來轉去製衣廠打工，辛辛苦苦湊大仔女。我呢一輩子都係為個家捱世界，"
        "街坊鄰里互相幫襯。而家退休咗，睇住孫仔孫女大，以前嘅風雨，"
        "都變咗今日嘅安樂。"
    ),
    "demo_hk_node_childhood": (
        "我出世在香港舊區的唐樓，一家幾口住一間房，樓下是茶餐廳，隔籬是街坊。"
        "放學就在樓梯口做功課，聽住樓下伙計招呼客人。環境擠，"
        "可鄰里之間互相幫襯，那份熱鬧到現在都記得。"
    ),
    "demo_hk_node_wedding": (
        "六二年冬天結的婚。紅裙是跟表姊借的，樓下擺了八圍酒席，牆上貼大紅喜字。"
        "他穿一件洗得發白的中山裝，站得筆直。結婚相是隔年才到照相館補影的。"
    ),
    "demo_hk_node_factory": (
        "五八年出來打工，先在茶餐廳做伙記，後來轉去製衣廠，一忙就是一整天。"
        "站久了雙腳浮腫，耳朵到現在還嗡嗡的。一班工友在一起，中午提著飯盒去飯堂，"
        "那是我年輕時最捱得苦的十幾年。"
    ),
    "demo_hk_node_later": (
        "退休以後，我就在陽台種點菜，紅了就掛起來。孫仔孫女一回來，"
        "我就擀皮包水餃。日子慢，人也老了，可一家人坐在一起，心裡就安樂。"
    ),
    "demo_hk_photo_c1": "夏天打著赤腳在街口跑，涼風一吹，舒服得很。",
    "demo_hk_photo_w2": "照相館補影的，他嫌自己站太直，像根竹竿。",
    "demo_hk_photo_worker": "我在這個廠房做了三十年，閉着眼都知道哪件車線出了問題。",
    "demo_hk_photo_later": "孫女包得歪歪扭扭，還非要放最中間。",
}


def synthesize(voice: str, base: str, text: str, rate: int | None = None) -> int:
    """合成单条 m4a，返回整秒时长。"""
    aiff = VOICE_DIR / f"{base}.aiff"
    m4a = VOICE_DIR / f"{base}.m4a"

    say_cmd = ["say", "-v", voice]
    if rate is not None:
        say_cmd += ["-r", str(rate)]
    say_cmd += ["-o", str(aiff), text]
    subprocess.run(say_cmd, check=True)
    subprocess.run(
        ["afconvert", "-f", "m4af", "-d", "aac", "-c", "1", "-r", "44100",
         str(aiff), str(m4a)],
        check=True,
    )
    aiff.unlink(missing_ok=True)

    info = subprocess.run(["afinfo", str(m4a)], capture_output=True, text=True, check=True).stdout
    duration = 0.0
    for line in info.splitlines():
        if "estimated duration" in line:
            duration = float(line.split(":")[1].strip().split()[0])
            break
    return round(duration)


def main():
    VOICE_DIR.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8")) if MANIFEST.exists() else {}

    langs = sys.argv[1:] or ["hk"]

    if "tw" in langs:
        print("[TW] 臺版旁白已使用 TTSMaker 離線素材入包，本腳本不再經系統 say 合成（詳見檔頭說明）。")

    if "hk" in langs:
        for base, text in HK.items():
            manifest[base] = {"voice": "zh-HK", "duration": synthesize(HK_VOICE, base, text, HK_RATE)}
            print(f"[HK] {base}.m4a  {manifest[base]['duration']}s")

    MANIFEST.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"\nmanifest -> {MANIFEST}")


if __name__ == "__main__":
    main()
