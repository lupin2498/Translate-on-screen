#!/usr/bin/env bash
# Máy mô phỏng iOS 27.2 làm treo máy GitHub: thử bản 27.0.
SIM_IOS=27.0 exec bash "$(dirname "$0")/tac-vu-cuoi.sh" "$1"
