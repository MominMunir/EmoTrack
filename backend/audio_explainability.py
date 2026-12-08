"""Bounded temporal occlusion, not named acoustic-feature attribution."""
import numpy as np


def explain_audio(audio, predict, baseline, sample_rate=16000, windows=8):
    """Freeze the target and compare scores after silencing each equal interval.

    The caller must freeze original chunk eligibility/weights in `predict`.
    Negative drops are retained, not presented as positive support.
    No transcription or mood rules are used.
    """
    audio = np.asarray(audio, dtype=np.float32)
    if (audio.ndim != 1 or not np.isfinite(audio).all()
            or not sample_rate <= audio.size <= 35 * sample_rate
            or not 1 <= windows <= 8):
        raise ValueError("Invalid explanation input")
    def valid(scores):
        return (bool(scores) and all(np.isfinite(v) and 0 <= v <= 1 for v in scores.values())
                and abs(sum(scores.values()) - 1) < .01)
    if not valid(baseline):
        raise ValueError("Invalid baseline distribution")
    target = max(baseline, key=baseline.get)
    edges = np.linspace(0, audio.size, min(windows, audio.size // sample_rate) + 1, dtype=int)
    intervals = []
    for start, end in zip(edges[:-1], edges[1:]):
        masked = audio.copy()
        masked[start:end] = 0
        scores = predict(masked)
        if not valid(scores) or set(scores) != set(baseline):
            raise ValueError("Invalid masked distribution")
        intervals.append({"start_seconds": float(start / sample_rate),
                          "end_seconds": float(end / sample_rate),
                          "score_drop": float(baseline[target] - scores[target])})
    return {"status": "ready", "method": "temporal_occlusion_v1",
            "target": target, "baseline_score": float(baseline[target]),
            "baseline": "zero waveform (silence), before feature-extractor normalization",
            "intervals": intervals,
            "interpretation": "Score sensitivity to masked audio intervals, not proof of mood or attribution to pitch, words or loudness."}
