#!/usr/bin/env python3
"""試験用の架空の文字盤ファイル（.clock2）を作る。
実在の文字盤やブランドは使わない。名前は架空の「NORTHFIELD」。
使い方: python3 tools/make_fixture.py Tests/DialboxCoreTests/Fixtures
"""
import base64, json, plistlib, struct, sys, zlib
from pathlib import Path


def png(width, height, rgba):
    """単色の PNG を標準ライブラリだけで作る"""
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)
    row = b"\x00" + bytes(rgba) * width
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))


def b64(data):
    return base64.b64encode(data).decode()


def layer(kind, **extra):
    base = {"type": kind, "name": kind, "xPos": 0, "yPos": 0, "width": 199, "height": 242, "rotAngle": 0,
            "alpha": 1, "isHidden": False, "isHeader": False, "colorHex": "#FFFFFFFF", "alignment": "center"}
    base.update(extra)
    return base


def face(schema):
    fake_font = b"\x00\x01\x00\x00" + b"\x00" * 60   # フォントの目印だけ付けた中身のないデータ
    layers = [
        layer("image", imageLayerSetting={"imageData": b64(png(8, 8, (10, 10, 10, 255))), "useTint": False}),
        layer("imageStrip", yPos=-22, width=15,
              imageLayerSetting={"imageData": b64(png(64, 8, (120, 160, 255, 255)))},
              imageStripLayerSetting={"timeWindowType": "moonPhase", "framesForAnimation": 8}),
        layer("date", yPos=45, dateLayerSetting={"formatType": "DD", "customFormat": ""},
              textLayerSetting={"fontName": "Northfield-Numbers", "ptSize": 13, "casingType": "unmodified"},
              imageLayerSetting={"imageData": b64(fake_font)}),
        layer("date", yPos=30, dateLayerSetting={"formatType": "DL", "customFormat": ""},
              textLayerSetting={"fontName": "Missing-Font", "ptSize": 11, "casingType": "uppercase"}),
        layer("text", name="group", isHeader=True, textLayerSetting={"fontName": "", "ptSize": 20}),
        layer("text", name="N", xPos=-42, yPos=-83, rotAngle=0,
              textLayerSetting={"fontName": "Missing-Font", "ptSize": 12, "effect": "curved", "effectModifier": 0.05}),
        layer("hand", width=221, height=284, imageLayerSetting={"imageData": b64(png(4, 40, (255, 255, 255, 255)))},
              handLayerSetting={"kind": "twelveHours", "format": "image", "useTint": False, "vectorStyle": "rounded"},
              secondHandLayerSetting={"animationFormat": "smooth"}),
        layer("hand", handLayerSetting={"kind": "minute", "format": "vector", "vectorStyle": "rounded"},
              minuteHandLayerSetting={"animationFormat": "step"}, secondHandLayerSetting={"animationFormat": "smooth"}),
        layer("hand", colorHex="#FF5A1FFF",
              handLayerSetting={"kind": "seconds", "format": "vector", "vectorStyle": "classic"},
              secondHandLayerSetting={"animationFormat": "step"}),
        layer("itemRing", width=223, height=223, textLayerSetting={"fontName": "Missing-Font", "ptSize": 20},
              ringLayerSetting={"type": "numbers", "numItems": 12, "renderShape": "square", "paddingScale": 0.8, "itemScale": 1}),
        layer("dataLabel", yPos=65, dataLabelLayerSetting={"kind": "stepCount"},
              textLayerSetting={"fontName": "Northfield-Numbers", "ptSize": 12}),   # フォントは日付の部品に入っている
        layer("dataRing", width=328, height=328, rotAngle=210,
              dataRingLayerSetting={"format": "battery", "endAngle": 120, "thickness": 50, "style": "flat",
                                    "startColorHex": "#FFFFFFFF", "endColorHex": "#FFFFFFFF", "backgroundColorHex": "#20202000"}),
        layer("icon", yPos=-30, width=100, height=20, iconLayerSetting={"isMoonPhase": True, "type": "circle_dashed"}),
        layer("weather", weatherLayerSetting={"formatType": "city"}),
        layer("shape", width=4, height=4, colorHex="#E2E2E3FF",
              shapeLayerSetting={"shapeType": "circle", "cornerRadius": 18, "outlineWidth": 0, "outlineColorHex": "#FFFFFFFF"}),
        layer("image", isHidden=True, imageLayerSetting={"imageData": b64(png(2, 2, (255, 0, 0, 255)))}),
    ]
    if schema == 3:
        for item in layers:   # 古いスキーマには無い項目を落とす
            item.pop("isHeader", None) if item["name"] != "group" else None
            item.pop("rotAngle", None) if item["type"] == "image" else None
    return {"schemaVersion": schema, "id": "00000000-0000-4000-8000-00000000000%d" % schema, "name": "NORTHFIELD",
            "faceFamily": "fullScreen",
            "complicationSettings": [
                {"clkComplicatonFamily": 7, "layerSettings": []},
                {"clkComplicatonFamily": 999, "schemaVersion": schema, "layerSettings": layers}]}


def archive(settings, thumbnail, settings_first):
    """NSKeyedArchiver と同じ形のバイナリ plist にする。並び順は実物でも 2 通りあった"""
    UID = plistlib.UID
    names = ["faceSettingsData", "thumbnailImageData"]
    blobs = [json.dumps(settings).encode(), thumbnail]
    if not settings_first:
        names.reverse(); blobs.reverse()
    objects = ["$null", {"NS.keys": [UID(2), UID(3)], "NS.objects": [UID(4), UID(5)], "$class": UID(6)},
               names[0], names[1], blobs[0], blobs[1],
               {"$classname": "NSDictionary", "$classes": ["NSDictionary", "NSObject"]}]
    return plistlib.dumps({"$version": 100000, "$archiver": "NSKeyedArchiver", "$top": {"root": UID(1)},
                           "$objects": objects}, fmt=plistlib.FMT_BINARY)


def main():
    out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
    thumb = png(4, 4, (0, 0, 0, 255))
    (out / "northfield-v6.clock2").write_bytes(archive(face(6), thumb, settings_first=False))
    (out / "northfield-v3.clock2").write_bytes(archive(face(3), thumb, settings_first=True))
    (out / "not-a-clock.clock2").write_bytes(b"this is not a clock file")
    (out / "no-fullscreen.clock2").write_bytes(archive(
        {"schemaVersion": 6, "id": "x", "name": "EMPTY", "complicationSettings": [{"clkComplicatonFamily": 7, "layerSettings": []}]},
        thumb, settings_first=True))


if __name__ == "__main__":
    main()
