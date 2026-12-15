#!/usr/bin/env bats

IFACE_PKG=vision_interfaces
IFACE_TAG=v0.2.0

setup() {
  load test_helper
}

repos_entry() {
  python3 -c '
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])) or {}
e = (doc.get("repositories") or {}).get(sys.argv[2])
if not e:
    sys.exit("no entry %s in %s" % (sys.argv[2], sys.argv[1]))
print(e.get("type"), e.get("url"), e.get("version"))
' "${RS_SRC}/interfaces.repos" "$1"
}

@test "interfaces.repos pins vision_interfaces (git) to tag v0.2.0" {
  run repos_entry "${IFACE_PKG}"
  echo "${output}"
  [ "${status}" -eq 0 ]
  read -r type url version <<<"${output}"
  [ "${type}" = git ]
  [[ "${url}" == *"/ycpss91255-lab/vision_interfaces" || "${url}" == *"/ycpss91255-lab/vision_interfaces.git" ]]
  [ "${version}" = "${IFACE_TAG}" ]
}

@test "interfaces.packages lists vision_interfaces" {
  run grep -vE '^[[:space:]]*(#|$)' "${RS_SRC}/interfaces.packages"
  echo "${output}"
  grep -qx "${IFACE_PKG}" <<<"${output}"
}

@test "the ROS package.xml depends on vision_interfaces" {
  run python3 -c '
import sys, xml.etree.ElementTree as E
root = E.parse(sys.argv[1]).getroot()
deps = [d.text for t in ("depend", "build_depend") for d in root.findall(t)]
print(deps)
sys.exit(0 if sys.argv[2] in deps else 1)
' "${RS_SRC}/ros/package.xml" "${IFACE_PKG}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "the test environment finds the vision_interfaces package" {
  run timeout --kill-after=5 60 ros2 pkg prefix "${IFACE_PKG}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "ros2 interface show vision_interfaces/msg/MarkOffsetResult lists marks" {
  run timeout --signal=INT --kill-after=5 60 \
    ros2 interface show "${IFACE_PKG}/msg/MarkOffsetResult"
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -q 'MarkOffset\[\] marks' <<<"${output}"
}

@test "the ROS crate compiles and runs a test using vision_interfaces::msg::MarkOffsetResult" {
  local src="${RS_WS}/vision_interfaces_probe_src"
  rm -rf "${src}"
  mkdir -p "${src}"
  cp -a "${RS_SRC}/." "${src}/"
  rm -rf "${src}/target"
  cp "${RS_FIXTURES}/vision_interfaces_probe/vision_interfaces_probe.rs" "${src}/ros/tests/"
  run cargo test --locked --offline --manifest-path "${src}/Cargo.toml" \
    -p "${PKG}" --test vision_interfaces_probe
  echo "${output}" | tail -n 40
  [ "${status}" -eq 0 ]
  grep -q 'vision_interfaces_v0_2_0_messages_are_usable ... ok' <<<"${output}"
}
