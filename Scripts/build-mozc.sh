#!/bin/bash
# 用語を加えたMozcをiPhone・iPhoneシミュレータ・Mac向けにビルドし、SkkishKitの中の生成物を置き換える。
# 生成物はコミットしてあるので、Mozcの版か、用語も含むMozc/の中を変えたときだけ使う。
# 使い方: Scripts/build-mozc.sh <作業用ディレクトリ>   bazeliskかbazelが要る（BAZELで場所を渡せる）。
set -euo pipefail
commit=83e3c2bc7dd937cdfaeefc12dffce68a1e4a58bb
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mkdir -p "$1" && cd "$1" && pwd)
bazel=${BAZEL:-$(command -v bazelisk || command -v bazel)}
kit="$repo/Packages/SkkishKit"

if [ ! -d "$work/mozc" ]; then
    git init -q "$work/mozc"
    git -C "$work/mozc" remote add origin https://github.com/google/mozc
fi
git -C "$work/mozc" fetch -q --depth 1 origin "$commit"
git -C "$work/mozc" checkout -q "$commit"
mkdir -p "$work/mozc/src/skkish"
cp "$repo"/Mozc/{BUILD.bazel,mozc_engine.h,mozc_engine.cc} "$work/mozc/src/skkish/"

cd "$work/mozc/src"
# Scripts/build-terms.pyで作った用語を、Mozcの辞書に加える。
cp "$repo/Mozc/terms.txt" data/dictionary_oss/skkish_terms.txt
git checkout -q data/dictionary_oss/BUILD.bazel
sed -i '' 's/^        "dictionary09.txt",$/&\
        "skkish_terms.txt",/' data/dictionary_oss/BUILD.bazel
build() {
    "$bazel" --output_user_root="$work/bazel" build --config=release_build --check_visibility=false "$@"
}
rm -rf "$work/libs" "$work/headers"
mkdir -p "$work/headers"
cp "$repo/Mozc/mozc_engine.h" "$repo/Mozc/module.modulemap" "$work/headers/"
library() { # 名前 ターゲット 追加の引数…
    build "${@:3}" "//skkish:$2"
    mkdir -p "$work/libs/$1"
    cp -L "bazel-bin/skkish/$2_lipo.a" "$work/libs/$1/libmozc_engine.a"
    chmod u+w "$work/libs/$1/libmozc_engine.a"
    strip -S "$work/libs/$1/libmozc_engine.a"
}
library ios mozc_ios --ios_multi_cpus=arm64
library simulator mozc_ios --ios_multi_cpus=sim_arm64
library macos mozc_macos --macos_cpus=arm64
build //data_manager/oss:mozc.data

rm -rf "$kit/Binaries/MozcEngine.xcframework"
arguments=()
for library in "$work"/libs/*/libmozc_engine.a; do
    arguments+=(-library "$library" -headers "$work/headers")
done
xcodebuild -create-xcframework "${arguments[@]}" -output "$kit/Binaries/MozcEngine.xcframework"
mkdir -p "$kit/Sources/SkkishConversion/Resources"
cp -fL bazel-bin/data_manager/oss/mozc.data "$kit/Sources/SkkishConversion/Resources/mozc.data"
chmod u+w "$kit/Sources/SkkishConversion/Resources/mozc.data"
