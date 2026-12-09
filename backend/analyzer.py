import json
import os
import re
import subprocess
import wave
from dataclasses import dataclass, asdict
from typing import Dict, List, Tuple

import numpy as np


@dataclass
class ClipSlot:
    index: int
    start: float
    end: float
    duration: float
    source: str  # "visual", "beat", "visual+beat", "end"
    transition: str = "cut"  # "cut", "dissolve", "flash", "dip_black"
    effect: str = "none"  # "none", "zoom_in", "beat_pulse"


@dataclass
class AnalysisResult:
    title: str
    duration: float
    fps: float
    width: int
    height: int
    aspect_ratio: str
    color_grade: str
    color_adjust: Dict[str, float]
    clip_count: int
    slots: List[ClipSlot]
    beat_timestamps: List[float]
    visual_cuts: List[float]


def _run(cmd: List[str]) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def probe_video(video_path: str) -> Tuple[float, float, int, int]:
    cmd = [
        "ffprobe",
        "-v", "quiet",
        "-print_format", "json",
        "-show_format",
        "-show_streams",
        video_path,
    ]
    res = _run(cmd)
    if res.returncode != 0:
        raise RuntimeError(f"ffprobe failed: {res.stderr.strip()}")
    data = json.loads(res.stdout)
    duration = float(data.get("format", {}).get("duration", 0.0) or 0.0)
    fps = 30.0
    width = 1080
    height = 1920
    for stream in data.get("streams", []):
        if stream.get("codec_type") == "video":
            width = int(stream.get("width", 1080) or 1080)
            height = int(stream.get("height", 1920) or 1920)
            rate_str = stream.get("r_frame_rate", "30/1")
            if "/" in rate_str:
                num, den = rate_str.split("/", 1)
                if float(den) > 0:
                    fps = round(float(num) / float(den), 2)
            break
    return duration, fps, width, height


def infer_aspect_ratio(width: int, height: int) -> str:
    if width <= 0 or height <= 0:
        return "9:16"
    ratio = width / float(height)
    candidates = {
        "9:16": 9.0 / 16.0,
        "4:5": 4.0 / 5.0,
        "1:1": 1.0,
        "16:9": 16.0 / 9.0,
    }
    return min(candidates.keys(), key=lambda k: abs(candidates[k] - ratio))


