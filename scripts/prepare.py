#!/usr/bin/env python3
"""把同版本 P0 依赖和原始图标接入 Stage 工程。"""
import json
from pathlib import Path
from shutil import copy2, copytree

root = Path(__file__).resolve().parents[1]
core = root.parent / "yingjian-core"
native = core / "dist/harmony"
assets = core / "assets"
entry = root / "entry"
main = entry / "src/main"
copy2(core / "demos/harmony/RemoteTransport.ets", main / "ets/model/RemoteTransport.ets")
types = main / "cpp/types/libyingjian_ohos"
types.mkdir(parents=True, exist_ok=True)
for name in ("index.d.ts", "oh-package.json5"):
    copy2(native / name, types / name)
for abi in ("arm64-v8a", "x86_64"):
    target = entry / "libs" / abi
    target.mkdir(parents=True, exist_ok=True)
    copy2(native / "libs" / abi / "libyingjian_ohos.so", target)
resources = main / "resources"
# SVG 的 M 之后可直接跟一串折线坐标，避免首次打开地图时逐点调用 ArkUI。
maps = resources / "rawfile/maps"
maps.mkdir(parents=True, exist_ok=True)
earth = json.loads((assets / "maps/earth.json").read_text())
outlines = {
    layer: "".join("M" + " ".join(map(str, line)) + ("" if layer == "rivers" else "Z") for line in lines)
    for layer, lines in earth.items()
}
(maps / "earth.json").write_text(json.dumps(outlines, separators=(",", ":")))

copytree(assets / "logos", resources / "rawfile/logos", dirs_exist_ok=True)
copytree(assets / "actions", resources / "base/media", dirs_exist_ok=True)
media = root / "AppScope/resources/base/media"
media.mkdir(parents=True, exist_ok=True)
copy2(assets / "icon/AppIcon.png", media / "yingjian.png")


def element(variant, kind, values):
    directory = resources / variant / "element"
    directory.mkdir(parents=True, exist_ok=True)
    data = {kind: [dict(name=name, value=value) for name, value in values.items()]}
    (directory / (kind + ".json")).write_text(json.dumps(data, indent=2) + "\n")


tokens = json.loads((assets / "tokens.json").read_text())
for variant, mode in (("base", "light"), ("dark", "dark")):
    colors = tokens[mode]
    line = f"#{round(tokens['hairlineOpacity'] * 255):02X}" + colors["hairline"][1:]
    element(variant, "color", {
        "white": "#FFFFFF", "remove": "#D84536", "start_window_background": colors["background"], "paper": colors["background"],
        "map_tint": ("#52" if mode == "light" else "#8A") + colors["surface"][1:],
        "float_fill": "#80" + colors["surface"][1:],
        "surface": colors["surface"], "ink": colors["ink"], "muted": colors["muted"],
        "accent": colors["accent"], "amber": tokens["amber"], "line": line,
        "on_accent": "#FFFFFF" if mode == "light" else colors["background"],
    })
element("base", "float", {
    **{k: f"{v:g}vp" for k, v in tokens["radii"].items()},
    **{k: f"{v:g}fp" for k, v in tokens["fontSizes"].items()},
    "tracking": f"{tokens['typography']['eyebrow']['tracking']:g}fp",
})

# 票面按高度排徽标。提前取宽高比，让本地 PNG 与 SVG 预留相同的版面。
import struct
import xml.etree.ElementTree as ET

icons = []
for logo in sorted((assets / 'logos').glob('*.*')):
    if logo.suffix == '.png':
        with logo.open('rb') as stream:
            width, height = struct.unpack(">II", stream.read(24)[16:24])
    elif logo.suffix == '.svg':
        attrs = ET.parse(logo).getroot().attrib
        width, height = map(float, attrs['viewBox'].replace(',', ' ').split()[-2:])
    else:
        continue
    icons.append(f"  ['{logo.stem}', new Logo($rawfile('logos/{logo.name}'), {width / height:.4f})]")
(main / 'ets/model/Logos.ets').write_text(
    "export class Logo {\n  source: Resource\n  ratio: number\n  constructor(source: Resource, ratio: number) { this.source = source; this.ratio = ratio }\n}\n\n"
    "export const logos: Map<string, Logo> = new Map<string, Logo>([\n" +
    ",\n".join(icons) + "\n])\n")

