# Larva Collector

A Flutter mobile app for field collection of larvae water sample videos. Users record or select videos from their gallery and upload them directly to S3, where the backend can process them for larva counting.

## Features

- **Record video** — full-screen camera with a one-tap record/stop flow
- **Review before upload** — discard, save to device, or upload immediately after recording
- **Gallery upload** — pick an existing video and upload it directly without a review step
- **Pending uploads screen** — lists locally saved videos with per-item upload buttons
- **Pluggable upload backends** — `S3Uploader` (default), `SupabaseUploader`, and `ApiUploader` all implement the same `VideoUploader` interface

## Upload flow (S3)

1. App calls `POST /api/v1/generate-upload-url` on the backend with the file extension
2. Backend returns a presigned S3 POST URL and a `video_key`
3. App POSTs the video file directly to S3 using the presigned URL (no data passes through the backend)
4. The `video_key` can be passed to `POST /api/v1/analyze` to trigger larva counting

## Setup

### Prerequisites

- Flutter SDK >= 3.10.7
- A running instance of the [LarvaeDetection](../LarvaeDetection) backend

### Environment variables

Create a `.env` file in the project root (it is bundled as a Flutter asset):

```env
BACKEND_BASE_URL=http://your-backend-url:8000
API_KEY=your_shared_secret
```

### Run

```bash
flutter pub get
flutter run
```

## Project structure

```
lib/
  main.dart           # Camera screen, recording flow, state machine
  upload_service.dart # VideoUploader interface + S3Uploader, SupabaseUploader, ApiUploader
  gallery_screen.dart # Pending uploads list
```

## Key dependencies

| Package | Purpose |
|---------|---------|
| `camera` | Live camera preview and video recording |
| `image_picker` | Gallery video selection |
| `gal` | Save video to a named device album ("Larva Collector") |
| `flutter_dotenv` | Load `.env` config at runtime |
| `http` | Presigned URL requests and S3 multipart upload |
| `supabase_flutter` | Alternative upload backend (Supabase Storage) |
