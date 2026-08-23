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
# 末尾は「しゃべり終わり」を基準に組む:
#   …しゃべり終わり ─[音楽だけ MUSIC_TAIL秒]─ 音楽終わり ─[沈黙 SILENCE_TAIL秒]─ 終端
#
# しゃべり終わりの時刻は素材から自動検出する（-t で明示も可）。
# 素材の末尾に沈黙が長く残っていれば音楽はその中で終わり、
# 沈黙がなければ音楽が本編からはみ出す。手でやっていた調整と同じ。
#
# 使い方:
#   ./scripts/make-bgm.sh <素材のWAV> [出力先]
#   ./scripts/make-bgm.sh ~/Documents/正しいラジオ/21-正しいシェアハウス/正しいシェアハウス2.wav
#
# オプション:
#   -t <秒>   しゃべり終わりの時刻を手で指定する（自動検出を使わない）
#   -m <秒>   しゃべり終わり後、音楽だけを鳴らす長さ（既定 8）
#   -s <秒>   音楽が終わったあとの沈黙の長さ（既定 3）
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
FADE=2.0           # フェード秒数

# 末尾の組み立て（-m / -s で変えられる）
MUSIC_TAIL=8.0     # しゃべり終わってから音楽が終わるまで
SILENCE_TAIL=3.0   # 音楽が終わってから終端までの沈黙
SPEECH_END=""      # -t で指定。空なら素材から自動検出

usage() {
  echo "usage: $0 [-t 秒] [-m 秒] [-s 秒] <素材のWAV> [出力先]" >&2
  echo "  -t  しゃべり終わりの時刻（既定: 素材から自動検出）" >&2
  echo "  -m  しゃべり終わり後、音楽だけの長さ（既定 ${MUSIC_TAIL}）" >&2
  echo "  -s  音楽のあとの沈黙の長さ（既定 ${SILENCE_TAIL}）" >&2
  exit 1
}

while getopts "t:m:s:h" opt; do
  case "$opt" in
    t) SPEECH_END="$OPTARG" ;;
    m) MUSIC_TAIL="$OPTARG" ;;
    s) SILENCE_TAIL="$OPTARG" ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))
[ $# -ge 1 ] || usage

SRC="$1"
[ -f "$SRC" ] || { echo "素材が見つからない: $SRC" >&2; exit 1; }
OUT="${2:-./bgm.wav}"

BODY_SEC=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$SRC")

# しゃべり終わりを検出する。
# 末尾が無音で終わっていれば、その無音の始まりが最後の発話の終わり。
# ※ ffmpeg は末尾の無音を閉じるため、ファイル終端に silence_end を必ず出す。
#    これを「発話が再開した」と誤読しないよう、終端との一致で判定する。
if [ -z "$SPEECH_END" ]; then
  SIL=$(ffmpeg -hide_banner -nostats -i "$SRC" \
      -af "silencedetect=noise=-38dB:d=0.8" -f null - 2>&1 \
    | grep -oE "silence_(start|end): [0-9.]+" || true)
  SILFILE="$(mktemp)"
  printf '%s\n' "$SIL" > "$SILFILE"
  SPEECH_END=$(python3 - "$BODY_SEC" "$SILFILE" <<'PYEOF'
import sys, re
total = float(sys.argv[1])
events = []
for line in open(sys.argv[2]):
    m = re.match(r'silence_(start|end): ([0-9.]+)', line.strip())
    if m:
        events.append((m.group(1), float(m.group(2))))
# 末尾の silence_end がファイル終端なら、それは無音を閉じただけ。捨てる。
if events and events[-1][0] == 'end' and abs(events[-1][1] - total) < 0.05:
    events.pop()
# その結果、最後が silence_start なら、そこがしゃべり終わり。
if events and events[-1][0] == 'start':
    print(f"{events[-1][1]:.3f}")
else:
    print(f"{total:.3f}")
PYEOF
)
  rm -f "$SILFILE"
  echo "しゃべり終わり: ${SPEECH_END}秒（自動検出）"
else
  echo "しゃべり終わり: ${SPEECH_END}秒（指定）"
fi

# 音楽が終わる時刻 = しゃべり終わり + 音楽だけの時間
MUSIC_END=$(python3 -c "print($SPEECH_END + $MUSIC_TAIL)")
# 全体の長さ = 音楽の終わり + 沈黙
TOTAL_SEC=$(python3 -c "print($MUSIC_END + $SILENCE_TAIL)")
# Cafe Breeze で埋める分 = 音楽の終わりまでから、頭と尻を引いたもの
LOOP_SEC=$(python3 -c "print(max(0, $MUSIC_END - $INTRO_LEN - $GAP - $OUTRO_LEN))")
LOOP_LEN=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$LOOP")
LOOP_N=$(python3 -c "import math; print(math.ceil($LOOP_SEC / $LOOP_LEN))")

echo "素材      : ${BODY_SEC}秒"
echo "イントロ  : コーヒーブレイク ${INTRO_LEN}秒 + 無音 ${GAP}秒"
echo "ループ部  : Cafe Breeze ${LOOP_SEC}秒 (${LOOP_LEN}秒 × ${LOOP_N}周ぶんから切り出し)"
echo "アウトロ  : コーヒーブレイク ${OUTRO_LEN}秒 → ${MUSIC_END}秒で音楽終わり"
echo "末尾      : 沈黙 ${SILENCE_TAIL}秒 → 全体 ${TOTAL_SEC}秒"
echo "出力      : $OUT"

OVERHANG=$(python3 -c "print(round($MUSIC_END - $BODY_SEC, 2))")
if python3 -c "exit(0 if $MUSIC_END > $BODY_SEC else 1)"; then
  echo "          ※ 音楽が素材より ${OVERHANG}秒はみ出す"
else
  echo "          ※ 音楽は素材の末尾 ${OVERHANG#-}秒手前で終わる"
fi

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

# 3c. 末尾の沈黙
ffmpeg -v error -y -f lavfi -i anullsrc=r=44100:cl=stereo -t "$SILENCE_TAIL" \
  -c:a pcm_s16le "$TMP/tail.wav"

# 4. 連結
printf "file '%s'\n" "$TMP/intro.wav" "$TMP/gap.wav" "$TMP/loop.wav" \
  "$TMP/outro.wav" "$TMP/tail.wav" > "$TMP/list.txt"
ffmpeg -v error -y -f concat -safe 0 -i "$TMP/list.txt" -c:a pcm_s16le -ar 44100 -ac 2 "$OUT"

RESULT=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT")
echo "完成: ${RESULT}秒"
