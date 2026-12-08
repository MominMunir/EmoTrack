"""Explicit pre-presentation checks; run from the repository root."""
import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--warm-model', action='store_true',
                        help='Load and validate the speech checkpoint; first run may download about 1.27 GB.')
    args = parser.parse_args()
    import numpy as np
    from backend.audio_features import compute_acoustic_features
    t = np.arange(3 * 16000) / 16000
    features = compute_acoustic_features((.15 * np.sin(2 * np.pi * 180 * t)).astype(np.float32))
    if not features['quality_usable'] or abs(features['pitch_hz'] - 180) > 5:
        raise RuntimeError('Acoustic feature preflight failed')
    print(f"Acoustic preflight passed: synthetic 180 Hz measured as {features['pitch_hz']} Hz.")
    if args.warm_model:
        from backend.app import _get_wav2vec, _predict_voice
        _get_wav2vec()
        scores = _predict_voice((.15 * np.sin(2 * np.pi * 180 * t)).astype(np.float32))
        if len(scores) != 7 or not all(np.isfinite(v) for v in scores.values()):
            raise RuntimeError('Speech inference preflight failed')
        print('Complete checkpoint (encoder + head), labels and inference passed. Synthetic audio is NOT an emotion accuracy test.')
    else:
        print('Speech checkpoint not tested. Use --warm-model before the presentation.')

if __name__ == '__main__':
    main()
