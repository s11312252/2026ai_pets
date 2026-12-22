"""
比對兩張照片是不是同一隻寵物

用法：
    .venv/bin/python compare.py                      # 列出 photos/ 裡所有照片，輸入兩個編號
    .venv/bin/python compare.py 照片A.jpg 照片B.jpg
    .venv/bin/python compare.py 照片A.jpg 照片B.jpg --backbone clip --save-crops
"""

from __future__ import annotations

import argparse
from pathlib import Path

from petmatch import BACKBONES, IMAGE_SUFFIXES, MODES, ROOT, PetMatcher, cosine, load_image

THRESHOLD = 0.75  # App 規格：相似度 ≥ 75% 就推播給飼主
MODE_NAMES = {"full": "整張照片", "crop": "YOLO 裁切", "mask": "YOLO 去背（App 用的）"}
PHOTOS = ROOT / "photos"


def all_photos() -> list[Path]:
    return sorted(
        p for p in PHOTOS.rglob("*")
        if p.is_file() and p.suffix.lower() in IMAGE_SUFFIXES
        and not any(part.startswith(".") for part in p.relative_to(PHOTOS).parts)
    )


def choose_photos() -> tuple[Path, Path] | None:
    """列出 photos/ 裡的照片，讓使用者輸入兩個編號"""
    photos = all_photos()
    if len(photos) < 2:
        print(f"{PHOTOS} 裡少於兩張照片")
        return None
    print("photos 裡的照片：")
    for number, path in enumerate(photos, start=1):
        print(f"  {number:>3}. {path.relative_to(PHOTOS)}")
    print()

    def ask(prompt: str) -> Path:
        while True:
            text = input(prompt).strip()
            if text.isdigit() and 1 <= int(text) <= len(photos):
                return photos[int(text) - 1]
            print(f"  請輸入 1 到 {len(photos)} 的數字")

    return ask("第一張照片的編號，輸入後按 Enter："), ask("第二張照片的編號，輸入後按 Enter：")


def resolve(text: str) -> Path | None:
    """找照片；副檔名打錯（.jpg / .jpeg / .JPG / .heic）時自動找同名的檔案"""
    path = Path(text)
    for candidate in (path, ROOT / path, ROOT.parent / path):
        if candidate.is_file():
            return candidate
    for folder in (path.parent, ROOT / path.parent, ROOT.parent / path.parent):
        if not folder.is_dir():
            continue
        same_name = [p for p in folder.iterdir() if p.stem.lower() == path.stem.lower() and p.suffix.lower() in IMAGE_SUFFIXES]
        if len(same_name) == 1:
            print(f"找不到 {path.name}，改用 {same_name[0].name}")
            return same_name[0]
        names = "、".join(sorted(p.name for p in folder.iterdir() if p.suffix.lower() in IMAGE_SUFFIXES))
        print(f"找不到 {text}。這個資料夾裡有：{names or '（沒有照片）'}")
        return None
    print(f"找不到 {text}（資料夾也不存在）")
    return None


def main() -> None:
    parser = argparse.ArgumentParser(description="比對兩張寵物照片")
    parser.add_argument("image_a", nargs="?", help="不給就列出 photos/ 裡的照片讓你選")
    parser.add_argument("image_b", nargs="?")
    parser.add_argument("--backbone", choices=BACKBONES, default="resnet50")
    parser.add_argument("--save-crops", action="store_true", help="把去背／裁切後的影像存到 output/crops 方便檢查")
    args = parser.parse_args()

    if args.image_a and args.image_b:
        paths = (resolve(args.image_a), resolve(args.image_b))
        if None in paths:
            return
    else:
        chosen = choose_photos()
        if chosen is None:
            return
        paths = chosen
    print(f"\n比對：{paths[0].parent.name}/{paths[0].name}  vs  {paths[1].parent.name}/{paths[1].name}")

    matcher = PetMatcher(args.backbone)
    print(f"特徵模型：{args.backbone}　運算裝置：{matcher.device}\n")

    images = [load_image(path) for path in paths]
    detections = [matcher.detect(image) for image in images]
    for path, detection in zip(paths, detections):
        found = f"{detection.species} {detection.confidence:.0%}" if detection.species else "沒偵測到貓狗（改用整張照片）"
        print(f"{path.name}：{found}")
    print()

    out_dir = ROOT / "output" / "crops"
    for mode in MODES:
        prepared = [matcher.prepare(image, det, mode) for image, det in zip(images, detections)]
        score = cosine(matcher.embed(prepared[0]), matcher.embed(prepared[1]))
        verdict = "← 影像相似度達 75%" if score >= THRESHOLD else ""
        print(f"  {MODE_NAMES[mode]:<14} 相似度 {score:6.2%} {verdict}")
        if args.save_crops:
            out_dir.mkdir(parents=True, exist_ok=True)
            for index, image in enumerate(prepared):
                image.save(out_dir / f"{mode}_{index + 1}_{paths[index].stem}.jpg")
    print("\nApp 的綜合分數 = 影像相似度 40% + 毛色／項圈／剪耳／距離／時間 60%，綜合分數 ≥ 75% 才推播。")
    if args.save_crops:
        print(f"處理後的影像已存到 {out_dir}")


if __name__ == "__main__":
    main()