def analyze_color_profile(video_path: str) -> Tuple[str, Dict[str, float]]:
    """Sample frames at 1fps (32x32 RGB) to estimate color grade & adjustments."""
    cmd = [
        "ffmpeg",
        "-hide_banner",
        "-loglevel", "error",
        "-i", video_path,
        "-vf", "fps=1,scale=32:32",
        "-f", "rawvideo",
        "-pix_fmt", "rgb24",
        "-",
    ]
    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    raw = res.stdout
    frame_bytes = 32 * 32 * 3
    if res.returncode != 0 or len(raw) < frame_bytes:
        return "original", {"exposure": 0.0, "contrast": 1.0, "saturation": 1.0, "warmth": 0.0}

    n_frames = min(15, len(raw) // frame_bytes)
    arr = np.frombuffer(raw[: n_frames * frame_bytes], dtype=np.uint8).reshape(n_frames, 32, 32, 3).astype(np.float32) / 255.0

    r = arr[..., 0]
    g = arr[..., 1]
    b = arr[..., 2]
    luma = 0.299 * r + 0.587 * g + 0.114 * b
    mean_luma = float(np.mean(luma))
    luma_std = float(np.std(luma))
    max_c = np.max(arr, axis=-1)
    min_c = np.min(arr, axis=-1)
    sat = float(np.mean((max_c - min_c) / np.maximum(max_c, 1e-4)))
    warmth_raw = float(np.mean(r - b))  # positive = warm/golden, negative = cool

    # Classify into a wedding/reel color grade preset
    if sat < 0.12:
        preset = "bw_classic"
    elif warmth_raw > 0.08 and mean_luma >= 0.42:
        preset = "shaadi_gold"
    elif luma_std > 0.24 and mean_luma < 0.40:
        preset = "moody_cinema"
    elif sat > 0.38:
        preset = "sangeet_vibrant"
    elif mean_luma > 0.58 and luma_std < 0.20:
        preset = "pastel_dream"
    else:
        preset = "royal_film"

    adjust = {
        "exposure": round(float(np.clip((mean_luma - 0.50) * 0.4, -0.5, 0.5)), 2),
        "contrast": round(float(np.clip(0.85 + luma_std * 0.9, 0.8, 1.35)), 2),
        "saturation": round(float(np.clip(0.75 + sat * 1.1, 0.0, 1.5)), 2),
        "warmth": round(float(np.clip(warmth_raw * 1.5, -0.4, 0.4)), 2),
    }
    return preset, adjust


def detect_visual_cuts(video_path: str, threshold: float = 0.30) -> List[float]:
    cmd = [
        "ffmpeg",
        "-hide_banner",
        "-i", video_path,
        "-filter:v", f"select='gt(scene,{threshold})',showinfo",
        "-f", "null",
        "-",
    ]
    res = _run(cmd)
    times: List[float] = []
    for match in re.finditer(r"pts_time:([0-9]+(?:\.[0-9]+)?)", res.stderr):
        t = round(float(match.group(1)), 3)
        if t > 0.15:
            times.append(t)
    return sorted(set(times))


def detect_audio_beats(video_path: str, tmp_wav: str) -> List[float]:
    cmd = [
        "ffmpeg",
        "-y",
        "-hide_banner",
        "-loglevel", "error",
        "-i", video_path,
        "-vn",
        "-ac", "1",
        "-ar", "16000",
        "-f", "wav",
        tmp_wav,
    ]
    res = _run(cmd)
    if res.returncode != 0 or not os.path.exists(tmp_wav):
        return []

    with wave.open(tmp_wav, "rb") as wf:
        n_frames = wf.getnframes()
        sample_rate = wf.getframerate()
        raw = wf.readframes(n_frames)

    if not raw or n_frames == 0:
        return []

    samples = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    hop_ms = 20
    hop = int(sample_rate * hop_ms / 1000)
    if hop <= 0 or len(samples) < hop * 4:
        return []

    n_windows = len(samples) // hop
    trimmed = samples[: n_windows * hop].reshape(n_windows, hop)
    energy = np.sqrt(np.mean(trimmed ** 2, axis=1) + 1e-10)

    flux = np.maximum(0.0, np.diff(energy, prepend=energy[0]))
    if np.max(flux) <= 1e-6:
        return []

    win = 15
    kernel = np.ones(win) / win
    local_mean = np.convolve(flux, kernel, mode="same")
    threshold = local_mean + 1.35 * np.std(flux)

    min_gap_frames = int(0.32 / (hop_ms / 1000.0))
    beats: List[float] = []
    last_idx = -min_gap_frames

    for i in range(1, len(flux) - 1):
        if (
            flux[i] > threshold[i]
            and flux[i] >= flux[i - 1]
            and flux[i] >= flux[i + 1]
            and (i - last_idx) >= min_gap_frames
        ):
            t = round(i * (hop_ms / 1000.0), 3)
            if t > 0.2:
                beats.append(t)
                last_idx = i

    return beats


def build_slots(
    duration: float,
    visual_cuts: List[float],
    beats: List[float],
    mode: str = "hybrid",
    min_slot_duration: float = 0.30,
) -> List[ClipSlot]:
    if duration <= 0:
        return []

    cut_points: List[Tuple[float, str]] = []

    if mode == "visual":
        cut_points = [(t, "visual") for t in visual_cuts if 0.2 < t < duration - 0.2]
    elif mode == "beats":
        cut_points = [(t, "beat") for t in beats if 0.2 < t < duration - 0.2]
    else:
        for vc in visual_cuts:
            if not (0.2 < vc < duration - 0.2):
                continue
            nearest_beat = None
            best_dist = 0.14
            for b in beats:
                d = abs(b - vc)
                if d <= best_dist:
                    best_dist = d
                    nearest_beat = b
            if nearest_beat is not None:
                cut_points.append((nearest_beat, "visual+beat"))
            else:
                cut_points.append((vc, "visual"))

        if not cut_points and beats:
            cut_points = [(b, "beat") for b in beats if 0.2 < b < duration - 0.2]

    cut_points.sort(key=lambda x: x[0])

    filtered: List[Tuple[float, str]] = []
    prev_t = 0.0
    for t, src in cut_points:
        if t - prev_t >= min_slot_duration and (duration - t) >= min_slot_duration:
            filtered.append((t, src))
            prev_t = t

    slots: List[ClipSlot] = []
    start = 0.0
    for idx, (end_t, src) in enumerate(filtered, start=1):
        dur = round(end_t - start, 2)
        transition = "flash" if src == "visual+beat" and dur < 1.0 else ("dissolve" if dur > 2.2 else "cut")
        effect = "beat_pulse" if src == "visual+beat" and dur < 1.1 else ("zoom_in" if dur >= 1.8 else "none")
        slots.append(
            ClipSlot(
                index=idx,
                start=round(start, 2),
                end=round(end_t, 2),
                duration=dur,
                source=src,
                transition=transition,
                effect=effect,
            )
        )
        start = end_t

    tail_dur = round(duration - start, 2)
    slots.append(
        ClipSlot(
            index=len(slots) + 1,
            start=round(start, 2),
            end=round(duration, 2),
            duration=tail_dur,
            source="end",
            transition="cut",
            effect="zoom_in" if tail_dur >= 1.8 else "none",
        )
    )
    return slots


def analyze_video(
    video_path: str,
    title: str = "Reference Reel",
    mode: str = "hybrid",
    scene_threshold: float = 0.30,
) -> dict:
    duration, fps, width, height = probe_video(video_path)
    aspect_ratio = infer_aspect_ratio(width, height)
    color_grade, color_adjust = analyze_color_profile(video_path)
    visual_cuts = detect_visual_cuts(video_path, threshold=scene_threshold)
    tmp_wav = video_path + ".analysis.wav"
    try:
        beats = detect_audio_beats(video_path, tmp_wav)
    finally:
        if os.path.exists(tmp_wav):
            os.remove(tmp_wav)

    slots = build_slots(duration, visual_cuts, beats, mode=mode)
    result = AnalysisResult(
        title=title,
        duration=round(duration, 2),
        fps=fps,
        width=width,
        height=height,
        aspect_ratio=aspect_ratio,
        color_grade=color_grade,
        color_adjust=color_adjust,
        clip_count=len(slots),
        slots=slots,
        beat_timestamps=beats,
        visual_cuts=visual_cuts,
    )
    return asdict(result)
