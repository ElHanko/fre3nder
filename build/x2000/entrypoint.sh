#!/bin/sh
set -eu

project=/project
work=/work
version_file="$project/VERSION"
[ -f "$version_file" ] || {
	echo 'VERSION is missing' >&2
	exit 1
}
parse_release_version() {
	candidate=$1

	printf '%s\n' "$candidate" |
		grep -Eq '^[1-9][0-9]{3}\.[1-9][0-9]*(\.[1-9][0-9]*)?(\.(a|b|rc))?$' ||
		return 1

	release_year=${candidate%%.*}
	version_tail=${candidate#*.}
	release_number=${version_tail%%.*}
	release_patch=0
	release_stage=final

	version_tail=${version_tail#"$release_number"}
	version_tail=${version_tail#.}

	case "$version_tail" in
	'') ;;
	a) release_stage=alpha ;;
	b) release_stage=beta ;;
	rc) release_stage=rc ;;
	*.*)
		release_patch=${version_tail%%.*}

		case "${version_tail#*.}" in
		a) release_stage=alpha ;;
		b) release_stage=beta ;;
		rc) release_stage=rc ;;
		esac
		;;
	*) release_patch=$version_tail ;;
	esac
}

version=$(cat "$version_file")
if [ "$(wc -l < "$version_file")" -ne 1 ] ||
	! printf '%s\n' "$version" | cmp -s - "$version_file" ||
	! parse_release_version "$version"; then
	echo 'VERSION must use YEAR.RELEASE[.PATCH][.a|.b|.rc] with a final newline' >&2
	exit 1
fi

release_scope=managed-platform
kernel="$work/kernel"
buildroot="$work/buildroot"
buildroot_dl="$work/buildroot-dl"
buildroot_external="$project/configs/x2000/buildroot-external"
klipper="$work/klipper"
klipper_linux_config="$project/build/x2000/klipper-linux.config"
artifact_root=/artifacts
f005_target_path=/var/lib/fre3nder/firmware/f005/klipper-f005-mainline.bin
f005_firmware=${FRE3NDER_F005_FIRMWARE:-"$artifact_root/f005/klipper-f005-mainline.bin"}
f005_firmware_mode=${FRE3NDER_F005_FIRMWARE_MODE:-qualified}
full_out="$artifact_root/full"
kernel_out="$artifact_root/kernel-only"
rootfs_out="$artifact_root/rootfs-only"
kernel_url=$("$project/scripts/source-value" kernel.source.url)
kernel_version=$("$project/scripts/source-value" kernel.kernel_version)
kernel_commit=$("$project/scripts/source-value" kernel.source.commit)
kernel_baseline_tree=$("$project/scripts/source-value" kernel.source.tree)
kernel_fre3nder_tree=$("$project/scripts/source-value" kernel.patch_series.result_tree)
kernel_localversion=$("$project/scripts/source-value" kernel.kernel_localversion)
kernel_tag="v$kernel_version"
kernel_release="${kernel_version}${kernel_localversion}"
kernel_fre3nder_patch_series=$(python3 - "$project/configs/x2000/sources.json" <<'PY'
import json
import pathlib
import sys

sources = json.loads(pathlib.Path(sys.argv[1]).read_text())
for patch in sources["kernel"]["patch_series"]["patches"]:
    print(f'{patch["patch"]}:{patch["patch_sha256"]}')
PY
)
buildroot_url=$("$project/scripts/source-value" buildroot.url)
buildroot_version=$("$project/scripts/source-value" buildroot.version)
buildroot_commit=$("$project/scripts/source-value" buildroot.commit)
buildroot_legacy_adoption_commit=$("$project/scripts/source-value" buildroot.legacy_adoption_commit)
buildroot_patch="$project/patches/buildroot/0001-mips-add-ingenic-xburst2-target.patch"
buildroot_python_patch="$project/patches/buildroot/0002-klipper-python-dependencies.patch"
buildroot_version_patch="$project/patches/buildroot/0003-fre3nder-version.patch"
buildroot_security_patch="$project/patches/buildroot/0004-python-package-security.patch"
buildroot_toolchain_marker=.fre3nder-toolchain-fingerprint
klipper_url=$("$project/scripts/source-value" userspace.klipper.repository)
klipper_commit=$("$project/scripts/source-value" userspace.klipper.commit)
klipper_tag=$("$project/scripts/source-value" userspace.klipper.tag)
klipper_patches="$("$project/scripts/source-value" klipper_patch_set.file)
$("$project/scripts/source-value" klipper_patch_set.mcu_version_patch)"
kernel_firmware_dir="$work/fre3nder-kernel-firmware"
klipper_overlay="$work/fre3nder-klipper-overlay"
development_marker="$klipper_overlay/usr/share/fre3nder/DEVELOPMENT"
firmware_names='brcm/brcmfmac43430-sdio.bin brcm/brcmfmac43430-sdio.clm_blob brcm/brcmfmac43430-sdio.txt'
artifact_mode=${FRE3NDER_ARTIFACT_MODE:-release}
project_commit=
project_worktree_status=
build_input_sha256=

case "$artifact_mode" in
release|development) ;;
*) echo 'invalid FRE3NDER_ARTIFACT_MODE' >&2; exit 2 ;;
esac

prepare_artifact_provenance() {
	project_commit=$("$project/scripts/x2000-build-input-sha256" --root "$project" --provenance project_commit)
	project_worktree_status=$("$project/scripts/x2000-build-input-sha256" --root "$project" --provenance project_worktree_status)

	if [ "$artifact_mode" = development ]; then
		build_input_sha256=$(
			"$project/scripts/x2000-build-input-sha256" --root "$project"
		)
	fi
}

