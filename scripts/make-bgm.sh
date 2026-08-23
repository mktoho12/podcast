#!/usr/bin/env bash
# 本編の長さに合わせて BGM を1本の WAV に書き出す。
#
# 過去回（#18/#19/#20）は Cafe Breeze を Audition 上で20回以上
# 手で並べていた。それを1コマンドに置き換えるもの。
#
# 構成（#18/#19/#20 から採寸）:
#   コーヒーブレイク 23.75秒 → 無音 6.6秒 → Cafe Breeze ループ
#   → コーヒーブレイク 110秒（アウトロ）
#
# 使い方:
#   ./scripts/make-bgm.sh <本編の秒数> [出力先]
#   ./scripts/make-bgm.sh 4058.9 ~/Documents/正しいラジオ/21-正しいシェアハウス/bgm.wav
#
# できたファイルを Audition の BGM トラックに 00:55 から1クリップで置く。
# トラックのフェーダーは -10dB（過去回と同じ）にすること。
# ※ このスクリプトは音量を変えない。素材のまま等倍で出力する。

set -euo pipefail

RADIO_DIR="${RADIO_DIR:-$HOME/Documents/正しいラジオ}"
SRC_DIR="${SRC_DIR:-$RADIO_DIR/20-正しいラジオ/Imported Files}"

INTRO="$SRC_DIR/コーヒーブレイク (1) 44100 1.wav"   # 77.4s（頭で23.75s使う）
LOOP="$SRC_DIR/Cafe Breeze 44100 1.wav"            # 182.52s
OUTRO="$SRC_DIR/コーヒーブレイク 44100 1.wav"        # 尻で110s使う

# 過去回（#18/#19/#20）から採った固定値
INTRO_LEN=23.75    # 頭のコーヒーブレイクの長さ
GAP=6.646          # 頭のあと、Cafe Breeze が始まるまでの無音
OUTRO_LEN=110.0    # 尻のコーヒーブレイク（3回とも110秒ちょうど）
TAIL=12.0          # 本編が終わったあとBGMを鳴らし続ける長さ
FADE=2.0           # フェード秒数

usage() { echo "usage: $0 <本編の秒数> [出力先]" >&2; exit 1; }
[ $# -ge 1 ] || usage

BODY_SEC="$1"
OUT="${2:-./bgm.wav}"

for f in "$INTRO" "$LOOP" "$OUTRO"; do
  [ -f "$f" ] || { echo "素材が見つからない: $f" >&2; exit 1; }
done

# 全体の長さ = 本編 + 余韻。そこから頭と尻を引いた分を Cafe Breeze で埋める。
TOTAL_SEC=$(python3 -c "print($BODY_SEC + $TAIL)")
LOOP_SEC=$(python3 -c "print(max(0, $TOTAL_SEC - $INTRO_LEN - $GAP - $OUTRO_LEN))")
LOOP_LEN=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$LOOP")
LOOP_N=$(python3 -c "import math; print(math.ceil($LOOP_SEC / $LOOP_LEN))")

echo "本編      : ${BODY_SEC}秒 (+ 余韻 ${TAIL}秒 = ${TOTAL_SEC}秒)"
echo "イントロ  : コーヒーブレイク ${INTRO_LEN}秒 + 無音 ${GAP}秒"
echo "ループ部  : Cafe Breeze ${LOOP_SEC}秒 (${LOOP_LEN}秒 × ${LOOP_N}周ぶんから切り出し)"
echo "アウトロ  : コーヒーブレイク ${OUTRO_LEN}秒"
echo "出力      : $OUT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 1. 頭のイントロ（末尾フェードアウト付き）
ffmpeg -v error -y -i "$INTRO" -t "$INTRO_LEN" \
  -af "afade=t=out:st=$(python3 -c "print($INTRO_LEN-$FADE)"):d=$FADE" \
  -c:a pcm_s16le -ar 44100 -ac 2 "$TMP/intro.wav"

# 2. 無音のつなぎ
ffmpeg -v error -y -f lavfi -i anullsrc=r=44100:cl=stereo -t "$GAP" \
  -c:a pcm_s16le "$TMP/gap.wav"

# 3. ループ部（必要な周回ぶん連結して、必要な長さで切り、両端フェード）
ffmpeg -v error -y -stream_loop "$((LOOP_N))" -i "$LOOP" -t "$LOOP_SEC" \
  -af "afade=t=in:st=0:d=$FADE,afade=t=out:st=$(python3 -c "print(max(0,$LOOP_SEC-$FADE))"):d=$FADE" \
  -c:a pcm_s16le -ar 44100 -ac 2 "$TMP/loop.wav"

# 3b. 尻のコーヒーブレイク（頭フェードイン・末尾フェードアウト）
ffmpeg -v error -y -i "$OUTRO" -t "$OUTRO_LEN" \
  -af "afade=t=in:st=0:d=$FADE,afade=t=out:st=$(python3 -c "print($OUTRO_LEN-4)"):d=4" \
  -c:a pcm_s16le -ar 44100 -ac 2 "$TMP/outro.wav"

# 4. 連結
printf "file '%s'\n" "$TMP/intro.wav" "$TMP/gap.wav" "$TMP/loop.wav" "$TMP/outro.wav" > "$TMP/list.txt"
ffmpeg -v error -y -f concat -safe 0 -i "$TMP/list.txt" -c:a pcm_s16le -ar 44100 -ac 2 "$OUT"

RESULT=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT")
echo "完成: ${RESULT}秒"
