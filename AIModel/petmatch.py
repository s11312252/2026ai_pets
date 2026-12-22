"""
寵物照片比對核心：YOLOv8 偵測／裁切 → 特徵向量 → 餘弦相似度

流程（對應第 7 次會議的做法）：
  1. 只偵測貓（COCO 類別 15）與狗（16），取信心度最高的一隻
       裁切：YOLOv8n 的方框
       去背：YOLOv8n-seg 的方框與分割遮罩（App 用的就是這個，見 export_coreml.py）
  2. 依 mode 處理影像
       full ：不處理，整張照片（對照組）
       crop ：裁切到寵物的方框（外擴 8%）
       mask ：用分割遮罩把背景塗成灰色後再裁切（真正的「去背」）
  3. 用 backbone 把影像轉成特徵向量並正規化
       resnet50：ResNet50 ImageNet V2、拿掉分類層（團隊選定，App 裡用的就是這個，見 export_coreml.py）
       clip    ：OpenCLIP ViT-B/32（簡報原本規劃的 CLIP）
       dinov2  ：DINOv2 ViT-S/14（擅長分辨「同一隻」這種細微差異）
  4. 兩張照片的相似度 = 兩個向量的餘弦相似度（-1 ~ 1，通常落在 0 ~ 1）
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent
WEIGHTS = ROOT / "weights"
WEIGHTS.mkdir(exist_ok=True)
# 所有下載的模型權重都放在 AIModel 資料夾裡，刪掉資料夾就清乾淨
os.environ.setdefault("HF_HOME", str(WEIGHTS / "huggingface"))
os.environ.setdefault("YOLO_CONFIG_DIR", str(WEIGHTS / "ultralytics"))
# Hugging Face 新的 xet 傳輸在這台 Mac 會卡住不動，改用一般 HTTP 下載
os.environ.setdefault("HF_HUB_DISABLE_XET", "1")
os.environ.setdefault("TORCH_HOME", str(WEIGHTS / "torch"))

import cv2  # noqa: E402
import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn.functional as F  # noqa: E402
from PIL import Image, ImageOps  # noqa: E402
from torchvision.transforms import functional as TF  # noqa: E402

try:  # iPhone 的 HEIC 照片
    from pillow_heif import register_heif_opener

    register_heif_opener()
except ImportError:
    pass

PET_CLASSES = {15: "貓", 16: "狗"}
MODES = ("full", "crop", "mask")
BACKBONES = ("resnet50", "clip", "dinov2")
YOLO_DETECTOR = "yolov8n.pt"  # 「裁切」用的偵測模型
YOLO_SEGMENTER = "yolov8n-seg.pt"  # 「去背」用的分割模型（App 的 YOLOv8nSeg.mlpackage 由它轉換）
IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".heic", ".heif", ".webp", ".bmp"}
BACKGROUND_GRAY = (124, 116, 104)  # ImageNet 平均色，去背後的背景


IMAGENET_MEAN = (0.485, 0.456, 0.406)
IMAGENET_STD = (0.229, 0.224, 0.225)


class PetEmbedder(torch.nn.Module):
    """ResNet50（ImageNet V2，去掉分類層 fc）+ ImageNet 正規化 + L2 正規化，輸出 2048 維。
    輸入是 0~1 的 RGB。export_coreml.py 也用同一個類別轉成 App 的 Core ML 模型。"""

    def __init__(self) -> None:
        super().__init__()
        import torchvision

        model = torchvision.models.resnet50(weights=torchvision.models.ResNet50_Weights.IMAGENET1K_V2)
        model.fc = torch.nn.Identity()
        self.backbone = model.eval()
        self.register_buffer("mean", torch.tensor(IMAGENET_MEAN).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor(IMAGENET_STD).view(1, 3, 1, 1))

    def forward(self, image: torch.Tensor) -> torch.Tensor:
        features = self.backbone((image - self.mean) / self.std)
        return F.normalize(features, dim=1)


def center_crop_224(image: Image.Image) -> Image.Image:
    """和 App 相同的前處理：短邊縮到 224，再取中間 224×224（等於 iOS Vision 的 centerCrop）"""
    image = TF.resize(image, 224, interpolation=TF.InterpolationMode.BILINEAR, antialias=True)
    return TF.center_crop(image, 224)


def pick_device() -> str:
    if torch.backends.mps.is_available():
        return "mps"
    if torch.cuda.is_available():
        return "cuda"
    return "cpu"


def load_image(path: str | Path) -> Image.Image:
    """讀圖並依 EXIF 轉正（手機直拍照片常常是橫的）"""
    image = Image.open(path)
    return ImageOps.exif_transpose(image).convert("RGB")


@dataclass
class Detection:
    species: str | None  # "貓"、"狗"，沒偵測到為 None
    confidence: float
    box: tuple[int, int, int, int] | None  # 偵測模型的方框 x1, y1, x2, y2（原圖座標）
    mask: np.ndarray | None  # 分割模型的遮罩，與原圖同尺寸的 0/1
    seg_box: tuple[int, int, int, int] | None = None  # 分割模型的方框（與遮罩同一隻）


class PetMatcher:
    def __init__(self, backbone: str = "resnet50", device: str | None = None):
        if backbone not in BACKBONES:
            raise ValueError(f"backbone 必須是 {BACKBONES}")
        self.device = device or pick_device()
        self.backbone = backbone

        from ultralytics import YOLO

        self.detector = YOLO(str(WEIGHTS / YOLO_DETECTOR))  # 「裁切」的方框
        self.segmenter = YOLO(str(WEIGHTS / YOLO_SEGMENTER))  # 「去背」的方框與遮罩（與 App 相同）

        if backbone == "resnet50":
            self.model = PetEmbedder().to(self.device)
            self.preprocess = lambda image: TF.to_tensor(center_crop_224(image))
            self._encode = self.model
        elif backbone == "clip":
            import open_clip

            self.model, _, self.preprocess = open_clip.create_model_and_transforms(
                "ViT-B-32", pretrained="laion2b_s34b_b79k", device=self.device
            )
            self._encode = self.model.encode_image
        else:
            import timm

            self.model = timm.create_model("vit_small_patch14_dinov2.lvd142m", pretrained=True, num_classes=0)
            self.model = self.model.to(self.device)
            config = timm.data.resolve_data_config({}, model=self.model)
            self.preprocess = timm.data.create_transform(**config)
            self._encode = self.model
        self.model.eval()

    # ---------- 1. 偵測 ----------
    def detect(self, image: Image.Image, min_confidence: float = 0.25) -> Detection:
        # YOLO 的 MPS 推論偶爾不穩，偵測固定用 CPU（模型很小，速度沒差）
        options = dict(classes=list(PET_CLASSES), conf=min_confidence, verbose=False, device="cpu")
        species, confidence, box = None, 0.0, None
        result = self.detector.predict(image, **options)[0]
        if result.boxes is not None and len(result.boxes) > 0:
            best = int(result.boxes.conf.argmax())
            box = tuple(int(v) for v in result.boxes.xyxy[best].tolist())
            species = PET_CLASSES[int(result.boxes.cls[best])]
            confidence = float(result.boxes.conf[best])

        mask, seg_box = None, None
        segmented = self.segmenter.predict(image, **options)[0]
        if segmented.masks is not None and len(segmented.boxes) > 0:
            best = int(segmented.boxes.conf.argmax())
            seg_box = tuple(int(v) for v in segmented.boxes.xyxy[best].tolist())
            if species is None:  # 偵測模型沒找到、分割模型有找到
                species = PET_CLASSES[int(segmented.boxes.cls[best])]
                confidence = float(segmented.boxes.conf[best])
            polygon = segmented.masks.xy[best]
            if len(polygon) >= 3:
                mask = np.zeros((image.height, image.width), dtype=np.uint8)
                cv2.fillPoly(mask, [polygon.astype(np.int32)], 1)
        return Detection(species, confidence, box, mask, seg_box)

    # ---------- 2. 前處理 ----------
    @staticmethod
    def prepare(image: Image.Image, detection: Detection, mode: str) -> Image.Image:
        array = np.asarray(image).copy()
        if mode == "mask" and detection.mask is not None and detection.seg_box is not None:
            array[detection.mask == 0] = BACKGROUND_GRAY  # 去背：遮罩外塗灰，再裁切到分割模型的方框
            box = detection.seg_box
        elif mode == "full" or detection.box is None:
            return image
        else:
            box = detection.box
        x1, y1, x2, y2 = box
        pad_x, pad_y = int((x2 - x1) * 0.08), int((y2 - y1) * 0.08)
        x1, y1 = max(0, x1 - pad_x), max(0, y1 - pad_y)
        x2, y2 = min(image.width, x2 + pad_x), min(image.height, y2 + pad_y)
        return Image.fromarray(array[y1:y2, x1:x2])

    # ---------- 3. 特徵向量 ----------
    @torch.no_grad()
    def embed(self, image: Image.Image) -> torch.Tensor:
        tensor = self.preprocess(image).unsqueeze(0).to(self.device)
        features = self._encode(tensor)
        return F.normalize(features.float(), dim=-1).squeeze(0).cpu()

    def analyze(self, path: str | Path, mode: str = "mask") -> tuple[Detection, torch.Tensor, Image.Image]:
        image = load_image(path)
        detection = self.detect(image)
        prepared = self.prepare(image, detection, mode)
        return detection, self.embed(prepared), prepared


def cosine(a: torch.Tensor, b: torch.Tensor) -> float:
    """兩個已正規化向量的餘弦相似度"""
    return float(torch.dot(a, b))


def list_images(folder: Path) -> list[Path]:
    return sorted(p for p in folder.iterdir() if p.suffix.lower() in IMAGE_SUFFIXES and not p.name.startswith("."))
