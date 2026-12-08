"""Train an EmoTrack-compatible fusion head locally on public SAMSEMO clips."""

import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import csv
from hashlib import sha256
import io
import json
from pathlib import Path
import re
import struct
import sys
from tempfile import NamedTemporaryFile
import threading
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))

DATASET_URL = (
    "https://huggingface.co/datasets/reeha-parkar/SAMSEMO-EN/resolve/"
    "e8d4d96fa5d0184155c2e2982f78e3463758b8b9"
)
ARCHIVE_URL = f"{DATASET_URL}/EN.zip"
CLASSES = ("anger", "happiness", "neutral", "sadness")
TEXT_WIDTH = 128
VOICE_FIELDS = (
    "pitch_norm", "pitch_stability", "energy_norm", "pauses_norm",
    "pitch_variation_semitones", "voiced_fraction", "rms_dbfs",
)
CHANNELS = (TEXT_WIDTH, len(VOICE_FIELDS), 64)
FEATURE_VERSION = "ascii-hash128_pyin_v1_face-gradient64_v1"
ZIP_ENTRY = struct.Struct("<4s6H3I5H2I")
THREAD = threading.local()


def prepare_sources(directory):
    import requests
    directory.mkdir(parents=True, exist_ok=True)
    for name, maximum in (("samsemo.tsv", 50_000_000), ("samsemo_utterances.csv", 1_000_000)):
        path = directory / name
        if not path.exists():
            with requests.get(f"{DATASET_URL}/{name}", timeout=(12, 90), stream=True) as response:
                response.raise_for_status()
                data = io.BytesIO()
                for chunk in response.iter_content(1 << 20):
                    if data.tell() + len(chunk) > maximum:
                        raise ValueError(f"{name} exceeds size budget")
                    data.write(chunk)
                path.write_bytes(data.getvalue())
    index = directory / "zip_index.bin"
    if not index.exists():
        # ZIP64 offsets for this published 22,036,633,515-byte archive.
        index.write_bytes(download_range(22_026_175_835, 22_036_633_416))


def text_features(text):
    words = re.findall(r"[A-Za-z]+(?:'[A-Za-z]+)?", text)[:512]
    if not words:
        return None
    counts = np.zeros(TEXT_WIDTH)
    for word in words:
        index = 0
        for letter in word.lower():
            index = (31 * index + ord(letter)) % TEXT_WIDTH
        counts[index] += 1
    return counts / np.linalg.norm(counts)


def voice_features(measurements):
    if measurements.get("feature_version") != "voiced_pyin_v1" or not measurements["quality_usable"]:
        return None
    values = [measurements.get(name) for name in VOICE_FIELDS]
    if any(v is None or not np.isfinite(v) for v in values):
        return None
    return np.asarray(values)


