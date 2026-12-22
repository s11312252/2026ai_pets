"""
辨識率測試報告：比較「整張照片／裁切／去背」× 「CLIP／DINOv2」哪個組合最能分辨同一隻寵物

照片放法（一隻寵物一個資料夾，每隻至少 2 張、建議 3~5 張不同角度／地點）：
    photos/
      咪咪/  1.jpg 2.jpg 3.heic
      小黃/  a.jpg b.jpg
      ...

用法：
    .venv/bin/python evaluate.py                      # 預設讀 photos/，兩種模型都測
    .venv/bin/python evaluate.py --photos 我的照片 --backbones clip

輸出在 output/report_日期時間/：report.md（報告）、pairs.csv（每一對的分數）、
distributions.png（分數分布）、roc.png（ROC 曲線）
"""

from __future__ import annotations

import argparse
import csv
import itertools
from datetime import datetime
from pathlib import Path

import numpy as np

from petmatch import BACKBONES, MODES, PetMatcher, cosine, list_images, load_image

ROOT = Path(__file__).resolve().parent
APP_THRESHOLD = 0.75
MODE_NAMES = {"full": "整張照片", "crop": "YOLO 裁切", "mask": "YOLO 去背"}
BACKBONE_NAMES = {"resnet50": "ResNet50", "clip": "CLIP ViT-B/32", "dinov2": "DINOv2 ViT-S/14"}


# ---------------- 指標 ----------------

def auc(same: np.ndarray, diff: np.ndarray) -> float:
    """ROC 曲線下面積：隨機挑一對同隻、一對不同隻，同隻分數較高的機率"""
    if len(same) == 0 or len(diff) == 0:
        return float("nan")
    greater = (same[:, None] > diff[None, :]).sum()
    ties = (same[:, None] == diff[None, :]).sum()
    return float((greater + 0.5 * ties) / (len(same) * len(diff)))


def rates(same: np.ndarray, diff: np.ndarray, threshold: float) -> tuple[float, float]:
    """(同隻被判對的比例 TPR, 不同隻被誤判為同隻的比例 FPR)"""
    tpr = float((same >= threshold).mean()) if len(same) else float("nan")
    fpr = float((diff >= threshold).mean()) if len(diff) else float("nan")
    return tpr, fpr


def best_threshold(same: np.ndarray, diff: np.ndarray) -> tuple[float, float, float]:
    """找讓 TPR − FPR 最大的門檻（Youden's J）"""
    candidates = np.unique(np.concatenate([same, diff]))
    best = (float("nan"), 0.0, 1.0)
    best_j = -1.0
    for t in candidates:
        tpr, fpr = rates(same, diff, float(t))
        if tpr - fpr > best_j:
            best_j, best = tpr - fpr, (float(t), tpr, fpr)
    return best


def retrieval_accuracy(labels: list[str], matrix: np.ndarray, k: int) -> float:
    """以圖搜圖：拿每張照片去搜其他照片，前 k 名內有沒有同一隻（只算該寵物有 ≥2 張的照片）"""
    hits, total = 0, 0
    for i, label in enumerate(labels):
        if labels.count(label) < 2:
            continue
        scores = matrix[i].copy()
        scores[i] = -np.inf
        top = np.argsort(-scores)[:k]
        hits += any(labels[j] == label for j in top)
        total += 1
    return hits / total if total else float("nan")


# ---------------- 主程式 ----------------

def collect(photos: Path) -> list[tuple[str, Path]]:
    items = []
    for folder in sorted(p for p in photos.iterdir() if p.is_dir() and not p.name.startswith(".")):
        items += [(folder.name, image) for image in list_images(folder)]
    return items