write_build_manifest() {
	out=$1
	shift

	if [ "$artifact_mode" = development ]; then
		current_build_input_sha256=$(
			"$project/scripts/x2000-build-input-sha256" --root "$project"
		)
		[ "$current_build_input_sha256" = "$build_input_sha256" ] || {
			echo 'X2000 build inputs changed during the build' >&2
			exit 1
		}
	fi

	export ARTIFACT_OUTPUT="$out"
	export artifact_mode project_commit project_worktree_status build_input_sha256
	export version release_year release_number release_patch release_stage release_scope
	buildroot_versions=$(buildroot_metadata "$brout" \
		'GCC_VERSION BINUTILS_VERSION GLIBC_VERSION LINUX_HEADERS_VERSION WPA_SUPPLICANT_VERSION DROPBEAR_VERSION BUSYBOX_VERSION PYTHON3_VERSION MJPG_STREAMER_VERSION')
	export buildroot_versions
	f005_identity=
	for artifact in "$@"; do
		if [ "$artifact" = rootfs.squashfs ]; then
			f005_identity=$(validate_f005_firmware "$brout/target$f005_target_path")
		fi
	done
	python3 - "$project/configs/x2000/sources.json" "$f005_identity" "$@" <<'PY'
import hashlib
import json
import os
import pathlib
import shlex
import sys

out = pathlib.Path(os.environ["ARTIFACT_OUTPUT"])
artifact_names = sys.argv[3:]
manifest = json.loads(pathlib.Path(sys.argv[1]).read_text())
packages = dict(item.split("=", 1) for item in shlex.split(os.environ["buildroot_versions"]))
source = f'upstream Buildroot {manifest["buildroot"]["version"]}'
for key in ("userspace_toolchain", "kernel_toolchain"):
    record = manifest[key]
    # Keep historical qualification in sources.json; a new source release
    # does not inherit it merely because the architecture stayed the same.
    record["hardware_validated"] = record["hardware_validated"] and record["source"] == source
    record.update(source=source, gcc=packages["GCC_VERSION"],
                  binutils=packages["BINUTILS_VERSION"], glibc=packages["GLIBC_VERSION"],
                  kernel_headers=packages["LINUX_HEADERS_VERSION"])
for name, variable in (("wpa_supplicant", "WPA_SUPPLICANT_VERSION"),
                       ("dropbear", "DROPBEAR_VERSION"), ("busybox", "BUSYBOX_VERSION"),
                       ("python", "PYTHON3_VERSION"), ("mjpg_streamer", "MJPG_STREAMER_VERSION")):
    manifest["userspace"][name]["commit" if name == "mjpg_streamer" else "version"] = packages[variable]
    manifest["userspace"][name]["source"] = source + " package"
if sys.argv[2]:
    manifest["f005_firmware"] = json.loads(sys.argv[2])
manifest.update({
    "version": os.environ["version"],
    "release_year": int(os.environ["release_year"]),
    "release_number": int(os.environ["release_number"]),
    "release_patch": int(os.environ["release_patch"]),
    "release_stage": os.environ["release_stage"],
    "release_scope": os.environ["release_scope"],
    "artifact_mode": os.environ["artifact_mode"],
    "project_commit": os.environ["project_commit"],
    "project_worktree_status": os.environ["project_worktree_status"],
})
if os.environ["artifact_mode"] == "development":
    manifest["build_input_sha256"] = os.environ["build_input_sha256"]

ota_public_key = os.environ.get("FRE3NDER_OTA_PUBLIC_KEY")
if ota_public_key:
    ota_public_key_path = pathlib.Path(ota_public_key)
    if ota_public_key_path.is_symlink() or not ota_public_key_path.is_file():
        raise SystemExit("OTA public key is missing, non-regular, or a symlink")
    manifest["ota_public_key_sha256"] = hashlib.sha256(
        ota_public_key_path.read_bytes()
    ).hexdigest()

system_seeds = os.environ.get("FRE3NDER_SYSTEM_APP_PACKAGES_DIR")
if system_seeds:
    seed_dir = pathlib.Path(system_seeds)
    if not seed_dir.is_dir() or seed_dir.is_symlink():
        raise SystemExit("image system-app seed directory is unavailable")
    manifest["system_apps"] = {
        p.name: {"sha256": hashlib.sha256(p.read_bytes()).hexdigest(),
                 "size": p.stat().st_size}
        for p in sorted(seed_dir.glob("*.fre3app"))
        if p.is_file() and not p.is_symlink()
    }

factory_seed = os.environ.get("FRE3NDER_FACTORY_FRE3NDERSCREEN_APP")
if factory_seed:
    path = pathlib.Path(factory_seed)
    if path.is_symlink() or not path.is_file():
        raise SystemExit("Fre3nderScreen factory app is missing or not a regular file")
    manifest["factory_apps"] = {
        "fre3nderscreen": {"sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
    }

manifest["artifacts"] = {
    name: hashlib.sha256(out.joinpath(name).read_bytes()).hexdigest()
    for name in artifact_names
}
out.joinpath("build-manifest.json").write_text(
    json.dumps(manifest, indent=2, sort_keys=True) + "\n"
)
PY
}

verify_buildroot_release() {
	[ "$(git -C "$buildroot" rev-parse HEAD)" = "$buildroot_commit" ] ||
		return 1
	[ "$(git -C "$buildroot" cat-file -t \
		"refs/tags/$buildroot_version")" = tag ] ||
		return 1
	[ "$(git -C "$buildroot" rev-parse \
		"refs/tags/${buildroot_version}^{}")" = "$buildroot_commit" ] ||
		return 1
}

prepare_buildroot() {
	[ -d "$buildroot/.git" ]
	[ "$(git -C "$buildroot" remote get-url origin)" = "$buildroot_url" ]
	git -C "$buildroot" reset --hard "$buildroot_commit"
	git -C "$buildroot" clean -fdx
	git -C "$buildroot" checkout --detach "$buildroot_commit"
	verify_buildroot_release
	for patch in "$buildroot_patch" "$buildroot_python_patch" \
		"$buildroot_version_patch" "$buildroot_security_patch"; do
		git -C "$buildroot" apply --check "$patch"
		git -C "$buildroot" apply "$patch"
		git -C "$buildroot" apply --reverse --check "$patch"
	done
	git -C "$buildroot" diff --check
	grep -Fxq 'config BR2_mips_xburst2' "$buildroot/arch/Config.in.mips"
	grep -Fq 'bool "XBurst II"' "$buildroot/arch/Config.in.mips"
	grep -Fq 'select BR2_MIPS_CPU_MIPS32R5' "$buildroot/arch/Config.in.mips"
	grep -Fq 'select BR2_MIPS_NAN_2008' "$buildroot/arch/Config.in.mips"
	grep -Eq '^[[:space:]]*default "mips32r2"[[:space:]]+if BR2_mips_xburst2$' \
		"$buildroot/arch/Config.in.mips"
	grep -Fxq 'ifneq ($(filter y,$(BR2_mips_xburst) $(BR2_mips_xburst2)),)' \
		"$buildroot/toolchain/toolchain-wrapper.mk"
	grep -Fxq 'TOOLCHAIN_WRAPPER_ARGS += -DBR_FP_CONTRACT_OFF' \
		"$buildroot/toolchain/toolchain-wrapper.mk"
	grep -Fq '"-ffp-contract=off",' \
		"$buildroot/toolchain/toolchain-wrapper.c"
	grep -Fxq "PYTHON_GREENLET_VERSION = $("$project/scripts/source-value" userspace.greenlet.version)" \
		"$buildroot/package/python-greenlet/python-greenlet.mk"
	grep -Fxq "PYTHON_CFFI_VERSION = $("$project/scripts/source-value" userspace.cffi.version)" \
		"$buildroot/package/python-cffi/python-cffi.mk"
}

check_buildroot_source() {
	(
		verify_buildroot_release
		git -C "$buildroot" diff --cached --quiet "$buildroot_commit" || {
			echo 'Unexpected staged Buildroot source changes' >&2
			exit 1
		}
		check_dir=$(mktemp -d)
		trap 'rm -rf -- "$check_dir"' EXIT HUP INT TERM
		export GIT_INDEX_FILE="$check_dir/index"
		git -C "$buildroot" read-tree "$buildroot_commit"
		for patch in "$buildroot_patch" "$buildroot_python_patch" \
			"$buildroot_version_patch" "$buildroot_security_patch"; do
			git -C "$buildroot" apply --cached --check "$patch"
			git -C "$buildroot" apply --cached "$patch"
		done
		# Buildroot picks up additional package files, including obsolete patches.
		[ -z "$(git -C "$buildroot" ls-files --others --exclude-standard)" ] || {
			echo 'Unexpected untracked Buildroot source files' >&2
			exit 1
		}
		# Compare exact tracked contents; generated build outputs are excluded.
		git -C "$buildroot" diff --quiet || {
			echo 'Unexpected tracked Buildroot source changes' >&2
			exit 1
		}
	)
}

buildroot_metadata() {
	# printvars is a metadata-only Buildroot target. Its quoted output is
	# suitable for eval; package versions and paths come from the prepared
	# pinned source and this output's effective configuration, never a glob.
	[ -f "$1/.config" ] && [ ! -L "$1/.config" ] || return 1
	make -s --no-print-directory -C "$buildroot" O="$1" \
		printvars VARS="$2" QUOTED_VARS=YES
}

buildroot_toolchain_metadata() {
	unset GCC_VERSION BINUTILS_VERSION GLIBC_VERSION HOST_GCC_FINAL_DIR \
		HOST_BINUTILS_DIR GLIBC_DIR LINUX_HEADERS_DIR
	metadata=$(buildroot_metadata "$1" \
		'GCC_VERSION BINUTILS_VERSION GLIBC_VERSION HOST_GCC_FINAL_DIR HOST_BINUTILS_DIR GLIBC_DIR LINUX_HEADERS_DIR') || return 1
	eval "$metadata"
	[ -n "${GCC_VERSION:-}" ] && [ -n "${BINUTILS_VERSION:-}" ] &&
		[ -n "${GLIBC_VERSION:-}" ] && [ -n "${HOST_GCC_FINAL_DIR:-}" ] &&
		[ -n "${HOST_BINUTILS_DIR:-}" ] && [ -n "${GLIBC_DIR:-}" ] &&
		[ -n "${LINUX_HEADERS_DIR:-}" ]
}

validate_f005_firmware() {
	firmware=$1
	shift
	if [ "${f005_firmware_mode:-qualified}" = candidate ]; then
		# The staged binary is checked against the original Candidate manifest.
		set -- "$@" --candidate-manifest "$(dirname -- "$f005_firmware")/build-manifest.json"
	fi

	python3 "$project/build/x2000/f005_firmware.py" --root "$project" \
		--firmware "$firmware" --mode "${f005_firmware_mode:-qualified}" \
		--artifact-mode "$artifact_mode" "$@"
}

buildroot_toolchain_fingerprint() {
	defconfig="$project/configs/x2000/buildroot.defconfig"
	defconfig_record=$(sha256sum "$defconfig")
	patch_record=$(sha256sum "$buildroot_patch")
	python_patch_record=$(sha256sum "$buildroot_python_patch")
	version_patch_record=$(sha256sum "$buildroot_version_patch")
	security_patch_record=$(sha256sum "$buildroot_security_patch")
	defconfig_sha256=${defconfig_record%% *}
	patch_sha256=${patch_record%% *}
	{
		printf '%s\n' \
			'fre3nder-buildroot-toolchain-fingerprint-v2' \
			"buildroot_commit=$buildroot_commit" \
			"buildroot_version=$buildroot_version"
		printf 'buildroot.defconfig=%s\n' "$defconfig_sha256"
		printf 'xburst2.patch=%s\n' "$patch_sha256"
		printf 'klipper-python.patch=%s\n' "${python_patch_record%% *}"
		printf 'version.patch=%s\n' "${version_patch_record%% *}"
		printf 'python-security.patch=%s\n' "${security_patch_record%% *}"
	} | sha256sum | awk '{print $1}'
}

read_buildroot_toolchain_fingerprint() {
	marker=$1/$buildroot_toolchain_marker
	[ -f "$marker" ] && [ ! -L "$marker" ] || return 1
	value=$(cat "$marker")
	[ "$(wc -l < "$marker")" -eq 1 ] || return 1
	printf '%s\n' "$value" | cmp -s - "$marker" || return 1
	printf '%s\n' "$value" | grep -Eq '^[0-9a-f]{64}$' || return 1
	printf '%s\n' "$value"
}

buildroot_toolchain_ready() {
	buildroot_output=$1
	buildroot_toolchain_metadata "$buildroot_output" || return 1
	prefix="$buildroot_output/host/bin/mipsel-buildroot-linux-gnu-"
	sysroot="$buildroot_output/host/mipsel-buildroot-linux-gnu/sysroot"
	wrapper="$buildroot_output/host/bin/toolchain-wrapper"
	# GCC's Linux libtool version determines the exact libstdc++ filename.
	# Requiring its source also ties this check to the expected GCC package.
	libstdcxx_name=$(awk -F= '
		/^libtool_VERSION=[0-9]+:[0-9]+:[0-9]+$/ {
			split($2, v, ":")
			printf "libstdc++.so.%d.%d.%d\n", v[1] - v[3], v[3], v[2]
			found++
		}
		END { if (found != 1) exit 1 }
	' "$HOST_GCC_FINAL_DIR/libstdc++-v3/acinclude.m4") || return 1
	case "$libstdcxx_name" in
	libstdc++.so.6.*) ;;
	*) return 1 ;;
	esac
	[ -f "$wrapper" ] && [ ! -L "$wrapper" ] && [ -x "$wrapper" ] &&
		[ -L "${prefix}gcc" ] &&
		[ "$(readlink "${prefix}gcc")" = toolchain-wrapper ] &&
		[ -L "${prefix}g++" ] &&
		[ "$(readlink "${prefix}g++")" = toolchain-wrapper ] &&
		[ -f "${prefix}gcc.br_real" ] &&
		[ ! -L "${prefix}gcc.br_real" ] && [ -x "${prefix}gcc.br_real" ] &&
		[ -f "${prefix}ld" ] && [ -x "${prefix}ld" ] &&
		[ -f "${prefix}strip" ] && [ -x "${prefix}strip" ] &&
		[ -f "$sysroot/lib/ld-linux-mipsn8.so.1" ] &&
		[ -f "$sysroot/lib/libc.so.6" ] &&
		[ -f "$sysroot/usr/include/stdio.h" ] &&
		[ -L "$sysroot/usr/lib/libstdc++.so" ] &&
		[ "$(readlink "$sysroot/usr/lib/libstdc++.so")" = \
			"$libstdcxx_name" ] &&
		[ -f "$sysroot/usr/lib/$libstdcxx_name" ] &&
		[ -f "$buildroot_output/build/toolchain/.stamp_target_installed" ] &&
		[ -f "$buildroot_output/build/toolchain-buildroot/.stamp_target_installed" ] &&
		[ -f "$HOST_GCC_FINAL_DIR/.stamp_host_installed" ] &&
		[ -f "$HOST_BINUTILS_DIR/.stamp_host_installed" ] &&
		[ -f "$GLIBC_DIR/.stamp_staging_installed" ] &&
		[ -f "$LINUX_HEADERS_DIR/.stamp_staging_installed" ]
}

buildroot_toolchain_contract_matches() {
	buildroot_output=$1
	buildroot_toolchain_metadata "$buildroot_output" || return 1
	prefix="$buildroot_output/host/bin/mipsel-buildroot-linux-gnu-"
	compiler="${prefix}gcc.br_real"
	wrapper="$buildroot_output/host/bin/toolchain-wrapper"
	sysroot="$buildroot_output/host/mipsel-buildroot-linux-gnu/sysroot"

	[ "$("$compiler" -dumpmachine)" = mipsel-buildroot-linux-gnu ] || return 1
	[ "$("$compiler" -dumpfullversion)" = "$GCC_VERSION" ] || return 1
	compiler_version=$("$compiler" --version) || return 1
	expected_compiler_version="mipsel-buildroot-linux-gnu-gcc.br_real (Buildroot ${buildroot_version}-fre3nder) $GCC_VERSION"
	printf '%s\n' "$compiler_version" |
		grep -Fx "$expected_compiler_version" >/dev/null ||
		return 1
	linker_version=$("${prefix}ld" --version) || return 1
	printf '%s\n' "$linker_version" |
		grep -Fx "GNU ld (GNU Binutils) $BINUTILS_VERSION" >/dev/null || return 1
	target_options=$("$compiler" -Q --help=target 2>/dev/null) || return 1
	for option in \
		'-mabi=ABI[[:space:]]+32' \
		'-march=ISA[[:space:]]+mips32r2' \
		'-mfp32[[:space:]]+\[enabled\]' \
		'-mhard-float[[:space:]]+\[enabled\]' \
		'-mnan=ENCODING[[:space:]]+2008' \
		'-msoft-float[[:space:]]+\[disabled\]'; do
		printf '%s\n' "$target_options" |
			grep -E "^[[:space:]]*${option}[[:space:]]*$" >/dev/null ||
			return 1
	done
	strings "$wrapper" | grep -Fx -- '-ffp-contract=off' >/dev/null ||
		return 1
	strings "$sysroot/lib/libc.so.6" |
		grep -Fx "GNU C Library (Buildroot) stable release version ${GLIBC_VERSION%%-*}." \
		>/dev/null ||
		return 1
}

buildroot_legacy_toolchain_adoptable() {
	buildroot_output=$1
	config="$buildroot_output/.config"
	# The qualified markerless-adoption commit is historical; changing the
	# productive pin alone must not authorize adoption for another release.
	[ "$buildroot_commit" = "$buildroot_legacy_adoption_commit" ] ||
		return 1
	[ -f "$config" ] && [ ! -L "$config" ] || return 1
	buildroot_toolchain_metadata "$buildroot_output" || return 1
	grep -Fxq "# Buildroot ${buildroot_version}-fre3nder Configuration" "$config" ||
		return 1
	for setting in \
		'BR2_mipsel=y' \
		'BR2_mips_xburst2=y' \
		'BR2_MIPS_CPU_MIPS32R5=y' \
		'# BR2_MIPS_SOFT_FLOAT is not set' \
		'BR2_MIPS_FP32_MODE_XX=y' \
		'BR2_MIPS_NAN_2008=y' \
		'BR2_MIPS_OABI32=y' \
		'BR2_GCC_TARGET_ARCH="mips32r2"' \
		'BR2_GCC_TARGET_ABI="32"' \
		'BR2_GCC_TARGET_FP32_MODE="xx"' \
		'BR2_GCC_TARGET_NAN="2008"' \
		'BR2_TOOLCHAIN_BUILDROOT=y' \
		'BR2_TOOLCHAIN_BUILDROOT_GLIBC=y' \
		'BR2_TOOLCHAIN_BUILDROOT_LIBC="glibc"' \
		'BR2_KERNEL_HEADERS_6_6=y' \
		"BR2_BINUTILS_VERSION=\"$BINUTILS_VERSION\"" \
		"BR2_GCC_VERSION=\"$GCC_VERSION\"" \
		'BR2_TOOLCHAIN_BUILDROOT_CXX=y'; do
		grep -Fxq "$setting" "$config" || return 1
	done
	! grep -Eq '^BR2_TOOLCHAIN_EXTERNAL(=|_)' "$config" || return 1
	! grep -Fxq 'BR2_MIPS_SOFT_FLOAT=y' "$config" || return 1
	! grep -Fxq 'BR2_MIPS_NAN_LEGACY=y' "$config" || return 1
	buildroot_toolchain_ready "$buildroot_output" || return 1
	buildroot_toolchain_contract_matches "$buildroot_output"
}

