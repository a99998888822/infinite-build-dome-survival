"""Summarise paired A/B draw-call census runs.

Each run hides one visual category on even frames and shows it on odd frames,
inside the same deterministic fixed-step fixture. The comparison pairs frame i
(hidden) with frame i+1 (shown), so run-to-run drift cancels instead of being
mistaken for a category's cost. A run whose category has no items (ui) measures
the method's own noise floor.
"""
import json
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REPORTS = ROOT / "artifacts" / "performance"
SKIP_FRAMES = 60
CONTROL = "ui"


def load(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    return data if data.get("probe") == "draw_call_census" else None


def percentiles(values, fraction):
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(len(ordered) * fraction))]


def analyse(data):
    draws = data["frame_draws"]
    hidden = data["frame_hidden"]
    wall = data.get("frame_wall_ms", [])
    frames = range(SKIP_FRAMES, len(draws))
    shown_values = [draws[i] for i in frames if hidden[i] == 0]
    hidden_values = [draws[i] for i in frames if hidden[i] == 1]
    paired = []
    paired_wall = []
    for i in frames:
        if hidden[i] == 1 and i + 1 < len(draws):
            paired.append(draws[i + 1] - draws[i])
            if len(wall) == len(draws):
                paired_wall.append(wall[i + 1] - wall[i])
    return {
        "shown_mean": statistics.fmean(shown_values) if shown_values else 0.0,
        "hidden_mean": statistics.fmean(hidden_values) if hidden_values else 0.0,
        "saved_mean": statistics.fmean(paired) if paired else 0.0,
        "saved_p50": percentiles(paired, 0.5) if paired else 0,
        "saved_p95": percentiles(paired, 0.95) if paired else 0,
        "saved_sd": statistics.pstdev(paired) if len(paired) > 1 else 0.0,
        "saved_se": (statistics.pstdev(paired) / len(paired) ** 0.5) if len(paired) > 1 else 0.0,
        "wall_ms": statistics.fmean(paired_wall) if paired_wall else 0.0,
        "wall_ms_se": (statistics.pstdev(paired_wall) / len(paired_wall) ** 0.5) if len(paired_wall) > 1 else 0.0,
        "pairs": len(paired),
    }


def main():
    runs = {}
    for path in sorted(REPORTS.glob("census_*.json")):
        data = load(path)
        if data is None:
            continue
        runs[path.stem.removeprefix("census_")] = data
    baseline = runs.get("none")
    if baseline is None:
        raise SystemExit("missing baseline census_none.json")

    base_stats = analyse(baseline)
    noise = analyse(runs[CONTROL]) if CONTROL in runs else None
    noise_floor = abs(noise["saved_mean"]) if noise else 0.0
    threshold = 2.0 * max(noise["saved_se"] if noise else 0.0, 1.0)

    rows = []
    for name, data in runs.items():
        if name == "none":
            continue
        stats = analyse(data)
        census = data["census"].get(name, {})
        frozen = data.get("frozen", {})
        rows.append({
            "category": name,
            "saved_mean": stats["saved_mean"],
            "saved_p95": stats["saved_p95"],
            "saved_sd": stats["saved_sd"],
            "saved_se": stats["saved_se"],
            "items": census.get("items_max", 0),
            "textures": len(census.get("textures", {})),
            "classes": census.get("classes", {}),
            "per_item": stats["saved_mean"] / max(1, census.get("items_max", 1)),
            "frozen_draws": frozen.get("draws_saved", 0.0),
            "wall_ms": frozen.get("wall_saved_ms", 0.0),
            "us_per_draw": (frozen.get("wall_saved_ms", 0.0) * 1000.0 / frozen.get("draws_saved", 0.0))
            if frozen.get("draws_saved", 0.0) else 0.0,
            "confidence": "noise" if abs(stats["saved_mean"]) <= threshold else "signal",
        })
    rows.sort(key=lambda row: row["saved_mean"], reverse=True)

    total = base_stats["shown_mean"]
    attributed = sum(max(0.0, row["saved_mean"]) for row in rows if row["confidence"] == "signal")

    lines = ["# draw call 归因普查（七武器压力场景）", ""]
    lines.append(f"- 基线：**{total:.1f} draws/帧**（固定步、静态 48 敌人、种子 {baseline['seed']}、"
                 f"{len(baseline['frame_draws']) - SKIP_FRAMES} 帧有效样本）")
    lines.append(f"- 方法：同一运行内偶数帧隐藏、奇数帧显示，配对求和；空类别 `{CONTROL}` 作噪声底噪")
    lines.append(f"- 噪声底噪：{noise_floor:.2f} draws，判读阈值为 2×标准差误（{threshold:.2f}），低于阈值标记 noise")
    lines.append(f"- 可信类别合计：**{attributed:.1f} draws/帧，占 {attributed / max(total, 0.001) * 100.0:.0f}%**")
    lines.append("")
    lines.append("| 类别 | 每帧省下 draws | 冻结帧省下 ms | µs/draw | 标准误 | p95 draws | 判读 | 绘制项 | 每项 draws |")
    lines.append("|---|---:|---:|---:|---:|---:|---|---:|---:|")
    for row in rows:
        lines.append("| {category} | {saved_mean:.1f} | {wall_ms:.2f} | {us_per_draw:.1f} | {saved_se:.1f} | "
                     "{saved_p95:.0f} | {confidence} | {items} | {per_item:.2f} |".format(**row))
    lines.append("")
    lines.append("## 构成")
    for row in rows:
        if row["items"] == 0:
            continue
        breakdown = ", ".join(f"{name} {count}" for name, count in
                              sorted(row["classes"].items(), key=lambda item: -item[1])[:6])
        lines.append(f"- **{row['category']}**：{row['items']} 个绘制项（{breakdown}），"
                     f"每帧 {row['saved_mean']:.1f} draws（每项 {row['per_item']:.2f}）")

    text = "\n".join(lines)
    (REPORTS / "draw_call_census_summary.md").write_text(text, encoding="utf-8")
    (REPORTS / "draw_call_census_summary.json").write_text(json.dumps({
        "baseline_draws_mean": total, "noise_floor": noise_floor, "threshold": threshold,
        "attributed_draws": attributed, "categories": rows,
    }, indent=2), encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