def main() -> None:
    parser = argparse.ArgumentParser(description="產生寵物照片辨識率測試報告")
    parser.add_argument("--photos", default=str(ROOT / "photos"), help="照片資料夾（每隻寵物一個子資料夾）")
    parser.add_argument("--backbones", nargs="+", choices=BACKBONES, default=list(BACKBONES))
    args = parser.parse_args()

    photos = Path(args.photos)
    items = collect(photos)
    pets = sorted({label for label, _ in items})
    counts = {pet: sum(1 for label, _ in items if label == pet) for pet in pets}
    if len(pets) < 2 or not any(c >= 2 for c in counts.values()):
        raise SystemExit("至少需要 2 隻寵物，而且至少有 1 隻有 2 張以上的照片，才能比較「同一隻」與「不同隻」。")

    print(f"讀到 {len(pets)} 隻寵物、{len(items)} 張照片：" + "、".join(f"{p}×{counts[p]}" for p in pets))
    labels = [label for label, _ in items]
    images = [load_image(path) for _, path in items]

    out_dir = ROOT / "output" / f"report_{datetime.now():%Y%m%d_%H%M%S}"
    out_dir.mkdir(parents=True)

    results = {}  # (backbone, mode) -> dict
    detections = None
    pair_rows = []
    for backbone in args.backbones:
        print(f"\n載入 {BACKBONE_NAMES[backbone]} …")
        matcher = PetMatcher(backbone)
        if detections is None:
            print("YOLOv8 偵測中 …")
            detections = [matcher.detect(image) for image in images]
        for mode in MODES:
            vectors = [matcher.embed(matcher.prepare(img, det, mode)) for img, det in zip(images, detections)]
            matrix = np.array([[cosine(a, b) for b in vectors] for a in vectors])
            same, diff = [], []
            for i, j in itertools.combinations(range(len(items)), 2):
                is_same = labels[i] == labels[j]
                (same if is_same else diff).append(matrix[i, j])
                pair_rows.append([backbone, mode, items[i][1].relative_to(photos), items[j][1].relative_to(photos),
                                  "同一隻" if is_same else "不同隻", f"{matrix[i, j]:.4f}"])
            same, diff = np.array(same), np.array(diff)
            tpr, fpr = rates(same, diff, APP_THRESHOLD)
            results[(backbone, mode)] = {
                "same": same, "diff": diff, "auc": auc(same, diff), "tpr75": tpr, "fpr75": fpr,
                "best": best_threshold(same, diff),
                "top1": retrieval_accuracy(labels, matrix, 1), "top3": retrieval_accuracy(labels, matrix, 3),
            }
            print(f"  {MODE_NAMES[mode]:<8} 同隻平均 {same.mean():.2%}  不同隻平均 {diff.mean():.2%}  AUC {results[(backbone, mode)]['auc']:.3f}")

    with open(out_dir / "pairs.csv", "w", newline="", encoding="utf-8-sig") as f:
        writer = csv.writer(f)
        writer.writerow(["特徵模型", "前處理", "照片A", "照片B", "關係", "餘弦相似度"])
        writer.writerows(pair_rows)

    plot(results, args.backbones, out_dir)
    write_report(results, args.backbones, items, detections, counts, out_dir)
    print(f"\n報告已產生：{out_dir / 'report.md'}")


# ---------------- 圖表與報告 ----------------

def plot(results: dict, backbones: list[str], out_dir: Path) -> None:
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib import font_manager

    for font in ("/System/Library/Fonts/Supplemental/Arial Unicode.ttf", "/System/Library/Fonts/STHeiti Medium.ttc"):
        if Path(font).exists():
            font_manager.fontManager.addfont(font)
            plt.rcParams["font.family"] = font_manager.FontProperties(fname=font).get_name()
            break
    plt.rcParams["axes.unicode_minus"] = False

    fig, axes = plt.subplots(len(backbones), len(MODES), figsize=(4.2 * len(MODES), 3.2 * len(backbones)), squeeze=False)
    bins = np.linspace(-0.1, 1.0, 34)
    for r, backbone in enumerate(backbones):
        for c, mode in enumerate(MODES):
            res, ax = results[(backbone, mode)], axes[r][c]
            ax.hist(res["diff"], bins=bins, alpha=0.6, color="#9AA0A6", label="不同隻", density=True)
            ax.hist(res["same"], bins=bins, alpha=0.75, color="#E8743B", label="同一隻", density=True)
            ax.axvline(APP_THRESHOLD, color="#1F2A37", linestyle="--", linewidth=1, label="App 門檻 75%")
            ax.set_title(f"{BACKBONE_NAMES[backbone]}｜{MODE_NAMES[mode]}", fontsize=10)
            ax.set_xlabel("餘弦相似度")
            ax.set_yticks([])
            if r == 0 and c == 0:
                ax.legend(fontsize=8)
    fig.tight_layout()
    fig.savefig(out_dir / "distributions.png", dpi=160)
    plt.close(fig)

    fig, ax = plt.subplots(figsize=(5, 5))
    for backbone in backbones:
        for mode in MODES:
            res = results[(backbone, mode)]
            thresholds = np.unique(np.concatenate([res["same"], res["diff"], [-1.0, 2.0]]))[::-1]
            points = [rates(res["same"], res["diff"], t) for t in thresholds]
            ax.plot([p[1] for p in points], [p[0] for p in points],
                    label=f"{BACKBONE_NAMES[backbone]}｜{MODE_NAMES[mode]}（AUC {res['auc']:.2f}）")
    ax.plot([0, 1], [0, 1], color="#ccc", linestyle=":")
    ax.set_xlabel("誤判率（不同隻被當成同一隻）")
    ax.set_ylabel("命中率（同一隻被認出來）")
    ax.legend(fontsize=7, loc="lower right")
    fig.tight_layout()
    fig.savefig(out_dir / "roc.png", dpi=160)
    plt.close(fig)


