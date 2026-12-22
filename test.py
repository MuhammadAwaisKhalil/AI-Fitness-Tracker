import time
import urllib.request
from pathlib import Path

import cv2
import mediapipe as mp
import numpy as np

# Load TFLite runtime (LiteRT preferred, TensorFlow fallback)
try:
    from ai_edge_litert.interpreter import Interpreter
except ImportError:
    import tensorflow as tf
    Interpreter = tf.lite.Interpreter

# =============================================================================
# 1. CONFIGURATION & RUNTIME GATING THRESHOLDS
# =============================================================================
MODEL_PATH = "gesture_model.tflite"
LABELS_PATH = "labels.txt"
HAND_TASK_PATH = "hand_landmarker.task"
HAND_TASK_URL = (
    "https://storage.googleapis.com/mediapipe-models/hand_landmarker/"
    "hand_landmarker/float16/1/hand_landmarker.task"
)

ACTION_MAP = {
    "thumb": "PLAY / RESUME",
    "open": "PAUSE / STOP",
    "peace": "NEXT EXERCISE",
    "point": "PREVIOUS EXERCISE",
    "none": "IGNORE",
}

CONFIDENCE_THRESHOLD = 0.90     # Minimum top-1 softmax probability
MARGIN_THRESHOLD = 0.30         # Minimum (top1 - top2) gap to reject ambiguous frames
HOLD_SECONDS = 1.0              # Continuous hold required to trigger a command
COOLDOWN_SECONDS = 2.5          # Lockout after a command fires
MAX_WRIST_SPEED = 0.035         # Normalized screen units/frame; above this = hand moving

HAND_CONNECTIONS = [
    (0, 1), (1, 2), (2, 3), (3, 4),
    (0, 5), (5, 6), (6, 7), (7, 8),
    (0, 9), (9, 10), (10, 11), (11, 12),
    (0, 13), (13, 14), (14, 15), (15, 16),
    (0, 17), (17, 18), (18, 19), (19, 20),
    (5, 9), (9, 13), (13, 17),
]


# =============================================================================
# 2. HELPERS
# =============================================================================
def ensure_hand_task_model() -> str:
    path = Path(HAND_TASK_PATH)
    if not path.exists():
        print(f"Downloading {HAND_TASK_PATH}...")
        urllib.request.urlretrieve(HAND_TASK_URL, path)
        print("Download complete.")
    return str(path)


def load_labels(path: str) -> list[str]:
    with open(path, "r", encoding="utf-8") as f:
        return [line.strip() for line in f if line.strip()]


def normalize_landmarks(hand_landmarks) -> np.ndarray:
    """Replicates the exact training normalization:
    1. Shift wrist (landmark 0) to (0, 0, 0)
    2. Divide all 21 (x, y, z) points by ||landmark_9 - landmark_0||
    """
    pts = np.array([[lm.x, lm.y, lm.z] for lm in hand_landmarks], dtype=np.float32)
    pts -= pts[0:1, :]
    palm_len = max(float(np.linalg.norm(pts[9])), 1e-6)
    pts /= palm_len
    return pts.reshape(1, 63)


def draw_hand(frame: np.ndarray, hand_landmarks) -> None:
    h, w, _ = frame.shape
    coords = [(int(lm.x * w), int(lm.y * h)) for lm in hand_landmarks]
    for a, b in HAND_CONNECTIONS:
        cv2.line(frame, coords[a], coords[b], (200, 200, 200), 2, cv2.LINE_AA)
    for x, y in coords:
        cv2.circle(frame, (x, y), 4, (0, 220, 100), -1, cv2.LINE_AA)


