# shellcheck shell=sh
# Package names used by the tests: the only place under test/ that spells
# them. A repo created from the template renames its core crate and ROS
# package to <module>_core / <module>_ros and changes them here (see the
# README, "從範本建立 node repo").
# POSIX sh: sourced by the bats helpers and the test/sh scripts.
PKG=node_ros
TEMPLATE_CORE=node_core
CORE=geometry_compensation_core
