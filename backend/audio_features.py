"""Measured acoustic observations, not emotion rules or model attributions."""
from __future__ import annotations
import re
from typing import Any
import numpy as np

def compute_acoustic_features(audio: np.ndarray, sr: int = 16000,
                              transcript: str = "") -> dict[str, Any]:
    import librosa
    samples = np.asarray(audio, dtype=np.float32)
    if sr <= 0 or samples.ndim != 1 or samples.size == 0 or not np.isfinite(samples).all():
        raise ValueError("Audio must contain finite mono samples at a valid sample rate")
    duration = samples.size / sr
    hop, frame = max(1, round(sr * .02)), 1024
    rms = librosa.feature.rms(y=samples, frame_length=frame, hop_length=hop)[0]
    mean_rms = float(np.sqrt(np.mean(samples.astype(np.float64) ** 2)))
    dbfs = float(20 * np.log10(max(mean_rms, 1e-10)))
    clipped = float(np.mean(np.abs(samples) >= .99))
    active = rms > max(.003, float(np.max(rms)) * .06)
    warnings, blockers = [], []
    if duration < 2:
        blockers.append("Record at least two seconds; five to fifteen seconds is recommended.")
    if duration > 35:
        blockers.append("Keep the recording within thirty-five seconds.")
    if mean_rms < .002:
        blockers.append("The recording is too quiet or silent. Move closer to the microphone.")
    if clipped > .02:
        blockers.append("The recording is distorted. Move farther from the microphone.")
    if mean_rms >= .002 and dbfs < -35:
        warnings.append("Low recording level; try a quiet room and move closer.")
    f0 = np.full(rms.shape, np.nan)
    flags = np.zeros(rms.shape, dtype=bool)
    probability = np.zeros(rms.shape)
    if duration >= .1 and mean_rms >= .002:
        try:
            f0, flags, probability = librosa.pyin(samples, sr=sr, fmin=65, fmax=500,
                frame_length=frame, hop_length=hop, fill_na=np.nan)
        except Exception:
            warnings.append("Pitch measurement unavailable for this recording.")
    n = min(len(rms), len(f0))
    voiced = np.asarray(flags[:n], dtype=bool) & np.isfinite(f0[:n]) & active[:n] & (probability[:n] >= .6)
    values = f0[:n][voiced]
    pitch_available = values.size >= 3
    fraction = float(np.mean(voiced)) if n else 0.0
    if not pitch_available:
        warnings.append("No reliable pitch could be measured; whispering, noise or unvoiced sound may be present.")
    if mean_rms >= .002 and fraction < .10:
        blockers.append("Not enough clear voiced audio. Speak naturally in a quieter room.")
    pitch = float(np.median(values)) if pitch_available else None
    low, high = (float(v) for v in np.percentile(values, [5, 95])) if pitch_available else (None, None)
    variation = float(12 * np.log2(high / low)) if pitch_available else None
    pause_count = 0
    silent_seconds = 0.0
    locations = np.flatnonzero(active)
    if locations.size:
        internal = active[locations[0]:locations[-1] + 1]
        lengths = np.diff(np.flatnonzero(np.r_[True, internal[1:] != internal[:-1], True]))
        states = internal[np.r_[0, np.cumsum(lengths)[:-1]]]
        for length, state in zip(lengths, states):
            if not state and length * hop / sr >= .25:
                pause_count += 1
                silent_seconds += length * hop / sr
    words = len(re.findall(r"\b[\w']+\b", transcript)) if transcript.strip() else None
    wpm = round(words * 60 / duration) if words is not None else None
    if words is None:
        warnings.append("Speech speed unavailable without a transcript; no substitute speed is invented.")
    contour = []
    for i in np.linspace(0, max(0, n - 1), min(n, 60), dtype=int):
        contour.append({"seconds": round(i * hop / sr, 3),
                        "hz": round(float(f0[i]), 1) if voiced[i] else None})
    return {
        "feature_version": "voiced_pyin_v1", "duration_seconds": round(duration, 3),
        "pitch_available": pitch_available, "pitch_hz": round(pitch, 1) if pitch is not None else None,
        "pitch_norm": round(float(np.clip((pitch - 65) / 435, 0, 1)), 3) if pitch is not None else None,
        "pitch_stability": round(float(np.clip(1 - np.std(values) / pitch, 0, 1)), 3) if pitch_available else None,
        "pitch_low_hz": round(low, 1) if low is not None else None,
        "pitch_high_hz": round(high, 1) if high is not None else None,
        "pitch_variation_semitones": round(variation, 2) if variation is not None else None,
        "pitch_contour": contour, "voiced_fraction": round(fraction, 3),
        "energy_norm": round(float(np.clip(mean_rms / .20, 0, 1)), 3),
        "rms_dbfs": round(dbfs, 1), "clipping_fraction": round(clipped, 4),
        "pause_count": pause_count, "pause_seconds": round(silent_seconds, 2),
        "pauses_norm": round(min(pause_count / 10, 1), 3),
        "speech_rate_wpm": wpm,
        "speech_rate_norm": round(float(np.clip((wpm - 60) / 180, 0, 1)), 3) if wpm is not None else None,
        "speech_rate_available": wpm is not None,
        "quality_usable": not blockers, "quality_blockers": blockers, "warnings": warnings,
        "interpretation": "Acoustic measurements describe this recording, not your inner feelings or the classifier's feature importance.",
    }
