# Module Reference — `train_emotion_model.py`

Training script that fine-tunes a **DistilBERT** transformer on a 42 000-sample,
10-class emotion dataset and exports the result as a **TFLite** model ready for
on-device inference inside the EmoTrack Flutter application.

---

## Table of Contents

1. [Standard Library Modules](#1-standard-library-modules)
2. [numpy](#2-numpy)
3. [pandas](#3-pandas)
4. [tensorflow / tf.keras](#4-tensorflow--tfkeras)
5. [transformers (HuggingFace)](#5-transformers-huggingface)
6. [scikit-learn](#6-scikit-learn)
7. [matplotlib](#7-matplotlib)
8. [seaborn](#8-seaborn)

---

## 1. Standard Library Modules

### `os`
**Import:** `import os`  
**Used for:**
- `os.makedirs(CONFIG["output_dir"], exist_ok=True)` — creates the output
  directory before writing any artefacts, without raising an error if it
  already exists.
- `os.path.join(…)` — assembles cross-platform file paths for checkpoints,
  plots, and TFLite files.
- `os.path.getsize(path)` — prints the file size in MB after each TFLite
  conversion so the developer can immediately see the compression ratio.

### `json`
**Import:** `import json`  
**Used for:** Writing `model_metadata.json` — a machine-readable record of
the model name, max token length, label map, special token IDs, and final
evaluation metrics. The Flutter `EmotionClassifier` class reads this file at
app startup to validate that the bundled TFLite model was trained with the
expected configuration.

### `collections.Counter`
**Import:** `from collections import Counter`  
**Used for:** Printing the per-class sample count in the training split
(`Counter(train_labels)`) so the developer can immediately see class
imbalance before training starts. This informs whether class weights will
have a large effect.

---

## 2. `numpy`

**Install:** `numpy>=1.24.0` (transitively required by TensorFlow and
transformers)  
**Import:** `import numpy as np`

### What it is
NumPy provides the N-dimensional array (ndarray) as the universal numeric
container shared across all scientific Python libraries.

### How it is used in `train_emotion_model.py`

| Location | Usage | Detail |
|---|---|---|
| `encode` | `return_tensors="np"` | HuggingFace tokenizer returns `np.ndarray` inputs for TensorFlow pipelines. |
| `make_tf_dataset` | `.astype(np.int32)` | Casts token IDs and attention masks to 32-bit integers as required by the TFLite input signature. |
| `make_tf_dataset` | `np.array(labels, dtype=np.int64)` | TensorFlow's `SparseCategoricalCrossentropy` expects 64-bit integer class indices. |
| `compute_class_weights_dict` | `np.unique(labels)`, `np.array(labels)` | scikit-learn's `compute_class_weight` takes numpy arrays as arguments. |
| `evaluate_model` | `np.concatenate(all_logits, axis=0)`, `np.argmax(logits, axis=1)`, `np.array(test_labels)` | Aggregates per-batch logit arrays into a single matrix, then picks the predicted class for each sample. |
| `plot_confusion_matrix` | `cm.astype(float) / cm.sum(…) * 100` | Converts raw confusion matrix counts to row-normalised percentages for the second heatmap. |
| `verify_tflite` | `np.argmax(out["probabilities"][0])` | Reads the TFLite runner output and selects the predicted class. |
| `tf.random.set_seed` / `np.random.seed` | `np.random.seed(CONFIG["seed"])` | Fixes the NumPy random seed so dataset shuffle and class weight computation are reproducible. |

### Why numpy
All four downstream libraries — TensorFlow, HuggingFace transformers,
scikit-learn, and matplotlib — accept and return `np.ndarray`. Using NumPy
as the intermediate representation avoids repeated format conversions and
keeps the code concise.

---

## 3. `pandas`

**Install:** `pandas` (transitively required)  
**Import:** `import pandas as pd`

### What it is
Pandas provides the `DataFrame` — a labelled, column-oriented table — and
efficient CSV I/O, making it the standard tool for loading and inspecting
tabular datasets in Python.

### How it is used in `train_emotion_model.py`

The `load_split` function is the only place pandas is used:

```python
df = pd.read_csv(path)
df = df[df["emotion"].isin(CONFIG["label_map"])].reset_index(drop=True)
texts  = df["cleaned_text"].astype(str).tolist()
labels = [CONFIG["label_map"][e] for e in df["emotion"]]
```

- `pd.read_csv` reads `train.csv`, `val.csv`, and `test.csv` — the pre-split
  dataset files produced by a separate `split_dataset.py` script.
- The boolean mask `df["emotion"].isin(CONFIG["label_map"])` filters out any
  rows whose label is not one of the 10 recognised classes, making the loader
  robust to extra or misspelled labels in the CSV.
- `.astype(str)` coerces any NaN cells in `cleaned_text` to the string `"nan"`
  rather than causing a downstream crash in the tokenizer.
- `.tolist()` converts the resulting pandas Series to plain Python lists,
  which is what the HuggingFace tokenizer's batch interface expects.

### Why pandas and not `csv.reader`
- `pd.read_csv` handles encoding detection, quoted commas inside text fields,
  and missing values automatically.
- The boolean masking syntax is more concise and readable than equivalent
  `for`-loop filtering.

---

## 4. `tensorflow` / `tf.keras`

**Install:** `tensorflow==2.16.1`  
**Imports:**
```python
import tensorflow as tf
from tensorflow.keras import mixed_precision
```

### What it is
TensorFlow is Google's end-to-end ML platform. In this script it serves
three distinct roles: the **training runtime**, the **data pipeline
(`tf.data`)**, and the **model exporter (`tf.saved_model` + TFLite
converter)**.

### Role 1 — Hardware configuration

```python
tf.config.threading.set_intra_op_parallelism_threads(16)
tf.config.threading.set_inter_op_parallelism_threads(4)
```
Configured for a Ryzen 7 5700X (8 cores, 16 threads). `intra_op` controls
parallelism within a single operation (e.g. matrix multiplication);
`inter_op` controls parallelism across independent operations in the
computation graph.

```python
tf.config.experimental.set_memory_growth(gpu, True)
```
Prevents TensorFlow from pre-allocating all available VRAM on the RTX 3070
at startup. With memory growth enabled, TF allocates only what is currently
needed, leaving room for other processes.

```python
mixed_precision.set_global_policy("mixed_float16")
```
Enables FP16 arithmetic for activations and gradients while keeping FP32
for master weights — approximately doubles throughput on Ampere/Turing GPUs
that have Tensor Cores. It is a no-op on CPU.

```python
tf.config.optimizer.set_jit(True)
```
Enables XLA (Accelerated Linear Algebra) JIT compilation, which fuses
multiple TF ops into a single optimised kernel. Gives 5–15 % speedup on
some workloads.

### Role 2 — Data pipeline (`tf.data`)

```python
ds = tf.data.Dataset.from_tensor_slices((encodings_dict, labels))
ds = ds.shuffle(…).batch(batch_size).prefetch(tf.data.AUTOTUNE)
```
- `from_tensor_slices` creates a dataset that yields one `(inputs, label)`
  pair per step.
- `.shuffle` randomises order each epoch to prevent the model from learning
  sample order.
- `.batch` groups samples into mini-batches of size 64.
- `.prefetch(AUTOTUNE)` overlaps data preparation for batch N+1 with GPU
  computation of batch N, eliminating the data-loading bottleneck.

### Role 3 — Training and compilation

```python
model.compile(
    optimizer = tf.keras.optimizers.Adam(lr=2e-5),
    loss      = SparseCategoricalCrossentropy(from_logits=True),
    metrics   = [SparseCategoricalAccuracy(name="accuracy")],
)
```
- **Adam at 2e-5** is the canonical learning rate for BERT-family fine-tuning.
  Higher rates cause catastrophic forgetting of pre-trained weights.
- **`SparseCategoricalCrossentropy(from_logits=True)`** is used because the
  HuggingFace `TFDistilBertForSequenceClassification` model head returns raw
  logits, not softmax probabilities. Passing `from_logits=True` makes
  TensorFlow apply the numerically stable log-softmax internally.
- **`SparseCategoricalAccuracy`** accepts integer labels directly, avoiding
  the need to one-hot encode the 42 000 labels.

### Role 4 — Callbacks

| Callback | Purpose |
|---|---|
| `EarlyStopping(patience=2)` | Stops training if `val_loss` does not improve for 2 consecutive epochs, preventing overfitting. `restore_best_weights=True` rolls back to the best checkpoint automatically. |
| `ModelCheckpoint` | Saves the model weights whenever `val_accuracy` improves. Provides a recoverable state if the process is interrupted. |
| `ReduceLROnPlateau(factor=0.5, patience=1)` | Halves the learning rate after 1 epoch of stagnant `val_loss`. This fine adjustment often recovers 0.5–1 % accuracy when the model has plateaued. |

### Role 5 — TFLite export

The `_TFLiteWrapper` class wraps the fine-tuned HuggingFace model in a
`tf.Module` and adds a `@tf.function` with a **fixed input signature**
(`[1, 64]` int32 tensors). Without a fixed signature, the TFLite converter
cannot trace the computation graph.

```python
tf.saved_model.save(wrapper, saved_model_path,
    signatures={"serving_default": wrapper.predict})
```
Exports under the `"serving_default"` key so the Flutter `tflite_flutter`
package and the backend `_get_runner()` both use the same signature name.

Two TFLite files are produced:

| File | Size | How |
|---|---|---|
| `emotion_model.tflite` | ~255 MB | Full float32 — reference copy |
| `emotion_model_quantized.tflite` | ~64 MB | Dynamic-range quantisation — **this is the file bundled in Flutter** |

**Dynamic-range quantisation** converts weight matrices from float32 to int8
at conversion time, reducing file size by ~4× with minimal accuracy loss
(typically < 0.5 %). Activations remain float32 at runtime, so no
representative calibration dataset is required.

```python
conv.target_spec.supported_ops = [
    tf.lite.OpsSet.TFLITE_BUILTINS,
    tf.lite.OpsSet.SELECT_TF_OPS,
]
```
`SELECT_TF_OPS` is added because HuggingFace models use GeLU activations and
LayerNorm operations that are not yet in the standard TFLite built-in op set.
The `tflite_flutter` package in Flutter bundles the Flex Delegate which can
execute these ops without any additional setup.

---

## 5. `transformers` (HuggingFace)

**Install:** `transformers==4.40.0`  
**Imports:**
```python
from transformers import (
    DistilBertTokenizerFast,
    TFDistilBertForSequenceClassification,
)
```

### What it is
HuggingFace `transformers` is the central library for using pre-trained
transformer models. It provides model weights, tokenisers, and TensorFlow /
PyTorch wrappers under a unified API.

### `DistilBertTokenizerFast`

DistilBERT was trained with the same WordPiece tokenizer as BERT. The
`Fast` variant is implemented in Rust via the HuggingFace `tokenizers`
library, making batch encoding approximately 10× faster than the pure-Python
`DistilBertTokenizer`.

**Key encoding parameters used:**

| Parameter | Value | Reason |
|---|---|---|
| `max_length` | 64 | Covers >95 % of emotion sentences in the dataset; longer sequences are truncated rather than wasting computation on padding. |
| `padding="max_length"` | fixed | Ensures all input tensors in a batch have identical shape, which is required by `tf.data` batching and the TFLite fixed input signature. |
| `truncation=True` | on | Silently trims texts exceeding 64 tokens rather than raising an error. |
| `return_tensors="np"` | numpy | Returns `np.ndarray` directly for TensorFlow input. |

The trained tokenizer is saved to `emotion_model_output/tokenizer/` and
`vocab.txt` is also exported separately. The Flutter app uses `vocab.txt`
to implement the same WordPiece tokenizer natively in Dart, ensuring that
the token IDs produced on the device exactly match those produced during
training.

### `TFDistilBertForSequenceClassification`

DistilBERT is a distilled (compressed) version of BERT:
- 40 % fewer parameters than BERT-base
- 60 % faster inference
- Retains ~97 % of BERT's performance on GLUE benchmarks

`TFDistilBertForSequenceClassification` adds a **classification head** (a
single linear projection from `hidden_size=768` to `num_labels=10`) on top
of the DistilBERT encoder's `[CLS]` token output. The pre-trained weights
initialise the encoder; the classification head is randomly initialised and
trained from scratch during fine-tuning.

```python
model = TFDistilBertForSequenceClassification.from_pretrained(
    "distilbert-base-uncased",
    num_labels=10,
    from_pt=False,
)
```
`from_pt=False` forces TensorFlow native weight loading, avoiding an issue
in Transformers 4.40 where the converter silently tries to use PyTorch
`.safetensors` weights and fails with a shape mismatch.

### Why DistilBERT and not BERT or RoBERTa
- **BERT-base** is 2× larger and 60 % slower for only a marginal accuracy gain
  on short emotion sentences.
- **RoBERTa** is more accurate but is not available in a TFLite-compatible
  TensorFlow checkpoint on HuggingFace Hub (its weights are PyTorch-only).
- **DistilBERT** exports cleanly to TFLite, runs on a mobile device without
  requiring a server call, and achieves sufficient accuracy for 10-class
  emotion classification.

---

## 6. `scikit-learn`

**Install:** `scikit-learn` (standard in the conda environment)  
**Imports:**
```python
from sklearn.metrics import (
    classification_report,
    confusion_matrix,
    accuracy_score,
    precision_score,
    recall_score,
    f1_score,
)
from sklearn.utils.class_weight import compute_class_weight
```

### What it is
Scikit-learn is the standard Python library for classical machine learning
and evaluation utilities. In this script it is used exclusively for
**evaluation metrics** and **class weight computation** — no scikit-learn
models are trained.

### `compute_class_weight`

```python
weights = compute_class_weight("balanced", classes=classes, y=np.array(labels))
```
The dataset has significant class imbalance — `happiness` has roughly 3×
more samples than `loneliness` or `disgust`. Without correction the model
would achieve high overall accuracy by simply predicting the majority class.

The `"balanced"` strategy computes a weight for each class proportional to
the inverse of its frequency: `weight_c = n_samples / (n_classes × count_c)`.
These weights are passed to `model.fit(class_weight=…)` so that each sample
from a minority class contributes proportionally more to the loss, pushing
the model to learn those rarer classes.

### Evaluation metrics

All metrics are computed with `average="weighted"` — each class's score is
weighted by its support (number of true samples), so the final figure
reflects the real-world distribution of the test set.

| Metric | Formula | Why included |
|---|---|---|
| `accuracy_score` | correct / total | Headline metric; easy to interpret. |
| `precision_score` | TP / (TP + FP) | How often the model is right when it predicts a class. |
| `recall_score` | TP / (TP + FN) | How often the model finds all instances of a class. |
| `f1_score` | 2 × P × R / (P + R) | Harmonic mean of precision and recall; primary metric for imbalanced datasets. |
| `classification_report` | Per-class P/R/F1 + support | Shows which specific emotions are hardest to classify. |
| `confusion_matrix` | N×N count matrix | Reveals systematic confusions (e.g. sadness predicted as loneliness). |

---

## 7. `matplotlib`

**Install:** `matplotlib` (standard in the conda environment)  
**Import:** `import matplotlib.pyplot as plt`

### What it is
Matplotlib is the foundational plotting library for Python, providing
figure/axes objects and rendering to PNG, PDF, or interactive windows.

### How it is used

#### Training history plot (`plot_history`)
Saves `training_history.png` with two subplots: accuracy curves and loss
curves for both the training and validation sets across all epochs.  
**Why:** Visual inspection of these curves is the primary tool for diagnosing
overfitting (diverging train/val loss) or underfitting (both losses still
decreasing at the final epoch).

#### Confusion matrix plot (`plot_confusion_matrix`)
Saves `confusion_matrix.png` with two heatmaps: raw counts and
row-normalised percentages.  
**Why:** The percentage heatmap is scale-invariant and immediately reveals
which emotion pairs are most frequently confused, regardless of class size
differences. This directly informed the decision to add `loneliness` and
`disgust` as separate classes rather than merging them into `sadness` and
`anger`.

Both PNG files are copied to `assets/` so they can be referenced in the
project's documentation and evaluation report.

---

## 8. `seaborn`

**Install:** `seaborn` (standard in the conda environment)  
**Import:** `import seaborn as sns`

### What it is
Seaborn is a statistical data visualisation library built on top of
matplotlib. It provides high-level wrappers for common plot types with
better default aesthetics.

### How it is used

```python
sns.heatmap(cm, annot=True, fmt="d",   cmap="Blues",  ax=axes[0])  # raw counts
sns.heatmap(cm_pct, annot=True, fmt=".1f", cmap="Greens", ax=axes[1])  # percentages
```

`sns.heatmap` renders the confusion matrix as a colour-coded grid with:
- `annot=True` — prints the numeric value in each cell
- `fmt="d"` / `fmt=".1f"` — formats cell annotations as integers / 1 decimal
- `cmap="Blues"` / `"Greens"` — different colour maps so the two heatmaps
  are visually distinct

### Why seaborn instead of raw matplotlib
Implementing an annotated heatmap from scratch in matplotlib requires
~15 lines of axis-level code (`imshow`, `colorbar`, manual `text` annotations,
axis tick labelling). `sns.heatmap` achieves the same result in one line with
better default padding and font sizing.

---

## Pipeline Summary

| Step | Function | Libraries |
|---|---|---|
| 1. Load CSVs | `load_split`, `load_dataset` | `pandas`, `collections` |
| 2. Tokenise | `load_tokenizer`, `encode` | `transformers` (DistilBertTokenizerFast), `numpy` |
| 3. Build tf.data pipelines | `make_tf_dataset` | `tensorflow`, `numpy` |
| 4. Compute class weights | `compute_class_weights_dict` | `scikit-learn`, `numpy` |
| 5. Build model | `build_model` | `transformers` (TFDistilBertForSequenceClassification), `tensorflow` |
| 6. Train | `train_model` | `tensorflow` (callbacks, fit loop) |
| 7. Evaluate | `evaluate_model` | `tensorflow`, `numpy`, `scikit-learn` |
| 8. Plot training curves | `plot_history` | `matplotlib` |
| 9. Plot confusion matrix | `plot_confusion_matrix` | `numpy`, `matplotlib`, `seaborn` |
| 10. Save tokenizer + metadata | `save_artifacts` | `transformers`, `json`, `os` |
| 11. Export TFLite | `convert_to_tflite` | `tensorflow` (SavedModel + TFLiteConverter) |
| 12. Verify TFLite | `verify_tflite` | `tensorflow`, `numpy`, `transformers` |