def face_features(rgb):
    y, x = rgb.shape[:2]
    grid = rgb[np.arange(32) * y // 32, :][:, np.arange(32) * x // 32]
    luma = grid.astype(np.int32) @ [299, 587, 114]
    dx = luma[1:-1, 2:] - luma[1:-1, :-2]
    dy = luma[2:, 1:-1] - luma[:-2, 1:-1]
    # Four directional bins in each of 16 spatial cells.
    bins = np.where(abs(dx) >= abs(dy), np.where(dx >= 0, 0, 1),
                    np.where(dy >= 0, 2, 3))
    cells = (np.arange(1, 31)[:, None] // 8 * 4 + np.arange(1, 31) // 8) * 4
    vector = np.bincount((cells + bins).ravel(),
                         weights=(abs(dx) + abs(dy)).ravel(), minlength=64)
    length = np.linalg.norm(vector)
    return vector / length if length > 0 else None


def archive_index(directory):
    entries = defaultdict(dict)
    raw = (directory / "zip_index.bin").read_bytes()
    pos = 0
    while pos < len(raw):
        fields = ZIP_ENTRY.unpack_from(raw, pos)
        if fields[0] != b"PK\x01\x02":
            raise ValueError("ZIP central directory is corrupt")
        name_len, extra_len, comment_len = fields[10:13]
        pos += ZIP_ENTRY.size
        path = raw[pos:pos + name_len].decode("utf-8").split("/")
        extra = raw[pos + name_len:pos + name_len + extra_len]
        pos += name_len + extra_len + comment_len
        if len(path) != 3 or path[0] != "EN" or path[2] not in ("audio.wav", path[1] + ".mp4"):
            continue
        offset = fields[-1]
        if offset == 0xffffffff:
            cursor = 0
            while cursor < len(extra):
                tag, length = struct.unpack_from("<HH", extra, cursor)
                cursor += 4
                if tag == 1:
                    skip = 8 * sum(size == 0xffffffff for size in fields[8:10])
                    offset, = struct.unpack_from("<Q", extra, cursor + skip)
                    break
                cursor += length
        entries[path[1]][path[-1]] = (offset, fields[8], fields[9], fields[7], fields[4])
    return entries


def metadata(directory, entries, limit):
    with (directory / "samsemo_utterances.csv").open(encoding="utf-8", newline="") as file:
        ids = {r["utterance_id"] for r in csv.DictReader(file)}
    candidates = []
    with (directory / "samsemo.tsv").open(encoding="utf-16", newline="") as file:
        for row in csv.DictReader(file, delimiter="\t"):
            uid, label = row["utterance_id"], row["aggregated_emotions"]
            group = row["movie_link"].strip()
            if (uid not in ids or label not in CLASSES or not group or
                    row["multiple_faces"] != "no" or row["covered_face"] != "no" or
                    len(entries.get(uid, {})) != 2 or not row["transcript"].strip()):
                continue
            h, m, s = map(float, row["duration"].split(":"))
            if 3 <= h * 3600 + m * 60 + s <= 14:
                candidates.append((uid, label, group, row["transcript"]))
    by_class = defaultdict(list)
    for row in sorted(candidates, key=lambda row: sha256(f"candidate-481:{row[0]}".encode()).digest()):
        by_class[row[1]].append(row)
    selected = []
    for records in by_class.values():
        group_counts = Counter()
        for row in records:
            if group_counts[row[2]] < 5:
                selected.append(row)
                group_counts[row[2]] += 1
            if sum(group_counts.values()) == limit:
                break
    return selected


def download_range(start, stop):
    import requests
    if not hasattr(THREAD, "http"):
        THREAD.http = requests.Session()
    headers = {"Range": f"bytes={start}-{stop}", "Accept-Encoding": "identity"}
    with THREAD.http.get(ARCHIVE_URL, params={"range_start": start},
                         headers=headers, timeout=(12, 40), stream=True) as response:
        if response.status_code != 206 or not response.headers.get("Content-Range", "").startswith(
                f"bytes {start}-{stop}/"):
            raise requests.HTTPError(f"Unexpected archive response ({response.status_code})")
        if int(response.headers.get("Content-Length", 0)) != stop - start + 1:
            raise ValueError("Archive range length mismatch")
        data = response.content
        if len(data) != stop - start + 1:
            raise ValueError("Incomplete archive range")
        return data


def read_members(members):
    start = min(member[0] for member in members)
    stop = max(offset + size + 511 for offset, size, *_ in members)
    if stop - start > 12_000_000:
        raise ValueError("Clip exceeds range budget")
    data = download_range(start, stop)
    files = []
    for offset, size, expanded, expected_crc, method in members:
        pos = offset - start
        if data[pos:pos + 4] != b"PK\x03\x04" or expanded > 12_000_000:
            raise ValueError("Invalid ZIP member")
        name_len, extra_len = struct.unpack_from("<HH", data, pos + 26)
        pos += 30 + name_len + extra_len
        compressed = data[pos:pos + size]
        if method not in (0, 8):
            raise ValueError("Unsupported ZIP compression")
        result = compressed if method == 0 else zlib.decompress(compressed, -15)
        if len(result) != expanded or zlib.crc32(result) != expected_crc:
            raise ValueError("ZIP member failed validation")
        files.append(result)
    return files


def extract_clip(row, members):
    import cv2
    import librosa
    import soundfile
    from audio_features import compute_acoustic_features

    uid, label, group, transcript = row
    words = text_features(transcript)
    if words is None:
        return "transcript"
    audio_bytes, video_bytes = read_members((members["audio.wav"], members[uid + ".mp4"]))
    pcm, source_rate = soundfile.read(io.BytesIO(audio_bytes), dtype="float32", always_2d=True)
    audio = librosa.resample(pcm.mean(axis=1), orig_sr=source_rate, target_sr=16000)
    voice = voice_features(compute_acoustic_features(audio))
    if voice is None:
        return "voice_quality"
    if not hasattr(THREAD, "detector"):
        THREAD.detector = cv2.CascadeClassifier(cv2.data.haarcascades + "haarcascade_frontalface_default.xml")
    features = []
    with NamedTemporaryFile(suffix=".mp4", delete=False) as file:
        file.write(video_bytes)
    path = Path(file.name)
    video = cv2.VideoCapture(str(path))
    try:
        for second in range(int(len(audio) / 16000)):
            video.set(cv2.CAP_PROP_POS_MSEC, 1000 * second)
            ok, frame = video.read()
            if not ok:
                continue
            h, w = frame.shape[:2]
            if max(w, h) > 640:
                frame = cv2.resize(frame, (round(w * 640 / max(w, h)), round(h * 640 / max(w, h))))
            gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
            faces = THREAD.detector.detectMultiScale(gray, scaleFactor=1.1,
                                                      minNeighbors=5, minSize=(60, 60))
            if len(faces) != 1:
                continue
            x, y, w, h = faces[0]
            if min(w, h) < 100 or not 25 <= gray[y:y + h, x:x + w].mean() <= 245:
                continue
            side = min(round(1.4 * max(w, h)), *gray.shape)
            left = np.clip(round(x + w / 2 - side / 2), 0, gray.shape[1] - side)
            top = np.clip(round(y + h / 2 - side / 2), 0, gray.shape[0] - side)
            vector = face_features(frame[top:top + side, left:left + side, ::-1])
            if vector is not None:
                features.append(vector)
    finally:
        video.release()
        path.unlink()
    if len(features) < 3:
        return "face_quality"
    return {"id": uid, "label": label, "group": sha256(group.encode()).hexdigest(),
            "x": np.concatenate((words, voice, np.mean(features, axis=0))).tolist()}


def build_cache(directory, limit, workers):
    import cv2
    import requests
    cv2.setNumThreads(1)
    entries = archive_index(directory)
    rows = metadata(directory, entries, limit)
    path = directory / "app_feature_rows_v1.jsonl"
    previous = {r["id"] for r in load_rows(path)} if path.exists() else set()
    rows = [row for row in rows if row[0] not in previous]
    print(f"Preparing {len(rows)} public clips ({len(previous)} already usable)", flush=True)

    def extract(row):
        try:
            return extract_clip(row, entries[row[0]])
        except (requests.RequestException, ValueError, RuntimeError, cv2.error, zlib.error) as error:
            return type(error).__name__

    statuses = Counter()
    with path.open("a", encoding="utf-8") as output, ThreadPoolExecutor(max_workers=workers) as pool:
        for index, item in enumerate(pool.map(extract, rows), 1):
            if isinstance(item, dict):
                output.write(json.dumps(item, separators=(",", ":")) + "\n")
                output.flush()
                statuses["usable"] += 1
            else:
                statuses[item] += 1
            if index % 20 == 0 or index == len(rows):
                print(index, dict(statuses), flush=True)


def load_rows(path):
    with path.open(encoding="utf-8") as file:
        return sorted((json.loads(line) for line in file), key=lambda row: row["id"])


def train(directory, output):
    from sklearn.metrics import balanced_accuracy_score, f1_score
    from sklearn.model_selection import GroupShuffleSplit
    from sklearn.neural_network import MLPClassifier
    from sklearn.preprocessing import StandardScaler

    rows = load_rows(directory / "app_feature_rows_v1.jsonl")
    x = np.asarray([row["x"] for row in rows])
    y = np.asarray([CLASSES.index(row["label"]) for row in rows])
    groups = np.asarray([row["group"] for row in rows])
    classes = np.arange(len(CLASSES))
    # The official clip split shares source videos. Split by source video here.
    # Choose a feasible split using class support before fitting any models.
    splitter = GroupShuffleSplit(n_splits=40, train_size=.62, random_state=613)
    holdouts = None
    for fit, hold in splitter.split(x, y, groups):
        halves = GroupShuffleSplit(n_splits=30, test_size=.5, random_state=614)
        for val, test in halves.split(x[hold], y[hold], groups[hold]):
            parts = (fit, hold[val], hold[test])
            if all(np.bincount(y[part], minlength=len(CLASSES)).min() >= 5 for part in parts):
                holdouts = parts
                break
        if holdouts is not None:
            break
    if holdouts is None:
        raise ValueError(f"Insufficient group-separated examples for all classes ({len(y)} usable)")
    fit, val, test = holdouts
    print("Split sizes:", [len(part) for part in holdouts], flush=True)
    assert all(not set(groups[a]) & set(groups[b])
               for a, b in ((fit, val), (fit, test), (val, test)))
    assert len({row["id"] for row in rows}) == len(rows)
    subsets = {
        "words": np.arange(CHANNELS[0]),
        "voice": np.arange(CHANNELS[0], sum(CHANNELS[:2])),
        "face": np.arange(sum(CHANNELS[:2]), sum(CHANNELS)),
    }
    subsets["words_voice_face"] = np.arange(sum(CHANNELS))
    rng = np.random.default_rng(615)
    count = np.bincount(y[fit], minlength=len(CLASSES)).max()
    balanced = np.concatenate([rng.choice(fit[y[fit] == label], count, replace=True)
                               for label in classes])
    models, estimates = {}, {}
    for name, columns in subsets.items():
        z = x[:, columns]
        scale = StandardScaler().fit(z[fit])
        z = np.clip(scale.transform(z), -5, 5)
        model = MLPClassifier(hidden_layer_sizes=(12,), max_iter=300, random_state=616,
                              activation="tanh", solver="lbfgs", alpha=4.0)
        model.fit(z[balanced], y[balanced])
        models[name] = (model, scale)
        estimates[name] = model.predict_proba(z)
    estimates["equal_weight_late"] = np.mean([estimates[key] for key in ("words", "voice", "face")], axis=0)

    def measure(target, predicted):
        return {"macroF1": float(f1_score(target, predicted, labels=classes,
                                          average="macro", zero_division=0)),
                "balancedAccuracy": float(balanced_accuracy_score(target, predicted)),
                "perClassF1": dict(zip(CLASSES, f1_score(target, predicted, labels=classes,
                                                        average=None, zero_division=0).tolist()))}

    predicted = {name: probabilities.argmax(axis=1) for name, probabilities in estimates.items()}
    metrics = {name: {"validation": measure(y[val], p[val]),
                      "test": measure(y[test], p[test])} for name, p in predicted.items()}
    test_groups = [test[groups[test] == group] for group in np.unique(groups[test])]
    differences = []
    for _ in range(1000):
        at = np.concatenate([test_groups[i] for i in rng.integers(len(test_groups), size=len(test_groups))])
        if len(np.unique(y[at])) == len(CLASSES):
            scores = [f1_score(y[at], predicted[name][at], labels=classes,
                               average="macro", zero_division=0)
                      for name in ("words_voice_face", "equal_weight_late")]
            differences.append(scores[0] - scores[1])
    report = {
        "featureVersion": FEATURE_VERSION,
        "dataset": "SAMSEMO English single visible face subset",
        "baseline": "Equal weight of three independently fitted classifiers on these same descriptors",
        "splits": {name: {"clips": len(part), "groups": len(np.unique(groups[part])),
                          "support": dict(Counter(CLASSES[i] for i in y[part]))}
                   for name, part in zip(("train", "validation", "test"), holdouts)},
        "methods": metrics,
        "testJointMinusLate95": np.quantile(differences, [.025, .975]).tolist() if differences else None,
    }
    output.mkdir(parents=True, exist_ok=True)
    (output / "samsemo_app_fusion_metrics.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    joint, scale = models["words_voice_face"]
    artifact = {"featureVersion": FEATURE_VERSION, "classes": CLASSES,
                "mean": scale.mean_.tolist(), "scale": scale.scale_.tolist(),
                "hiddenWeights": joint.coefs_[0].T.round(9).tolist(),
                "hiddenBias": joint.intercepts_[0].round(9).tolist(),
                "outputWeights": joint.coefs_[1].T.round(9).tolist(),
                "outputBias": joint.intercepts_[1].round(9).tolist()}
    (output / "research_feature_fusion.json").write_text(json.dumps(artifact, separators=(",", ":")), encoding="utf-8")
    # A generated numeric parity fixture contains no material from the dataset.
    example = np.random.default_rng(617).normal(size=sum(CHANNELS))
    fixture = {"input": example.tolist(),
               "scores": joint.predict_proba(np.clip(scale.transform(example.reshape(1, -1)), -5, 5))[0].tolist()}
    (output / "app_fusion_parity.json").write_text(json.dumps(fixture, separators=(",", ":")), encoding="utf-8")
    print(json.dumps(report, indent=2), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--collect", action="store_true")
    parser.add_argument("--per-class", default=140, type=int)
    parser.add_argument("--workers", default=6, type=int)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.collect:
        prepare_sources(args.directory)
        build_cache(args.directory, args.per_class, args.workers)
    if args.output is not None:
        train(args.directory, args.output)


if __name__ == "__main__":
    main()