def draw_hud(
    frame: np.ndarray,
    labels: list[str],
    probs: np.ndarray | None,
    status_text: str,
    hold_progress: float,
    triggered_text: str,
    fps: float,
) -> None:
    h, w, _ = frame.shape

    # Semi-transparent side panel for probabilities
    overlay = frame.copy()
    cv2.rectangle(overlay, (10, 10), (270, 210), (20, 20, 20), -1)
    cv2.addWeighted(overlay, 0.65, frame, 0.35, 0, frame)

    cv2.putText(
        frame, f"FPS: {fps:.1f}", (20, 35),
        cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 180), 2, cv2.LINE_AA,
    )

    if probs is not None:
        for i, (name, p) in enumerate(zip(labels, probs)):
            y = 65 + i * 26
            bar_w = int(p * 130)
            color = (0, 220, 0) if (name != "none" and p >= CONFIDENCE_THRESHOLD) else (160, 160, 160)
            cv2.putText(
                frame, f"{name:6s} {p:4.2f}", (20, y),
                cv2.FONT_HERSHEY_SIMPLEX, 0.5, (240, 240, 240), 1, cv2.LINE_AA,
            )
            cv2.rectangle(frame, (130, y - 12), (130 + bar_w, y), color, -1)

    # Hold-to-trigger progress bar at bottom
    cv2.putText(
        frame, status_text, (20, h - 45),
        cv2.FONT_HERSHEY_SIMPLEX, 0.65, (255, 255, 255), 2, cv2.LINE_AA,
    )
    cv2.rectangle(frame, (20, h - 30), (320, h - 14), (60, 60, 60), -1)
    if hold_progress > 0:
        fill_w = int(min(hold_progress, 1.0) * 300)
        cv2.rectangle(frame, (20, h - 30), (20 + fill_w, h - 14), (0, 220, 255), -1)

    # Active command banner
    if triggered_text:
        cv2.rectangle(frame, (w // 2 - 200, 15), (w // 2 + 200, 70), (0, 170, 60), -1)
        cv2.putText(
            frame, triggered_text, (w // 2 - 180, 52),
            cv2.FONT_HERSHEY_SIMPLEX, 0.9, (255, 255, 255), 2, cv2.LINE_AA,
        )


# =============================================================================
# 3. MAIN LOOP
# =============================================================================
def main() -> None:
    task_model = ensure_hand_task_model()
    labels = load_labels(LABELS_PATH)

    interpreter = Interpreter(model_path=MODEL_PATH)
    interpreter.allocate_tensors()
    in_idx = interpreter.get_input_details()[0]["index"]
    out_idx = interpreter.get_output_details()[0]["index"]

    BaseOptions = mp.tasks.BaseOptions
    HandLandmarker = mp.tasks.vision.HandLandmarker
    HandLandmarkerOptions = mp.tasks.vision.HandLandmarkerOptions
    RunningMode = mp.tasks.vision.RunningMode

    options = HandLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=task_model),
        running_mode=RunningMode.VIDEO,
        num_hands=1,
        min_hand_detection_confidence=0.6,
        min_hand_presence_confidence=0.6,
        min_tracking_confidence=0.6,
    )

    cap = cv2.VideoCapture(0)
    if not cap.isOpened():
        raise RuntimeError("Could not open webcam (index 0).")

    # Runtime gating state
    candidate_label = None
    hold_start = 0.0
    cooldown_until = 0.0
    banner_until = 0.0
    banner_text = ""
    prev_wrist = None

    start_time = time.time()
    prev_tick = cv2.getTickCount()
    last_ts_ms = -1

    with HandLandmarker.create_from_options(options) as detector:
        while True:
            ok, frame = cap.read()
            if not ok:
                break

            frame = cv2.flip(frame, 1)  # Mirror for natural webcam feel
            rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)

            # Strictly increasing timestamp required by RunningMode.VIDEO
            ts_ms = int((time.time() - start_time) * 1000)
            if ts_ms <= last_ts_ms:
                ts_ms = last_ts_ms + 1
            last_ts_ms = ts_ms

            result = detector.detect_for_video(mp_image, ts_ms)
            now = time.time()

            probs = None
            hold_progress = 0.0
            status_text = "No hand detected"

            if result.hand_landmarks:
                hand_lms = result.hand_landmarks[0]
                draw_hand(frame, hand_lms)

                # Stillness check on wrist (landmark 0)
                wrist = np.array([hand_lms[0].x, hand_lms[0].y], dtype=np.float32)
                wrist_speed = float(np.linalg.norm(wrist - prev_wrist)) if prev_wrist is not None else 0.0
                prev_wrist = wrist

                # Run TFLite gesture classifier
                features = normalize_landmarks(hand_lms)
                interpreter.set_tensor(in_idx, features)
                interpreter.invoke()
                probs = interpreter.get_tensor(out_idx)[0]

                sorted_idx = np.argsort(probs)[::-1]
                top1_idx, top2_idx = int(sorted_idx[0]), int(sorted_idx[1])
                top1_label = labels[top1_idx]
                top1_conf = float(probs[top1_idx])
                margin = top1_conf - float(probs[top2_idx])

                if now < cooldown_until:
                    candidate_label = None
                    status_text = f"Cooldown: {cooldown_until - now:.1f}s"
                elif wrist_speed > MAX_WRIST_SPEED:
                    candidate_label = None
                    status_text = "Moving (ignored)"
                elif top1_label == "none" or top1_conf < CONFIDENCE_THRESHOLD or margin < MARGIN_THRESHOLD:
                    candidate_label = None
                    status_text = f"Idle ({top1_label} {top1_conf:.2f})"
                else:
                    if top1_label != candidate_label:
                        candidate_label = top1_label
                        hold_start = now
                    elapsed = now - hold_start
                    hold_progress = elapsed / HOLD_SECONDS
                    status_text = f"Holding {top1_label} ({elapsed:.2f}s / {HOLD_SECONDS:.1f}s)"

                    if elapsed >= HOLD_SECONDS:
                        action = ACTION_MAP.get(top1_label, top1_label.upper())
                        banner_text = f"TRIGGERED: {action}"
                        banner_until = now + 1.8
                        cooldown_until = now + COOLDOWN_SECONDS
                        candidate_label = None
                        hold_progress = 0.0
                        print(f"[{time.strftime('%H:%M:%S')}] {banner_text} (conf={top1_conf:.3f})")
            else:
                prev_wrist = None
                candidate_label = None

            curr_tick = cv2.getTickCount()
            fps = cv2.getTickFrequency() / max(curr_tick - prev_tick, 1)
            prev_tick = curr_tick

            active_banner = banner_text if now < banner_until else ""
            draw_hud(frame, labels, probs, status_text, hold_progress, active_banner, fps)

            cv2.imshow("Gesture Model Test (Press 'q' to quit)", frame)
            if cv2.waitKey(1) & 0xFF == ord("q"):
                break

    cap.release()
    cv2.destroyAllWindows()


if __name__ == "__main__":
    main()