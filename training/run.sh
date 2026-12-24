#!/usr/bin/env bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
work_dir="${ADSB_TRAIN_WORK_DIR:-$project_dir/training/work}"
image_name="adsb-trainer:qwen3-0.6b-v2"
export_image="adsb-exporter:${image_name#*:}"
mkdir -p "$work_dir"
work_dir="$(cd "$work_dir" && pwd)"
command_name="${1:-check}"
if [[ $# -gt 0 ]]; then shift; fi
common=(--rm --network=host --cpus=2 --memory=6g --memory-swap=6g --shm-size=512m --mount "type=bind,source=$work_dir,target=/work")
gpu=(--device=nvidia.com/gpu=all)
case "$command_name" in
  build)
    docker build --file "$project_dir/training/Dockerfile" --tag "$image_name" "$project_dir"
    ;;
  check)
    docker run "${common[@]}" "${gpu[@]}" "$image_name" --check "$@"
    ;;
  smoke)
    set +e
    docker run "${common[@]}" "${gpu[@]}" "$image_name" --smoke --output /work/smoke "$@"
    result=$?
    set -e
    if [[ $result -eq 42 ]]; then
      docker run "${common[@]}" "${gpu[@]}" "$image_name" --smoke --length 256 --rank 4 --output /work/smoke-small "$@"
      cp "$work_dir/smoke-small/report.json" "$work_dir/smoke/report.json"
    elif [[ $result -ne 0 ]]; then
      exit "$result"
    fi
    ;;
  train)
    read -r sequence_length lora_rank < <(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["length"],r["rank"])' "$work_dir/smoke/report.json")
    docker run "${common[@]}" "${gpu[@]}" "$image_name" --length "$sequence_length" --rank "$lora_rank" "$@"
    ;;
  evaluate)
    docker run "${common[@]}" "${gpu[@]}" --entrypoint python "$image_name" /app/training/evaluate.py "$@"
    ;;
  export-image)
    docker build --file "$project_dir/training/Dockerfile.export" --tag "$export_image" "$project_dir"
    ;;
  export)
    docker run "${common[@]}" "$export_image" "$@"
    ;;
  *)
    echo "Usage: training/run.sh {build|check|smoke|train|evaluate|export-image|export} [arguments]" >&2
    exit 2
    ;;
esac
