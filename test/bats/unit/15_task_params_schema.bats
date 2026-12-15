#!/usr/bin/env bats

setup() {
  load test_helper
  PS="${RS_SRC}/script/lint/param_schema.sh"
  REPO_CONFIG="${RS_SRC}/config/ros_node.param.yaml"
  SCHEMA="${RS_SRC}/schema/ros_node.schema.json"
  MUTATED="${BATS_TEST_TMPDIR}/mutated.param.yaml"
}

mutate() {
  python3 -c '
import json, sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
node = doc["/**"]["ros__parameters"]
*path, leaf = sys.argv[3].split(".")
for k in path:
    node = node.setdefault(k, {})
if sys.argv[4] == "--delete":
    if leaf not in node:
        sys.exit(f"missing repo default: {sys.argv[3]}")
    del node[leaf]
else:
    node[leaf] = json.loads(sys.argv[4])
yaml.safe_dump(doc, open(sys.argv[2], "w"))
' "${REPO_CONFIG}" "${MUTATED}" "$1" "$2"
}

check_mutated() {
  run "${PS}" "${MUTATED}" "${SCHEMA}"
  echo "exit=${status}"
  echo "${output}"
}

rejects() {
  mutate "$1" "$2"
  check_mutated
  [ "${status}" -eq 1 ] || { echo "$1=$2 was accepted"; return 1; }
  grep -q "${3:-${1##*.}}" <<<"${output}" || { echo "output does not name $1"; return 1; }
}

accepts() {
  mutate "$1" "$2"
  check_mutated
  [ "${status}" -eq 0 ] || { echo "$1=$2 was rejected"; return 1; }
}

MARK_KEYS=(
  enabled
  roi.x
  roi.y
  instance_select
  min_extent_px
  feature.row
  feature.col
  target.row_px
  target.col_px
  target.offset_x_opt_m
  target.offset_y_opt_m
  scale.source
  scale.known_height_m
  scale.known_width_m
  scale.fixed_m_per_px
)

@test "repo param file passes its schema" {
  run "${PS}" "${REPO_CONFIG}" "${SCHEMA}"
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "schema requires every task key" {
  local mark key
  for mark in mark_a mark_b; do
    for key in roi feature target scale "${MARK_KEYS[@]}"; do
      rejects "${mark}.${key}" --delete
    done
  done
  rejects mark_a --delete
  rejects mark_b --delete
  rejects output_frame --delete
  rejects body_frame_id --delete
}

@test "schema rejects an unknown key inside a mark" {
  rejects mark_a.extra 1 extra
  rejects mark_b.scale.extra 1 extra
}

@test "output_frame: body and optical only" {
  accepts output_frame '"optical"'
  accepts output_frame '"body"'
  rejects output_frame '"camera"'
}

@test "body_frame_id: non-empty string" {
  accepts body_frame_id '"synthetic_frame"'
  rejects body_frame_id '""'
  rejects body_frame_id '1'
}

@test "choice keys reject values outside their set" {
  rejects mark_a.instance_select '"biggest"'
  rejects mark_a.feature.row '"bbox_left"'
  rejects mark_a.feature.col '"bbox_top"'
  rejects mark_a.scale.source '"depth"'
  rejects mark_b.scale.source '"mark_b"'
}

@test "choice keys accept every value of their set" {
  local v
  for v in union largest; do accepts mark_b.instance_select "\"${v}\""; done
  for v in bbox_center bbox_top bbox_bottom centroid; do accepts mark_b.feature.row "\"${v}\""; done
  for v in bbox_center bbox_left bbox_right centroid; do accepts mark_b.feature.col "\"${v}\""; done
  for v in known_height known_width fixed mark_a; do accepts mark_b.scale.source "\"${v}\""; done
}

@test "types: enabled bool, min_extent_px non-negative integer, target and scale numbers" {
  rejects mark_a.enabled '"yes"'
  rejects mark_a.min_extent_px '-1'
  rejects mark_a.min_extent_px '1.5'
  rejects mark_a.target.row_px '"415"'
  rejects mark_b.target.offset_y_opt_m 'null'
  rejects mark_b.scale.fixed_m_per_px '"0.002"'
}

@test "roi: two non-negative integers" {
  rejects mark_a.roi.x '[600]' roi
  rejects mark_a.roi.x '[600, 700, 800]' roi
  rejects mark_a.roi.y '[-1, 500]' roi
  rejects mark_b.roi.y '[0.5, 500]' roi
  rejects mark_b.roi.x '"0:100"' roi
}

@test "target and scale accept integers and reject non-finite numbers" {
  local mark key
  for mark in mark_a mark_b; do
    for key in "${MARK_KEYS[@]}"; do
      case "${key}" in
        target.* | scale.*_m | scale.fixed_m_per_px)
          accepts "${mark}.${key}" 0
          rejects "${mark}.${key}" NaN
          rejects "${mark}.${key}" Infinity
          rejects "${mark}.${key}" -Infinity
          ;;
      esac
    done
  done
}

@test "schema leaves scale positivity to core validation" {
  accepts mark_a.scale.known_height_m -1
  accepts mark_b.scale.fixed_m_per_px -0.5
}
