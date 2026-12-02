#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

usage() {
	cat <<USAGE
Usage: $0 [--apply VERSION]

With no arguments, report available updates as tab-separated columns:
family, current version, new version, upstream tag. No files are changed.
--apply VERSION updates the version .hcl file for the family in VERSION.

Examples:
  $0
  $0 --apply 26.05.7
  $0 --apply 26.11.1-2
USAGE
}

parse_tag() {
	local tag=$1 patch revision stable
	[[ $tag =~ ^slurm-([0-9]{2})-([0-9]{2})-([0-9]+)-([0-9]+|0rc[0-9]+)$ ]] || return 1
	release_family="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
	patch=${BASH_REMATCH[3]}
	revision=${BASH_REMATCH[4]}
	release_version="${release_family}.${patch}"
	stable=1
	if [[ $revision == 0rc* ]]; then
		release_version+="-${revision}"
		revision=${revision#0rc}
		stable=0
	elif [[ $revision != 1 ]]; then
		release_version+="-${revision}"
	fi
	printf -v release_key '%09d%d%09d' "$((10#$patch))" "$stable" "$((10#$revision))"
}

read_family() {
	local family=$1 config
	config="schedmd/slurm/${family}.hcl"
	[[ -f $config ]] || {
		echo "No configuration for $family" >&2
		return 1
	}
	current_version=$(sed -nE 's/^slurm_version = "([^"]+)"$/\1/p' "$config")
	if [[ ! $current_version =~ ^${family//./\.}\.[0-9]+(-([0-9]+|0rc[0-9]+))?$ ]]; then
		echo "Invalid Slurm version in $config" >&2
		return 1
	fi
	current_tag="slurm-${current_version//./-}"
	[[ $current_version == *-* ]] || current_tag+=-1
	parse_tag "$current_tag"
	current_key=$release_key
}

apply_update() {
	local version=$1 tag family
	[[ $version =~ ^[0-9]{2}\.[0-9]{2}\.[0-9]+(-([0-9]+|0rc[0-9]+))?$ ]] || {
		echo "Not a Slurm version: $version" >&2
		return 1
	}
	tag="slurm-${version//./-}"
	[[ $version == *-* ]] || tag+=-1
	parse_tag "$tag"
	family=$release_family
	read_family "$family"
	# read_family reuses the release_* globals, so re-parse the tag.
	parse_tag "$tag"
	if [[ ! $release_key > $current_key ]] ||
		[[ $current_version != *rc* && $release_version == *rc* ]]; then
		echo "Not a permitted update: $current_version -> $release_version" >&2
		return 1
	fi
	config="schedmd/slurm/${family}.hcl"
	sed -E "s/^slurm_version = .*/slurm_version = \"$release_version\"/" "$config" >"$config.tmp"
	mv "$config.tmp" "$config"
}

options=$(getopt -o h --long help,apply: -n "$0" -- "$@") || {
	usage >&2
	exit 1
}
eval set -- "$options"
while true; do
	case $1 in
	-h | --help)
		usage
		exit 0
		;;
	--apply)
		apply=$2
		shift 2
		;;
	--)
		shift
		break
		;;
	esac
done
if [[ -v apply ]]; then
	apply_update "$apply"
	exit 0
fi
[[ $# == 0 ]] || {
	usage >&2
	exit 1
}

export LC_ALL=C
tags=$(git ls-remote --tags --refs https://github.com/SchedMD/slurm.git 'slurm-*')
for config in schedmd/slurm/[0-9][0-9].[0-9][0-9].hcl; do
	[[ -f $config ]] || continue
	family=${config##*/}
	family=${family%.hcl}
	read_family "$family"
	latest_key=$current_key
	latest_version=$current_version
	latest_tag=$current_tag
	while read -r _ ref; do
		tag=${ref##*/}
		parse_tag "$tag" || continue
		[[ $release_family == "$family" ]] || continue
		[[ $current_version == *rc* || $release_version != *rc* ]] || continue
		if [[ $release_key > $latest_key ]]; then
			latest_key=$release_key
			latest_version=$release_version
			latest_tag=$tag
		fi
	done <<<"$tags"
	if [[ $latest_key > $current_key ]]; then
		printf '%s\t%s\t%s\t%s\n' "$family" "$current_version" "$latest_version" "$latest_tag"
	fi
done