def pct(value: float) -> str:
    return "—" if np.isnan(value) else f"{value:.1%}"


def write_report(results, backbones, items, detections, counts, out_dir: Path) -> None:
    n_same = len(results[(backbones[0], "full")]["same"])
    n_diff = len(results[(backbones[0], "full")]["diff"])
    missed = [str(path.relative_to(path.parent.parent)) for (_, path), det in zip(items, detections) if det.species is None]
    detected = len(items) - len(missed)

    best_key = max(results, key=lambda k: (np.nan_to_num(results[k]["auc"]), np.nan_to_num(results[k]["top1"])))
    lines = [
        "# 寵物照片辨識率測試報告",
        "",
        f"- 產生時間：{datetime.now():%Y-%m-%d %H:%M}",
        f"- 測試資料：{len(counts)} 隻寵物、{len(items)} 張照片（" + "、".join(f"{k} {v} 張" for k, v in counts.items()) + "）",
        f"- 比對組數：同一隻 {n_same} 對、不同隻 {n_diff} 對",
        f"- YOLOv8 偵測到貓狗：{detected}/{len(items)} 張（{detected / len(items):.0%}）",
        f"- App 推播門檻：{APP_THRESHOLD:.0%}",
        "",
        "## 結果總表",
        "",
        "| 特徵模型 | 前處理 | 同一隻平均 | 不同隻平均 | 75% 門檻命中率 | 75% 門檻誤判率 | 最佳門檻 | AUC | 以圖搜圖 Top-1 | Top-3 |",
        "|---|---|---|---|---|---|---|---|---|---|",
    ]
    for backbone in backbones:
        for mode in MODES:
            r = results[(backbone, mode)]
            t, t_tpr, t_fpr = r["best"]
            lines.append(
                f"| {BACKBONE_NAMES[backbone]} | {MODE_NAMES[mode]} | {pct(r['same'].mean())} | {pct(r['diff'].mean())} "
                f"| {pct(r['tpr75'])} | {pct(r['fpr75'])} | {t:.2f}（命中 {pct(t_tpr)}／誤判 {pct(t_fpr)}） "
                f"| {r['auc']:.3f} | {pct(r['top1'])} | {pct(r['top3'])} |"
            )
    b, m = best_key
    lines += [
        "",
        f"**表現最好的組合：{BACKBONE_NAMES[b]} + {MODE_NAMES[m]}**（AUC {results[best_key]['auc']:.3f}）",
        "",
        "## 怎麼看這張表",
        "",
        "- **同一隻平均 / 不同隻平均**：兩者差距越大越好。",
        "- **75% 門檻命中率**：同一隻寵物的照片對，相似度達到 75% 的比例（越高越好，代表不會漏通知飼主）。",
        "- **75% 門檻誤判率**：不同寵物的照片對，卻達到 75% 的比例（越低越好，代表不會亂通知）。",
        "- **最佳門檻**：讓「命中率 − 誤判率」最大的分數。若與 75% 差很多，App 的門檻應改用這個值。",
        "- **AUC**：0.5 等於亂猜，1.0 代表同一隻的分數永遠高於不同隻。",
        "- **以圖搜圖 Top-1 / Top-3**：拿一張照片去搜其他所有照片，排第 1 名（或前 3 名）就是同一隻的比例。這最接近 App 實際用法（路人照片去搜協尋文）。",
        "",
        "![分數分布](distributions.png)",
        "",
        "![ROC 曲線](roc.png)",
        "",
        "## 注意事項",
        "",
        f"- 樣本數少時結果波動很大；建議每種組合至少 10 隻寵物、每隻 3~5 張（目前 {len(counts)} 隻、{len(items)} 張）。",
        "- 同一隻的照片最好在不同時間、地點、角度拍攝，才接近路人實際拍到的情況。",
        "- 每一對的分數在 pairs.csv，可以用 Excel 開啟。",
    ]
    if missed:
        lines += ["", f"- YOLOv8 沒偵測到貓狗的照片（改用整張照片計算）：{'、'.join(missed)}"]
    (out_dir / "report.md").write_text("\n".join(lines), encoding="utf-8")


if __name__ == "__main__":
    main()
