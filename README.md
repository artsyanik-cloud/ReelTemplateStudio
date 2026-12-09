# ReelTemplateStudio

An iOS Reel template app (VN-style) + free-tier Python analysis & audio server.

## Features
- **Reference Video / Link Analysis**: Paste an Instagram Reel or YouTube link (via the Python server) or pick a local video on-device to detect visual scene cuts and audio beats.
- **VN-Style Clip Slot Breakdown**: Shows exact clip count, total duration, proportional timeline bar, and individual slot lengths (e.g. `1.40s`, `0.85s`, `2.10s`).
- **Save & Reuse Templates**: Save any analyzed or customized template locally for future reels.
- **Manual Project Editor**:
  - Pick phone footage per slot or quick-fill multiple clips from Photos.
  - Scrub each clip's **Trim Start** offset, adjust slot lengths, split/add/delete slots, and toggle clip audio.
  - **Audio Source Prompt**: Use audio from the same reference video, paste any Instagram/YouTube link, pick a local file, or keep original clip audio.
  - **Live 9:16 Preview & Export**: Renders `1080x1920` MP4 and saves directly to your iPhone Photos library.

---

## 1. Build & Download the `.ipa` via GitHub Actions
1. Create a new GitHub repository and push this folder:
   ```bash
   cd /Users/aniketkanitkar/.gemini/antigravity/scratch/ReelTemplateStudio
   git init
   git add .
   git commit -m "Initial ReelTemplateStudio"
   git branch -M main
   git remote add origin https://github.com/<YOUR_USER>/<YOUR_REPO>.git
   git push -u origin main
   ```
2. Open your repository on GitHub → **Actions** tab → **Build iOS IPA**.
3. When the workflow finishes, download **`ReelTemplateStudio-unsigned-ipa`** from **Artifacts** and unzip it to get `ReelTemplateStudio-unsigned.ipa`.
4. Install it on your iPhone using **Sideloadly**, **AltStore**, or **SideStore** (which signs it with your free Apple ID).

---

## 2. Deploy the Free Python Server (for Instagram / YouTube Links)
1. Push this repo to GitHub (done in Step 1).
2. On [Render.com](https://render.com) (free tier): **New → Blueprint** (or **New → Web Service** pointing to `backend/` with Docker), and deploy!
3. Copy your Render URL (e.g. `https://reel-template-studio-api.onrender.com`) and paste it into **Reel Studio → ⚙️ Settings**.

### Running the server locally for testing
```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn server:app --host 0.0.0.0 --port 8000
```
