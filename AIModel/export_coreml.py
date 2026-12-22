"""
把 YOLOv8n-seg 與 ResNet50 轉成 iOS 用的 Core ML 模型，放進 Xcode 專案

  YOLOv8nSeg.mlpackage   分割貓狗：輸出候選框、類別分數、遮罩係數與遮罩原型，App 用它「去背」
                         （遮罩外塗灰、再裁切到方框，與 Python 的 mask 模式相同）
  PetResNet50.mlpackage  輸入 224×224 圖片 → 輸出 2048 維、已正規化的特徵向量
                         （ResNet50 ImageNet V2 權重，拿掉最後的分類層 fc）
                         兩張照片的相似度 = 兩個向量的內積（餘弦相似度）

coremltools 的預測功能只支援 Python 3.13 以下，所以用另一個環境執行：
    .venv-coreml/bin/python export_coreml.py

轉完會用咪咪的兩張照片比對「PyTorch 原始模型」和「Core ML 模型」的輸出，確認轉換沒有失真。
"""

from __future__ import annotations

import os
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent
WEIGHTS = ROOT / "weights"
APP_MODELS = ROOT.parent / "PetFinder" / "AIModels"
os.environ.setdefault("YOLO_CONFIG_DIR", str(WEIGHTS / "ultralytics"))
os.environ.setdefault("TORCH_HOME", str(WEIGHTS / "torch"))

import coremltools as ct  # noqa: E402
import numpy as np  # noqa: E402
import torch  # noqa: E402

from petmatch import YOLO_SEGMENTER, PetEmbedder, PetMatcher, center_crop_224, load_image  # noqa: E402  與 Mac 上的比對程式共用同一個模型定義

def export_yolo() -> Path:
    from ultralytics import YOLO

    print("① 轉換 YOLOv8n-seg（分割，去背用）…", flush=True)
    exported = Path(YOLO(str(WEIGHTS / YOLO_SEGMENTER)).export(format="coreml", imgsz=640))
    for old in APP_MODELS.glob("YOLO*.mlpackage"):  # 換模型時移除舊的
        shutil.rmtree(old)
    target = APP_MODELS / "YOLOv8nSeg.mlpackage"
    shutil.move(str(exported), target)
    return target


def export_resnet() -> tuple[Path, PetEmbedder]:
    print("② 轉換 ResNet50（特徵向量）…", flush=True)
    embedder = PetEmbedder().eval()
    traced = torch.jit.trace(embedder, torch.rand(1, 3, 224, 224))
    mlmodel = ct.convert(
        traced,
        inputs=[ct.ImageType(name="image", shape=(1, 3, 224, 224), scale=1 / 255.0, color_layout=ct.colorlayout.RGB)],
        outputs=[ct.TensorType(name="embedding")],
        minimum_deployment_target=ct.target.iOS17,
        compute_precision=ct.precision.FLOAT16,
    )
    mlmodel.short_description = "ResNet50（ImageNet V2，去掉 fc）寵物外觀特徵向量，2048 維、已 L2 正規化"
    mlmodel.input_description["image"] = "224×224 RGB 圖片（先用 YOLOv8 裁切出寵物）"
    mlmodel.output_description["embedding"] = "2048 維特徵向量，兩張照片的內積 = 餘弦相似度"
    target = APP_MODELS / "PetResNet50.mlpackage"
    shutil.rmtree(target, ignore_errors=True)
    mlmodel.save(str(target))
    return target, embedder


def verify(resnet_path: Path) -> None:
    print("③ 驗證：PyTorch vs Core ML（咪咪坐著 / 趴著，YOLO 去背）", flush=True)
    photos = [ROOT / "photos" / "咪咪" / name for name in ("坐著.jpg", "趴著.jpg")]
    if not all(p.exists() for p in photos):
        print("   找不到 photos/咪咪/坐著.jpg、趴著.jpg，略過驗證")
        return
    matcher = PetMatcher("resnet50", device="cpu")
    mlmodel = ct.models.MLModel(str(resnet_path))
    torch_vectors, coreml_vectors = [], []
    for path in photos:
        image = load_image(path)
        subject = matcher.prepare(image, matcher.detect(image), "mask")
        torch_vectors.append(matcher.embed(subject).numpy())
        coreml_vectors.append(np.asarray(mlmodel.predict({"image": center_crop_224(subject)})["embedding"]).reshape(-1))
        agreement = float(np.dot(torch_vectors[-1], coreml_vectors[-1]))
        print(f"   {path.name}：Core ML 與 PyTorch 向量一致度 {agreement:.4f}（1.0000 = 完全相同）")
    print(f"   兩張照片相似度  PyTorch {float(np.dot(*torch_vectors)):.2%}　Core ML {float(np.dot(*coreml_vectors)):.2%}")


if __name__ == "__main__":
    APP_MODELS.mkdir(parents=True, exist_ok=True)
    yolo = export_yolo()
    resnet, _ = export_resnet()
    verify(resnet)
    for path in (yolo, resnet):
        size = sum(f.stat().st_size for f in path.rglob("*") if f.is_file()) / 1e6
        print(f"已放進 App：{path.relative_to(ROOT.parent)}（{size:.1f} MB）")
