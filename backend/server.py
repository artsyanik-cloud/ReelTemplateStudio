import os
import shutil
import subprocess
import tempfile
import uuid
from typing import Optional

from fastapi import BackgroundTasks, FastAPI, File, Form, HTTPException, Query, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from pydantic import BaseModel

from analyzer import analyze_video

app = FastAPI(title="ReelTemplateStudio Backend", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


class AnalyzeRequest(BaseModel):
    url: str
    mode: str = "hybrid"  # "hybrid" | "visual" | "beats"
    scene_threshold: float = 0.30


def _download_media(url: str, out_dir: str, audio_only: bool = False) -> tuple[str, str]:
    """Download video or audio from Instagram/YouTube using yt-dlp."""
    template = os.path.join(out_dir, "%(id)s.%(ext)s")
    cmd = [
        "yt-dlp",
        "--no-playlist",
        "--restrict-filenames",
        "--print", "after_move:filepath",
        "--print", "title",
    ]
    if audio_only:
        cmd += [
            "-f", "bestaudio/best",
            "-x",
            "--audio-format", "m4a",
            "--audio-quality", "192K",
        ]
    else:
        cmd += [
            "-f", "bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/best",
            "--merge-output-format", "mp4",
        ]
    cmd += ["-o", template, url]

    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=120)
    if res.returncode != 0:
        raise HTTPException(
            status_code=400,
            detail=f"Failed to fetch media from URL: {res.stderr.strip()[:400]}",
        )

    lines = [line.strip() for line in res.stdout.splitlines() if line.strip()]
    if not lines:
        raise HTTPException(status_code=500, detail="yt-dlp did not return a file path.")

    # yt-dlp prints title first (before download/move) or filepath last
    filepath = lines[-1]
    title = lines[0] if len(lines) > 1 else "Reference Reel"
    if not os.path.exists(filepath):
        # Fallback: pick first media file in out_dir
        files = [os.path.join(out_dir, f) for f in os.listdir(out_dir)]
        if not files:
            raise HTTPException(status_code=500, detail="Downloaded file not found on server.")
        filepath = files[0]
    return filepath, title


@app.get("/health")
def health():
    return {"status": "ok", "service": "reel-template-studio"}


@app.post("/analyze")
def analyze_url(req: AnalyzeRequest):
    tmp_dir = tempfile.mkdtemp(prefix="reel_analyze_")
    try:
        video_path, title = _download_media(req.url, tmp_dir, audio_only=False)
        result = analyze_video(
            video_path,
            title=title,
            mode=req.mode,
            scene_threshold=req.scene_threshold,
        )
        result["source_url"] = req.url
        return result
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


@app.post("/analyze-upload")
async def analyze_upload(
    file: UploadFile = File(...),
    mode: str = Form("hybrid"),
    scene_threshold: float = Form(0.30),
):
    tmp_dir = tempfile.mkdtemp(prefix="reel_upload_")
    try:
        ext = os.path.splitext(file.filename or "video.mp4")[1] or ".mp4"
        dest = os.path.join(tmp_dir, f"{uuid.uuid4().hex}{ext}")
        with open(dest, "wb") as f:
            while chunk := await file.read(1024 * 1024):
                f.write(chunk)
        result = analyze_video(
            dest,
            title=file.filename or "Uploaded Reference",
            mode=mode,
            scene_threshold=scene_threshold,
        )
        return result
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


@app.get("/audio")
def download_audio(
    background_tasks: BackgroundTasks,
    url: str = Query(..., description="Instagram or YouTube URL"),
):
    tmp_dir = tempfile.mkdtemp(prefix="reel_audio_")
    try:
        audio_path, title = _download_media(url, tmp_dir, audio_only=True)
        # Ensure .m4a for native iOS AVFoundation compatibility
        if not audio_path.lower().endswith(".m4a"):
            m4a_path = os.path.join(tmp_dir, "audio.m4a")
            subprocess.run(
                ["ffmpeg", "-y", "-i", audio_path, "-vn", "-c:a", "aac", "-b:a", "192k", m4a_path],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=True,
            )
            audio_path = m4a_path

        safe_name = "".join(c for c in title if c.isalnum() or c in " _-").strip() or "reel_audio"
        background_tasks.add_task(shutil.rmtree, tmp_dir, True)
        return FileResponse(
            path=audio_path,
            media_type="audio/mp4",
            filename=f"{safe_name}.m4a",
        )
    except Exception:
        shutil.rmtree(tmp_dir, ignore_errors=True)
        raise