prepare_buildroot_output() {
	buildroot_output=$1
	marker="$buildroot_output/$buildroot_toolchain_marker"

	if [ "$artifact_mode" = release ]; then
		if [ "${FRE3NDER_REUSE_PREPARED_TOOLCHAIN:-0}" = 1 ]; then
			stored_fingerprint=$(read_buildroot_toolchain_fingerprint "$buildroot_output") || {
				echo 'prepared Buildroot toolchain fingerprint is missing or invalid' >&2
				exit 1
			}
			[ "$stored_fingerprint" = "$(buildroot_toolchain_fingerprint)" ] &&
				buildroot_toolchain_ready "$buildroot_output" &&
				buildroot_toolchain_contract_matches "$buildroot_output" || {
				echo 'prepared Buildroot toolchain is incompatible' >&2
				exit 1
			}
			echo 'Buildroot release toolchain: REUSED'
			return
		fi
		echo 'Buildroot release build: CLEAN'
		rm -rf -- "$buildroot_output"
		return
	fi

	if [ ! -d "$buildroot_output" ]; then
		reason='output missing'
	elif [ ! -e "$marker" ] && [ ! -L "$marker" ]; then
		if buildroot_legacy_toolchain_adoptable "$buildroot_output"; then
			write_buildroot_toolchain_fingerprint "$buildroot_output"
			echo 'Buildroot development cache: ADOPTED (legacy output without fingerprint)'
			return
		fi
		reason='legacy output not safely adoptable'
	elif ! stored_fingerprint=$(
		read_buildroot_toolchain_fingerprint "$buildroot_output"
	); then
		reason='fingerprint marker missing or invalid'
	elif [ "$stored_fingerprint" != "$(buildroot_toolchain_fingerprint)" ]; then
		reason='toolchain fingerprint changed'
	elif ! buildroot_toolchain_ready "$buildroot_output"; then
		reason='toolchain output incomplete'
	elif ! buildroot_toolchain_contract_matches "$buildroot_output"; then
		reason='toolchain output incompatible'
	else
		echo 'Buildroot development cache: HIT'
		return
	fi

	echo "Buildroot development cache: MISS ($reason)"
	rm -rf -- "$buildroot_output"
}

write_buildroot_toolchain_fingerprint() {
	buildroot_output=$1
	marker="$buildroot_output/$buildroot_toolchain_marker"
	temporary_marker="$marker.tmp.$$"
	if ! buildroot_toolchain_ready "$buildroot_output" ||
		! buildroot_toolchain_contract_matches "$buildroot_output"; then
		echo 'Buildroot toolchain is incomplete; fingerprint not recorded' >&2
		return 1
	fi
	printf '%s\n' "$(buildroot_toolchain_fingerprint)" > "$temporary_marker"
	mv -f -- "$temporary_marker" "$marker"
}

configure_buildroot() {
	check_buildroot_source
	buildroot_output=$1
	extra_overlay=${2:-}
	rootfs_overlay="$project/configs/x2000/rootfs-overlay"
	[ -z "$extra_overlay" ] || rootfs_overlay="$rootfs_overlay $extra_overlay"
	prepare_buildroot_output "$buildroot_output"
	rm -f -- "$buildroot_output/$buildroot_toolchain_marker"
	make -C "$buildroot" O="$buildroot_output" \
		BR2_EXTERNAL="$buildroot_external" \
		BR2_DEFCONFIG="$project/configs/x2000/buildroot.defconfig" defconfig
	cat "$project/configs/x2000/buildroot.fragment" >> "$buildroot_output/.config"
	cat >> "$buildroot_output/.config" <<EOF
BR2_DL_DIR="$buildroot_dl"
BR2_GLOBAL_PATCH_DIR="$project/patches"
BR2_ROOTFS_OVERLAY="$rootfs_overlay"
EOF
	make -C "$buildroot" O="$buildroot_output" olddefconfig
	buildroot_toolchain_metadata "$buildroot_output"
	grep -Fxq 'BR2_mipsel=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_mips_xburst2=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_MIPS_CPU_MIPS32R5=y' "$buildroot_output/.config"
	grep -Fxq '# BR2_MIPS_SOFT_FLOAT is not set' "$buildroot_output/.config"
	grep -Fxq 'BR2_MIPS_FP32_MODE_XX=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_MIPS_NAN_2008=y' "$buildroot_output/.config"
	! grep -Fxq 'BR2_MIPS_NAN_LEGACY=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_MIPS_OABI32=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_GCC_TARGET_ARCH="mips32r2"' "$buildroot_output/.config"
	grep -Fxq 'BR2_GCC_TARGET_ABI="32"' "$buildroot_output/.config"
	grep -Fxq 'BR2_GCC_TARGET_FP32_MODE="xx"' "$buildroot_output/.config"
	grep -Fxq 'BR2_GCC_TARGET_NAN="2008"' "$buildroot_output/.config"
	grep -Fxq 'BR2_TOOLCHAIN_BUILDROOT=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_TOOLCHAIN_BUILDROOT_GLIBC=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_KERNEL_HEADERS_6_6=y' "$buildroot_output/.config"
	grep -Fxq "BR2_BINUTILS_VERSION=\"$BINUTILS_VERSION\"" "$buildroot_output/.config"
	grep -Fxq "BR2_GCC_VERSION=\"$GCC_VERSION\"" "$buildroot_output/.config"
	grep -Fxq 'BR2_TOOLCHAIN_BUILDROOT_CXX=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_PACKAGE_LINUX_FIRMWARE=y' "$buildroot_output/.config"
	grep -Fxq 'BR2_PACKAGE_LINUX_FIRMWARE_CYPRESS_CYW43XXX=y' \
		"$buildroot_output/.config"
	! grep -Eq '^BR2_TOOLCHAIN_EXTERNAL(=|_)' "$buildroot_output/.config"
	grep -Fxq "BR2_DL_DIR=\"$buildroot_dl\"" "$buildroot_output/.config"
	grep -Fxq "BR2_GLOBAL_PATCH_DIR=\"$project/patches\"" \
		"$buildroot_output/.config"
	grep -Fxq "export BR2_EXTERNAL_FRE3NDER_PATH = $buildroot_external" \
		"$buildroot_output/.br2-external.mk"
}

fetch_buildroot_release() {
	[ -d "$buildroot/.git" ] ||
		git clone --filter=blob:none --no-checkout --no-tags \
			"$buildroot_url" "$buildroot"
	[ "$(git -C "$buildroot" remote get-url origin)" = "$buildroot_url" ]
	git -C "$buildroot" fetch --no-tags origin "$buildroot_commit"
	git -C "$buildroot" fetch --no-tags origin \
		"refs/tags/$buildroot_version:refs/tags/$buildroot_version"
	git -C "$buildroot" checkout --detach "$buildroot_commit"
	verify_buildroot_release
}

fetch_buildroot_inputs() {
	fetch_buildroot_release
	prepare_buildroot

	brfetch="$work/buildroot-fetch"
	configure_buildroot "$brfetch"
	make -C "$buildroot" O="$brfetch" source
}

fetch_kernel_inputs() {
	[ -d "$kernel/.git" ] ||
		git clone --filter=blob:none --no-checkout --no-tags "$kernel_url" "$kernel"
	[ "$(git -C "$kernel" remote get-url origin)" = "$kernel_url" ]

	git -C "$kernel" fetch --no-tags origin "$kernel_commit"
	git -C "$kernel" fetch --no-tags origin \
		"refs/tags/$kernel_tag:refs/tags/$kernel_tag"
	git -C "$kernel" checkout -f --detach "$kernel_commit"
	git -C "$kernel" reset --hard "$kernel_commit"
	git -C "$kernel" clean -fdx

	[ "$(git -C "$kernel" rev-parse HEAD)" = "$kernel_commit" ]
	[ "$(git -C "$kernel" rev-parse HEAD^{tree})" = "$kernel_baseline_tree" ]
	[ "$(git -C "$kernel" rev-parse "refs/tags/${kernel_tag}^{}")" = "$kernel_commit" ]

	fetch_buildroot_inputs
}

fetch_rootfs_inputs() {
	fetch_buildroot_inputs

	[ -d "$klipper/.git" ] ||
		git clone --filter=blob:none --no-checkout "$klipper_url" "$klipper"
	[ "$(git -C "$klipper" remote get-url origin)" = "$klipper_url" ]
	git -C "$klipper" fetch --no-tags origin "$klipper_commit"
	git -C "$klipper" fetch --no-tags origin \
		"refs/tags/$klipper_tag:refs/tags/$klipper_tag"
	[ "$(git -C "$klipper" rev-parse "refs/tags/${klipper_tag}^{}")" = "$klipper_commit" ]
	git -C "$klipper" checkout -f --detach "$klipper_commit"
	[ "$(git -C "$klipper" rev-parse HEAD)" = "$klipper_commit" ]

}

prepare_klipper_overlay() {
	git -C "$klipper" clean -fdx
	git -C "$klipper" reset --hard "$klipper_commit"
	git -C "$klipper" checkout --detach "$klipper_commit"
	[ "$(git -C "$klipper" rev-parse HEAD)" = "$klipper_commit" ]
	for patch in $klipper_patches; do
		git -C "$klipper" apply --check "$project/$patch"
		git -C "$klipper" apply "$project/$patch"
		git -C "$klipper" apply --reverse --check "$project/$patch"
	done

	rm -rf -- "$klipper_overlay"
	install -d -m 0755 \
		"$klipper_overlay/usr/share/klipper" \
		"$klipper_overlay/usr/share/fre3nder" \
		"$klipper_overlay/usr/share/fre3nder/defaults" \
		"$klipper_overlay/var/lib/fre3nder/firmware/f005"
	rsync -a --exclude=.git/ "$klipper/" \
		"$klipper_overlay/usr/share/klipper/"
	klipper_version=$(git -C "$klipper" describe --always --tags --long --abbrev=9 "$klipper_commit")
	printf '%s-fre3nder-passive-uart-v2\n' "$klipper_version" > \
		"$klipper_overlay/usr/share/klipper/klippy/.version"
	install -m 0644 "$project/configs/klipper-f005/printer-f005-mainline.cfg" \
		"$klipper_overlay/usr/share/fre3nder/defaults/printer.cfg"
	install -m 0644 "$project/configs/klipper-f005/fre3nder_filament_recovery.py" \
		"$klipper_overlay/usr/share/klipper/klippy/extras/fre3nder_filament_recovery.py"
	install -m 0644 "$project/configs/x2000/f005-mcu-release.json" \
		"$klipper_overlay/usr/share/fre3nder/f005-mcu-release.json"
	validate_f005_firmware "$f005_firmware" --runtime-target > \
		"$klipper_overlay/usr/share/fre3nder/f005-runtime-target.json"
	chmod 0644 "$klipper_overlay/usr/share/fre3nder/f005-runtime-target.json"
	install -m 0644 "$f005_firmware" \
		"$klipper_overlay$f005_target_path"
	install -m 0644 "$version_file" \
		"$klipper_overlay/usr/share/fre3nder/VERSION"
	if [ "$artifact_mode" = development ]; then
		printf '%s\n' \
			'mode=development' \
			"commit=$project_commit" \
			"build_input_sha256=$build_input_sha256" \
			> "$development_marker"
	fi
}

