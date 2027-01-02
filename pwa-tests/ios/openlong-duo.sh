#!/usr/bin/env bash
# iOS 27 có cắt link dài khi một ứng dụng mở Safari không? (iPhone Duo không có ứng dụng Phím tắt: chỉ phần đầu của bài thử có kết quả)
SIM_NAME="iPhone Duo" exec bash "$(dirname "$0")/openlong.sh" "$1"
