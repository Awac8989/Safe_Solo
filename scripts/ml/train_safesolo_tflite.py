"""
SafeSolo TinyML Risk & Vitals Anomaly Classifier Training Script
Trains a compact 3-layer MLP (6 -> 16 -> 8 -> 1) in PyTorch on balanced
physiological + IMU fusion samples and exports:
  1. assets/models/safesolo_ai.tflite (TFLite v3 FlatBuffer binary)
  2. assets/models/safesolo_ai_metadata.json (benchmark metrics + fallback float32 weights)
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

import flatbuffers
import numpy as np
import tflite
import torch
import torch.nn as nn
from sklearn.metrics import (
    accuracy_score,
    confusion_matrix,
    f1_score,
    precision_score,
    recall_score,
    roc_auc_score,
)
from sklearn.model_selection import train_test_split


def generate_clinical_dataset(n_samples: int = 6000, seed: int = 42):
    """Generates balanced multi-scenario clinical vitals + IMU fusion samples.

    Features:
      0: currentHr (BPM)
      1: currentSpo2 (%)
      2: baselineHr (BPM)
      3: baselineSpo2 (%)
      4: svmPeakG (G-force SVM peak; 1.0 = idle)
      5: stillnessRatio (0.0 .. 1.0 post-impact stillness)
    """
    rng = np.random.default_rng(seed)
    X_list = []
    y_list = []

    n_each = n_samples // 6

    # 1. Normal resting / walking / light exercise (SAFE = 0)
    b_hr = rng.normal(74, 7, n_each).clip(55, 95)
    b_sp = rng.normal(98, 1.0, n_each).clip(94, 100)
    hr = (b_hr + rng.normal(6, 14, n_each)).clip(50, 142)
    sp = (b_sp - rng.uniform(0, 2.5, n_each) + rng.normal(0, 0.8, n_each)).clip(91.5, 100)
    svm = rng.uniform(0.9, 2.1, n_each)
    still = rng.uniform(0.0, 0.55, n_each)
    X_list.append(np.column_stack([hr, sp, b_hr, b_sp, svm, still]))
    y_list.append(np.zeros(n_each, dtype=np.float32))

    # 2. Vigorous jogging/gym exercise (SAFE = 0 — elevated HR & SVM, LOW stillness!)
    b_hr = rng.normal(72, 6, n_each).clip(55, 90)
    b_sp = rng.normal(98, 0.8, n_each).clip(95, 100)
    hr = rng.uniform(118, 154, n_each) + rng.normal(0, 4, n_each)
    sp = rng.uniform(93.0, 99.0, n_each)
    svm = rng.uniform(1.8, 3.1, n_each)
    still = rng.uniform(0.0, 0.38, n_each)  # keeps moving continuously
    X_list.append(np.column_stack([hr, sp, b_hr, b_sp, svm, still]))
    y_list.append(np.zeros(n_each, dtype=np.float32))

    # 3. False-alarm phone/watch bump recovered quickly (SAFE = 0)
    b_hr = rng.normal(75, 6, n_each).clip(58, 92)
    b_sp = rng.normal(97.5, 1.0, n_each).clip(94, 100)
    hr = (b_hr + rng.normal(5, 9, n_each)).clip(52, 128)
    sp = (b_sp - rng.uniform(0, 1.5, n_each)).clip(92.5, 100)
    svm = rng.uniform(2.4, 3.9, n_each)
    still = rng.uniform(0.05, 0.48, n_each)  # user picks up / moves right away
    X_list.append(np.column_stack([hr, sp, b_hr, b_sp, svm, still]))
    y_list.append(np.zeros(n_each, dtype=np.float32))

    # 4. Critical Tachycardia / Bradycardia / Arrhythmia Shock (ANOMALY = 1)
    b_hr = rng.normal(74, 7, n_each).clip(55, 92)
    b_sp = rng.normal(98, 0.9, n_each).clip(94, 100)
    half = n_each // 2
    hr_high = rng.uniform(140, 205, half)
    hr_low = rng.uniform(26, 46, n_each - half)
    hr = np.concatenate([hr_high, hr_low])
    sp = rng.uniform(86, 97, n_each)
    svm = rng.uniform(0.95, 1.6, n_each)
    still = rng.uniform(0.45, 1.0, n_each)
    X_list.append(np.column_stack([hr, sp, b_hr, b_sp, svm, still]))
    y_list.append(np.ones(n_each, dtype=np.float32))

    # 5. Acute Hypoxia / Desaturation SpO2 < 90% or drop >= 6% (ANOMALY = 1)
    b_hr = rng.normal(76, 8, n_each).clip(58, 95)
    b_sp = rng.normal(98, 0.8, n_each).clip(95, 100)
    hr = (b_hr + rng.uniform(18, 55, n_each)).clip(65, 190)
    sp = rng.uniform(72, 91.5, n_each)
    svm = rng.uniform(0.95, 1.7, n_each)
    still = rng.uniform(0.42, 1.0, n_each)
    X_list.append(np.column_stack([hr, sp, b_hr, b_sp, svm, still]))
    y_list.append(np.ones(n_each, dtype=np.float32))

    # 6. Hard Fall on Wrist + Post-Fall Unconsciousness (ANOMALY = 1)
    b_hr = rng.normal(74, 6, n_each).clip(58, 92)
    b_sp = rng.normal(97.5, 1.0, n_each).clip(94, 100)
    hr = (b_hr + rng.uniform(20, 68, n_each)).clip(60, 195)
    sp = rng.uniform(84, 95.5, n_each)
    svm = rng.uniform(2.55, 6.2, n_each)
    still = rng.uniform(0.58, 1.0, n_each)  # motionless after impact
    X_list.append(np.column_stack([hr, sp, b_hr, b_sp, svm, still]))
    y_list.append(np.ones(n_each, dtype=np.float32))

    X = np.vstack(X_list).astype(np.float32)
    y = np.concatenate(y_list).astype(np.float32)
    return X, y


class SafeSoloRiskNet(nn.Module):
    def __init__(self):
        super().__init__()
        self.fc1 = nn.Linear(6, 16)
        self.relu1 = nn.ReLU()
        self.fc2 = nn.Linear(16, 8)
        self.relu2 = nn.ReLU()
        self.fc3 = nn.Linear(8, 1)

    def forward(self, x):
        x = self.relu1(self.fc1(x))
        x = self.relu2(self.fc2(x))
        return self.fc3(x)


def _create_byte_buffer(builder: flatbuffers.Builder, arr: np.ndarray | None) -> int:
    if arr is not None:
        raw = np.ascontiguousarray(arr, dtype=np.float32).tobytes()
        data_vec = builder.CreateByteVector(raw)
    else:
        data_vec = None
    tflite.BufferStart(builder)
    if data_vec is not None:
        tflite.BufferAddData(builder, data_vec)
    return tflite.BufferEnd(builder)


def _create_tensor(
    builder: flatbuffers.Builder,
    name: str,
    shape: list[int],
    buffer_idx: int,
) -> int:
    name_off = builder.CreateString(name)
    tflite.TensorStartShapeVector(builder, len(shape))
    for dim in reversed(shape):
        builder.PrependInt32(int(dim))
    shape_off = builder.EndVector()

    tflite.TensorStart(builder)
    tflite.TensorAddShape(builder, shape_off)
    tflite.TensorAddType(builder, tflite.TensorType.FLOAT32)
    tflite.TensorAddBuffer(builder, buffer_idx)
    tflite.TensorAddName(builder, name_off)
    return tflite.TensorEnd(builder)


def _create_fc_operator(
    builder: flatbuffers.Builder,
    opcode_idx: int,
    inputs: list[int],
    outputs: list[int],
    activation: int,
) -> int:
    tflite.OperatorStartInputsVector(builder, len(inputs))
    for idx in reversed(inputs):
        builder.PrependInt32(idx)
    in_off = builder.EndVector()

    tflite.OperatorStartOutputsVector(builder, len(outputs))
    for idx in reversed(outputs):
        builder.PrependInt32(idx)
    out_off = builder.EndVector()

    tflite.FullyConnectedOptionsStart(builder)
    tflite.FullyConnectedOptionsAddFusedActivationFunction(builder, activation)
    fc_opt_off = tflite.FullyConnectedOptionsEnd(builder)

    tflite.OperatorStart(builder)
    tflite.OperatorAddOpcodeIndex(builder, opcode_idx)
    tflite.OperatorAddInputs(builder, in_off)
    tflite.OperatorAddOutputs(builder, out_off)
    tflite.OperatorAddBuiltinOptionsType(
        builder, tflite.BuiltinOptions.FullyConnectedOptions
    )
    tflite.OperatorAddBuiltinOptions(builder, fc_opt_off)
    return tflite.OperatorEnd(builder)


def _create_logistic_operator(
    builder: flatbuffers.Builder,
    opcode_idx: int,
    input_idx: int,
    output_idx: int,
) -> int:
    tflite.OperatorStartInputsVector(builder, 1)
    builder.PrependInt32(input_idx)
    in_off = builder.EndVector()

    tflite.OperatorStartOutputsVector(builder, 1)
    builder.PrependInt32(output_idx)
    out_off = builder.EndVector()

    tflite.OperatorStart(builder)
    tflite.OperatorAddOpcodeIndex(builder, opcode_idx)
    tflite.OperatorAddInputs(builder, in_off)
    tflite.OperatorAddOutputs(builder, out_off)
    return tflite.OperatorEnd(builder)


def export_tflite_flatbuffer(
    w0: np.ndarray,
    b0: np.ndarray,
    w1: np.ndarray,
    b1: np.ndarray,
    w2: np.ndarray,
    b2: np.ndarray,
    out_path: Path,
) -> bytes:
    """Exports trained MLP (FC+ReLU -> FC+ReLU -> FC -> Logistic) into TFLite v3 binary."""
    builder = flatbuffers.Builder(32768)

    # Buffers: 0 empty, 1..6 layer weights/biases
    buffers = [
        _create_byte_buffer(builder, None),
        _create_byte_buffer(builder, w0),
        _create_byte_buffer(builder, b0),
        _create_byte_buffer(builder, w1),
        _create_byte_buffer(builder, b1),
        _create_byte_buffer(builder, w2),
        _create_byte_buffer(builder, b2),
    ]
    tflite.ModelStartBuffersVector(builder, len(buffers))
    for buf in reversed(buffers):
        builder.PrependUOffsetTRelative(buf)
    buffers_vec = builder.EndVector()

    # Tensors: 0=input[1,6], 1=W0, 2=b0, 3=h1[1,16], 4=W1, 5=b1, 6=h2[1,8], 7=W2, 8=b2, 9=logits[1,1], 10=prob[1,1]
    tensors = [
        _create_tensor(builder, "vitals_imu_input", [1, 6], 0),
        _create_tensor(builder, "fc1_weight", list(w0.shape), 1),
        _create_tensor(builder, "fc1_bias", list(b0.shape), 2),
        _create_tensor(builder, "fc1_relu_out", [1, 16], 0),
        _create_tensor(builder, "fc2_weight", list(w1.shape), 3),
        _create_tensor(builder, "fc2_bias", list(b1.shape), 4),
        _create_tensor(builder, "fc2_relu_out", [1, 8], 0),
        _create_tensor(builder, "fc3_weight", list(w2.shape), 5),
        _create_tensor(builder, "fc3_bias", list(b2.shape), 6),
        _create_tensor(builder, "fc3_logits", [1, 1], 0),
        _create_tensor(builder, "risk_probability", [1, 1], 0),
    ]
    tflite.SubGraphStartTensorsVector(builder, len(tensors))
    for t in reversed(tensors):
        builder.PrependUOffsetTRelative(t)
    tensors_vec = builder.EndVector()

    # OperatorCodes: 0 = FULLY_CONNECTED (9), 1 = LOGISTIC (14)
    opcodes = []
    for code in (tflite.BuiltinOperator.FULLY_CONNECTED, tflite.BuiltinOperator.LOGISTIC):
        tflite.OperatorCodeStart(builder)
        tflite.OperatorCodeAddDeprecatedBuiltinCode(builder, code)
        tflite.OperatorCodeAddBuiltinCode(builder, code)
        tflite.OperatorCodeAddVersion(builder, 1)
        opcodes.append(tflite.OperatorCodeEnd(builder))
    tflite.ModelStartOperatorCodesVector(builder, len(opcodes))
    for oc in reversed(opcodes):
        builder.PrependUOffsetTRelative(oc)
    opcodes_vec = builder.EndVector()

    # Operators
    operators = [
        _create_fc_operator(builder, 0, [0, 1, 2], [3], tflite.ActivationFunctionType.RELU),
        _create_fc_operator(builder, 0, [3, 4, 5], [6], tflite.ActivationFunctionType.RELU),
        _create_fc_operator(builder, 0, [6, 7, 8], [9], tflite.ActivationFunctionType.NONE),
        _create_logistic_operator(builder, 1, 9, 10),
    ]
    tflite.SubGraphStartOperatorsVector(builder, len(operators))
    for op in reversed(operators):
        builder.PrependUOffsetTRelative(op)
    ops_vec = builder.EndVector()

    tflite.SubGraphStartInputsVector(builder, 1)
    builder.PrependInt32(0)
    sg_inputs = builder.EndVector()

    tflite.SubGraphStartOutputsVector(builder, 1)
    builder.PrependInt32(10)
    sg_outputs = builder.EndVector()

    sg_name = builder.CreateString("safesolo_risk_mlp")
    tflite.SubGraphStart(builder)
    tflite.SubGraphAddTensors(builder, tensors_vec)
    tflite.SubGraphAddInputs(builder, sg_inputs)
    tflite.SubGraphAddOutputs(builder, sg_outputs)
    tflite.SubGraphAddOperators(builder, ops_vec)
    tflite.SubGraphAddName(builder, sg_name)
    sg_off = tflite.SubGraphEnd(builder)

    tflite.ModelStartSubgraphsVector(builder, 1)
    builder.PrependUOffsetTRelative(sg_off)
    subgraphs_vec = builder.EndVector()

    desc_off = builder.CreateString("SafeSolo TinyML Risk Classifier v1.0 (6->16->8->1)")
    tflite.ModelStart(builder)
    tflite.ModelAddVersion(builder, 3)
    tflite.ModelAddOperatorCodes(builder, opcodes_vec)
    tflite.ModelAddSubgraphs(builder, subgraphs_vec)
    tflite.ModelAddDescription(builder, desc_off)
    tflite.ModelAddBuffers(builder, buffers_vec)
    model_off = tflite.ModelEnd(builder)

    builder.Finish(model_off, file_identifier=b"TFL3")
    raw_bytes = bytes(builder.Output())
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(raw_bytes)
    return raw_bytes


def verify_flatbuffer_roundtrip(
    raw_bytes: bytes, X_probe: np.ndarray, torch_probs: np.ndarray
) -> float:
    parsed = tflite.Model.GetRootAs(raw_bytes, 0)
    assert parsed.Version() == 3, f"Expected TFLite version 3, got {parsed.Version()}"
    assert parsed.SubgraphsLength() == 1
    sg = parsed.Subgraphs(0)
    assert sg.TensorsLength() == 11
    assert sg.OperatorsLength() == 4

    def _buf_f32(tensor_idx: int, shape: tuple[int, ...]) -> np.ndarray:
        b_idx = sg.Tensors(tensor_idx).Buffer()
        buf_bytes = parsed.Buffers(b_idx).DataAsNumpy().tobytes()
        return np.frombuffer(buf_bytes, dtype=np.float32).reshape(shape)

    w0 = _buf_f32(1, (16, 6))
    b0 = _buf_f32(2, (16,))
    w1 = _buf_f32(4, (8, 16))
    b1 = _buf_f32(5, (8,))
    w2 = _buf_f32(7, (1, 8))
    b2 = _buf_f32(8, (1,))

    h1 = np.maximum(0.0, X_probe @ w0.T + b0)
    h2 = np.maximum(0.0, h1 @ w1.T + b1)
    logits = h2 @ w2.T + b2
    fb_probs = 1.0 / (1.0 + np.exp(-logits.reshape(-1)))
    max_diff = float(np.max(np.abs(fb_probs - torch_probs)))
    assert max_diff < 1e-4, f"FlatBuffer forward mismatch: {max_diff}"
    return max_diff


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--eval", action="store_true", help="Print full evaluation benchmark report")
    parser.add_argument("--samples", type=int, default=6000)
    parser.add_argument("--epochs", type=int, default=160)
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parents[2]
    tflite_path = repo_root / "assets" / "models" / "safesolo_ai.tflite"
    meta_path = repo_root / "assets" / "models" / "safesolo_ai_metadata.json"

    torch.manual_seed(42)
    X, y = generate_clinical_dataset(args.samples, seed=42)
    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.2, random_state=42, stratify=y
    )

    mean = X_train.mean(axis=0).astype(np.float32)
    std = np.where(X_train.std(axis=0) < 1e-5, 1.0, X_train.std(axis=0)).astype(np.float32)

    X_train_n = torch.tensor((X_train - mean) / std, dtype=torch.float32)
    y_train_t = torch.tensor(y_train.reshape(-1, 1), dtype=torch.float32)
    X_test_n = torch.tensor((X_test - mean) / std, dtype=torch.float32)

    model = SafeSoloRiskNet()
    optimizer = torch.optim.Adam(model.parameters(), lr=0.015, weight_decay=1e-4)
    criterion = nn.BCEWithLogitsLoss()

    for _ in range(args.epochs):
        model.train()
        optimizer.zero_grad()
        loss = criterion(model(X_train_n), y_train_t)
        loss.backward()
        optimizer.step()

    model.eval()
    with torch.no_grad():
        probs = torch.sigmoid(model(X_test_n)).numpy().reshape(-1)
    preds = (probs >= 0.5).astype(np.int32)
    y_true = y_test.astype(np.int32)

    acc = float(accuracy_score(y_true, preds))
    prec = float(precision_score(y_true, preds))
    rec = float(recall_score(y_true, preds))
    f1 = float(f1_score(y_true, preds))
    auc = float(roc_auc_score(y_true, probs))
    cm = confusion_matrix(y_true, preds).tolist()

    # Fold standardization (x - mean) / std directly into fc1 weights so TFLite takes raw clinical inputs
    w0_raw = model.fc1.weight.detach().numpy().astype(np.float32)
    b0_raw = model.fc1.bias.detach().numpy().astype(np.float32)
    w0_eff = (w0_raw / std.reshape(1, -1)).astype(np.float32)
    b0_eff = (b0_raw - (w0_eff @ mean)).astype(np.float32)

    w1 = model.fc2.weight.detach().numpy().astype(np.float32)
    b1 = model.fc2.bias.detach().numpy().astype(np.float32)
    w2 = model.fc3.weight.detach().numpy().astype(np.float32)
    b2 = model.fc3.bias.detach().numpy().astype(np.float32)

    raw_bytes = export_tflite_flatbuffer(w0_eff, b0_eff, w1, b1, w2, b2, tflite_path)
    max_diff = verify_flatbuffer_roundtrip(raw_bytes, X_test[:32], probs[:32])

    metadata = {
        "modelVersion": "safesolo-tinyml-v1.0",
        "architecture": "MLP 6 -> 16 (ReLU) -> 8 (ReLU) -> 1 (Sigmoid)",
        "features": [
            "currentHr",
            "currentSpo2",
            "baselineHr",
            "baselineSpo2",
            "svmPeakG",
            "stillnessRatio",
        ],
        "trainSamples": int(len(X_train)),
        "testSamples": int(len(X_test)),
        "tfliteBytes": int(len(raw_bytes)),
        "accuracy": round(acc, 4),
        "precision": round(prec, 4),
        "recall": round(rec, 4),
        "f1Score": round(f1, 4),
        "rocAuc": round(auc, 4),
        "confusionMatrix": cm,
        "flatbufferParityMaxError": max_diff,
        "weights": {
            "w0": w0_eff.tolist(),
            "b0": b0_eff.tolist(),
            "w1": w1.tolist(),
            "b1": b1.tolist(),
            "w2": w2.tolist(),
            "b2": b2.tolist(),
        },
    }
    meta_path.write_text(json.dumps(metadata, indent=2), encoding="utf-8")

    print(f"Exported TFLite: {tflite_path} ({len(raw_bytes)} bytes, magic={raw_bytes[4:8]})")
    print(f"Benchmark (n={len(X_test)}): Acc={acc:.4f}, Prec={prec:.4f}, Rec={rec:.4f}, F1={f1:.4f}, AUC={auc:.4f}")
    print(f"Confusion Matrix: {cm}, FlatBuffer Max Error: {max_diff:.2e}")
    if args.eval:
        assert acc >= 0.92, f"Expected accuracy >= 0.92, got {acc}"
        assert f1 >= 0.92, f"Expected F1 >= 0.92, got {f1}"


if __name__ == "__main__":
    main()
