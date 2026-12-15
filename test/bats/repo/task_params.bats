#!/usr/bin/env bats

setup() {
  load test_helper
  PARAMS="${RS_SRC}/config/ros_node.param.yaml"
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

param() {
  yq ".[\"/**\"].ros__parameters.$1" "${PARAMS}"
}

param_tag() {
  yq ".[\"/**\"].ros__parameters.$1 | tag" "${PARAMS}"
}

@test "param file sets every task key of mark_a and mark_b" {
  local mark key missing=()
  for mark in mark_a mark_b; do
    for key in "${MARK_KEYS[@]}"; do
      [ "$(param_tag "${mark}.${key}")" = '!!null' ] && missing+=("${mark}.${key}")
    done
  done
  echo "missing: ${missing[*]}"
  [ "${#missing[@]}" -eq 0 ]
}

@test "mark keys have the expected YAML types" {
  local mark key want got bad=()
  for mark in mark_a mark_b; do
    for key in "${MARK_KEYS[@]}"; do
      case "${key}" in
        enabled) want='!!bool' ;;
        roi.*) want='!!seq' ;;
        min_extent_px) want='!!int' ;;
        instance_select | feature.* | scale.source) want='!!str' ;;
        *) want='!!float|!!int' ;;
      esac
      got="$(param_tag "${mark}.${key}")"
      [[ "${got}" =~ ^(${want})$ ]] || bad+=("${mark}.${key}=${got}(want ${want})")
    done
  done
  echo "bad: ${bad[*]}"
  [ "${#bad[@]}" -eq 0 ]
}

@test "roi.x and roi.y are two non-negative integers, begin < end" {
  local mark axis n
  for mark in mark_a mark_b; do
    for axis in x y; do
      n="$(param "${mark}.roi.${axis} | length")"
      echo "${mark}.roi.${axis}: $(param "${mark}.roi.${axis}" | tr '\n' ' ')"
      [ "${n}" -eq 2 ]
      [ "$(param "${mark}.roi.${axis}[0] | tag")" = '!!int' ]
      [ "$(param "${mark}.roi.${axis}[1] | tag")" = '!!int' ]
      [ "$(param "${mark}.roi.${axis}[0]")" -ge 0 ]
      [ "$(param "${mark}.roi.${axis}[0]")" -lt "$(param "${mark}.roi.${axis}[1]")" ]
    done
  done
}

@test "mark_a is enabled" {
  [ "$(param mark_a.enabled)" = true ]
}

@test "mark_a does not take its scale from mark_a" {
  local src
  src="$(param mark_a.scale.source)"
  echo "mark_a.scale.source=${src}"
  [[ "${src}" =~ ^(known_height|known_width|fixed)$ ]]
}

@test "choice keys hold one of the allowed values" {
  local mark
  for mark in mark_a mark_b; do
    echo "${mark}: $(param "${mark}.instance_select") $(param "${mark}.feature.row") $(param "${mark}.feature.col") $(param "${mark}.scale.source")"
    [[ "$(param "${mark}.instance_select")" =~ ^(union|largest)$ ]]
    [[ "$(param "${mark}.feature.row")" =~ ^(bbox_center|bbox_top|bbox_bottom|centroid)$ ]]
    [[ "$(param "${mark}.feature.col")" =~ ^(bbox_center|bbox_left|bbox_right|centroid)$ ]]
    [[ "$(param "${mark}.scale.source")" =~ ^(known_height|known_width|fixed|mark_a)$ ]]
  done
}

@test "output_frame defaults to body" {
  [ "$(param_tag output_frame)" = '!!str' ]
  [ "$(param output_frame)" = body ]
}

@test "body_frame_id is a non-empty string" {
  [ "$(param_tag body_frame_id)" = '!!str' ]
  [ -n "$(param body_frame_id)" ]
}
