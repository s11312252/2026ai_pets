"""
第一次使用前先下載所有模型權重（約 700 MB，存在 weights/ 資料夾）

用法：
    .venv/bin/python download_weights.py
"""

from petmatch import BACKBONES, PetMatcher

if __name__ == "__main__":
    for backbone in BACKBONES:
        print(f"下載／載入 {backbone} …", flush=True)
        PetMatcher(backbone)
    print("全部模型都準備好了", flush=True)
