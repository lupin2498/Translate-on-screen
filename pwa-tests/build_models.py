#!/usr/bin/env python3
"""Tạo các tệp trong pwa/models/ từ mô hình PP-OCR gốc của PaddlePaddle (Apache-2.0).

Trọng số được lưu dạng float16 để tệp tải về nhỏ đi một nửa; ONNX Runtime đổi lại float32 khi nạp,
nên tốc độ và kết quả như bản gốc.

Dùng: build_models.py <thư mục chứa <tên>/inference.onnx và inference.yml> <thư mục ra>
Tải gốc: https://huggingface.co/PaddlePaddle/<tên>/resolve/<revision>/inference.onnx (và inference.yml)
"""
import hashlib
import os
import sys

import numpy as np
import onnx
import yaml
from onnx import TensorProto, helper, numpy_helper

# tên tệp ra: (tên mô hình gốc, sha256 của inference.onnx gốc)
MODELS = {
    "v6-tiny-det": ("PP-OCRv6_tiny_det_onnx", "193bab7a"),
    "v6-tiny-rec": ("PP-OCRv6_tiny_rec_onnx", "9ef676d6"),
    "v6-small-rec": ("PP-OCRv6_small_rec_onnx", "5435fd74"),
    "v5-cyrillic-rec": ("cyrillic_PP-OCRv5_mobile_rec_onnx", "5371ee1d"),
    "v5-korean-rec": ("korean_PP-OCRv5_mobile_rec_onnx", "92f0b778"),
    "v5-thai-rec": ("th_PP-OCRv5_mobile_rec_onnx", None),
    "v5-arabic-rec": ("arabic_PP-OCRv5_mobile_rec_onnx", None),
    "v5-devanagari-rec": ("devanagari_PP-OCRv5_mobile_rec_onnx", None),
}
MIN_ELEMENTS = 1024

src, dst = sys.argv[1], sys.argv[2]
os.makedirs(dst, exist_ok=True)
for name, (folder, sha) in MODELS.items():
    path = os.path.join(src, folder, "inference.onnx")
    raw = open(path, "rb").read()
    digest = hashlib.sha256(raw).hexdigest()
    if sha and not digest.startswith(sha):
        sys.exit(f"{folder}: sha256 {digest[:8]} khác {sha}")
    model = onnx.load_from_string(raw)
    graph = model.graph
    casts, packed = [], 0

    def pack(array, out):
        """Trọng số float32 → hằng float16 + phép đổi về float32 mang đúng tên cũ."""
        half = array.astype(np.float16)
        if not np.isfinite(half).all():
            return None
        casts.append(helper.make_node("Cast", [out + "_f16"], [out], to=TensorProto.FLOAT, name=out + "_cast"))
        return numpy_helper.from_array(half, out + "_f16")

    for t in list(graph.initializer):
        if t.data_type == TensorProto.FLOAT and np.prod(t.dims) >= MIN_ELEMENTS:
            new = pack(numpy_helper.to_array(t), t.name)
            if new:
                graph.initializer.remove(t)
                graph.initializer.append(new)
                packed += 1
    for node in list(graph.node):
        if node.op_type != "Constant" or not node.attribute or node.attribute[0].name != "value":
            continue
        t = node.attribute[0].t
        if t.data_type == TensorProto.FLOAT and np.prod(t.dims) >= MIN_ELEMENTS:
            new = pack(numpy_helper.to_array(t), node.output[0])
            if new:
                graph.node.remove(node)
                graph.initializer.append(new)
                packed += 1
    nodes = list(graph.node)
    del graph.node[:]
    graph.node.extend(casts + nodes)
    del graph.value_info[:]
    # IR 3 bắt khai báo trọng số như đầu vào, khi đó ONNX Runtime không coi chúng là hằng số
    names = {t.name for t in graph.initializer} | {c.output[0] for c in casts}
    inputs = [i for i in graph.input if i.name not in names]
    del graph.input[:]
    graph.input.extend(inputs)
    model.ir_version = max(model.ir_version, 4)
    onnx.checker.check_model(model)
    out = os.path.join(dst, name + ".onnx")
    onnx.save(model, out)
    line = f"{name:18} {folder:38} {digest[:16]} {len(raw)/1e6:6.2f} MB → {os.path.getsize(out)/1e6:5.2f} MB ({packed} bảng trọng số)"
    chars = (yaml.safe_load(open(os.path.join(src, folder, "inference.yml"), encoding="utf-8")).get("PostProcess") or {}).get("character_dict")
    if chars:
        with open(os.path.join(dst, name + ".txt"), "w", encoding="utf-8") as f:
            f.write("\n".join(str(c) for c in chars) + "\n")
        line += f", {len(chars)} ký tự"
    print(line)