build_klipper_chelper() {
	buildroot_output=$1
	cc="$buildroot_output/host/bin/mipsel-buildroot-linux-gnu-gcc"
	strip="$buildroot_output/host/bin/mipsel-buildroot-linux-gnu-strip"
	chelper="$klipper_overlay/usr/share/klipper/klippy/chelper"
	[ -x "$cc" ]
	[ -x "$strip" ]
	set -- $(python3 - "$chelper/__init__.py" <<'PY'
import ast
import pathlib
import sys

tree = ast.parse(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
for node in tree.body:
    if isinstance(node, ast.Assign):
        if any(isinstance(target, ast.Name) and target.id == "SOURCE_FILES"
               for target in node.targets):
            for name in ast.literal_eval(node.value):
                print(name)
            break
else:
    raise SystemExit("Klipper chelper SOURCE_FILES not found")
PY
	)
	(
		cd "$chelper"
		"$cc" -Wall -g -O2 -shared -fPIC \
			-flto -fwhole-program -fno-use-linker-plugin \
			-o c_helper.so "$@"
		"$strip" --strip-unneeded c_helper.so
	)
	file "$chelper/c_helper.so" | grep -q 'ELF 32-bit LSB shared object, MIPS, MIPS32 rel2'
	! readelf -S "$chelper/c_helper.so" | grep -qE '\.debug(_|$)'
	readelf -h "$chelper/c_helper.so" | grep -Fq 'Class:                             ELF32'
	readelf -h "$chelper/c_helper.so" | grep -Fq 'Data:                              2'
	readelf -h "$chelper/c_helper.so" | grep -Eq 'Flags:.*o32, mips32r2'
	readelf -h "$chelper/c_helper.so" | grep -Fq 'nan2008'
	readelf -A "$chelper/c_helper.so" | grep -Fq 'ISA: MIPS32r2'
	readelf -A "$chelper/c_helper.so" |
		grep -Fq 'FP ABI: Hard float (32-bit CPU, Any FPU)'
	readelf -d "$chelper/c_helper.so" | grep -Fq 'Shared library: [libc.so.6]'
	readelf -d "$chelper/c_helper.so" |
		grep -Fq 'Shared library: [ld-linux-mipsn8.so.1]'
}

check_klipper_source() {
	(
		# Reject staged changes, including newly tracked source files.
		[ "$(git -C "$klipper" rev-parse HEAD)" = "$klipper_commit" ]
		git -C "$klipper" diff --cached --quiet "$klipper_commit" || {
			echo 'Unexpected staged Klipper source changes' >&2
			exit 1
		}
		check_dir=$(mktemp -d)
		trap 'rm -rf -- "$check_dir"' EXIT HUP INT TERM
		export GIT_INDEX_FILE="$check_dir/index"
		git -C "$klipper" read-tree "$klipper_commit"
		for patch in $klipper_patches; do
			git -C "$klipper" apply --cached --check "$project/$patch"
			git -C "$klipper" apply --cached "$project/$patch"
		done
		# Compare contents against the exact patch set, ignoring build outputs.
		git -C "$klipper" diff --quiet || {
			echo 'Unexpected tracked Klipper source changes' >&2
			exit 1
		}
	)
}

build_klipper_mcu() {
	check_klipper_source
	buildroot_output=$1
	cross_prefix="$buildroot_output/host/bin/mipsel-buildroot-linux-gnu-"
	strip="${cross_prefix}strip"
	mcu="$klipper_overlay/usr/bin/klipper_mcu"
	[ -x "${cross_prefix}gcc" ]
	[ -x "$strip" ]
	cmp -s "$klipper_linux_config" "$klipper/test/configs/linuxprocess.config"

	make -C "$klipper" distclean
	cp "$klipper_linux_config" "$klipper/.config"
	make -C "$klipper" CROSS_PREFIX="$cross_prefix" olddefconfig
	grep -Fxq 'CONFIG_MACH_LINUX=y' "$klipper/.config"
	make -C "$klipper" -j"${JOBS:-4}" CROSS_PREFIX="$cross_prefix"
	install -D -m 0755 "$klipper/out/klipper.elf" "$mcu"
	"$strip" --strip-unneeded "$mcu"

	file "$mcu" | grep -q 'ELF 32-bit LSB.*MIPS, MIPS32 rel2'
	! readelf -S "$mcu" | grep -qE '\.debug(_|$)'
	readelf -h "$mcu" | grep -Eq 'Flags:.*o32, mips32r2'
	readelf -h "$mcu" | grep -Fq 'nan2008'
	readelf -A "$mcu" | grep -Fq 'ISA: MIPS32r2'
	readelf -A "$mcu" |
		grep -Fq 'FP ABI: Hard float (32-bit CPU, Any FPU)'
	readelf -l "$mcu" |
		grep -Fq 'Requesting program interpreter: /lib/ld-linux-mipsn8.so.1'
	readelf -d "$mcu" | grep -Fq 'Shared library: [libc.so.6]'
}

stage_kernel_firmware() {
	buildroot_output=$1
	firmware="$buildroot_output/target/lib/firmware/cypress/cyfmac43430-sdio.bin"
	clm="$buildroot_output/target/lib/firmware/cypress/cyfmac43430-sdio.clm_blob"
	nvram="$project/configs/x2000/rootfs-overlay/lib/firmware/brcm/brcmfmac43430-sdio.txt"

	[ "$(sha256sum "$firmware" | awk '{print $1}')" = \
		93f3c40c94340c29a40714cb04e3e89974870fcae42a844b8a4544750159f40d ] || {
		echo 'linux-firmware CYW43430 firmware hash mismatch' >&2
		exit 1
	}
	[ "$(sha256sum "$clm" | awk '{print $1}')" = \
		3376b9c9b32d16bf762e21c7fafb665365070ae240d092498d0d1987c22022aa ] || {
		echo 'linux-firmware CYW43430 CLM hash mismatch' >&2
		exit 1
	}
	[ "$(sha256sum "$nvram" | awk '{print $1}')" = \
		6167b8aaa5e80eabe09ac5bd8570760e5241aa3a9a6243a94be9fcba33cc1915 ] || {
		echo 'Radxa AZW372 WLAN NVRAM hash mismatch' >&2
		exit 1
	}
	[ "$(wc -c < "$nvram")" -eq 1016 ]

	rm -rf -- "$kernel_firmware_dir"
	install -d -m 0700 "$kernel_firmware_dir/brcm"
	install -m 0644 "$firmware" \
		"$kernel_firmware_dir/brcm/brcmfmac43430-sdio.bin"
	install -m 0644 "$clm" \
		"$kernel_firmware_dir/brcm/brcmfmac43430-sdio.clm_blob"
	install -m 0644 "$nvram" \
		"$kernel_firmware_dir/brcm/brcmfmac43430-sdio.txt"
}

prepare_kernel() {
	cross_compile=$1
	cc=$2
	k="$kernel"

	git -C "$k" clean -fdx
	git -C "$k" reset --hard "$kernel_commit"

	[ "$(git -C "$k" rev-parse HEAD)" = "$kernel_commit" ]
	[ "$(git -C "$k" rev-parse HEAD^{tree})" = "$kernel_baseline_tree" ]

	for patch_record in $kernel_fre3nder_patch_series; do
		patch_name=${patch_record%%:*}
		expected_patch_sha256=${patch_record#*:}
		patch_path="$project/$patch_name"
		actual_patch_sha256=$(sha256sum "$patch_path" | awk '{print $1}')
		[ "$actual_patch_sha256" = "$expected_patch_sha256" ] || {
			echo "Fre3nder kernel patch SHA256 mismatch: $patch_name" >&2
			return 1
		}
	done

	fre3nder_index="$work/kernel-fre3nder-index"
	rm -f -- "$fre3nder_index"

	GIT_INDEX_FILE="$fre3nder_index" git -C "$k" read-tree "$kernel_commit"

	for patch_record in $kernel_fre3nder_patch_series; do
		patch_name=${patch_record%%:*}
		patch_path="$project/$patch_name"
		GIT_INDEX_FILE="$fre3nder_index" git -C "$k" apply \
			--cached --whitespace=nowarn --check "$patch_path"
		GIT_INDEX_FILE="$fre3nder_index" git -C "$k" apply \
			--cached --whitespace=nowarn "$patch_path"
	done

	actual_fre3nder_tree=$(
		GIT_INDEX_FILE="$fre3nder_index" git -C "$k" write-tree
	)

	rm -f -- "$fre3nder_index"

	[ "$actual_fre3nder_tree" = "$kernel_fre3nder_tree" ] || {
		echo "Fre3nder X2000 tree mismatch: $actual_fre3nder_tree" >&2
		return 1
	}

	for patch_record in $kernel_fre3nder_patch_series; do
		patch_name=${patch_record%%:*}
		patch_path="$project/$patch_name"
		git -C "$k" apply --whitespace=nowarn --check "$patch_path"
		git -C "$k" apply --whitespace=nowarn "$patch_path"
		git -C "$k" apply --reverse --check "$patch_path"
	done

	cp "$project/configs/x2000/kernel-fre3nder.defconfig" "$k/.config"
	cat "$project/configs/x2000/kernel.fragment" >> "$k/.config"
	cat >> "$k/.config" <<EOF
CONFIG_LOCALVERSION="$kernel_localversion"
CONFIG_DT_ENDER3_V3_KE=y
CONFIG_EXTRA_FIRMWARE="$firmware_names"
CONFIG_EXTRA_FIRMWARE_DIR="$kernel_firmware_dir"
EOF
	LOCALVERSION= make -C "$k" ARCH=mips CROSS_COMPILE="$cross_compile" CC="$cc" \
		olddefconfig

	grep -Fxq '# CONFIG_DT_HALLEY5_V30 is not set' "$k/.config"
	grep -Fxq 'CONFIG_DT_ENDER3_V3_KE=y' "$k/.config"
	grep -Fxq 'CONFIG_PREEMPT=y' "$k/.config"
	grep -Fxq '# CONFIG_PREEMPT_RT is not set' "$k/.config"
	grep -Fxq 'CONFIG_BLK_DEV_INITRD=y' "$k/.config"
	grep -Fxq 'CONFIG_INITRAMFS_SOURCE=""' "$k/.config"
	grep -Fxq 'CONFIG_OVERLAY_FS=y' "$k/.config"
	grep -Fxq 'CONFIG_DEVTMPFS=y' "$k/.config"
	grep -Fxq 'CONFIG_DEVTMPFS_MOUNT=y' "$k/.config"
	grep -Fxq 'CONFIG_BRCMFMAC=y' "$k/.config"
	grep -Fxq 'CONFIG_BRCMFMAC_SDIO=y' "$k/.config"
	! grep -Eq '^CONFIG_BCMDHD=' "$k/.config"
	! grep -Eq '^CONFIG_SND_ASOC_INGENIC=' "$k/.config"
	! grep -Eq '^CONFIG_VIDEOBUF2_DMA_CONTIG_INGENIC=' "$k/.config"
	! grep -Eq '^CONFIG_INGENIC_SPI=' "$k/.config"
	grep -Fxq 'CONFIG_SPI=y' "$k/.config"
	grep -Fxq 'CONFIG_SPI_MASTER=y' "$k/.config"
	grep -Fxq 'CONFIG_SPI_BITBANG=y' "$k/.config"
	grep -Fxq 'CONFIG_SPI_GPIO=y' "$k/.config"
	grep -Fxq 'CONFIG_SPI_SPIDEV=y' "$k/.config"
	! grep -Eq '^CONFIG_INGENIC_SFC=' "$k/.config"
	grep -Fxq '# CONFIG_INGENIC_RSA is not set' "$k/.config"
	grep -Fxq '# CONFIG_SPINLOCK_TEST is not set' "$k/.config"
	grep -Fxq 'CONFIG_MEDIA_SUPPORT=y' "$k/.config"
	grep -Fxq 'CONFIG_MEDIA_SUPPORT_FILTER=y' "$k/.config"
	grep -Fxq 'CONFIG_MEDIA_CAMERA_SUPPORT=y' "$k/.config"
	grep -Fxq 'CONFIG_VIDEO_DEV=y' "$k/.config"
	grep -Fxq 'CONFIG_MEDIA_CONTROLLER=y' "$k/.config"
	grep -Fxq 'CONFIG_MEDIA_USB_SUPPORT=y' "$k/.config"
	grep -Fxq 'CONFIG_USB_VIDEO_CLASS=y' "$k/.config"
	grep -Fxq 'CONFIG_UVC_COMMON=y' "$k/.config"
	grep -Fxq 'CONFIG_VIDEOBUF2_CORE=y' "$k/.config"
	grep -Fxq 'CONFIG_VIDEOBUF2_V4L2=y' "$k/.config"
	grep -Fxq 'CONFIG_VIDEOBUF2_MEMOPS=y' "$k/.config"
	grep -Fxq 'CONFIG_VIDEOBUF2_VMALLOC=y' "$k/.config"
	for setting in \
		CONFIG_MEDIA_ANALOG_TV_SUPPORT \
		CONFIG_MEDIA_DIGITAL_TV_SUPPORT \
		CONFIG_MEDIA_RADIO_SUPPORT \
		CONFIG_MEDIA_SDR_SUPPORT \
		CONFIG_MEDIA_PLATFORM_SUPPORT \
		CONFIG_MEDIA_TEST_SUPPORT \
		CONFIG_USB_VIDEO_CLASS_INPUT_EVDEV; do
		grep -Fxq "# $setting is not set" "$k/.config"
	done
	for setting in \
		CONFIG_VIDEO_INGENIC_ISP \
		CONFIG_VIDEO_INGENIC_ROTATE \
		CONFIG_VIDEO_INGENIC_VCODEC; do
		! grep -Eq "^${setting}=" "$k/.config"
	done
	! grep -Eq '^CONFIG_(VIDEO_INGENIC|INGENIC_ISP_CAMERA|HALLEY5_CAMERA|RD_X2000_HALLEY5_CAMERA).*=' \
		"$k/.config"
	! grep -Eq '^CONFIG_(MEDIA_PLATFORM_DRIVERS|V4L_PLATFORM_DRIVERS|V4L_MEM2MEM_DRIVERS|VIDEOBUF2_DMA_CONTIG|VIDEOBUF2_DMA_SG|V4L2_MEM2MEM_DEV|V4L2_FWNODE|V4L2_ASYNC)=' \
		"$k/.config"
	grep -Fxq '# CONFIG_SOUND is not set' "$k/.config"
	for option in VT VT_CONSOLE FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_ROTATION \
		FRAMEBUFFER_CONSOLE_DEFERRED_TAKEOVER FONT_8x16 HID_GENERIC USB_HID; do
		grep -Fxq "CONFIG_$option=y" "$k/.config"
	done
	grep -Fxq 'CONFIG_FB=y' "$k/.config"
	grep -Fxq 'CONFIG_FB_INGENIC=y' "$k/.config"
	grep -Fxq 'CONFIG_FB_INGENIC_STAGE=y' "$k/.config"
	grep -Fxq 'CONFIG_STAGE_ENDER3_V3_KE_480X272=y' "$k/.config"
	grep -Fxq '# CONFIG_IIO is not set' "$k/.config"
	grep -Fxq 'CONFIG_INPUT_TOUCHSCREEN=y' "$k/.config"
	grep -Fxq 'CONFIG_TOUCHSCREEN_NS2009=y' "$k/.config"
	grep -Fxq 'CONFIG_INPUT_MISC=y' "$k/.config"
	grep -Fxq 'CONFIG_INPUT_PWM_BEEPER=y' "$k/.config"
	grep -Fxq 'CONFIG_USB_STORAGE=y' "$k/.config"
	grep -Fxq 'CONFIG_MII=y' "$k/.config"
	grep -Fxq 'CONFIG_USB_NET_DRIVERS=y' "$k/.config"
	grep -Fxq 'CONFIG_USB_USBNET=y' "$k/.config"
	grep -Fxq 'CONFIG_USB_NET_AX88179_178A=y' "$k/.config"
	grep -Fxq 'CONFIG_USB_NET_CDC_NCM=y' "$k/.config"
	grep -Fxq 'CONFIG_USB_NET_CDCETHER=y' "$k/.config"
	! grep -Eq '^CONFIG_USB_LIBCOMPOSITE=y$' "$k/.config"
	grep -Fxq 'CONFIG_FAT_FS=y' "$k/.config"
	grep -Fxq 'CONFIG_VFAT_FS=y' "$k/.config"
	grep -Fxq "CONFIG_EXTRA_FIRMWARE=\"$firmware_names\"" "$k/.config"
	grep -Fxq "CONFIG_EXTRA_FIRMWARE_DIR=\"$kernel_firmware_dir\"" "$k/.config"
}

check_kernel_dtb() {
	k=$1
	dts="$k/module_drivers/dts/x2000/ender3-v3-ke.dts"
	dtb="$k/module_drivers/dts/x2000/ender3-v3-ke.dtb"
	decoded="$work/fre3nder-x2000-kernel-only.dts"

	grep -Fxq 'CONFIG_MIPS_CMDLINE_FROM_DTB=y' "$k/.config"
	grep -Fxq '# CONFIG_MIPS_CMDLINE_FROM_BOOTLOADER is not set' "$k/.config"

	if grep -Fq 'bootargs =' "$dts"; then
		echo 'KE DTS must not embed bootargs; A/B root selection belongs to the bootloader' >&2
		exit 1
	fi
	grep -Fq 'ingenic,drvvbus-gpio = <&gpc 9 GPIO_ACTIVE_HIGH INGENIC_GPIO_NOBIAS>;' "$dts"
	grep -Fq 'ingenic,vbus-dete-gpio = <&gpd 17 GPIO_ACTIVE_LOW INGENIC_GPIO_NOBIAS>;' "$dts"
	grep -Fq 'compatible = "pwm-beeper";' "$dts"
	grep -Fq 'pwms = <&pwm 3 1000000>;' "$dts"
	grep -Fq 'pinctrl-0 = <&pwm3_pc>;' "$dts"
	awk '
		$0 == "&otg {" { in_node = 1; next }
		in_node && $0 == "};" { exit !okay }
		in_node && /status = "okay";/ { okay = 1 }
		END { exit !okay }
	' "$dts"
	awk '
		$0 == "&otg_phy {" { in_node = 1; next }
		in_node && $0 == "};" { exit !okay }
		in_node && /status = "okay";/ { okay = 1 }
		END { exit !okay }
	' "$dts"
	dtc -I dtb -O dts -o "$decoded" "$dtb"
	grep -Fq 'creality,ender-3-v3-ke' "$decoded"
	grep -Fq 'compatible = "pwm-beeper";' "$decoded"
	if grep -Fq 'bootargs =' "$decoded"; then
		echo 'built KE DTB unexpectedly contains fixed bootargs' >&2
		exit 1
	fi
	if grep -Eq 'root=/dev/mmcblk0p(7|8)' "$decoded"; then
		echo 'built KE DTB unexpectedly contains a slot-specific root device' >&2
		exit 1
	fi
	grep -Fq 'wifi-bt-power' "$decoded"
	grep -Fq 'vmmc-supply' "$decoded"
	grep -Fq 'wlan-reg-on-gpios' "$decoded"
	grep -Fq 'ingenic,drvvbus-gpio' "$decoded"
	grep -Fq 'ingenic,vbus-dete-gpio' "$decoded"
	grep -Fq 'spi2 = "/spi-gpio-adxl345";' "$decoded"
	grep -Fq 'compatible = "spi-gpio";' "$decoded"
	grep -Fq 'compatible = "rohm,dh2228fv";' "$decoded"
	grep -Fq 'spi-max-frequency = <0x1e8480>;' "$decoded"
	rm -f -- "$decoded"
}

check_default_initramfs() {
	k=$1
	archive="$k/usr/initramfs_data.cpio"
	[ -f "$archive" ]
	entries=$(cpio -it < "$archive" 2>/dev/null)
	[ "$(printf '%s\n' "$entries" | sed '/^$/d' | wc -l)" -eq 3 ]
	printf '%s\n' "$entries" | grep -Fxq dev
	printf '%s\n' "$entries" | grep -Fxq dev/console
	printf '%s\n' "$entries" | grep -Fxq root
	! printf '%s\n' "$entries" | grep -Eq '(^|/)init$'
	nm -C --defined-only "$k/vmlinux" | awk '{print $3}' | grep -Fxq '__initramfs_size'
}

check_rootfs() {
	brout=$1
	target="$brout/target"
	inittab="$target/etc/inittab"
	metadata=$(buildroot_metadata "$brout" \
		'BUSYBOX_DIR DROPBEAR_DIR PYTHON3_VERSION_MAJOR')
	unset BUSYBOX_DIR DROPBEAR_DIR PYTHON3_VERSION_MAJOR
	eval "$metadata"
	busybox_config="${BUSYBOX_DIR:?}/.config"
	dropbear_options="${DROPBEAR_DIR:?}/localoptions.h"

	if find "$project/configs/x2000/rootfs-overlay" \
		\( -type d -name __pycache__ -o -type f \( -name '*.pyc' -o -name '*.pyo' \) \) \
		-print -quit | grep -q .; then
		echo 'RootFS overlay contains forbidden Python bytecode/cache files' >&2
		exit 1
	fi

	grep -Fxq 'BR2_ROOTFS_DEVICE_CREATION_DYNAMIC_MDEV=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_WPA_SUPPLICANT=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_WPA_SUPPLICANT_NL80211=y' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_WPA_SUPPLICANT_WEXT is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_WPA_SUPPLICANT_EAP is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_WPA_SUPPLICANT_DBUS is not set' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_LIBNL=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_DROPBEAR=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_DROPBEAR_SMALL=y' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_DROPBEAR_CLIENT is not set' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_DROPBEAR_LOCALOPTIONS_FILE="/project/configs/x2000/dropbear.localoptions"' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON3=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON3_ZLIB=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON3_PYEXPAT=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON3_SQLITE=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_PIP=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_SETUPTOOLS=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON3_SSL=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_CA_CERTIFICATES=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_NUMPY=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_LIGHTTPD=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_LIGHTTPD_PCRE=y' "$brout/.config"
	[ "$(grep -Ec '^BR2_PACKAGE_LIGHTTPD.*=y$' "$brout/.config")" -eq 2 ]
	grep -Fxq 'BR2_PACKAGE_PYTHON_PILLOW=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_PYYAML=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_TORNADO=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_MARKUPSAFE=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_CFFI=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_GREENLET=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_JINJA2=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_MARKUPSAFE=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_SERIAL=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_ZEROCONF=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_DBUS_FAST=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_STREAMING_FORM_DATA=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_DISTRO=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_PAHO_MQTT=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_PERIPHERY=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_CERTIFI=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_REQUESTS=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_REQUESTS_OAUTHLIB=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_CLICK=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_MARKDOWN=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_PYASN1=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_PYTHON_WRAPT=y' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_PYTHON_CAN is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_ALSA_LIB is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_ALSA_UTILS is not set' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_OPENSSL=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_MJPG_STREAMER=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_JPEG=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_EXPAT=y' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_SQLITE=y' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_NCURSES is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_READLINE is not set' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_ZLIB=y' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_MTD is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_BUSYBOX_SHOW_OTHERS is not set' "$brout/.config"
	grep -Fxq 'BR2_PACKAGE_IPROUTE2=y' "$brout/.config"
	[ -z "$(find "$brout/build" -maxdepth 1 -type d \
		-name 'i2c-tools-*' -print -quit)" ]

	grep -Fxq 'CONFIG_I2CGET=y' "$busybox_config"
	grep -Fxq 'CONFIG_I2CSET=y' "$busybox_config"
	grep -Fxq 'CONFIG_I2CDUMP=y' "$busybox_config"
	grep -Fxq 'CONFIG_I2CDETECT=y' "$busybox_config"
	grep -Fxq 'CONFIG_I2CTRANSFER=y' "$busybox_config"
	grep -Fxq '# CONFIG_IP is not set' "$busybox_config"
	grep -Fxq '# BR2_PACKAGE_INPUT_EVENT_DAEMON is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_SPI_TOOLS is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_SYSSTAT is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_IFUPDOWN_SCRIPTS is not set' "$brout/.config"
	[ -z "$(find "$brout/build" -maxdepth 1 -type d \
		-name 'bash-*' -print -quit)" ]
	[ ! -e "$target/bin/bash" ]
	[ "$(readlink "$target/bin/sh")" = busybox ]
	grep -Fxq 'CONFIG_ASH=y' "$busybox_config"
	grep -Fxq 'CONFIG_FEATURE_ADDUSER_TO_GROUP=y' "$busybox_config"
	grep -Fxq '# BR2_PACKAGE_ANDROID_TOOLS is not set' "$brout/.config"
	grep -Fxq '# BR2_PACKAGE_DAEMON is not set' "$brout/.config"
	# e2fsprogs needs libblkid and libuuid from util-linux.
	if ! grep -Fxq 'BR2_PACKAGE_E2FSPROGS=y' "$brout/.config" ||
	   ! grep -Fxq 'BR2_PACKAGE_RSYNC=y' "$brout/.config" ||
	   ! grep -Fxq 'BR2_PACKAGE_UTIL_LINUX_LIBBLKID=y' "$brout/.config" ||
	   ! grep -Fxq 'BR2_PACKAGE_UTIL_LINUX_LIBUUID=y' "$brout/.config" ||
	   [ ! -x "$target/sbin/mke2fs" ] || [ -L "$target/sbin/mke2fs" ] ||
	   [ ! -x "$target/sbin/tune2fs" ] || [ ! -x "$target/usr/bin/rsync" ]; then
		echo 'Fre3nder RootFS is missing the eMMC migration tools or their libraries' >&2
		exit 1
	fi
	grep -Fxq '# BR2_TARGET_GENERIC_REMOUNT_ROOTFS_RW is not set' "$brout/.config"
	grep -Fxq '# BR2_TARGET_ROOTFS_JFFS2 is not set' "$brout/.config"
	grep -Fxq '# BR2_TARGET_ROOTFS_UBIFS is not set' "$brout/.config"
	grep -Fxq 'BR2_TARGET_ROOTFS_SQUASHFS4_XZ=y' "$brout/.config"
	[ -x "$target/etc/init.d/fre3nder-root" ]
	for init_script in S10mdev S20fre3nder-provision S30fre3nder-user \
		S40fre3nder-network S50dropbear S59fre3nder-klipper-mcu \
		S60fre3nder-klipper \
		S61fre3nder-moonraker S63fre3nder-factory-app \
		S64fre3nder-display; do
		[ -x "$target/etc/init.d/$init_script" ]
	done
	[ ! -e "$target/etc/init.d/S64fre3nderscreen" ]
	[ ! -e "$target/etc/init.d/S51fre3nder-ssh-recovery-test" ]
	[ ! -e "$target/usr/share/fre3nder-ssh-recovery-test" ]
	printf '%s\n' \
		S20fre3nder-provision \
		S30fre3nder-user \
		S40fre3nder-network \
		S50dropbear \
		S59fre3nder-klipper-mcu \
		S60fre3nder-klipper \
		S61fre3nder-moonraker \
		S63fre3nder-camera \
		S63fre3nder-factory-app \
		S64fre3nder-display | sort -C
	[ -n "$busybox_config" ]
	[ -n "$dropbear_options" ]
	[ "$(readlink "$target/sbin/init")" = ../bin/busybox ]
	[ -x "$target/bin/busybox" ]
	[ -x "$target/lib/ld-linux-mipsn8.so.1" ]
	[ -x "$target/lib/libc.so.6" ]
	[ ! -e "$target/lib/ld.so.1" ]
	for elf in \
		"$target/bin/busybox" \
		"$target/usr/sbin/lighttpd" \
		"$target/usr/lib/lighttpd/mod_proxy.so" \
		"$target/sbin/ip" \
		"$target/lib/ld-linux-mipsn8.so.1" \
		"$target/lib/libc.so.6"; do
		file "$elf" | grep -q 'ELF 32-bit LSB.*MIPS, MIPS32 rel2'
		readelf -h "$elf" | grep -Eq 'Flags:.*nan2008, o32, mips32r2'
		readelf -A "$elf" | grep -Fq 'ISA: MIPS32r2'
		readelf -A "$elf" |
			grep -Fq 'FP ABI: Hard float (32-bit CPU, Any FPU)'
	done
	readelf -l "$target/bin/busybox" |
		grep -Fq 'Requesting program interpreter: /lib/ld-linux-mipsn8.so.1'
	readelf -d "$target/bin/busybox" | grep -Fq 'Shared library: [libc.so.6]'
	readelf -d "$target/bin/busybox" |
		grep -Fq 'Shared library: [ld-linux-mipsn8.so.1]'
	readelf -d "$target/lib/ld-linux-mipsn8.so.1" |
		grep -Fq 'Library soname: [ld-linux-mipsn8.so.1]'
	readelf -l "$target/lib/libc.so.6" |
		grep -Fq 'Requesting program interpreter: /lib/ld-linux-mipsn8.so.1'
	readelf -d "$target/lib/libc.so.6" |
		grep -Fq 'Shared library: [ld-linux-mipsn8.so.1]'
	grep -Fxq '# CONFIG_UDHCPD is not set' "$busybox_config"
	grep -Fxq 'CONFIG_UDHCPC=y' "$busybox_config"
	grep -Fxq 'CONFIG_NTPD=y' "$busybox_config"
	grep -Fxq '# CONFIG_FEATURE_NTPD_SERVER is not set' "$busybox_config"
	grep -Fxq '# CONFIG_FEATURE_NTPD_CONF is not set' "$busybox_config"
	grep -Fxq '# CONFIG_FEATURE_NTP_AUTH is not set' "$busybox_config"
	grep -Fxq '#define DROPBEAR_SVR_PASSWORD_AUTH 0' "$dropbear_options"
	[ -x "$target/sbin/udhcpc" ]
	[ -x "$target/sbin/ip" ]
	[ ! -L "$target/sbin/ip" ]
	[ -x "$target/usr/sbin/ntpd" ]
	[ -x "$target/sbin/blkid" ]
	[ -x "$target/sbin/pivot_root" ]
	[ -x "$target/bin/mount" ]
	[ -x "$target/bin/umount" ]
	[ ! -e "$target/usr/sbin/udhcpd" ]
	[ -x "$target/usr/sbin/wpa_supplicant" ]
	[ -x "$target/usr/sbin/dropbear" ]
	[ -x "$target/usr/bin/dropbearkey" ]
	[ -x "$target/usr/bin/python3" ]
	numpy_dir="$target/usr/lib/python${PYTHON3_VERSION_MAJOR:?}/site-packages/numpy"
	[ -d "$numpy_dir" ]
	find "$numpy_dir" -maxdepth 2 -type f \
		\( -name '__init__.py' -o -name '__init__*.pyc' \) \
		-print -quit | grep -q .
	find "$numpy_dir/core" -type f -name '_multiarray_umath*.so' \
		-print -quit | grep -q .
	[ -x "$target/usr/bin/fre3nder" ]
	[ -x "$target/usr/libexec/fre3nder/managementd" ]
	[ -x "$target/usr/libexec/fre3nder/package-core" ]
	[ -x "$target/usr/libexec/fre3nder/ota-core" ]
	[ -x "$target/usr/libexec/fre3nder/backup-core" ]
	[ -d "$target/ota/packages" ]
	[ -x "$target/etc/init.d/S57fre3nder-management" ]
	[ -x "$target/etc/init.d/S58fre3nder-app-restore" ]
	[ -x "$target/usr/sbin/lighttpd" ]
	[ -f "$target/usr/lib/lighttpd/mod_proxy.so" ]
	[ -x "$target/etc/init.d/S62fre3nder-maintenance-web" ]
	[ -f "$target/etc/lighttpd/fre3nder-maintenance.conf" ]
	[ -x "$target/etc/init.d/S62fre3nder-web" ]
	[ -s "$target/usr/share/fre3nder/web-root/maintenance/index.html" ]
	[ -s "$target/usr/share/fre3nder/web-root/maintenance/maintenance.css" ]
	[ -s "$target/usr/share/fre3nder/web-root/maintenance/maintenance.js" ]
	[ -x "$target/etc/init.d/S65fre3nder-app-runtime" ]
	[ -x "$target/usr/bin/mjpg_streamer" ]
	[ -f "$target/usr/lib/mjpg-streamer/input_uvc.so" ]
	[ -f "$target/usr/lib/mjpg-streamer/output_http.so" ]
	[ -x "$target/etc/init.d/S63fre3nder-camera" ]
	[ ! -e "$target/etc/init.d/S50lighttpd" ]
	cmp -s "$project/configs/x2000/rootfs-overlay/etc/lighttpd/fre3nder.conf" \
		"$target/etc/lighttpd/fre3nder.conf"
	cmp -s "$project/configs/x2000/rootfs-overlay/etc/lighttpd/fre3nder-maintenance.conf" \
		"$target/etc/lighttpd/fre3nder-maintenance.conf"
	[ -x "$target/usr/libexec/fre3nder/f005-mcu-state" ]
	[ -x "$target/usr/libexec/fre3nder/f005-stock-to-fre3nder" ]
	[ -x "$target/usr/bin/git" ]
	[ -f "$target/usr/libexec/fre3nder/f005_bootloader.py" ]
	[ -f "$target/usr/share/klipper/COPYING" ]
	[ -f "$target/usr/share/klipper/klippy/klippy.py" ]
	[ -f "$target/usr/share/klipper/klippy/chelper/c_helper.so" ]
	[ -x "$target/usr/bin/klipper_mcu" ]
	[ -f "$target/usr/share/fre3nder/f005-mcu-release.json" ]
	cmp -s "$project/configs/x2000/f005-mcu-release.json" \
		"$target/usr/share/fre3nder/f005-mcu-release.json"
	[ -f "$target/usr/share/fre3nder/f005-runtime-target.json" ]
	[ ! -L "$target/usr/share/fre3nder/f005-runtime-target.json" ]
	expected_f005_runtime_target=$(validate_f005_firmware "$target$f005_target_path" --runtime-target)
	printf '%s\n' "$expected_f005_runtime_target" | \
		cmp -s - "$target/usr/share/fre3nder/f005-runtime-target.json"
	[ "$(stat -c '%a' "$target$f005_target_path")" = 644 ]
	cmp -s "$version_file" "$target/usr/share/fre3nder/VERSION"
	if [ "$artifact_mode" = development ]; then
		printf '%s\n' \
			'mode=development' \
			"commit=$project_commit" \
			"build_input_sha256=$build_input_sha256" |
			cmp -s - "$target/usr/share/fre3nder/DEVELOPMENT"
	else
		[ ! -e "$target/usr/share/fre3nder/DEVELOPMENT" ]
	fi
	[ -f "$target/usr/share/fre3nder/defaults/printer.cfg" ]
	[ -f "$target/usr/share/fre3nder/defaults/moonraker.conf" ]
	[ -f "$target/usr/share/fre3nder/defaults/camera.conf" ]
	cmp -s "$project/configs/klipper-f005/printer-f005-mainline.cfg" \
		"$target/usr/share/fre3nder/defaults/printer.cfg"
	cmp -s "$project/configs/klipper-f005/fre3nder_filament_recovery.py" \
		"$target/usr/share/klipper/klippy/extras/fre3nder_filament_recovery.py"
	cmp -s \
		"$project/configs/x2000/rootfs-overlay/usr/share/fre3nder/defaults/moonraker.conf" \
		"$target/usr/share/fre3nder/defaults/moonraker.conf"
	cmp -s \
		"$project/configs/x2000/rootfs-overlay/usr/share/fre3nder/defaults/camera.conf" \
		"$target/usr/share/fre3nder/defaults/camera.conf"
	grep -Fxq 'x2000_passive_uart: True' \
		"$target/usr/share/fre3nder/defaults/printer.cfg"
	file "$target/usr/bin/klipper_mcu" |
		grep -q 'ELF 32-bit LSB.*MIPS, MIPS32 rel2'
	readelf -h "$target/usr/bin/klipper_mcu" |
		grep -Eq 'Flags:.*o32, mips32r2'
	readelf -h "$target/usr/bin/klipper_mcu" | grep -Fq 'nan2008'
	readelf -A "$target/usr/bin/klipper_mcu" |
		grep -Fq 'FP ABI: Hard float (32-bit CPU, Any FPU)'
	readelf -l "$target/usr/bin/klipper_mcu" |
		grep -Fq 'Requesting program interpreter: /lib/ld-linux-mipsn8.so.1'
	[ "$(stat -c '%a' "$target/usr/bin/klipper_mcu")" = 755 ]
	[ ! -e "$target/etc/klipper/printer.cfg" ]
	host_mcu_service="$target/etc/init.d/S59fre3nder-klipper-mcu"
	grep -Fq 'binary=${FRE3NDER_KLIPPER_MCU:-/usr/bin/klipper_mcu}' \
		"$host_mcu_service"
	grep -Fq 'host_tty=${FRE3NDER_KLIPPER_HOST_MCU_TTY:-/tmp/klipper_host_mcu}' \
		"$host_mcu_service"
	grep -Fq 'spi_device=${FRE3NDER_ADXL_SPI_DEVICE:-/dev/spidev2.0}' \
		"$host_mcu_service"
	grep -Fq -- '-c root:fre3nder' "$host_mcu_service"
	grep -Fq -- '-x "$binary" -- -r -I "$host_tty"' "$host_mcu_service"
	grep -Fq 'set_status spi-unavailable' "$host_mcu_service"
	grep -Fq 'set_status startup-failed' "$host_mcu_service"
	service="$target/etc/init.d/S60fre3nder-klipper"
	grep -Fq 'input_tty=$runtime/printer' "$service"
	grep -Fq 'api_socket=${FRE3NDER_KLIPPER_API_SOCKET:-$runtime/klippy.sock}' \
		"$service"
	grep -Fq 'set_status starting' "$service"
	grep -Fq -- '-a "$api_socket"' "$service"
	grep -Fq 'set_status startup-failed' "$service"
	grep -Fq 'set_status host-mcu-unavailable' "$service"
	grep -Fq 'rm -f "$pid_file" "$input_tty" "$api_socket"' "$service"
	if grep -Fq '"$python" "$klippy" "$config" -l "$log_file"' "$service"; then
		echo 'Fre3nder RootFS contains obsolete Klippy /tmp input-TTY launch' >&2
		exit 1
	fi
	moonraker_service="$target/etc/init.d/S61fre3nder-moonraker"
	grep -Fq 'service-start moonraker' "$moonraker_service"
	! grep -Fq 'start-stop-daemon' "$moonraker_service"
	grep -Fxq '[include fre3nder/*.conf]' \
		"$target/usr/share/fre3nder/defaults/moonraker.conf"
	grep -Fxq '[webcam fre3nder_camera]' \
		"$target/usr/share/fre3nder/defaults/camera.conf"
	seed="$target/usr/share/fre3nder/system-apps/moonraker.fre3app"
	[ -f "$seed" ] && [ ! -L "$seed" ]
	[ ! -e "$target/opt/fre3nder/moonraker" ]
	[ ! -e "$target/opt/fre3nder/moonraker-env" ]
	factory_seed=${FRE3NDER_FACTORY_FRE3NDERSCREEN_APP:?}
	rootfs_seed="$target/usr/share/fre3nder/factory-apps/fre3nderscreen.fre3app"
	[ -f "$rootfs_seed" ] && [ ! -L "$rootfs_seed" ]
	[ "$(stat -c '%a' "$rootfs_seed")" = 644 ]
	cmp -s "$factory_seed" "$rootfs_seed"
	for legacy in \
		"$target/opt/fre3nder/fre3nderscreen" \
		"$target/usr/share/fre3nderscreen" \
		"$target/usr/share/licenses/fre3nderscreen" \
		"$target/usr/share/fre3nder/defaults/fre3nderscreen.json"; do
		[ ! -e "$legacy" ] && [ ! -L "$legacy" ]
	done
	! grep -Fq 'fre3nderscreen' "$target/etc/init.d/S30fre3nder-user"
	display_service="$target/etc/init.d/S64fre3nder-display"
	grep -Fxq 'input_name=${FRE3NDER_DISPLAY_INPUT_NAME:-ns2009_ts}' \
		"$display_service"
	grep -Fq 'FRE3NDER_DISPLAY_API=1' "$display_service"
	grep -Fq 'FRE3NDER_DISPLAY_FRAMEBUFFER="$framebuffer"' "$display_service"
	grep -Fq 'FRE3NDER_DISPLAY_INPUT="$input_link"' "$display_service"
	grep -Fq '"$package_core" "display-service-$action"' "$display_service"
	! grep -Fq 'FRE3NDERSCREEN_' "$display_service"
	! grep -Fq '/dev/input/event0' "$display_service"
	[ ! -e "$target/usr/share/klipper/.git" ]
	grep -Fxq '[update_manager]' \
		"$target/usr/share/fre3nder/defaults/moonraker.conf"
	grep -Fxq 'channel: stable' \
		"$target/usr/share/fre3nder/defaults/moonraker.conf"
	grep -Fxq 'enable_system_updates: False' \
		"$target/usr/share/fre3nder/defaults/moonraker.conf"
	file "$target/usr/share/klipper/klippy/chelper/c_helper.so" |
		grep -q 'ELF 32-bit LSB shared object, MIPS, MIPS32 rel2'
	readelf -h "$target/usr/share/klipper/klippy/chelper/c_helper.so" |
		grep -Eq 'Flags:.*o32, mips32r2'
	readelf -h "$target/usr/share/klipper/klippy/chelper/c_helper.so" |
		grep -Fq 'nan2008'
	readelf -A "$target/usr/share/klipper/klippy/chelper/c_helper.so" |
		grep -Fq 'FP ABI: Hard float (32-bit CPU, Any FPU)'
	if find "$target" -type f -name mcu_util -print -quit | grep -q .; then
		echo 'Fre3nder RootFS contains forbidden BYOF mcu_util' >&2
		exit 1
	fi
	[ ! -e "$target/init" ]
	[ -d "$target/dev/pts" ]
	[ -d "$target/home" ] && [ ! -L "$target/home" ]
	[ -d "$target/rom" ] && [ ! -L "$target/rom" ]
	[ -d "$target/mnt/fre3nder-root" ] && [ ! -L "$target/mnt/fre3nder-root" ]
	[ -d "$target/var" ] && [ ! -L "$target/var" ]
	[ "$(readlink "$target/var/run")" = ../run ]
	[ "$(readlink "$target/var/lock")" = ../run/lock ]
	[ -d "$target/root/.ssh" ] && [ ! -L "$target/root/.ssh" ]
	[ "$(readlink "$target/etc/resolv.conf")" = ../run/fre3nder/resolv.conf ]
	mkdir_line=$(grep -nF '::sysinit:/bin/mkdir -p /dev/pts' "$inittab" | cut -d: -f1)
	mount_line=$(grep -nF '::sysinit:/bin/mount -t devpts devpts /dev/pts' "$inittab" | cut -d: -f1)
	[ "$mkdir_line" -lt "$mount_line" ]
	grep -Fq '::sysinit:/bin/mount -t tmpfs -o mode=1777,nosuid,nodev tmpfs /tmp' \
		"$inittab"
	grep -Fq '"$mount_cmd" -t vfat -o ro,nosuid,nodev,noexec' \
		"$target/etc/init.d/S20fre3nder-provision"
	! grep -Eq 'blkid.*TYPE|TYPE=.*vfat' \
		"$target/etc/init.d/S20fre3nder-provision"
	grep -Fq 'usb_wait_seconds=${FRE3NDER_USB_WAIT_SECONDS:-10}' \
		"$target/etc/init.d/S20fre3nder-provision"
	grep -Fq 'multiple provisioning volumes found; refusing all' \
		"$target/etc/init.d/S20fre3nder-provision"
	[ ! -e "$target/persist" ]
	[ ! -e "$target/etc/init.d/S09fre3nder-storage" ]
	[ ! -e "$target/etc/init.d/S10fre3nder-persistence" ]
	root_setup="$target/etc/init.d/fre3nder-root"
	grep -Fxq '::sysinit:/etc/init.d/fre3nder-root start' "$inittab"
	root_setup_line=$(
		grep -nF '::sysinit:/etc/init.d/fre3nder-root start' "$inittab" |
		cut -d: -f1
	)
	rcs_line=$(
		grep -nF '::sysinit:/usr/libexec/fre3nder/console services' "$inittab" |
		cut -d: -f1
	)
	[ "$root_setup_line" -lt "$rcs_line" ]
	grep -Fq 'LABEL="FRE3NDERSYS-U"' "$root_setup"
	grep -Fq 'LABEL="FRE3NDERHOME-U"' "$root_setup"
	grep -Fq 'LABEL="FRE3NDERSYS-I"' "$root_setup"
	grep -Fq 'LABEL="FRE3NDERHOME-I"' "$root_setup"
	[ "$(grep -Fc '"$mount_cmd" -t ext4 -o rw,nosuid,nodev' "$root_setup")" -eq 2 ]
	grep -Fq 'lowerdir=/,upperdir=$system_mount/upper,workdir=$system_mount/work' \
		"$root_setup"
	grep -Fq '"$pivot_root_cmd" "$new_root" "$new_root/rom"' "$root_setup"
	if grep -Eq 'fsck|mkfs|mke2fs|/dev/sd[a-z]|FRE3NDERDATA' "$root_setup"; then
		echo 'Fre3nder root setup contains filesystem repair, formatting or a fixed USB device' >&2
		exit 1
	fi
	grep -Fq 'root_state=${FRE3NDER_ROOT_STATE:-/run/fre3nder-root}' \
		"$target/etc/init.d/S60fre3nder-klipper"
	grep -Fq 'while [ "$seconds" -lt 30 ]' \
		"$target/etc/init.d/S40fre3nder-network"
	grep -Fq '"$ifconfig" lo 127.0.0.1 netmask 255.0.0.0 up' \
		"$target/etc/init.d/S40fre3nder-network"
	grep -Fq 'Ethernet selected; DHCP lease acquired' \
		"$target/etc/init.d/S40fre3nder-network"
	grep -Fq 'lease_file=$runtime/lease' \
		"$target/etc/init.d/S40fre3nder-network"
	grep -Fq 'printf '\''%s\n'\'' "$interface" > "$lease_file"' \
		"$target/usr/libexec/fre3nder/udhcpc"
	grep -Fq '"$udhcpc" -f -i "$interface"' \
		"$target/etc/init.d/S40fre3nder-network"
	! grep -Eq 'udhcpc .*-[^ ]*b.*-[^ ]*q|udhcpc .*-[^ ]*q.*-[^ ]*b' \
		"$target/etc/init.d/S40fre3nder-network"
	grep -Fq '[ ! -s "$provisioning/enable_ssh" ]' \
		"$target/etc/init.d/S50dropbear"
	grep -Fq 'config=$provisioning/wpa_supplicant.conf' \
		"$target/etc/init.d/S40fre3nder-network"
	grep -Fq 'install -m 0600 "$provisioning/authorized_keys"' \
		"$target/etc/init.d/S50dropbear"
	grep -Fq '/dev/pts devpts ' "$target/etc/init.d/S50dropbear"
	grep -Fq 'dropbear_ed25519_host_key' "$target/etc/init.d/S50dropbear"
	grep -Fq 'root_active()' "$target/etc/init.d/S50dropbear"
	grep -Fq 'fre3nder_ssh_dir=${FRE3NDER_SSH_DIR:-$fre3nder_state_dir/ssh}' \
		"$target/etc/init.d/S50dropbear"
	! grep -E -i -q 's09x2000|fre3nderdata|usb|sd\[a-z\]|mmcblk0|p9|p10' \
		"$target/etc/init.d/S50dropbear"
	grep -Fq '"$dropbear" -r "$hostkey" -P "$pid_file"' \
		"$target/etc/init.d/S50dropbear"
	! grep -Eq '"\$dropbear"[[:space:]]+-s([[:space:]]|$)' \
		"$target/etc/init.d/S50dropbear"
	if find "$target" -type f \( -name authorized_keys -o -name wpa_supplicant.conf -o -name 'id_*' \) -print -quit | grep -q .; then
		echo 'Fre3nder RootFS contains credential files' >&2
		exit 1
	fi
	if find "$target" -type f -name enable_ssh -print -quit | grep -q .; then
		echo 'Fre3nder RootFS enables SSH at build time' >&2
		exit 1
	fi
	if find "$target" -type f -name '*dropbear*host*key*' -print -quit | grep -q .; then
		echo 'Fre3nder RootFS contains persistent Dropbear host keys' >&2
		exit 1
	fi
	if find "$target/root/.ssh" -mindepth 1 -print -quit | grep -q .; then
		echo 'Fre3nder RootFS contains SSH state' >&2
		exit 1
	fi
	if grep -R -I -E -q -- '-----BEGIN [A-Z ]*PRIVATE KEY-----|(^|[[:space:]])psk=' \
		"$target/etc" "$target/root" 2>/dev/null; then
		echo 'Fre3nder RootFS contains credential material' >&2
		exit 1
	fi
	# Only fre3nder-root may reference the internal persistence partitions.
	if grep -R -E -i -q 'mmcblk0p1([^0-9]|$)|ota:kernel|slot-b-selector|slot-b-revert' \
		"$target/etc/init.d" "$target/etc/inittab" "$target/etc/fstab" 2>/dev/null ||
	   grep -R -E -i -q --exclude=fre3nder-root 'mmcblk0p(9|10)([^0-9]|$)' \
		"$target/etc/init.d" "$target/etc/inittab" "$target/etc/fstab" 2>/dev/null; then
		echo 'Fre3nder RootFS contains selector or reserved-partition logic' >&2
		exit 1
	fi

	firmware="$target/lib/firmware/cypress/cyfmac43430-sdio.bin"
	firmware_link="$target/lib/firmware/brcm/brcmfmac43430-sdio.bin"
	clm="$target/lib/firmware/cypress/cyfmac43430-sdio.clm_blob"
	clm_link="$target/lib/firmware/brcm/brcmfmac43430-sdio.clm_blob"
	nvram="$target/lib/firmware/brcm/brcmfmac43430-sdio.txt"
	license="$target/usr/share/licenses/linux-firmware/LICENCE.cypress"
	nvram_license="$target/usr/share/licenses/radxa-rkwifibt/LICENSE"
	[ "$(sha256sum "$firmware" | awk '{print $1}')" = \
		93f3c40c94340c29a40714cb04e3e89974870fcae42a844b8a4544750159f40d ]
	[ -L "$firmware_link" ]
	[ "$(readlink "$firmware_link")" = ../cypress/cyfmac43430-sdio.bin ]
	[ "$(sha256sum "$clm" | awk '{print $1}')" = \
		3376b9c9b32d16bf762e21c7fafb665365070ae240d092498d0d1987c22022aa ]
	[ -L "$clm_link" ]
	[ "$(readlink "$clm_link")" = ../cypress/cyfmac43430-sdio.clm_blob ]
	[ "$(sha256sum "$nvram" | awk '{print $1}')" = \
		6167b8aaa5e80eabe09ac5bd8570760e5241aa3a9a6243a94be9fcba33cc1915 ]
	[ "$(wc -c < "$nvram")" -eq 1016 ]
	cmp -s \
		"$project/configs/x2000/rootfs-overlay/lib/firmware/brcm/brcmfmac43430-sdio.txt" \
		"$nvram"
	[ "$(sha256sum "$license" | awk '{print $1}')" = \
		ae0db6cc4db33941148df0f67de53e76a77b1b5a46b3165edb7040aa2750015f ]
	[ "$(sha256sum "$nvram_license" | awk '{print $1}')" = \
		ec1dabfa95bf2e8f0de4311a9ceacfd841c45a772bf7eab3aa4c121284616df2 ]
	cmp -s \
		"$project/configs/x2000/rootfs-overlay/usr/share/licenses/radxa-rkwifibt/LICENSE" \
		"$nvram_license"
}

build() {
	jobs=${JOBS:-4}
	prepare_buildroot
	prepare_klipper_overlay
	# Runtime delivered exclusively through the verified image system-app seed.
	brout="$work/buildroot-output-fre3nder"
	extra_overlay="$klipper_overlay"
	configure_buildroot "$brout" "$extra_overlay"
	make -C "$buildroot" O="$brout" -j"$jobs" toolchain
	write_buildroot_toolchain_fingerprint "$brout"
	make -C "$buildroot" O="$brout" -j"$jobs" linux-firmware
	stage_kernel_firmware "$brout"
	kernel_cross_compile="$brout/host/bin/mipsel-buildroot-linux-gnu-"
	kernel_cc="${kernel_cross_compile}gcc.br_real"
	[ -x "$kernel_cc" ]
	prepare_kernel "$kernel_cross_compile" "$kernel_cc"
	k="$kernel"
	LOCALVERSION= make -C "$k" -j"$jobs" ARCH=mips \
		CROSS_COMPILE="$kernel_cross_compile" CC="$kernel_cc" \
		HOSTCFLAGS='-Wno-error=incompatible-pointer-types' xImage dtbs
	check_default_initramfs "$k"
	check_kernel_dtb "$k"
	[ "$(LOCALVERSION= make -s -C "$k" ARCH=mips CROSS_COMPILE="$kernel_cross_compile" \
		CC="$kernel_cc" kernelrelease)" = "$kernel_release" ]

	out="$full_out"
	build_klipper_chelper "$brout"
	build_klipper_mcu "$brout"
	make -C "$buildroot" O="$brout" -j"$jobs"
	check_rootfs "$brout"

	rm -rf -- "$out"
	mkdir -p "$out"
	cp "$k/arch/mips/boot/compressed/xImage" "$out/kernel.uImage"
	cp "$brout/images/rootfs.squashfs" "$out/rootfs.squashfs"
	cp "$k/module_drivers/dts/x2000/ender3-v3-ke.dtb" "$out/ender3-v3-ke.dtb"
	cp "$k/.config" "$out/effective-kernel-config"
	cp "$brout/.config" "$out/buildroot.config"

	write_build_manifest "$out" \
		buildroot.config \
		effective-kernel-config \
		ender3-v3-ke.dtb \
		kernel.uImage \
		rootfs.squashfs
	(cd "$out" && sha256sum build-manifest.json buildroot.config \
		effective-kernel-config ender3-v3-ke.dtb kernel.uImage rootfs.squashfs) \
		> "$out/SHA256SUMS"
	(cd "$out" && sha256sum -c SHA256SUMS)

	[ "$(find "$out" -maxdepth 1 -type f | wc -l)" -eq 7 ]
	file "$out/kernel.uImage" "$out/rootfs.squashfs" "$out/ender3-v3-ke.dtb"
	file "$out/rootfs.squashfs" | grep -q ', xz compressed,'
	dumpimage -l "$out/kernel.uImage"
	fdtdump "$out/ender3-v3-ke.dtb" 2>&1 | grep -E \
		'ender-3-v3-ke|wifi-bt-power|wlan-reg-on-gpios'
	if fdtdump "$out/ender3-v3-ke.dtb" 2>&1 | \
		grep -Eq 'bootargs =|root=/dev/mmcblk0p(7|8)'; then
		echo 'kernel artifact DTB unexpectedly contains slot-specific bootargs' >&2
		exit 1
	fi
	[ "$(stat -c '%s' "$out/kernel.uImage")" -lt 8388608 ]
	[ "$(stat -c '%s' "$out/rootfs.squashfs")" -lt 524288000 ]
	unsquashfs -ll "$out/rootfs.squashfs" | grep -q '/dev/pts$'
	! strings "$k/vmlinux" | grep -q 'ingenic,halley5'
	strings "$k/vmlinux" | grep -q 'creality,ender-3-v3-ke'
}

build_kernel_only() {
	jobs=${JOBS:-4}
	[ "$artifact_mode" != development ] || printf '[fre3nder-toolchain] START %s\n' "$(date +%s)"
	prepare_buildroot
	brout="$work/buildroot-output-fre3nder"
	configure_buildroot "$brout"
	make -C "$buildroot" O="$brout" -j"$jobs" toolchain
	write_buildroot_toolchain_fingerprint "$brout"
	[ "$artifact_mode" != development ] || printf '[fre3nder-toolchain] END %s\n' "$(date +%s)"
	make -C "$buildroot" O="$brout" -j"$jobs" linux-firmware
	stage_kernel_firmware "$brout"
	kernel_cross_compile="$brout/host/bin/mipsel-buildroot-linux-gnu-"
	kernel_cc="${kernel_cross_compile}gcc.br_real"
	[ -x "$kernel_cc" ]
	prepare_kernel "$kernel_cross_compile" "$kernel_cc"
	k="$kernel"
	LOCALVERSION= make -C "$k" -j"$jobs" ARCH=mips \
		CROSS_COMPILE="$kernel_cross_compile" CC="$kernel_cc" \
		HOSTCFLAGS='-Wno-error=incompatible-pointer-types' xImage dtbs
	check_default_initramfs "$k"
	[ "$(LOCALVERSION= make -s -C "$k" ARCH=mips CROSS_COMPILE="$kernel_cross_compile" \
		CC="$kernel_cc" kernelrelease)" = "$kernel_release" ]
	check_kernel_dtb "$k"

	out="$kernel_out"
	rm -rf -- "$out"
	mkdir -p "$out"
	cp "$k/arch/mips/boot/compressed/xImage" "$out/kernel.uImage"
	cp "$k/module_drivers/dts/x2000/ender3-v3-ke.dtb" "$out/ender3-v3-ke.dtb"
	cp "$k/.config" "$out/effective-kernel-config"
	write_build_manifest "$out" \
		kernel.uImage ender3-v3-ke.dtb effective-kernel-config
	(cd "$out" && sha256sum build-manifest.json kernel.uImage \
		ender3-v3-ke.dtb effective-kernel-config) \
		> "$out/SHA256SUMS"
	(cd "$out" && sha256sum -c SHA256SUMS)

	[ "$(find "$out" -maxdepth 1 -type f | wc -l)" -eq 5 ]
	file "$out/kernel.uImage" "$out/ender3-v3-ke.dtb"
	dumpimage -l "$out/kernel.uImage"
	[ "$(stat -c '%s' "$out/kernel.uImage")" -lt 8388608 ]
	if strings "$k/vmlinux" | grep -q 'ingenic,halley5'; then
		exit 1
	fi
	strings "$k/vmlinux" | grep -q 'creality,ender-3-v3-ke'
}

build_rootfs_only() {
	prepare_buildroot
	prepare_klipper_overlay
	# Runtime delivered exclusively through the verified image system-app seed.
	brout="$work/buildroot-output-fre3nder"
	configure_buildroot "$brout" \
		"$klipper_overlay"
	make -C "$buildroot" O="$brout" -j"${JOBS:-4}" toolchain
	write_buildroot_toolchain_fingerprint "$brout"
	build_klipper_chelper "$brout"
	build_klipper_mcu "$brout"
	make -C "$buildroot" O="$brout" rootfs-squashfs
	check_rootfs "$brout"

	out="$rootfs_out"
	rm -rf -- "$out"
	mkdir -p "$out"
	cp "$brout/images/rootfs.squashfs" "$out/rootfs.squashfs"
	cp "$brout/.config" "$out/buildroot.config"
	write_build_manifest "$out" buildroot.config rootfs.squashfs
	(cd "$out" && sha256sum build-manifest.json buildroot.config \
		rootfs.squashfs) > "$out/SHA256SUMS"
	(cd "$out" && sha256sum -c SHA256SUMS)

	[ "$(find "$out" -maxdepth 1 -type f | wc -l)" -eq 4 ]
	file "$out/rootfs.squashfs" | grep -q ', xz compressed,'
	[ "$(stat -c '%s' "$out/rootfs.squashfs")" -lt 524288000 ]
}

prepare_buildroot_toolchain() {
	prepare_artifact_provenance
	prepare_buildroot
	brout="$work/buildroot-output-fre3nder"
	configure_buildroot "$brout"
	make -C "$buildroot" O="$brout" -j"${JOBS:-4}" toolchain
	write_buildroot_toolchain_fingerprint "$brout"
}

case "${1:-build}" in
	fetch-kernel) fetch_kernel_inputs ;;
	fetch-rootfs) fetch_rootfs_inputs ;;
	fetch-buildroot) fetch_buildroot_inputs ;;
	fetch-fre3nderscreen) "$project/build/x2000/fre3nderscreen-component.sh" fetch ;;
	build) prepare_artifact_provenance; build ;;
	build-kernel-only) prepare_artifact_provenance; build_kernel_only ;;
	build-rootfs-only) prepare_artifact_provenance; build_rootfs_only ;;
	build-fre3nderscreen-app) "$project/build/x2000/fre3nderscreen-component.sh" build ;;
	prepare-buildroot-toolchain) prepare_buildroot_toolchain ;;
	*) echo 'usage: fre3nder-x2000 {fetch-kernel|fetch-rootfs|fetch-buildroot|fetch-fre3nderscreen|build|build-kernel-only|build-rootfs-only|build-fre3nderscreen-app|prepare-buildroot-toolchain}' >&2; exit 2 ;;
esac
